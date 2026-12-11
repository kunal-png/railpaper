// The train on the lock screen: makes the film for this Mac's screen (again
// when the screen's shape or the art changes), puts it in place of the chosen
// Aerial's video, keeps it there if Apple re-downloads the file, and puts
// Apple's back when asked.
import Cocoa
import RailpaperCore

@MainActor
final class LockScreen {
    let settings: Settings, scheme: SchemeHandler, art: ArtStore, desktop: Desktop
    let aerial = AerialStore(support: App.support)
    var recorder: Recorder?
    var progress: Double = 0
    var lastError: String?
    var dir: URL { App.support }
    var film: URL { dir.appendingPathComponent("aerial.mov") }
    var meta: URL { dir.appendingPathComponent("film.json") }
    struct Meta: Codable { let artVersion: Int; let worlds: [String]; let w: Double; let h: Double }

    init(settings: Settings, scheme: SchemeHandler, art: ArtStore, desktop: Desktop) {
        self.settings = settings; self.scheme = scheme; self.art = art; self.desktop = desktop
        NotificationCenter.default.addObserver(forName: ArtStore.didChange, object: art, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.start() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.start() }
        }
        // Apple may re-download the Aerial over ours
        Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.start() } }
    }

    var aerialReady: Bool { if case .success = aerial.chosenAsset() { return true } else { return false } }

    var statusText: String {
        if recorder != nil { return String(format: "Making the lock-screen film… %d%%", Int(progress * 100)) }
        switch aerial.chosenAsset() {
        case .failure(.noAerialChosen): return "Pick an Aerial in Wallpaper settings"
        case .failure(.notDownloaded): return "Waiting for the Aerial to download"
        case .success: break
        }
        if let lastError { return "Couldn't make the film: \(lastError)" }
        if !filmIsCurrent { return waitingForPower ? "Will make the film when charging" : "Film is out of date" }
        return aerial.isInstalled(film) ? "On the lock screen" : "Ready"
    }

    var screenPoints: CGSize? { NSScreen.main?.frame.size }
    var waitingForPower: Bool { Power.onBattery && Power.batteryLevel < 0.5 }

    /// The film matches this screen and the art we have now.
    var filmIsCurrent: Bool {
        guard let s = screenPoints, FileManager.default.fileExists(atPath: film.path),
              let m = try? JSONDecoder().decode(Meta.self, from: Data(contentsOf: meta)) else { return false }
        return m.w == s.width && m.h == s.height && m.worlds == art.availableWorlds
    }

    func start() {
        guard settings.lockScreen, settings.onboarded, aerialReady, recorder == nil else { return }
        if filmIsCurrent {
            if !aerial.isInstalled(film) { install() }
            return
        }
        if waitingForPower { return }
        record()
    }

    func powerChanged() {
        if recorder != nil, Power.onBattery, Power.batteryLevel < 0.4 { recorder?.cancel() }
        else { start() }
    }

    func record() {
        guard let pts = screenPoints else { return }
        let r = Recorder(scheme: scheme)
        recorder = r; progress = 0; lastError = nil
        let worlds = art.availableWorlds, version = art.activeVersion
        Task { @MainActor in
            defer { recorder = nil }
            do {
                let parts = try await r.record(points: pts, into: dir) { [weak self] p in Task { @MainActor in self?.progress = p } }
                // swap the finished files in together
                let fm = FileManager.default
                for (part, name) in [(parts.ride, "ride.mov"), (parts.aerial, "aerial.mov"), (parts.json, "ride.json"), (parts.thumbs, "ride.thumbs")] {
                    let dest = dir.appendingPathComponent(name)
                    try? fm.removeItem(at: dest)
                    try fm.moveItem(at: part, to: dest)
                }
                try JSONEncoder().encode(Meta(artVersion: version, worlds: worlds, w: pts.width, h: pts.height)).write(to: meta)
                desktop.reloadRide()
                install()
            } catch Recorder.Failure.cancelled {
            } catch {
                lastError = "\(error)"
                NSLog("Railpaper: film: \(error)")
            }
        }
    }

    func install() {
        do {
            try aerial.install(film)
            restartWallpaperAgent()
        } catch { lastError = "\(error)" }
    }

    func restoreApple() {
        recorder?.cancel()
        try? aerial.restore()
        restartWallpaperAgent()
    }

    func restartWallpaperAgent() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["WallpaperAgent", "WallpaperAerialsExtension"]
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}
