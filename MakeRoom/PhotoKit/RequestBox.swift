import Foundation
import Photos

enum MediaLoadError: Error, Equatable {
    case notFound, cancelled, failed
}

/// A value that PhotoKit hands over on its own queue but that is only used from one place afterwards.
struct Handoff<Value>: @unchecked Sendable {
    let value: Value
}

/// Ties one PhotoKit request to one awaiting task. Whatever happens first (the result, a cancel that arrives
/// before or after the request id is known) resumes the continuation exactly once, so no task is left waiting.
final class RequestBox<Value: Sendable>: @unchecked Sendable {
    typealias Outcome = Result<Value, MediaLoadError>

    private let lock = NSLock()
    private var continuation: CheckedContinuation<Outcome, Never>?
    private var requestID: PHImageRequestID?
    private var finished = false
    private var cancelled = false

    /// Stores the continuation. False when a cancel got there first: the continuation is already resumed and no
    /// request should be made.
    func install(_ continuation: CheckedContinuation<Outcome, Never>) -> Bool {
        let wasCancelled = lock.withLock { () -> Bool in
            if cancelled { finished = true } else { self.continuation = continuation }
            return cancelled
        }
        if wasCancelled { continuation.resume(returning: .failure(.cancelled)) }
        return !wasCancelled
    }

    /// Remembers the request id. True when the task was cancelled while the request was being made, so the caller
    /// must cancel the request now.
    func attach(_ id: PHImageRequestID) -> Bool {
        lock.withLock {
            requestID = id
            return cancelled
        }
    }

    /// Resumes with the outcome the first time it is called; later calls (late PhotoKit callbacks) do nothing.
    func finish(_ outcome: Outcome) {
        let pending = lock.withLock { () -> CheckedContinuation<Outcome, Never>? in
            guard !finished else { return nil }
            finished = true
            defer { continuation = nil }
            return continuation
        }
        pending?.resume(returning: outcome)
    }

    /// Resumes the waiting task with `.cancelled` and hands back the request id, if there is one, to cancel.
    func cancel(_ cancelRequest: (PHImageRequestID) -> Void) {
        let id = lock.withLock { () -> PHImageRequestID? in
            cancelled = true
            return requestID
        }
        finish(.failure(.cancelled))
        if let id { cancelRequest(id) }
    }
}
