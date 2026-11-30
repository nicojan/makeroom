import Photos
import XCTest
@testable import MakeRoom

/// The request plumbing behind every picture: it must never leave a task waiting, whenever the cancel arrives.
@MainActor
final class MediaLoaderTests: XCTestCase {
    func test_cancelWhileWaitingResumesAtOnceAndCancelsTheRequest() async {
        let task = Task { @MainActor in
            await MediaLoader.shared.run { (_: @escaping @Sendable (Result<Int, MediaLoadError>) -> Void) -> PHImageRequestID in
                PHImageRequestID(41)  // PhotoKit never answers
            }
        }
        try? await Task.sleep(for: .milliseconds(100))
        task.cancel()
        let result = await task.value
        XCTAssertEqual(result, .failure(.cancelled), "the continuation resumed instead of leaking")
    }

    func test_cancelBeforeTheRequestIsMadeNeverMakesIt() async {
        let began = Locked(false)
        let task = Task { @MainActor in
            await MediaLoader.shared.run { (_: @escaping @Sendable (Result<Int, MediaLoadError>) -> Void) -> PHImageRequestID in
                began.set(true)
                return PHImageRequestID(42)
            }
        }
        task.cancel()  // the task has not started yet: this test is on the main actor
        let result = await task.value
        XCTAssertEqual(result, .failure(.cancelled))
        XCTAssertFalse(began.get(), "a cancel that arrives first stops the request from starting")
    }

    func test_boxCancelBeforeInstallResumesWithCancelled() async {
        let box = RequestBox<Int>()
        box.cancel { _ in }
        let result = await withCheckedContinuation { (continuation: CheckedContinuation<Result<Int, MediaLoadError>, Never>) in
            XCTAssertFalse(box.install(continuation))
        }
        XCTAssertEqual(result, .failure(.cancelled))
    }

    func test_attachAfterCancelTellsTheCallerToCancelTheRequest() {
        let box = RequestBox<Int>()
        box.cancel { _ in XCTFail("no request id yet") }
        XCTAssertTrue(box.attach(7))
    }

    func test_aLateAnswerAfterCancelIsIgnored() async {
        let box = RequestBox<Int>()
        let result = await withCheckedContinuation { (continuation: CheckedContinuation<Result<Int, MediaLoadError>, Never>) in
            XCTAssertTrue(box.install(continuation))
            _ = box.attach(9)
            let cancelled = Locked<PHImageRequestID?>(nil)
            box.cancel { cancelled.set($0) }
            XCTAssertEqual(cancelled.get(), 9)
            box.finish(.success(1))  // would crash on a second resume
        }
        XCTAssertEqual(result, .failure(.cancelled))
    }

    func test_theFirstAnswerWins() async {
        let box = RequestBox<Int>()
        let result = await withCheckedContinuation { (continuation: CheckedContinuation<Result<Int, MediaLoadError>, Never>) in
            _ = box.install(continuation)
            box.finish(.success(1))
            box.finish(.success(2))
        }
        XCTAssertEqual(result, .success(1))
    }

    func test_assetsThatAreGoneAreLeftOutOfABatchLookup() async {
        let found = await AssetResolver.shared.assets(for: ["no-such-asset-1", "no-such-asset-2"])
        XCTAssertTrue(found.isEmpty)
        let one = await AssetResolver.shared.asset(for: "no-such-asset-3")
        XCTAssertNil(one)
    }

    // Ruling 55: a thumbnail is decoded before it reaches the screen, so scrolling never waits on a decode.
    func test_preparedThumbnailKeepsItsPixelsAndIsDecoded() async {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 192, height: 128), format: {
            let format = UIGraphicsImageRendererFormat(); format.scale = 1; return format
        }()).image { context in
            UIColor.systemTeal.setFill(); context.fill(CGRect(x: 0, y: 0, width: 192, height: 128))
        }
        let encoded = UIImage(data: source.pngData()!)!  // lazily decoded, as PhotoKit's can be
        let prepared = await MediaLoader.preparedForDisplay(encoded)
        XCTAssertEqual(prepared.cgImage?.width, 192)
        XCTAssertEqual(prepared.cgImage?.height, 128)
        XCTAssertFalse(prepared === encoded, "a decoded copy, not the lazily decoded original")
    }
}

/// A value that tests read and write from closures that may run anywhere.
private final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value
    init(_ value: Value) { self.value = value }
    func get() -> Value { lock.withLock { value } }
    func set(_ new: Value) { lock.withLock { value = new } }

}

