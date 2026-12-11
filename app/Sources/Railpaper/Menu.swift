// The menu bar item: speed, pause, journeys, the carriage and glass, the lock
// screen, art and app updates.
import Cocoa

@MainActor
final class Menu: NSObject, NSMenuDelegate {
    unowned let app: App
    let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    var speedLabel: NSTextField!
    var pauseItem: NSMenuItem!, carriageItem: NSMenuItem!, coldItem: NSMenuItem!
    var lockItem: NSMenuItem!, lockStatus: NSMenuItem!, loginItem: NSMenuItem!, batteryItem: NSMenuItem!, artItem: NSMenuItem!
    var settings: Settings { app.settings }

    init(app: App) {
        self.app = app
        super.init()
        status.button?.image = NSImage(systemSymbolName: "tram.fill", accessibilityDescription: "Railpaper")
        let m = NSMenu()
        m.delegate = self
        let title = NSMenuItem(title: "Railpaper", action: nil, keyEquivalent: ""); title.isEnabled = false
        m.addItem(title)

        let box = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 48))
        speedLabel = NSTextField(labelWithString: "")
        speedLabel.frame = NSRect(x: 18, y: 26, width: 210, height: 16)
        speedLabel.font = .menuFont(ofSize: 13)
        let slider = NSSlider(value: settings.pace, minValue: 0.4, maxValue: 2.5, target: self, action: #selector(speed(_:)))
        slider.frame = NSRect(x: 16, y: 4, width: 210, height: 20)
        slider.isContinuous = true
        box.addSubview(speedLabel); box.addSubview(slider)
        let sliderItem = NSMenuItem(); sliderItem.view = box
        m.addItem(sliderItem)
        updateSpeedLabel()

        pauseItem = item(m, "Pause", #selector(togglePause), "p")
        m.addItem(.separator())
        for (label, kind) in [("Next world", ""), ("Go through a tunnel", "tunnel"), ("Roll through a station", "station"), ("Cross a bridge", "bridge")] {
            item(m, label, #selector(journey(_:))).representedObject = kind
        }
        m.addItem(.separator())
        carriageItem = item(m, "Show carriage", #selector(toggleCarriage))
        coldItem = item(m, "Cold glass", #selector(toggleCold))
        m.addItem(.separator())
        lockItem = item(m, "Train on the lock screen", #selector(toggleLock))
        lockStatus = NSMenuItem(title: "", action: nil, keyEquivalent: ""); lockStatus.isEnabled = false
        m.addItem(lockStatus)
        artItem = item(m, "Check for new worlds", #selector(checkArt))
        item(m, "Check for app updates…", #selector(checkUpdates))
        m.addItem(.separator())
        loginItem = item(m, "Start at login", #selector(toggleLogin))
        batteryItem = item(m, "Save battery (30 fps)", #selector(toggleBattery))
        m.addItem(.separator())
        item(m, "Quit and restore Apple's wallpaper", #selector(restore))
        item(m, "Quit Railpaper", #selector(quit), "q")
        status.menu = m
    }

    @discardableResult
    func item(_ m: NSMenu, _ title: String, _ sel: Selector, _ key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.target = self
        m.addItem(i)
        return i
    }

    func menuWillOpen(_ menu: NSMenu) {
        pauseItem.title = settings.paused ? "Resume" : "Pause"
        carriageItem.state = settings.carriage ? .on : .off
        coldItem.state = settings.cold ? .on : .off
        lockItem.state = settings.lockScreen ? .on : .off
        lockStatus.title = "    " + app.lockScreen.statusText
        lockStatus.isHidden = !settings.lockScreen
        loginItem.state = settings.startAtLogin ? .on : .off
        batteryItem.state = settings.batterySaver ? .on : .off
        let n = app.art.availableWorlds.count
        artItem.title = "Check for new worlds (\(n) here)"
    }

    func updateSpeedLabel() { speedLabel.stringValue = String(format: "Speed  %.1f×", settings.pace) }
    @objc func speed(_ s: NSSlider) {
        settings.pace = (s.doubleValue * 10).rounded() / 10
        updateSpeedLabel()
        app.desktop.paceChanged()
    }
    @objc func togglePause() { settings.paused.toggle(); app.desktop.pauseChanged() }
    @objc func journey(_ i: NSMenuItem) {
        let k = i.representedObject as? String ?? ""
        app.desktop.send(k.isEmpty ? "train.next()" : "train.next('\(k)')")
    }
    @objc func toggleCarriage() { settings.carriage.toggle(); app.desktop.send("train.carriage(\(settings.carriage))") }
    @objc func toggleCold() { settings.cold.toggle(); app.desktop.send("train.cold(\(settings.cold))") }
    @objc func toggleLock() {
        settings.lockScreen.toggle()
        if settings.lockScreen { app.lockScreen.aerialReady ? app.lockScreen.start() : app.showOnboarding() }
        else { app.lockScreen.restoreApple() }
    }
    @objc func checkArt() { app.checkForArt() }
    @objc func checkUpdates() { app.checkForUpdates() }
    @objc func toggleLogin() { app.setStartAtLogin(!settings.startAtLogin) }
    @objc func toggleBattery() { settings.batterySaver.toggle(); app.desktop.powerChanged() }
    @objc func restore() { app.restoreAndQuit() }
    @objc func quit() {
        NSLog("Railpaper: quit from the menu (%@)", NSApp.currentEvent.map { "\($0.type.rawValue)" } ?? "no event")
        NSApp.terminate(nil)
    }
}
