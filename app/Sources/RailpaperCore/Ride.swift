// Our copy of the lock-screen film, for carrying on from the frame the lock
// screen stopped on: the video, the train's state per frame (ride.json) and a
// 32x18 greyscale thumbnail of the centre 60% of every frame (ride.thumbs).
import Foundation
import CoreGraphics

public struct Ride: Sendable {
    public static let fw = 32, fh = 18
    public let video: URL, json: String, fps: Double
    let thumbs: [[Float]]

    /// nil unless all three files are there, agree with each other, and the
    /// film was made for this screen's shape (otherwise the handoff can't line up)
    public static func load(support: URL, screen: CGSize) -> Ride? {
        let v = support.appendingPathComponent("ride.mov"), j = support.appendingPathComponent("ride.json"),
            t = support.appendingPathComponent("ride.thumbs")
        guard FileManager.default.fileExists(atPath: v.path), let jd = try? Data(contentsOf: j),
              let raw = try? Data(contentsOf: t), !raw.isEmpty,
              let head = try? JSONDecoder().decode(Head.self, from: jd),
              Int(head.w) == Int(screen.width), Int(head.h) == Int(screen.height),
              raw.count == head.frames.count * fw * fh else { return nil }
        let n = fw * fh
        let thumbs = stride(from: 0, to: raw.count, by: n).map { normalise(raw[$0..<$0 + n].map(Float.init)) }
        return Ride(video: v, json: String(decoding: jd, as: UTF8.self), fps: head.fps, thumbs: thumbs)
    }
    struct Head: Decodable { let fps: Double; let w: Double; let h: Double; let frames: [Empty] }
    struct Empty: Decodable {}

    public static func normalise(_ v: [Float]) -> [Float] {
        let m = v.reduce(0, +) / Float(v.count)
        let c = v.map { $0 - m }
        let len = max(1e-3, c.reduce(0) { $0 + $1 * $1 }.squareRoot())
        return c.map { $0 / len }
    }

    /// The thumbnail of an image (a captured screen, or a frame being recorded).
    public static func thumb(_ img: CGImage) -> [UInt8]? {
        let w = Double(img.width), h = Double(img.height)
        guard let crop = img.cropping(to: CGRect(x: w * 0.2, y: h * 0.2, width: w * 0.6, height: h * 0.6)),
              let ctx = CGContext(data: nil, width: fw, height: fh, bitsPerComponent: 8, bytesPerRow: fw,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: fw, height: fh))
        guard let p = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        return Array(UnsafeBufferPointer(start: p, count: fw * fh))
    }

    /// Film time of the best-matching frame, if it's a convincing match.
    public func find(_ t: [Float]) -> Double? {
        var best = -1, score: Float = -1
        for (i, f) in thumbs.enumerated() {
            var d: Float = 0
            for k in 0..<f.count { d += f[k] * t[k] }
            if d > score { score = d; best = i }
        }
        return score > 0.85 ? Double(best) / fps : nil
    }
}
