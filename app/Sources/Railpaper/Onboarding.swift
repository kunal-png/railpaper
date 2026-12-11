// First run: three steps to get the train onto the lock screen.
import Cocoa

@MainActor
final class Onboarding: NSObject, NSWindowDelegate {
    let lockScreen: LockScreen
    let done: () -> Void
    var window: NSWindow!
    var aerialMark: NSTextField!, recordMark: NSTextField!
    var timer: Timer?

    init(lockScreen: LockScreen, done: @escaping () -> Void) {
        self.lockScreen = lockScreen; self.done = done
        super.init()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 330), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Welcome to Railpaper"
        window.isReleasedWhenClosed = false
        window.delegate = self
        let v = NSStackView()
        v.orientation = .vertical; v.alignment = .leading; v.spacing = 16
        v.edgeInsets = NSEdgeInsets(top: 24, left: 28, bottom: 24, right: 28)
        let title = NSTextField(labelWithString: "The train is now your wallpaper.")
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        let sub = NSTextField(wrappingLabelWithString: "To have it on the lock screen too, Railpaper puts its film in place of an Aerial wallpaper. Two steps:")
        sub.textColor = .secondaryLabelColor
        v.addArrangedSubview(title); v.addArrangedSubview(sub)
        (aerialMark, _) = step(v, "1.  In Wallpaper settings, choose any Aerial (a moving landscape) and let it download.",
                               "Open Wallpaper Settings", #selector(openWallpaper))
        (recordMark, _) = step(v, "2.  Allow Screen Recording, so unlocking carries on from the exact scene on your lock screen.",
                               "Allow Screen Recording", #selector(allowRecording))
        let doneButton = NSButton(title: "Done", target: self, action: #selector(finish))
        doneButton.keyEquivalent = "\r"
        let row = NSStackView(views: [NSView(), doneButton]); row.orientation = .horizontal
        v.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: v.widthAnchor, constant: -56).isActive = true
        window.contentView = v
    }

    func step(_ v: NSStackView, _ text: String, _ button: String, _ sel: Selector) -> (NSTextField, NSButton) {
        let mark = NSTextField(labelWithString: "○")
        mark.font = .systemFont(ofSize: 15)
        let label = NSTextField(wrappingLabelWithString: text)
        label.preferredMaxLayoutWidth = 400
        let b = NSButton(title: button, target: self, action: sel)
        let col = NSStackView(views: [label, b]); col.orientation = .vertical; col.alignment = .leading; col.spacing = 6
        let row = NSStackView(views: [mark, col]); row.orientation = .horizontal; row.alignment = .top
        v.addArrangedSubview(row)
        return (mark, b)
    }

    func show() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func refresh() {
        aerialMark.stringValue = lockScreen.aerialReady ? "✓" : "○"
        recordMark.stringValue = CGPreflightScreenCaptureAccess() ? "✓" : "○"
    }

    @objc func openWallpaper() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension")!)
    }
    @objc func allowRecording() {
        if !CGRequestScreenCaptureAccess() {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
    }
    @objc func finish() { window.close() }
    func windowWillClose(_ n: Notification) { timer?.invalidate(); done() }
}
