#if os(iOS)
import Photos
import UIKit

enum DelTest {
  static func run(n: Int) async -> String {
    let t0 = Date()
    let img = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { c in UIColor.systemTeal.setFill(); c.fill(CGRect(x: 0, y: 0, width: 8, height: 8)) }
    var ids: [String] = []
    var made = 0
    while made < n {
      let k = min(500, n - made); var batch: [String] = []
      do { try await PHPhotoLibrary.shared().performChanges {
          for _ in 0..<k { if let ph = PHAssetCreationRequest.creationRequestForAsset(from: img).placeholderForCreatedAsset { batch.append(ph.localIdentifier) } } }
      } catch { return "create failed after \(made): \(error)" }
      ids += batch; made += k
    }
    let tc = Date().timeIntervalSince(t0)
    let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
    let t1 = Date()
    do {
      try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets) }
      let left = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).count
      return "DELTEST n=\(n) created in \(String(format: "%.1f", tc))s; one delete request OK in \(String(format: "%.1f", Date().timeIntervalSince(t1)))s (incl. alert); remaining visible \(left)"
    } catch { return "DELTEST n=\(n) delete FAILED: \(error)" }
  }
}
#endif
