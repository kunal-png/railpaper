// Otherworldz screen saver: plays the pre-rendered seamless train loop
// (lockscreen.mov, inside the bundle) full screen, looping forever.
// Build: scripts/install-screensaver.sh
import ScreenSaver
import AVFoundation

@objc(OtherworldzSaverView)
final class OtherworldzSaverView: ScreenSaverView {
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private let videoLayer = AVPlayerLayer()

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        videoLayer.videoGravity = .resizeAspectFill
        videoLayer.frame = bounds
        videoLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer?.addSublayer(videoLayer)
        let bundle = Bundle(for: OtherworldzSaverView.self)
        if let url = bundle.url(forResource: "lockscreen", withExtension: "mov") {
            let item = AVPlayerItem(url: url)
            let p = AVQueuePlayer()
            p.isMuted = true
            looper = AVPlayerLooper(player: p, templateItem: item)
            videoLayer.player = p
            player = p
        }
    }
    required init?(coder: NSCoder) { super.init(coder: coder) }

    override func startAnimation() { super.startAnimation(); player?.play() }
    override func stopAnimation() { super.stopAnimation(); player?.pause() }
    override var hasConfigureSheet: Bool { false }
}
