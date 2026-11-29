import Photos
import ObjectiveC

enum M0 {
  static func has(_ o: AnyObject, _ k: String) -> Bool {
    if o.responds(to: NSSelectorFromString(k)) { return true }
    let isK = "is" + k.prefix(1).uppercased() + k.dropFirst()
    return o.responds(to: NSSelectorFromString(isK)) }
  static func kv(_ o: NSObject?, _ k: String) -> String {
    guard let o else { return "nilobj" }; guard has(o, k) else { return "NA" }
    guard let v = o.value(forKey: k) else { return "nil" }; return "\(v)" }
  static func call(_ cls: String, _ sel: String, _ a: Any?, _ b: Any? = nil) -> AnyObject? {
    guard let c = NSClassFromString(cls) as? NSObject.Type else { return nil }
    let s = NSSelectorFromString(sel); guard c.responds(to: s) else { return nil }
    return (b == nil ? c.perform(s, with: a) : c.perform(s, with: a, with: b))?.takeUnretainedValue() }
  static func first(_ r: AnyObject?) -> NSObject? { (r as? PHFetchResult<AnyObject>)?.firstObject as? NSObject }
  static func fsize(_ r: PHAssetResource) -> Int64 { has(r, "fileSize") ? ((r.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? -1) : -1 }
  static func gb(_ x: Int64) -> String { String(format: "%.2f GB", Double(x) / 1e9) }

  static func run() -> String {
    var o = ""
    // A. iCloud Photos enabled
    o += "A. isCloudPhotoLibraryEnabled = \(kv(PHPhotoLibrary.shared(), "isCloudPhotoLibraryEnabled"))\n"
    // B. Shared Library role
    let lo = PHFetchOptions()
    guard has(lo, "photoLibrary") else { return o + "B. PHFetchOptions.photoLibrary NA\n" }
    lo.setValue(PHPhotoLibrary.shared(), forKey: "photoLibrary")
    let scope0 = first(call("PHLibraryScope", "fetchActiveLibraryScopeWithOptions:", lo))
    o += "B. active library scope: \(scope0 == nil ? "none" : "found")\n"
    if let all = call("PHLibraryScope", "fetchLibraryScopesWithOptions:", lo) as? PHFetchResult<AnyObject> {
      o += "   fetchLibraryScopesWithOptions count=\(all.count)\n" }
    let scope = scope0 ?? first(call("PHLibraryScope", "fetchLibraryScopesWithOptions:", lo))
    o += "   using scope: \(scope == nil ? "none" : "found") assetCount=\(kv(scope, "assetCount")) status=\(kv(scope, "status"))\n"
    if let scope {
      let owner = first(call("PHShareParticipant", "fetchOwnerParticipantInShare:options:", scope, lo))
      let me = first(call("PHShareParticipant", "fetchCurrentUserParticipantInShare:options:", scope, lo))
      o += "   owner: isCurrentUser=\(kv(owner, "isCurrentUser")) role=\(kv(owner, "participantRole"))\n"
      o += "   me:    isCurrentUser=\(kv(me, "isCurrentUser")) role=\(kv(me, "participantRole"))\n"
      if let all = call("PHShareParticipant", "fetchParticipantsInShare:options:", scope, lo) as? PHFetchResult<AnyObject> {
        var roles: [String] = []; all.enumerateObjects { p, _, _ in roles.append("\(kv(p as? NSObject, "isCurrentUser"))/\(kv(p as? NSObject, "participantRole"))") }
        o += "   participants (isCurrentUser/role): \(roles)\n" }
    }
    do {
      let mo = PHFetchOptions(); mo.setValue(true, forKey: "includeOnlyContentContributedByCurrentUser"); mo.fetchLimit = 1
      let oo = PHFetchOptions(); oo.setValue(true, forKey: "includeBothPrivateAssetsAndSharedContentContributedByCurrentUser")
      let mine = PHAsset.fetchAssets(with: mo).firstObject
      var other: PHAsset? = nil
      let allShared = PHAsset.fetchAssets(with: PHFetchOptions())
      for i in stride(from: 0, to: allShared.count, by: 7) { let a = allShared.object(at: i)
        if (a.value(forKey: "participatesInLibraryScope") as? Bool) == true, mine?.localIdentifier != a.localIdentifier {
          let c = call("PHShareParticipant", "fetchContributorsForAsset:options:", a, lo) as? PHFetchResult<AnyObject>
          var cur = false; c?.enumerateObjects { p, _, _ in if (p.value(forKey: "isCurrentUser") as? Bool) == true { cur = true } }
          if !cur && (c?.count ?? 0) > 0 { other = a; break } } }
      for (label, a) in [("mine", mine), ("other's", other)] { guard let a else { o += "   no \(label) asset\n"; continue }
        let c = call("PHShareParticipant", "fetchContributorsForAsset:options:", a, lo) as? PHFetchResult<AnyObject>
        var d: [String] = []; c?.enumerateObjects { p, _, _ in let p = p as? NSObject; d.append("cur=\(kv(p, "isCurrentUser")) role=\(kv(p, "participantRole")) kind=\(kv(p, "participantKind"))") }
        o += "   contributors of \(label) shared asset: \(d)\n" }
      _ = oo
    }
    // C. Recently Deleted
    let base = PHFetchOptions(); base.includeHiddenAssets = true; base.includeAllBurstAssets = true
    let nDefault = PHAsset.fetchAssets(with: base).count
    let t = PHFetchOptions(); t.includeHiddenAssets = true; t.includeAllBurstAssets = true
    if has(t, "includeTrashedAssets") {
      t.setValue(true, forKey: "includeTrashedAssets")
      let all = PHAsset.fetchAssets(with: t); var n = 0; var bytes: Int64 = 0; var oldest: Date? = nil
      all.enumerateObjects { a, _, _ in
        if (a.value(forKey: "isTrashed") as? Bool) == true { n += 1
          bytes += PHAssetResource.assetResources(for: a).first { [.photo, .video, .audio].contains($0.type) }.map(fsize) ?? 0
          if let d = a.value(forKey: "trashedDate") as? Date { oldest = min(oldest ?? d, d) } } }
      o += "C. default fetch \(nDefault); with includeTrashedAssets \(all.count); trashed \(n) items \(gb(bytes)); oldest trashedDate \(oldest.map { "\($0)" } ?? "-")\n"
    } else { o += "C. includeTrashedAssets NA\n" }
    let co = PHFetchOptions(); co.setValue(true, forKey: "includeTrashBinAlbum")
    let albums = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .any, options: co)
    albums.enumerateObjects { c, _, _ in
      let st = c.assetCollectionSubtype.rawValue
      guard st > 1000000000 || (c.localizedTitle ?? "").lowercased().contains("deleted") else { return }
      let ao = PHFetchOptions(); ao.setValue(true, forKey: "includeTrashedAssets"); ao.includeHiddenAssets = true
      let fa = PHAsset.fetchAssets(in: c, options: ao); var bytes: Int64 = 0
      fa.enumerateObjects { a, _, _ in bytes += PHAssetResource.assetResources(for: a).first { [.photo, .video, .audio].contains($0.type) }.map(fsize) ?? 0 }
      o += "   album '\(c.localizedTitle ?? "?")' subtype \(st): \(fa.count) items \(gb(bytes))\n" }
    do {
      let x = PHFetchOptions(); x.setValue(PHPhotoLibrary.shared(), forKey: "photoLibrary"); x.setValue(true, forKey: "includeTrashedAssets")
      x.setValue(NSPredicate(format: "trashedState != 0"), forKey: "internalPredicate")
      o += "   internalPredicate trashedState!=0 with library: \(PHAsset.fetchAssets(with: x).count)\n"
    }
    // D. local availability + isCloudPhotoLibraryAsset (sample)
    let assets = PHAsset.fetchAssets(with: base); let step = max(1, assets.count / 3000)
    var loc: [String: Int] = [:]; var cpl: [String: Int] = [:]; var sampled = 0
    for i in stride(from: 0, to: assets.count, by: step) { let a = assets.object(at: i); sampled += 1
      cpl[kv(a, "isCloudPhotoLibraryAsset"), default: 0] += 1
      if let r = PHAssetResource.assetResources(for: a).first(where: { [.photo, .video, .audio].contains($0.type) }) { loc[kv(r, "locallyAvailable"), default: 0] += 1 } }
    o += "D. sampled \(sampled): primary locallyAvailable \(loc); isCloudPhotoLibraryAsset \(cpl)\n"
    // E. bursts
    let nb = PHFetchOptions(); nb.includeHiddenAssets = true
    var reps = 0; PHAsset.fetchAssets(with: nb).enumerateObjects { a, _, _ in if a.representsBurst { reps += 1 } }
    o += "E. burst stacks \(reps); assets with bursts collapsed \(PHAsset.fetchAssets(with: nb).count) vs all frames \(nDefault)\n"
    return o
  }
}
