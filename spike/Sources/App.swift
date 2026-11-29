import SwiftUI
import Photos

@main struct SizeSpikeApp: App {
  var body: some Scene { WindowGroup { ContentView() } }
}

struct Row {
  let id: String; let media: Int; let subtypes: UInt
  let scope: String; let deletable: String; let cloudShared: String
  let primary: Int64; let originals: Int64; let all: Int64; let nRes: Int; let date: String
}

func kv(_ o: NSObject, _ k: String) -> String {
  guard o.responds(to: NSSelectorFromString(k)) else { return "NA" }
  guard let v = o.value(forKey: k) else { return "nil" }
  if let b = v as? Bool { return b ? "1" : "0" }
  return "\(v)"
}
func size(_ r: PHAssetResource) -> Int64 {
  guard r.responds(to: NSSelectorFromString("fileSize")) else { return -1 }
  return (r.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? -1
}

@MainActor final class Scanner: ObservableObject {
  @Published var status = "Idle"
  @Published var log = ""
  func run() {
    status = "Requesting access…"
    PHPhotoLibrary.requestAuthorization(for: .readWrite) { auth in
      Task { @MainActor in
        guard auth == .authorized else { self.status = "Access: \(auth.rawValue) (need full access)"; return }
        if ProcessInfo.processInfo.arguments.contains("-fullscan") { self.scan(); return }
        #if os(iOS)
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-deltest"), i + 1 < args.count, let n = Int(args[i + 1]) {
          self.status = "Delete test \(n)…"; Task { let r = await DelTest.run(n: n); self.status = r; self.log = r }; return }
        #endif
        self.status = "Milestone 0 checks…"
        Task.detached { let r = M0.run()
          let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
          try? r.write(to: dir.appendingPathComponent("m0.txt"), atomically: true, encoding: .utf8)
          print(r); Task { @MainActor in self.status = "M0 done"; self.log = r } }
      }
    }
  }
  func scan() {
    status = "Scanning…"
    Task.detached(priority: .userInitiated) {
      let t0 = Date()
      let opts = PHFetchOptions()
      opts.includeHiddenAssets = true
      opts.includeAllBurstAssets = true
      let assets = PHAsset.fetchAssets(with: opts)
      let n = assets.count
      var rows: [Row] = []; rows.reserveCapacity(n)
      let df = ISO8601DateFormatter()
      let originalTypes: Set<PHAssetResourceType> = [.photo, .video, .pairedVideo, .alternatePhoto, .audio]
      for i in 0..<n {
        autoreleasepool {
          let a = assets.object(at: i)
          let res = PHAssetResource.assetResources(for: a)
          let primary = res.first { $0.type == .photo || $0.type == .video || $0.type == .audio }.map(size) ?? -1
          let orig = res.filter { originalTypes.contains($0.type) }.map(size).filter { $0 > 0 }.reduce(0, +)
          let all = res.map(size).filter { $0 > 0 }.reduce(0, +)
          rows.append(Row(id: a.localIdentifier, media: a.mediaType.rawValue, subtypes: a.mediaSubtypes.rawValue,
                          scope: kv(a, "participatesInLibraryScope"), deletable: kv(a, "cloudIsDeletable"),
                          cloudShared: kv(a, "isCloudSharedAsset"),
                          primary: primary, originals: orig, all: all, nRes: res.count,
                          date: a.creationDate.map { df.string(from: $0) } ?? ""))
        }
        if i % 1000 == 0 { let s = "Scanning \(i)/\(n)…"; Task { @MainActor in self.status = s } }
      }
      let secs = Date().timeIntervalSince(t0)
      // summary
      func gb(_ x: Int64) -> String { String(format: "%.1f GB", Double(x) / 1e9) }
      var groups: [String: (Int, Int64)] = [:]
      for r in rows { let k = "scope=\(r.scope) deletable=\(r.deletable) media=\(r.media)"
        let g = groups[k] ?? (0, 0); groups[k] = (g.0 + 1, g.1 + max(r.primary, 0)) }
      var out = "Assets: \(n)  scan: \(String(format: "%.1f", secs)) s\n"
      out += "Primary total: \(gb(rows.map { max($0.primary, 0) }.reduce(0, +)))  originals: \(gb(rows.map(\.originals).reduce(0, +)))  all resources: \(gb(rows.map(\.all).reduce(0, +)))\n"
      out += "Missing size: \(rows.filter { $0.primary < 0 }.count)\n\n"
      for k in groups.keys.sorted() { let g = groups[k]!; out += "\(k): \(g.0) items, \(gb(g.1))\n" }
      var sizeById: [String: (Int64, String)] = [:]
      for r in rows { sizeById[r.id] = (max(r.primary, 0), r.scope) }
      for key in ["includeBothPrivateAssetsAndSharedContentContributedByCurrentUser", "includeOnlyContentContributedByCurrentUser"] {
        let o = PHFetchOptions(); o.includeHiddenAssets = true; o.includeAllBurstAssets = true
        guard o.responds(to: NSSelectorFromString(key)) else { out += "\n\(key): NA"; continue }
        o.setValue(true, forKey: key)
        let f = PHAsset.fetchAssets(with: o)
        var c0 = 0, c1 = 0; var s0: Int64 = 0, s1: Int64 = 0
        f.enumerateObjects { a, _, _ in let v = sizeById[a.localIdentifier] ?? (0, "?")
          if v.1 == "1" { c1 += 1; s1 += v.0 } else { c0 += 1; s0 += v.0 } }
        out += "\n\(key): total \(f.count); personal \(c0) \(gb(s0)); shared \(c1) \(gb(s1))"
      }
      out += "\n"
      // CSV
      var csv = "id,media,subtypes,scope,deletable,cloudShared,primary,originals,all,nres,date\n"
      for r in rows { csv += "\(r.id),\(r.media),\(r.subtypes),\(r.scope),\(r.deletable),\(r.cloudShared),\(r.primary),\(r.originals),\(r.all),\(r.nRes),\(r.date)\n" }
      let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      let url = dir.appendingPathComponent("sizespike.csv")
      try? csv.write(to: url, atomically: true, encoding: .utf8)
      try? out.write(to: dir.appendingPathComponent("sizespike-summary.txt"), atomically: true, encoding: .utf8)
      print(out); print("CSV: \(url.path)")
      let final = out
      Task { @MainActor in self.status = "Done"; self.log = final + "\nCSV: \(url.path)" }
    }
  }
}

struct ContentView: View {
  @StateObject var s = Scanner()
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("SizeSpike").font(.title.bold())
      Text(s.status)
      Button("Scan") { s.run() }.buttonStyle(.borderedProminent)
      ScrollView { Text(s.log).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
    }.padding().onAppear { s.run() }
  }
}
