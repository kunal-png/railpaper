// The lock screen shows the Aerial you picked as wallpaper. macOS has no way
// to add your own, so Railpaper swaps the chosen Aerial's video file for its
// film (keeping Apple's original to put back). On macOS 26 Aerials are kept per
// user, so no password is needed.
import Foundation

public enum AerialError: Error, Equatable { case noAerialChosen, notDownloaded }

public struct AerialStore: Sendable {
    let home: URL, support: URL
    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, support: URL) { self.home = home; self.support = support }

    var wallpaper: URL { home.appendingPathComponent("Library/Application Support/com.apple.wallpaper") }
    var videos: URL { wallpaper.appendingPathComponent("aerials/videos") }
    var backups: URL { support.appendingPathComponent("aerial-backup") }
    var marker: URL { support.appendingPathComponent("aerial-installed.json") }

    /// The video file of the Aerial chosen as desktop (and so lock screen) wallpaper.
    public func chosenAsset() -> Result<URL, AerialError> {
        guard let d = try? Data(contentsOf: wallpaper.appendingPathComponent("Store/Index.plist")),
              let idx = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any],
              let all = idx["AllSpacesAndDisplays"] as? [String: Any], let desk = all["Desktop"] as? [String: Any],
              let content = desk["Content"] as? [String: Any], let choice = (content["Choices"] as? [[String: Any]])?.first,
              let provider = choice["Provider"] as? String, provider.contains("aerials"),
              let cfgData = choice["Configuration"] as? Data,
              let cfg = try? PropertyListSerialization.propertyList(from: cfgData, format: nil) as? [String: Any],
              let id = cfg["assetID"] as? String, id.range(of: #"^[A-Za-z0-9-]+$"#, options: .regularExpression) != nil
        else { return .failure(.noAerialChosen) }
        let u = videos.appendingPathComponent("\(id).mov")
        return FileManager.default.fileExists(atPath: u.path) ? .success(u) : .failure(.notDownloaded)
    }

    struct Marker: Codable { let path: String; var target: String? = nil; var film: String? = nil }
    /// Cheap identity of a file: size, modification time and inode. Changes whenever it's rewritten.
    static func stamp(_ u: URL) -> String? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: u.path),
              let size = a[.size] as? Int, let m = a[.modificationDate] as? Date, let ino = a[.systemFileNumber] as? Int else { return nil }
        return "\(size):\(m.timeIntervalSince1970):\(ino)"
    }

    /// Our film is the chosen Aerial's video right now.
    public func isInstalled(_ film: URL) -> Bool {
        guard case .success(let target) = chosenAsset(), let m = try? JSONDecoder().decode(Marker.self, from: Data(contentsOf: marker)),
              m.path == target.path, let t = m.target, let f = m.film else { return false }
        return Self.stamp(target) == t && Self.stamp(film) == f
    }

    /// Put our film in place of the chosen Aerial's video, backing up Apple's once.
    public func install(_ film: URL) throws {
        let target = try chosenAsset().get()
        let fm = FileManager.default
        try fm.createDirectory(at: backups, withIntermediateDirectories: true)
        let backup = backups.appendingPathComponent(target.lastPathComponent)
        // An Aerial's video never changes, so the first backup of it is Apple's and
        // is kept for good. What's in place now may be a film of ours (an earlier
        // install, or the prototype's), and must never replace it.
        if !fm.fileExists(atPath: backup.path) { try fm.copyItem(at: target, to: backup) }
        try Data(target.path.utf8).write(to: backup.appendingPathExtension("path"))
        let tmp = target.deletingLastPathComponent().appendingPathComponent(".railpaper-\(UUID().uuidString).mov")
        try fm.copyItem(at: film, to: tmp)
        _ = try fm.replaceItemAt(target, withItemAt: tmp)
        try JSONEncoder().encode(Marker(path: target.path,
                                        target: Self.stamp(target), film: Self.stamp(film))).write(to: marker)
    }

    /// Put Apple's videos back.
    public func restore() throws {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: backups.path)) ?? [] where name.hasSuffix(".mov") {
            let b = backups.appendingPathComponent(name)
            guard let p = try? String(contentsOf: b.appendingPathExtension("path"), encoding: .utf8),
                  p.hasPrefix(videos.path + "/") else { continue }
            let target = URL(fileURLWithPath: p)
            let tmp = target.deletingLastPathComponent().appendingPathComponent(".railpaper-\(UUID().uuidString).mov")
            try fm.copyItem(at: b, to: tmp)
            _ = try fm.replaceItemAt(target, withItemAt: tmp)
        }
        try? fm.removeItem(at: marker)
    }
}
