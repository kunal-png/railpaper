// Otherworldz desktop wallpaper: a borderless window at desktop level on every
// screen, showing the train in wallpaper mode, plus a menu bar item to control
// it.
//
// The lock screen plays a film of the ride (an Aerial whose video we swapped,
// see scripts/install-lockscreen.sh). While locked this window is hidden, so on
// unlock the desktop shows the frame the film stopped on. We grab that frame,
// find it in our copy of the film, and play the film on from there behind a
// transparent page that draws only the carriage. Deep in the film's next
// tunnel the page takes over with the live ride and the film is dropped.
// Without the film (or Screen Recording permission) the window just fades in.
//
// Build: swiftc -O wallpaper/Wallpaper.swift -o <out>   (see scripts/install-wallpaper.sh)

import Cocoa
import WebKit
import AVFoundation
import ScreenCaptureKit

let pageURL = URL(string: CommandLine.arguments.dropFirst().first ?? "http://localhost:5173/?wallpaper")!
let prefs = UserDefaults(suiteName: "com.otherworldz.wallpaper")!

let support = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/Otherworldz")

// Our copy of the lock-screen film: the video, the train's state per frame,
// and a tiny greyscale thumbnail of every frame (32x18, centre 60%) to find
// where the lock screen stopped.
struct Ride {
    static let fw = 32, fh = 18
    let video: URL, json: String, thumbs: [[Float]], fps: Double
    init?() {
        let v = support.appendingPathComponent("ride.mov"), j = support.appendingPathComponent("ride.json"),
            f = support.appendingPathComponent("ride.thumbs")
        guard FileManager.default.fileExists(atPath: v.path), let js = try? String(contentsOf: j, encoding: .utf8),
              let raw = try? Data(contentsOf: f), !raw.isEmpty else { return nil }
        let n = Ride.fw * Ride.fh
        video = v; json = js; fps = 60
        thumbs = stride(from: 0, to: raw.count - n + 1, by: n).map { Ride.normalise(raw[$0..<$0 + n].map(Float.init)) }
    }
    static func normalise(_ v: [Float]) -> [Float] {
        let m = v.reduce(0, +) / Float(v.count)
        let c = v.map { $0 - m }
        let len = max(1e-3, c.reduce(0) { $0 + $1 * $1 }.squareRoot())
        return c.map { $0 / len }
    }
    // the same thumbnail of a captured screen
    static func thumb(_ img: CGImage) -> [Float]? {
        let w = Double(img.width), h = Double(img.height)
        guard let crop = img.cropping(to: CGRect(x: w * 0.2, y: h * 0.2, width: w * 0.6, height: h * 0.6)),
              let ctx = CGContext(data: nil, width: fw, height: fh, bitsPerComponent: 8, bytesPerRow: fw,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: fw, height: fh))
        guard let p = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        return normalise((0..<fw * fh).map { Float(p[$0]) })
    }
    // film time of the best-matching frame, if it's a convincing match
    func find(_ t: [Float]) -> Double? {
        var best = -1, score: Float = -1
        for (i, f) in thumbs.enumerated() {
            var d: Float = 0
            for k in 0..<f.count { d += f[k] * t[k] }
            if d > score { score = d; best = i }
        }
        NSLog("otherworldz: lock screen frame \(best) (match \(score))")
        return score > 0.85 ? Double(best) / fps : nil
    }
}

// The desktop picture's window (the Aerial, frozen where the lock screen left it).
func grabDesktopPicture(of screen: NSScreen) async -> CGImage? {
    guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else { return nil }
    let h0 = NSScreen.screens.first?.frame.height ?? 0
    let f = screen.frame, want = CGRect(x: f.minX, y: h0 - f.maxY, width: f.width, height: f.height)
    guard let win = content.windows.first(where: {
        $0.owningApplication?.bundleIdentifier == "com.apple.wallpaper.agent" && $0.frame.integral == want.integral
    }) else { return nil }
    let cfg = SCStreamConfiguration()
    cfg.width = 384; cfg.height = Int(384 * f.height / f.width)
    return try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: win), configuration: cfg)
}

func screenIsLocked() -> Bool {
    let d = CGSessionCopyCurrentDictionary() as? [String: Any]
    return (d?["CGSSessionScreenIsLocked"] as? Bool) ?? false
}

final class Wallpaper: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKScriptMessageHandler, NSMenuDelegate {
    var windows: [NSWindow] = []
    var views: [WKWebView] = []
    var covers: [NSImageView] = []
    var players: [AVPlayer] = []
    var filmLayers: [AVPlayerLayer] = []
    var following: Set<Int> = []
    var unlockTask: Task<Void, Never>?
    let ride = Ride()
    func coverURL(_ i: Int) -> URL { support.appendingPathComponent("still-\(i).png") }
    var status: NSStatusItem!
    var speedLabel: NSTextField!
    var pauseItem: NSMenuItem!, carriageItem: NSMenuItem!, coldItem: NSMenuItem!

    // settings, remembered between launches
    var pace: Double { get { prefs.object(forKey: "pace") as? Double ?? 1 } set { prefs.set(newValue, forKey: "pace") } }
    var carriage: Bool { get { prefs.object(forKey: "carriage") as? Bool ?? true } set { prefs.set(newValue, forKey: "carriage") } }
    var cold: Bool { get { prefs.bool(forKey: "cold") } set { prefs.set(newValue, forKey: "cold") } }
    var paused = false

    func applicationDidFinishLaunching(_ note: Notification) {
        buildWindows()
        buildMenu()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(locked), name: .init("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(unlocked), name: .init("com.apple.screenIsUnlocked"), object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(locked),
            name: NSWorkspace.screensDidSleepNotification, object: nil)
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.saveStills() }
        // keep the page's idea of the film's time in step with the player
        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.syncFollowers() }
        if ride != nil && !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
    }

    // MARK: windows

    func buildWindows() {
        windows.forEach { $0.close() }
        windows = []; views = []; covers = []
        players.forEach { $0.pause() }
        players = []; filmLayers = []; following = []
        for (i, screen) in NSScreen.screens.enumerated() {
            let win = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false, screen: screen)
            win.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
            win.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
            win.ignoresMouseEvents = true
            win.backgroundColor = .clear
            win.isOpaque = false
            win.alphaValue = screenIsLocked() ? 0 : 1
            win.isReleasedWhenClosed = false
            win.setFrame(screen.frame, display: true)

            let size = NSRect(origin: .zero, size: screen.frame.size)
            let cfg = WKWebViewConfiguration()
            cfg.mediaTypesRequiringUserActionForPlayback = .all
            cfg.userContentController.add(self, name: "ready")
            cfg.userContentController.add(self, name: "handoff")
            let web = WKWebView(frame: size, configuration: cfg)
            web.setValue(false, forKey: "drawsBackground")
            web.autoresizingMask = [.width, .height]
            web.navigationDelegate = self
            web.load(URLRequest(url: pageURL))

            // Until the ride is actually running, show the last frame we saw,
            // so there's never a black or half-loaded screen.
            let cover = NSImageView(frame: size)
            cover.image = NSImage(contentsOf: coverURL(i))
            cover.imageScaling = .scaleAxesIndependently
            cover.autoresizingMask = [.width, .height]
            cover.wantsLayer = true
            let root = NSView(frame: size)
            root.wantsLayer = true
            // the film plays here, under the page, only just after an unlock
            let player = AVPlayer()
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            if let ride { player.replaceCurrentItem(with: AVPlayerItem(url: ride.video)) }
            player.actionAtItemEnd = .none
            NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { _ in
                player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            }
            let film = AVPlayerLayer(player: player)
            film.videoGravity = .resizeAspectFill
            film.frame = root.bounds
            film.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            film.isHidden = true
            root.layer?.addSublayer(film)
            players.append(player); filmLayers.append(film)
            root.addSubview(web)
            root.addSubview(cover)
            win.contentView = root
            win.orderBack(nil)
            windows.append(win); views.append(web); covers.append(cover)
        }
    }

    func send(_ js: String) { views.forEach { $0.evaluateJavaScript("window.train && (\(js))") } }

    func applySettings(to web: WKWebView? = nil) {
        let js = "window.train && (train.pace(\(pace)), train.carriage(\(carriage)), train.cold(\(cold)), train.pause(\(paused)))"
        (web.map { [$0] } ?? views).forEach { $0.evaluateJavaScript(js) }
    }

    @objc func locked() {
        unlockTask?.cancel()
        saveStills()
        send("train.lock()")
        for i in windows.indices {
            windows[i].alphaValue = 0 // leave the desktop picture (the film's frame) showing
            following.remove(i)
            players[i].pause()
            filmLayers[i].isHidden = true
        }
    }

    @objc func unlocked() {
        unlockTask?.cancel()
        unlockTask = Task { @MainActor in
            for i in windows.indices { await unlock(i) }
        }
    }

    func unlock(_ i: Int) async {
        let web = views[i], win = windows[i]
        if let ride, !paused, covers[i].isHidden, let screen = win.screen,
           let img = await grabDesktopPicture(of: screen), let thumb = Ride.thumb(img), let t = ride.find(thumb),
           !Task.isCancelled {
            // same frame as the desktop picture, under a page that shows only the carriage
            let p = players[i]
            await p.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            guard !Task.isCancelled else { return }
            let ok = (try? await web.evaluateJavaScript("train.follow(\(t), 0)")) as? Bool ?? false
            if ok {
                CATransaction.begin(); CATransaction.setDisableActions(true)
                filmLayers[i].isHidden = false
                CATransaction.commit()
                following.insert(i)
                web.evaluateJavaScript("train.unlock()", completionHandler: nil)
                try? await Task.sleep(for: .milliseconds(100)) // a frame or two of the page, then show it
                guard !Task.isCancelled else { return }
                win.alphaValue = 1
                // the train gets going again as you sit down
                for k in 1...40 {
                    try? await Task.sleep(for: .milliseconds(50))
                    guard following.contains(i), !Task.isCancelled else { return }
                    let e = Double(k) / 40
                    p.rate = Float(pace * e * e * (3 - 2 * e))
                }
                return
            }
        }
        web.evaluateJavaScript("train.unlock()", completionHandler: nil)
        await NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.8
            win.animator().alphaValue = 1
        }
    }

    func syncFollowers() {
        for i in following {
            let t = players[i].currentTime().seconds
            if t.isFinite { views[i].evaluateJavaScript("train.sync(\(t), \(players[i].rate))") }
        }
    }

    // the page has taken over from the film
    func dropFilm(_ i: Int) {
        following.remove(i)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [self] in
            guard i < players.count, !following.contains(i) else { return }
            players[i].pause()
            filmLayers[i].isHidden = true
        }
    }
    @objc func screensChanged() { buildWindows() }

    // The page says it's running: apply settings, fade the still away, and
    // (the page opens "locked") sit back into the seat.
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let web = message.webView, let i = views.firstIndex(of: web) else { return }
        if message.name == "handoff" { dropFilm(i); return }
        applySettings(to: web)
        if let ride { web.evaluateJavaScript("train.ride(\(ride.json)), 0") }
        if !screenIsLocked() { web.evaluateJavaScript("window.train && train.unlock()") }
        let cover = covers[i]
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 1.2
            cover.animator().alphaValue = 0
        }, completionHandler: { cover.isHidden = true })
    }

    // Keep a recent still of each screen for the next start.
    func saveStills() {
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        for (i, web) in views.enumerated() where covers[i].isHidden && !following.contains(i) && windows[i].alphaValue > 0 {
            web.takeSnapshot(with: nil) { [self] img, _ in
                guard let img, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                      let png = rep.representation(using: .png, properties: [:]) else { return }
                try? png.write(to: coverURL(i))
            }
        }
    }

    // Server not up yet (e.g. right after login): retry.
    func webView(_ web: WKWebView, didFailProvisionalNavigation nav: WKNavigation!, withError error: Error) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { web.load(URLRequest(url: pageURL)) }
    }

    // MARK: menu bar

    func buildMenu() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "tram.fill", accessibilityDescription: "Otherworldz")
        let menu = NSMenu()
        menu.delegate = self

        let title = NSMenuItem(title: "Otherworldz", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)

        // speed slider
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 48))
        speedLabel = NSTextField(labelWithString: "")
        speedLabel.frame = NSRect(x: 18, y: 26, width: 210, height: 16)
        speedLabel.font = .menuFont(ofSize: 13)
        let slider = NSSlider(value: pace, minValue: 0.4, maxValue: 2.5, target: self, action: #selector(speedChanged(_:)))
        slider.frame = NSRect(x: 16, y: 4, width: 210, height: 20)
        slider.isContinuous = true
        box.addSubview(speedLabel); box.addSubview(slider)
        let sliderItem = NSMenuItem()
        sliderItem.view = box
        menu.addItem(sliderItem)
        updateSpeedLabel()

        pauseItem = NSMenuItem(title: "Pause", action: #selector(togglePause), keyEquivalent: "p")
        menu.addItem(pauseItem)
        menu.addItem(.separator())

        for (label, kind) in [("Next world", ""), ("Go through a tunnel", "tunnel"), ("Roll through a station", "station"), ("Cross a bridge", "bridge")] {
            let item = NSMenuItem(title: label, action: #selector(journey(_:)), keyEquivalent: "")
            item.representedObject = kind
            menu.addItem(item)
        }
        menu.addItem(.separator())

        carriageItem = NSMenuItem(title: "Show carriage", action: #selector(toggleCarriage), keyEquivalent: "")
        coldItem = NSMenuItem(title: "Cold glass", action: #selector(toggleCold), keyEquivalent: "")
        menu.addItem(carriageItem); menu.addItem(coldItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit wallpaper", action: #selector(quit), keyEquivalent: "q"))
        menu.items.forEach { $0.target = self }
        status.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        pauseItem.title = paused ? "Resume" : "Pause"
        carriageItem.state = carriage ? .on : .off
        coldItem.state = cold ? .on : .off
    }

    func updateSpeedLabel() { speedLabel.stringValue = String(format: "Speed  %.1f×", pace) }

    @objc func speedChanged(_ s: NSSlider) {
        pace = (s.doubleValue * 10).rounded() / 10
        updateSpeedLabel()
        send("train.pace(\(pace))")
        for i in following where players[i].rate > 0 { players[i].rate = Float(pace) }
    }
    @objc func togglePause() {
        paused.toggle()
        send("train.pause(\(paused))")
        // still on the film: hand back to the live ride, which brakes itself
        for i in following { views[i].evaluateJavaScript("train.stop()"); dropFilm(i) }
    }
    @objc func journey(_ item: NSMenuItem) {
        let kind = item.representedObject as? String ?? ""
        send(kind.isEmpty ? "train.next()" : "train.next('\(kind)')")
    }
    @objc func toggleCarriage() { carriage.toggle(); send("train.carriage(\(carriage))") }
    @objc func toggleCold() { cold.toggle(); send("train.cold(\(cold))") }
    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = Wallpaper()
app.delegate = delegate
app.run()
