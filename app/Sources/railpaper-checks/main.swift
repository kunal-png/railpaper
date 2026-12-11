// The test suite: `swift run railpaper-checks` (exits non-zero on any failure).
import Foundation
import CryptoKit
import RailpaperCore
import CoreGraphics

nonisolated(unsafe) var failures = 0, passed = 0
func check(_ ok: Bool, _ what: String, file: String = #file, line: Int = #line) {
    if ok { passed += 1 } else { failures += 1; print("FAIL \(what)  (\((file as NSString).lastPathComponent):\(line))") }
}
func temp() -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("rp-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

// MARK: fixtures: a tiny art release signed with a throwaway key
let PNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(base64Encoded: "AAAADUlIRFIAAAABAAAAAQgGAAAAHxXEiQAAAA1JREFUeJxjYGBg+A8AAQQBAHAgOM8AAAAASUVORK5CYII=")!
func png(_ tag: String) -> Data { PNG + Data(tag.utf8) } // valid header + chunks; tail bytes make each unique
let key = Curve25519.Signing.PrivateKey()
func sha(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

struct Release {
    var version: Int, tag: String
    var files: [String: Data] // path -> bytes
    var worlds: [String: [String]] // slug -> paths
    var shared: [String]
    func manifest() -> Data {
        func e(_ p: String) -> [String: Any] { ["path": p, "size": files[p]!.count, "sha256": sha(files[p]!)] }
        let m: [String: Any] = ["version": version, "tag": tag,
            "worlds": worlds.keys.sorted().map { ["slug": $0, "spec": ["slug": $0, "theme": "earth"], "files": worlds[$0]!.map(e)] as [String: Any] },
            "shared": shared.map(e)]
        return try! JSONSerialization.data(withJSONObject: m, options: [.sortedKeys])
    }
    func pointer() -> Data { try! JSONSerialization.data(withJSONObject: ["version": version, "tag": tag]) }
}
func sig(_ d: Data) -> Data { Data(try! key.signature(for: d).base64EncodedString().utf8) }

// a fake CDN: serves the release, can fail or tamper
final class CDN: @unchecked Sendable {
    var release: Release
    var down = false
    var tamper: [String: Data] = [:]
    var failAfter: Int? = nil // fail every request after this many
    var requests: [String] = []
    init(_ r: Release) { release = r }
    func fetch(_ url: URL, _ max: Int) async throws -> Data {
        requests.append(url.path)
        if down { throw URLError(.notConnectedToInternet) }
        if let n = failAfter, requests.count > n { throw URLError(.networkConnectionLost) }
        let p = url.path
        let body: Data
        if p.hasSuffix("/art-latest.json") { body = release.pointer() }
        else if p.hasSuffix("/art-latest.json.sig") { body = sig(release.pointer()) }
        else if p.hasSuffix("/assets/manifest.json") { body = release.manifest() }
        else if p.hasSuffix("/assets/manifest.json.sig") { body = sig(release.manifest()) }
        else {
            let rel = String(p[p.range(of: "/assets/")!.upperBound...])
            guard let d = tamper[rel] ?? release.files[rel] else { throw URLError(.fileDoesNotExist) }
            body = d
        }
        if body.count > max { throw ArtError.tooBig(p) }
        return body
    }
}

func makeStore(_ cdn: CDN, support: URL, bundled: URL? = nil) -> ArtStore {
    ArtStore(support: support, bundled: bundled, publicKey: key.publicKey, base: URL(string: "https://cdn.jsdelivr.net/gh/kunal-png/railpaper")!, fetch: cdn.fetch)
}

let v1 = Release(version: 1, tag: "art-v1",
    files: ["cabin.png": png("cabin"), "worlds/a/sky.png": png("a-sky"), "worlds/a/near-1.png": png("a-near"),
            "worlds/b/sky.png": png("b-sky"), "worlds/b/near-1.png": png("b-near")],
    worlds: ["a": ["worlds/a/sky.png", "worlds/a/near-1.png"], "b": ["worlds/b/sky.png", "worlds/b/near-1.png"]],
    shared: ["cabin.png"])

// bundled art: the release manifest plus only world a and the shared files
func bundle(_ r: Release, worlds: [String]) -> URL {
    let b = temp()
    try! r.manifest().write(to: b.appendingPathComponent("manifest.json"))
    try! sig(r.manifest()).write(to: b.appendingPathComponent("manifest.json.sig"))
    for p in r.shared + worlds.flatMap({ r.worlds[$0]! }) {
        let u = b.appendingPathComponent(p)
        try! FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! r.files[p]!.write(to: u)
    }
    return b
}

// MARK: checks

func run() async {
    // paths
    for bad in ["../x.png", "worlds/../../x.png", "/abs.png", "a/b.js", "A.png", "a//b.png", "a.png.exe", ""] {
        check(!ArtStore.isSafePath(bad), "refuses path \(bad)")
    }
    check(ArtStore.isSafePath("worlds/amber-dunes/near-1.png"), "accepts a world path")

    // bundled art works offline
    do {
        let cdn = CDN(v1); cdn.down = true
        let s = makeStore(cdn, support: temp(), bundled: bundle(v1, worlds: ["a"]))
        await s.refresh()
        check(s.availableWorlds == ["a"], "offline: built-in world rides (\(s.availableWorlds))")
        check(s.url(for: "cabin.png") != nil, "offline: built-in cabin served")
        check(s.url(for: "worlds/b/sky.png") == nil, "offline: missing world not served")
        check(s.lastError != nil, "offline: error kept for retry")
    }

    // full download
    do {
        let cdn = CDN(v1)
        let sup = temp()
        let s = makeStore(cdn, support: sup, bundled: bundle(v1, worlds: ["a"]))
        await s.refresh()
        check(s.availableWorlds == ["a", "b"], "download: world b arrives (\(s.availableWorlds))")
        check(s.url(for: "worlds/b/near-1.png").map { (try? Data(contentsOf: $0)) == v1.files["worlds/b/near-1.png"] } == true, "download: file content")
        check(!cdn.requests.contains { $0.hasSuffix("worlds/a/sky.png") }, "download: built-in files not fetched")
        // a second refresh at the same version fetches only the pointer
        cdn.requests = []
        await s.refresh()
        check(cdn.requests.count == 2, "same version: only the pointer is fetched (\(cdn.requests))")
        // a new store over the same folder remembers everything
        let s2 = makeStore(CDN(v1), support: sup, bundled: bundle(v1, worlds: ["a"]))
        check(s2.availableWorlds == ["a", "b"], "restart: downloaded worlds remembered")
    }

    // interrupted mid-world: never half a world
    do {
        let cdn = CDN(v1)
        cdn.failAfter = 3 // pointer, its signature, then one file of world b (the bundled manifest is already v1)
        let s = makeStore(cdn, support: temp(), bundled: bundle(v1, worlds: ["a"]))
        await s.refresh()
        check(s.availableWorlds == ["a"], "interrupted: b not available half-loaded (\(s.availableWorlds))")
        cdn.failAfter = nil
        await s.refresh()
        check(s.availableWorlds == ["a", "b"], "interrupted: resumes later")
    }

    // tampering
    do {
        let cdn = CDN(v1); cdn.tamper["worlds/b/sky.png"] = png("evil")
        let s = makeStore(cdn, support: temp(), bundled: bundle(v1, worlds: ["a"]))
        await s.refresh()
        check(s.availableWorlds == ["a"], "wrong hash: world refused")
        check(s.url(for: "worlds/b/sky.png") == nil, "wrong hash: file not served")
    }
    do {
        var bad = v1; bad.files["worlds/b/sky.png"] = png("b-sky") + Data(count: 10)
        let cdn = CDN(v1); cdn.tamper["worlds/b/sky.png"] = bad.files["worlds/b/sky.png"]
        let s = makeStore(cdn, support: temp(), bundled: bundle(v1, worlds: ["a"]))
        await s.refresh()
        check(s.availableWorlds == ["a"], "oversize: world refused")
    }
    do {
        // signed by someone else
        let other = Curve25519.Signing.PrivateKey()
        let s = ArtStore(support: temp(), bundled: bundle(v1, worlds: ["a"]), publicKey: other.publicKey,
                         base: URL(string: "https://cdn.jsdelivr.net/gh/x/y")!, fetch: CDN(v1).fetch)
        await s.refresh()
        check(s.availableWorlds.isEmpty, "foreign signature: even bundled manifest refused")
    }
    do {
        // not a PNG, even with the right hash
        var r = v1; r.version = 2; r.tag = "art-v2"; r.files["worlds/b/sky.png"] = Data("<script>alert(1)</script>".utf8)
        let cdn = CDN(r)
        let s = makeStore(cdn, support: temp(), bundled: bundle(v1, worlds: ["a"]))
        await s.refresh()
        check(!s.availableWorlds.contains("b"), "non-PNG content refused")
    }
    do {
        // a path that escapes, inside a validly signed manifest
        var r = v1; r.version = 2; r.tag = "art-v2"
        r.files["../../evil.png"] = png("x"); r.worlds["b"]!.append("../../evil.png")
        let s = makeStore(CDN(r), support: temp(), bundled: bundle(v1, worlds: ["a"]))
        await s.refresh()
        check(s.activeVersion == 1, "escaping path: manifest refused (version \(s.activeVersion))")
    }

    // replay / downgrade
    do {
        var v2 = v1; v2.version = 2; v2.tag = "art-v2"
        v2.files["worlds/b/sky.png"] = png("b-sky-2")
        let cdn = CDN(v2)
        let sup = temp()
        let s = makeStore(cdn, support: sup, bundled: bundle(v1, worlds: ["a"]))
        await s.refresh()
        check(s.activeVersion == 2, "upgrade to v2")
        check(s.url(for: "worlds/b/sky.png").map { (try? Data(contentsOf: $0)) == v2.files["worlds/b/sky.png"] } == true, "replaced file served")
        cdn.release = v1 // an old, validly signed release replayed
        await s.refresh()
        check(s.activeVersion == 2, "replayed v1 refused")
        // stale downloaded files are cleaned up
        let files = (try? FileManager.default.contentsOfDirectory(atPath: sup.appendingPathComponent("art/files").path)) ?? []
        check(!files.contains(sha(png("b-sky")) + ".png"), "old file removed after upgrade")
    }

    // routes for railpaper://app/...
    do {
        let web = temp()
        try! Data("<html>".utf8).write(to: web.appendingPathComponent("index.html"))
        try! FileManager.default.createDirectory(at: web.appendingPathComponent("src"), withIntermediateDirectories: true)
        try! Data("x".utf8).write(to: web.appendingPathComponent("src/main.js"))
        let s = makeStore(CDN(v1), support: temp(), bundled: bundle(v1, worlds: ["a"]))
        let r = Routes(web: web, art: s)
        check(r.resolve("/index.html").map { $0.mime == "text/html" } == true, "route: index")
        check(r.resolve("/src/main.js").map { $0.mime == "text/javascript" } == true, "route: engine js")
        check(r.resolve("/assets/cabin.png").map { $0.mime == "image/png" } == true, "route: art")
        check(r.resolve("/assets/railpaper.json").map { $0.mime == "application/json" } == true, "route: engine art list")
        for bad in ["/../etc/passwd", "/src/../../x.js", "/src/main.js.map", "/assets/../index.html", "/assets/worlds/b/sky.png", "/other.html", "/src/sub/x.js"] {
            check(r.resolve(bad) == nil, "route refused: \(bad)")
        }
    }

    // the lock-screen film's files: refused when made for another screen shape
    do {
        let sup = temp()
        try! Data(count: 1000).write(to: sup.appendingPathComponent("ride.mov"))
        try! Data(#"{"fps":60,"w":1920,"h":1243,"worlds":[],"frames":[{},{}]}"#.utf8).write(to: sup.appendingPathComponent("ride.json"))
        try! Data(count: 2 * 576).write(to: sup.appendingPathComponent("ride.thumbs"))
        check(Ride.load(support: sup, screen: CGSize(width: 1920, height: 1243)) != nil, "ride: loads for its screen")
        check(Ride.load(support: sup, screen: CGSize(width: 1512, height: 982)) == nil, "ride: refused for another screen")
        try! Data(count: 3 * 576).write(to: sup.appendingPathComponent("ride.thumbs"))
        check(Ride.load(support: sup, screen: CGSize(width: 1920, height: 1243)) == nil, "ride: refused when thumbnails don't match the log")
        // matching: a frame finds itself
        let r = Ride.load(support: sup, screen: CGSize(width: 1920, height: 1243))
        check(r == nil, "ride: still refused")
        var thumbs = Data(), frames: [[UInt8]] = []
        for i in 0..<5 { let f = (0..<576).map { UInt8(truncatingIfNeeded: ($0 * (i + 3) * 7919) % 251) }; frames.append(f); thumbs.append(contentsOf: f) }
        try! thumbs.write(to: sup.appendingPathComponent("ride.thumbs"))
        try! Data(#"{"fps":60,"w":1920,"h":1243,"worlds":[],"frames":[{},{},{},{},{}]}"#.utf8).write(to: sup.appendingPathComponent("ride.json"))
        let r2 = Ride.load(support: sup, screen: CGSize(width: 1920, height: 1243))!
        check(r2.find(Ride.normalise(frames[3].map(Float.init))) == 3.0 / 60, "ride: frame 3 found")
    }

    // the Aerial we put the film into
    do {
        func home(provider: String?, asset: String) -> URL {
            let h = temp()
            let store = h.appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store")
            try! FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
            var choices: [[String: Any]] = []
            if let provider {
                let cfg = try! PropertyListSerialization.data(fromPropertyList: ["assetID": asset], format: .binary, options: 0)
                choices = [["Provider": provider, "Configuration": cfg]]
            }
            let idx: [String: Any] = ["AllSpacesAndDisplays": ["Desktop": ["Content": ["Choices": choices]]]]
            try! PropertyListSerialization.data(fromPropertyList: idx, format: .binary, options: 0).write(to: store.appendingPathComponent("Index.plist"))
            return h
        }
        let h0 = home(provider: "com.apple.wallpaper.choice.image", asset: "")
        check(AerialStore(home: h0, support: temp()).chosenAsset() == .failure(.noAerialChosen), "aerial: a photo wallpaper -> pick an Aerial")
        let h1 = home(provider: "com.apple.wallpaper.choice.aerials", asset: "ABC")
        let a1 = AerialStore(home: h1, support: temp())
        check(a1.chosenAsset() == .failure(.notDownloaded), "aerial: chosen but not downloaded")
        let vids = h1.appendingPathComponent("Library/Application Support/com.apple.wallpaper/aerials/videos")
        try! FileManager.default.createDirectory(at: vids, withIntermediateDirectories: true)
        let apple = Data("apple video".utf8), ours = Data("our film".utf8), ours2 = Data("our film 2".utf8)
        try! apple.write(to: vids.appendingPathComponent("ABC.mov"))
        check(a1.chosenAsset() == .success(vids.appendingPathComponent("ABC.mov")), "aerial: found")
        let film = temp().appendingPathComponent("aerial.mov"); try! ours.write(to: film)
        try! a1.install(film)
        check((try? Data(contentsOf: vids.appendingPathComponent("ABC.mov"))) == ours, "aerial: installed")
        check(a1.isInstalled(film), "aerial: knows it's ours")
        try! ours2.write(to: film)
        check(!a1.isInstalled(film), "aerial: a re-recorded film isn't installed yet")
        try! a1.install(film) // a second install must not back up our own film
        check(a1.isInstalled(film), "aerial: re-recorded film installed")
        try! apple.write(to: vids.appendingPathComponent("ABC.mov"))
        check(!a1.isInstalled(film), "aerial: Apple re-downloading its video is noticed")
        try! a1.install(film)
        try! a1.restore()
        check((try? Data(contentsOf: vids.appendingPathComponent("ABC.mov"))) == apple, "aerial: restore puts Apple's back")
        check(!a1.isInstalled(film), "aerial: no longer ours")

        // a backup carried over from the prototype is Apple's original; the prototype's
        // film sitting in place (no Railpaper marker yet) must not replace it
        let h2 = home(provider: "com.apple.wallpaper.choice.aerials", asset: "XYZ")
        let sup2 = temp()
        let a2 = AerialStore(home: h2, support: sup2)
        let vids2 = h2.appendingPathComponent("Library/Application Support/com.apple.wallpaper/aerials/videos")
        try! FileManager.default.createDirectory(at: vids2, withIntermediateDirectories: true)
        try! Data("old prototype film".utf8).write(to: vids2.appendingPathComponent("XYZ.mov"))
        let bk = sup2.appendingPathComponent("aerial-backup")
        try! FileManager.default.createDirectory(at: bk, withIntermediateDirectories: true)
        try! apple.write(to: bk.appendingPathComponent("XYZ.mov"))
        try! a2.install(film)
        check((try? Data(contentsOf: bk.appendingPathComponent("XYZ.mov"))) == apple, "aerial: an existing backup of Apple's video is kept")
        try! a2.restore()
        check((try? Data(contentsOf: vids2.appendingPathComponent("XYZ.mov"))) == apple, "aerial: restore after migration puts Apple's back")
    }

    // change notices arrive on the main thread (the app's observers are main-actor code)
    do {
        final class Seen: @unchecked Sendable { var main: [Bool] = [] }
        let seen = Seen()
        let s = makeStore(CDN(v1), support: temp())
        let o = NotificationCenter.default.addObserver(forName: ArtStore.didChange, object: s, queue: nil) { _ in seen.main.append(Thread.isMainThread) }
        await Task.detached { await s.refresh() }.value
        try? await Task.sleep(for: .milliseconds(200))
        NotificationCenter.default.removeObserver(o)
        check(!seen.main.isEmpty && seen.main.allSatisfy { $0 }, "didChange is posted on the main thread (\(seen.main))")
    }

    // engine view
    do {
        let s = makeStore(CDN(v1), support: temp(), bundled: bundle(v1, worlds: ["a"]))
        await s.refresh()
        let j = try! JSONSerialization.jsonObject(with: s.engineJSON()) as! [String: Any]
        let worlds = j["worlds"] as! [[String: Any]]
        check(worlds.map { $0["slug"] as! String } == ["a", "b"], "engine JSON lists available worlds")
        check((j["files"] as! [String]).contains("worlds/b/near-1.png"), "engine JSON lists available files")
    }
}

/// `railpaper-checks --site ../build/site`: the real store, real key and real
/// art host URLs, served from a built website folder (scripts/build-site.sh).
func siteCheck(_ dir: URL) async {
    let pub = try! Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: "HRSteC/Ii5z54SLadhiA6hWkXvdE3g5xRQ8TkmXZEJU=")!)
    let base = URL(string: "https://railpaper.pages.dev/art")!
    let fetch: ArtStore.Fetch = { url, max in
        guard url.host == "railpaper.pages.dev", url.path.hasPrefix("/art/") else { throw URLError(.badURL) }
        let d: Data
        if dir.isFileURL { d = try Data(contentsOf: dir.appendingPathComponent(String(url.path.dropFirst()))) }
        else {
            let (data, r) = try await URLSession.shared.data(from: url)
            guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            d = data
        }
        if d.count > max { throw ArtError.tooBig(url.path) }
        return d
    }
    let s = ArtStore(support: temp(), bundled: nil, publicKey: pub, base: base, fetch: fetch)
    await s.refresh()
    check(s.lastError == nil, "site: refresh without errors (\(s.lastError.map { "\($0)" } ?? "none"))")
    check(s.activeVersion >= 1, "site: a signed release is active (v\(s.activeVersion))")
    print("site worlds: \(s.availableWorlds.joined(separator: ", "))")
    check(s.availableWorlds.count >= 6, "site: every world downloaded and verified")
}

if let i = CommandLine.arguments.firstIndex(of: "--site"), i + 1 < CommandLine.arguments.count {
    let arg = CommandLine.arguments[i + 1]
    await siteCheck(arg.hasPrefix("https://") ? URL(string: arg)! : URL(fileURLWithPath: arg))
} else {
    await run()
}
print("\(passed) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
