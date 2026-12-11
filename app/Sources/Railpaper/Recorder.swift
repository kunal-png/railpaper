// Records the lock-screen film on this Mac: the engine runs off-screen in
// render mode, stepped one exact 1/60 s frame at a time, and each frame goes
// straight into two video writers:
//   ride.mov    the desktop copy (screen size at 2x, 60 fps), for the unlock handoff
//   aerial.mov  for the lock screen, exactly like Apple's Aerials (3840x2160,
//               padded to 16:9, 239.76 fps with each frame repeated, HEVC Main10
//               with B-frames, BT.709, sRGB transfer, limited range). Anything
//               else and the lock screen's slow-down on unlock fails and freezes.
// plus ride.json (the train's state per frame) and ride.thumbs (a thumbnail of
// every frame, to find where the lock screen stopped).
//
// The film starts and ends deep inside a tunnel and its last 1.5 s crossfades
// into its first, so it loops without a jump. To write in order, the first 1.5 s
// and a rolling last 1.5 s are held back (as JPEG) until the end.
import Cocoa
import WebKit
import AVFoundation
import CoreImage
import VideoToolbox
import RailpaperCore

struct FilmFiles { let ride: URL, aerial: URL, json: URL, thumbs: URL }

@MainActor
final class Recorder: NSObject, WKNavigationDelegate {
    enum Failure: Error { case pageDidNotStart, noTunnel, writer(String), cancelled }
    static let fps = 60, fade = 90, legs = 2, cruise = 35 * 60

    let scheme: SchemeHandler
    var window: NSWindow?
    var web: WKWebView!
    var cancelled = false
    init(scheme: SchemeHandler) { self.scheme = scheme }

    func cancel() { cancelled = true }

    func record(points: CGSize, into dir: URL, progress: @escaping (Double) -> Void) async throws -> FilmFiles {
        // an off-screen window: the page needs a real view to draw into
        let cfg = WKWebViewConfiguration()
        cfg.setURLSchemeHandler(scheme, forURLScheme: "railpaper")
        cfg.websiteDataStore = .nonPersistent()
        // the window is off screen; without this WebKit throttles it to about a frame a second
        cfg.preferences.inactiveSchedulingPolicy = .none
        let win = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: points), styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.ignoresMouseEvents = true
        win.alphaValue = 0.0
        web = WKWebView(frame: NSRect(origin: .zero, size: points), configuration: cfg)
        win.contentView = web
        win.orderBack(nil)
        window = win
        defer { win.close(); window = nil }

        web.load(URLRequest(url: URL(string: "railpaper://app/index.html?wallpaper&render")!))
        var waited = 0
        while (try? await js("!!window.__ready")) as? Bool != true {
            try await Task.sleep(for: .milliseconds(250)); waited += 1
            if waited > 480 { throw Failure.pageDidNotStart }
        }
        try await js(Self.helper)

        let px = CGSize(width: points.width * 2, height: points.height * 2)
        let out = FilmFiles(ride: dir.appendingPathComponent("ride.mov.part"), aerial: dir.appendingPathComponent("aerial.mov.part"),
                            json: dir.appendingPathComponent("ride.json.part"), thumbs: dir.appendingPathComponent("ride.thumbs.part"))
        let w = try FilmWriter(out: out, px: px)

        // warm up, then into the opening tunnel (not recorded)
        for _ in 0..<120 { _ = try await step(grab: false) }
        try await deepInTunnel(w, grab: false)
        let total = Double(Self.cruise * Self.legs + 2400)
        for leg in 0..<Self.legs {
            for i in 0..<Self.cruise {
                try await frame(w)
                progress(min(0.99, Double(leg * Self.cruise + i) / total))
            }
            try await deepInTunnel(w, grab: true)
        }
        for _ in 0..<Self.fade { try await frame(w, hold: true) }
        try await w.finish(points: points)
        return out
    }

    // MARK: stepping the page

    @discardableResult
    func js(_ s: String) async throws -> Any? { try await web.evaluateJavaScript(s) }

    /// Steps one frame; returns the page's state for it (JSON).
    func step(grab: Bool) async throws -> Data {
        if cancelled { throw Failure.cancelled }
        return Data((try await js("__rec.step()") as? String ?? "{}").utf8)
    }

    func frame(_ w: FilmWriter, hold: Bool = false) async throws {
        let st = try await step(grab: true)
        let cfg = WKSnapshotConfiguration()
        cfg.afterScreenUpdates = true
        let img = try await web.takeSnapshot(configuration: cfg)
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { throw Failure.writer("snapshot") }
        try await w.add(cg, state: st, hold: hold)
    }

    // until the tunnel interior fills the view and the world has changed
    func deepInTunnel(_ w: FilmWriter, grab: Bool) async throws {
        // the previous journey has to finish first
        while (try await js("!!__train.S.seq")) as? Bool == true { if grab { try await frame(w) } else { _ = try await step(grab: false) } }
        // a tunnel starts only once the next world has loaded
        var tries = 0
        while (try await js("(__train.S.seq || train.next('tunnel'), !!__train.S.seq)")) as? Bool != true {
            try await Task.sleep(for: .milliseconds(100)); tries += 1
            if tries > 1200 { throw Failure.noTunnel }
        }
        for _ in 0..<3600 {
            if (try await js("__rec.deep()")) as? Bool == true { return }
            if grab { try await frame(w) } else { _ = try await step(grab: false) }
        }
        throw Failure.noTunnel
    }

    static let helper = """
    window.__rec = {
      step() {
        __frame(1 / 60);
        const S = __train.S, A = __train.A, W = innerWidth, r = (v) => Math.round(v * 1e4) / 1e4;
        return JSON.stringify({
          w: A.worlds[S.world].spec.slug, a: r(S.adapt), f: r(S.fogged), sw: S.pending < 0,
          v: r(S.speed), c: r(S.acc), u: r(S.susp), uv: r(S.suspV), time: r(S.time),
          s: S.spans.map((sp) => [sp.kind, r((sp.start - S.off.near) / W), r(sp.len / W), sp.interiorKind || null, sp.from?.spec.slug || null, sp.to?.spec.slug || null]),
        });
      },
      deep() {
        const S = __train.S, W = innerWidth, T = S.spans.find((s) => s.kind === 'tunnel');
        if (!T) return false;
        const x0 = T.start - S.off.near;
        return S.pending < 0 && x0 < -W * 0.2 && x0 + T.len > W * 1.2;
      },
    }; 0
    """
}

/// The two video writers and the logs, fed one frame at a time (off the main thread).
actor FilmWriter {
    let out: FilmFiles, px: CGSize
    let ride: AVAssetWriter, rideIn: AVAssetWriterInput, rideAd: AVAssetWriterInputPixelBufferAdaptor
    let aerial: AVAssetWriter, aerialIn: AVAssetWriterInput, aerialAd: AVAssetWriterInputPixelBufferAdaptor
    let ci = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, .cacheIntermediates: false])
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    static let F = 90 // 1.5 s at 60 fps (Recorder.fade)
    var head: [Data] = [], tail: [(Data, Data)] = [], states: [Data] = [], headStates: [Data] = []
    var written = 0
    var thumbs = Data()

    init(out: FilmFiles, px: CGSize) throws {
        self.out = out; self.px = px
        for u in [out.ride, out.aerial, out.json, out.thumbs] { try? FileManager.default.removeItem(at: u) }
        let color: [String: Any] = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                    AVVideoTransferFunctionKey: AVVideoTransferFunction_IEC_sRGB,
                                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
        ride = try AVAssetWriter(outputURL: out.ride, fileType: .mov)
        rideIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: Int(px.width), AVVideoHeightKey: Int(px.height),
            AVVideoColorPropertiesKey: color,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 30_000_000, AVVideoExpectedSourceFrameRateKey: 60]])
        rideIn.expectsMediaDataInRealTime = false
        rideAd = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: rideIn, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(px.width), kCVPixelBufferHeightKey as String: Int(px.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]])
        ride.add(rideIn)

        aerial = try AVAssetWriter(outputURL: out.aerial, fileType: .mov)
        aerial.movieTimeScale = 239760
        aerialIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: 3840, AVVideoHeightKey: 2160,
            AVVideoColorPropertiesKey: color,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 15_000_000, AVVideoExpectedSourceFrameRateKey: 240,
                                              AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main10_AutoLevel as String,
                                              AVVideoAllowFrameReorderingKey: true]])
        aerialIn.mediaTimeScale = 239760
        aerialIn.expectsMediaDataInRealTime = false
        aerialAd = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: aerialIn, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
            kCVPixelBufferWidthKey as String: 3840, kCVPixelBufferHeightKey as String: 2160,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]])
        aerial.add(aerialIn)
        guard ride.startWriting(), aerial.startWriting() else { let re = ride.error, ae = aerial.error; let e = re ?? ae; throw Recorder.Failure.writer("\(e as Any)") }
        ride.startSession(atSourceTime: .zero)
        aerial.startSession(atSourceTime: .zero)
    }

    func jpeg(_ img: CGImage) -> Data {
        let d = NSMutableData()
        let dest = CGImageDestinationCreateWithData(d, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.93] as CFDictionary)
        CGImageDestinationFinalize(dest)
        return d as Data
    }
    func decode(_ d: Data) -> CGImage {
        let src = CGImageSourceCreateWithData(d as CFData, nil)!
        return CGImageSourceCreateImageAtIndex(src, 0, nil)!
    }

    // the first F frames are kept for the closing crossfade, and so are the
    // closing F (`hold`); everything in between is written straight away
    func add(_ img: CGImage, state: Data, hold: Bool) throws {
        if head.count < Self.F { head.append(jpeg(img)); headStates.append(state); return }
        if hold { tail.append((jpeg(img), state)); return }
        try write(CIImage(cgImage: img), state: state)
    }

    func write(_ frame: CIImage, state: Data) throws {
        let j = written
        while !rideIn.isReadyForMoreMediaData || !aerialIn.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
        let img = frame.cropped(to: CGRect(origin: .zero, size: px))
        // desktop copy
        guard let pool = rideAd.pixelBufferPool, let aPool = aerialAd.pixelBufferPool else { throw Recorder.Failure.writer("pool") }
        var pb: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
        guard let pb else { throw Recorder.Failure.writer("buffer") }
        ci.render(img, to: pb, bounds: CGRect(origin: .zero, size: px), colorSpace: srgb)
        guard rideAd.append(pb, withPresentationTime: CMTime(value: CMTimeValue(j), timescale: 60)) else { throw Recorder.Failure.writer("\(ride.error as Any)") }
        // lock screen: scaled to 2160 high, centred on a 3840 wide black frame
        let s = 2160 / px.height, w = px.width * s
        let placed = img.transformed(by: CGAffineTransform(scaleX: s, y: s).concatenating(CGAffineTransform(translationX: (3840 - w) / 2, y: 0)))
            .composited(over: CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 3840, height: 2160)))
        var ab: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, aPool, &ab)
        guard let ab else { throw Recorder.Failure.writer("buffer") }
        CVBufferSetAttachment(ab, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(ab, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_sRGB, .shouldPropagate)
        CVBufferSetAttachment(ab, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        ci.render(placed, to: ab, bounds: CGRect(x: 0, y: 0, width: 3840, height: 2160), colorSpace: srgb)
        for k in 0..<4 {
            while !aerialIn.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
            guard aerialAd.append(ab, withPresentationTime: CMTime(value: CMTimeValue((j * 4 + k) * 1001), timescale: 239760)) else {
                throw Recorder.Failure.writer("\(aerial.error as Any)")
            }
        }
        // thumbnail and state for this final frame
        if let cg = ci.createCGImage(img.transformed(by: CGAffineTransform(scaleX: 384 / px.width, y: 384 / px.width)),
                                     from: CGRect(x: 0, y: 0, width: 384, height: (384 * px.height / px.width).rounded())),
           let t = Ride.thumb(cg) { thumbs.append(contentsOf: t) }
        states.append(state)
        written += 1
        if written % 600 == 0 { NSLog("Railpaper: film frame %d", written) }
    }

    // the tail crossfades into the head; then close everything
    func finish(points: CGSize) async throws {
        let F = Self.F
        // tail now holds the last F raw frames; the head's first F were never written
        for i in 0..<min(F, tail.count) {
            let a = CGFloat(i) / CGFloat(F)
            let t = CIImage(cgImage: decode(tail[i].0)), h = CIImage(cgImage: decode(head[i]))
            let mixed = h.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: a)]).composited(over: t)
            // the state log follows whichever picture dominates; no takeover here
            let src = i < F / 2 ? tail[i].1 : (headStates.count > i ? headStates[i] : tail[i].1)
            var st = (try? JSONSerialization.jsonObject(with: src) as? [String: Any]) ?? [:]
            st["h"] = false
            try write(mixed, state: (try? JSONSerialization.data(withJSONObject: st)) ?? Data("{}".utf8))
        }
        rideIn.markAsFinished(); aerialIn.markAsFinished()
        await ride.finishWriting(); await aerial.finishWriting()
        if ride.status != .completed || aerial.status != .completed { let re = ride.error, ae = aerial.error; let e = re ?? ae; throw Recorder.Failure.writer("\(e as Any)") }
        // the log, indexed like the final film
        var worlds: [String] = []
        let frames: [[String: Any]] = states.enumerated().map { j, s in
            var st = (try? JSONSerialization.jsonObject(with: s) as? [String: Any]) ?? [:]
            let slug = st["w"] as? String ?? ""
            if !worlds.contains(slug) { worlds.append(slug) }
            st["w"] = worlds.firstIndex(of: slug)
            if st["h"] == nil { st["h"] = st["sw"] as? Bool ?? false }
            st["sw"] = nil
            return st
        }
        let log: [String: Any] = ["fps": 60, "w": points.width, "h": points.height, "worlds": worlds, "frames": frames]
        try JSONSerialization.data(withJSONObject: log).write(to: out.json)
        try thumbs.write(to: out.thumbs)
    }
}
