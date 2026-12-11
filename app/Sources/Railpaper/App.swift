// Railpaper: an endless train ride as your Mac's desktop and lock screen.
import Cocoa
import ServiceManagement
import RailpaperCore
import Sparkle

@main
@MainActor
final class App: NSObject, NSApplicationDelegate {
    nonisolated static let support: URL = {
        let u = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Railpaper")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    let settings = Settings()
    var art: ArtStore!
    var desktop: Desktop!
    var menu: Menu!
    var lockScreen: LockScreen!
    var onboarding: Onboarding?
    let updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    static func main() {
        let app = NSApplication.shared
        let d = App()
        app.delegate = d
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        Migration.run()
        let res = Bundle.main.resourceURL!
        art = ArtStore(support: Self.support, bundled: res.appendingPathComponent("art"), publicKey: Keys.art, base: Keys.artBase, fetch: CDN.shared.fetch)
        let scheme = SchemeHandler(routes: Routes(web: res.appendingPathComponent("web"), art: art))
        desktop = Desktop(settings: settings, scheme: scheme, art: art)
        lockScreen = LockScreen(settings: settings, scheme: scheme, art: art, desktop: desktop)
        menu = Menu(app: self)
        Power.watch { [weak self] in Task { @MainActor in self?.desktop.powerChanged(); self?.lockScreen.powerChanged() } }

        if settings.startAtLogin { setStartAtLogin(true) }
        if !settings.onboarded || (settings.lockScreen && !lockScreen.aerialReady) { showOnboarding() }

        // new art: now, then once a day
        checkForArt()
        Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in self?.checkForArt() }
        lockScreen.start()
    }

    func showOnboarding() {
        onboarding = Onboarding(lockScreen: lockScreen) { [weak self] in
            self?.settings.onboarded = true
            self?.onboarding = nil
            self?.lockScreen.start()
        }
        onboarding?.show()
    }

    func setStartAtLogin(_ on: Bool) {
        settings.startAtLogin = on
        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
        catch { NSLog("Railpaper: login item: \(error)") }
    }

    func checkForArt() {
        Task {
            await art.refresh()
            if let e = art.lastError { NSLog("Railpaper: art: \(e)") } else { NSLog("Railpaper: art v\(art.activeVersion): \(art.availableWorlds.joined(separator: ", "))") }
        }
    }
    func checkForUpdates() { updater.checkForUpdates(nil) }

    func restoreAndQuit() {
        lockScreen.restoreApple()
        setStartAtLogin(false)
        NSApp.terminate(nil)
    }
}

/// One-time clean-up of the Otherworldz prototype (the same app, before it had a name).
enum Migration {
    static func run() {
        let uid = getuid(), agents = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")
        for label in ["com.otherworldz.wallpaper", "com.otherworldz.serve"] {
            let plist = agents.appendingPathComponent("\(label).plist")
            guard FileManager.default.fileExists(atPath: plist.path) else { continue }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            p.arguments = ["bootout", "gui/\(uid)/\(label)"]
            try? p.run(); p.waitUntilExit()
            try? FileManager.default.removeItem(at: plist)
        }
        // the prototype's backup of Apple's Aerial is the real original: keep it
        let fm = FileManager.default
        let old = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Otherworldz/aerial-backup")
        let new = App.support.appendingPathComponent("aerial-backup")
        if fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) { try? fm.copyItem(at: old, to: new) }
    }
}
