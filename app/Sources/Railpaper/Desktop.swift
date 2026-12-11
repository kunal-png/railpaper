// The ride on the desktop: a borderless window at desktop level on every
// screen, each with the engine in a web view.
//
// While the Mac is locked the windows are hidden, so on unlock the desktop
// shows the frame the lock-screen film stopped on. We grab that frame, find it
// in our copy of the film, and play the film on from there behind a
// transparent page that draws only the carriage. Deep in the film's next
// tunnel the page takes over with the live ride and the film is dropped.
// Without the film (or Screen Recording permission) the window fades in.
import Cocoa
import WebKit
import AVFoundation
import ScreenCaptureKit
import RailpaperCore

func screenIsLocked() -> Bool {
    let d = CGSessionCopyCurrentDictionary() as? [String: Any]
    return (d?["CGSSessionScreenIsLocked"] as? Bool) ?? false
}

// The desktop picture's window (the Aerial, frozen where the lock screen left it).
func grabDesktopPicture(of screen: NSScreen) async -> CGImage? {
    guard CGPreflightScreenCaptureAccess(),
          let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else { return nil }
    let h0 = NSScreen.screens.first?.frame.height ?? 0
    let f = screen.frame, want = CGRect(x: f.minX, y: h0 - f.maxY, width: f.width, height: f.height)
    guard let win = content.windows.first(where: {
        $0.owningApplication?.bundleIdentifier == "com.apple.wallpaper.agent" && $0.frame.integral == want.integral
    }) else { return nil }
    let cfg = SCStreamConfiguration()
    cfg.width = 384; cfg.height = Int(384 * f.height / f.width)
    return try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: win), configuration: cfg)
}

@MainActor
final class Desktop: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    struct Screen {
        let window: NSWindow, web: WKWebView, cover: NSImageView, player: AVPlayer, film: AVPlayerLayer
        var ready = false
    }
    var screens: [Screen] = []
    var following: Set<Int> = []
    var unlockTask: Task<Void, Never>?
    var locked = screenIsLocked()
    let settings: Settings
    let scheme: SchemeHandler
    let art: ArtStore
    var ride: Ride?
    static let page = URL(string: "railpaper://app/index.html?wallpaper")!

    init(settings: Settings, scheme: SchemeHandler, art: ArtStore) {
        self.settings = settings; self.scheme = scheme; self.art = art
        super.init()
        let nc = NotificationCenter.default, dnc = DistributedNotificationCenter.default(), ws = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(rebuild), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        dnc.addObserver(self, selector: #selector(didLock), name: .init("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(didUnlock), name: .init("com.apple.screenIsUnlocked"), object: nil)
        ws.addObserver(self, selector: #selector(didLock), name: NSWorkspace.screensDidSleepNotification, object: nil)
        nc.addObserver(self, selector: #selector(artChanged), name: ArtStore.didChange, object: art)
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.saveStills() } }
        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.syncFollowers() } }
        reloadRide()
        rebuild()
    }

    var support: URL { App.support }
    func coverURL(_ i: Int) -> URL { support.appendingPathComponent("still-\(i).png") }

    /// The film for the main screen, if one was made for its current shape.
    func reloadRide() {
        ride = NSScreen.main.flatMap { Ride.load(support: support, screen: $0.frame.size) }
        if let ride { for s in screens where s.ready { s.web.evaluateJavaScript("train.ride(\(ride.json)), 0") } }
    }

    // MARK: windows

    @objc func rebuild() {
        for s in screens { s.player.pause(); s.window.close() }
        screens = []; following = []
        reloadRide()
        for (i, screen) in NSScreen.screens.enumerated() {
            let win = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false, screen: screen)
            win.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
            win.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
            win.ignoresMouseEvents = true
            win.backgroundColor = .clear
            win.isOpaque = false
            win.alphaValue = locked ? 0 : 1
            win.isReleasedWhenClosed = false
            win.setFrame(screen.frame, display: true)

            let size = NSRect(origin: .zero, size: screen.frame.size)
            let cfg = WKWebViewConfiguration()
            cfg.setURLSchemeHandler(scheme, forURLScheme: "railpaper")
            cfg.mediaTypesRequiringUserActionForPlayback = .all
            cfg.websiteDataStore = .nonPersistent()
            for name in ["ready", "handoff"] { cfg.userContentController.add(self, name: name) }
            let web = WKWebView(frame: size, configuration: cfg)
            web.setValue(false, forKey: "drawsBackground")
            web.autoresizingMask = [.width, .height]
            web.navigationDelegate = self
            web.load(URLRequest(url: Self.page))

            // until the ride is actually running, show the last frame we saw
            let cover = NSImageView(frame: size)
            cover.image = NSImage(contentsOf: coverURL(i)) ?? NSImage(contentsOf: Bundle.main.url(forResource: "cover", withExtension: "jpg") ?? coverURL(i))
            cover.imageScaling = .scaleProportionallyUpOrDown
            cover.autoresizingMask = [.width, .height]
            cover.wantsLayer = true

            let root = NSView(frame: size)
            root.wantsLayer = true
            let player = AVPlayer()
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            player.actionAtItemEnd = .none
            let film = AVPlayerLayer(player: player)
            film.videoGravity = .resizeAspectFill
            film.frame = root.bounds
            film.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            film.isHidden = true
            root.layer?.addSublayer(film)
            root.addSubview(web)
            root.addSubview(cover)
            win.contentView = root
            win.orderBack(nil)
            NotificationCenter.default.addObserver(self, selector: #selector(occlusionChanged(_:)), name: NSWindow.didChangeOcclusionStateNotification, object: win)
            screens.append(Screen(window: win, web: web, cover: cover, player: player, film: film))
        }
    }

    func index(of web: WKWebView?) -> Int? { screens.firstIndex { $0.web === web } }

    func send(_ js: String) { for s in screens where s.ready { s.web.evaluateJavaScript("window.train && (\(js))") } }

    func applySettings(_ i: Int) {
        let s = settings
        screens[i].web.evaluateJavaScript("window.train && (train.pace(\(s.pace)), train.carriage(\(s.carriage)), train.cold(\(s.cold)), train.pause(\(s.paused)), train.fpsCap(\(Power.onBattery && s.batterySaver ? 30 : 0)), 0)")
    }

    // MARK: page messages

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let i = index(of: message.webView) else { return }
        if message.name == "handoff" { dropFilm(i); return }
        screens[i].ready = true
        applySettings(i)
        if let ride, i == 0 { screens[i].web.evaluateJavaScript("train.ride(\(ride.json)), 0") }
        if !locked { screens[i].web.evaluateJavaScript("train.unlock()") } else { screens[i].web.evaluateJavaScript("train.sleep(true)") }
        let cover = screens[i].cover
        NSAnimationContext.runAnimationGroup({ $0.duration = 1.2; cover.animator().alphaValue = 0 }, completionHandler: { cover.isHidden = true })
    }

    // the engine isn't up yet (shouldn't happen with a bundled page): retry
    func webView(_ web: WKWebView, didFailProvisionalNavigation nav: WKNavigation!, withError error: Error) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { web.load(URLRequest(url: Self.page)) }
    }
    // the web content process died (e.g. memory pressure): reload
    func webViewWebContentProcessDidTerminate(_ web: WKWebView) {
        if let i = index(of: web) { screens[i].ready = false; screens[i].cover.isHidden = false; screens[i].cover.alphaValue = 1 }
        web.load(URLRequest(url: Self.page))
    }

    // MARK: art

    @objc func artChanged() {
        let json = String(decoding: art.engineJSON(), as: UTF8.self)
        send("train.art(\(json))")
    }

    // MARK: saving power

    @objc func occlusionChanged(_ n: Notification) { updateSleep() }
    func updateSleep() {
        for (i, s) in screens.enumerated() where s.ready {
            let hidden = locked || !s.window.occlusionState.contains(.visible)
            s.web.evaluateJavaScript("train.sleep(\(hidden && !following.contains(i)))")
        }
    }
    func powerChanged() { for i in screens.indices where screens[i].ready { applySettings(i) } }

    // MARK: lock and unlock

    @objc func didLock() {
        unlockTask?.cancel()
        saveStills()
        locked = true
        send("train.lock()")
        for i in screens.indices {
            screens[i].window.alphaValue = 0 // leave the desktop picture (the film's frame) showing
            following.remove(i)
            screens[i].player.pause()
            screens[i].film.isHidden = true
        }
        updateSleep()
    }

    @objc func didUnlock() {
        locked = false
        unlockTask?.cancel()
        unlockTask = Task { @MainActor in
            for i in screens.indices { await unlock(i) }
            updateSleep()
        }
    }

    func unlock(_ i: Int) async {
        let s = screens[i]
        s.web.evaluateJavaScript("train.sleep(false)", completionHandler: nil)
        if i == 0, let ride, settings.lockScreen, !settings.paused, s.cover.isHidden, let screen = s.window.screen,
           let img = await grabDesktopPicture(of: screen), let thumb = Ride.thumb(img),
           let t = ride.find(Ride.normalise(thumb.map(Float.init))), !Task.isCancelled {
            if s.player.currentItem == nil || (s.player.currentItem?.asset as? AVURLAsset)?.url != ride.video {
                let item = AVPlayerItem(url: ride.video)
                s.player.replaceCurrentItem(with: item)
                NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [player = s.player] _ in
                    player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
                }
            }
            await s.player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            guard !Task.isCancelled else { return }
            let ok = (try? await s.web.evaluateJavaScript("train.follow(\(t), 0)")) as? Bool ?? false
            if ok {
                CATransaction.begin(); CATransaction.setDisableActions(true)
                s.film.isHidden = false
                CATransaction.commit()
                following.insert(i)
                s.web.evaluateJavaScript("train.unlock()", completionHandler: nil)
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                s.window.alphaValue = 1
                // the train gets going again as you sit down
                for k in 1...40 {
                    try? await Task.sleep(for: .milliseconds(50))
                    guard following.contains(i), !Task.isCancelled else { return }
                    let e = Double(k) / 40
                    s.player.rate = Float(settings.pace * e * e * (3 - 2 * e))
                }
                return
            }
        }
        s.web.evaluateJavaScript("train.unlock()", completionHandler: nil)
        await NSAnimationContext.runAnimationGroup { $0.duration = 0.8; s.window.animator().alphaValue = 1 }
    }

    func syncFollowers() {
        for i in following {
            let p = screens[i].player, t = p.currentTime().seconds
            if t.isFinite { screens[i].web.evaluateJavaScript("train.sync(\(t), \(p.rate))") }
        }
    }

    // the page has taken over from the film
    func dropFilm(_ i: Int) {
        following.remove(i)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [self] in
            guard i < screens.count, !following.contains(i) else { return }
            screens[i].player.pause()
            screens[i].player.replaceCurrentItem(with: nil) // free the decoder
            screens[i].film.isHidden = true
        }
    }

    // speed and pause from the menu also reach the film while it's playing
    func paceChanged() {
        send("train.pace(\(settings.pace))")
        for i in following where screens[i].player.rate > 0 { screens[i].player.rate = Float(settings.pace) }
    }
    func pauseChanged() {
        send("train.pause(\(settings.paused))")
        for i in following { screens[i].web.evaluateJavaScript("train.stop()"); dropFilm(i) }
    }

    // a recent still of each screen for the next start
    func saveStills() {
        for (i, s) in screens.enumerated() where s.cover.isHidden && !following.contains(i) && s.window.alphaValue > 0 {
            s.web.takeSnapshot(with: nil) { [url = coverURL(i)] img, _ in
                guard let img, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                      let jpg = rep.representation(using: .png, properties: [:]) else { return }
                try? jpg.write(to: url)
            }
        }
    }
}
