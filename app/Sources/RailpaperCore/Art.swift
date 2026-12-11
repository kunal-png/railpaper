// Railpaper's artwork: a little built into the app, the rest downloaded from
// the art release on GitHub (via jsDelivr).
//
// Everything downloaded is checked against a manifest signed with the
// publisher's Ed25519 key: the manifest's signature and version, then each
// file's path, size, SHA-256 and that it really is a PNG. Files are stored by
// hash, so unchanged files are never fetched twice and a replaced file can't
// overwrite one in use. A world is offered to the engine only once every one
// of its files has checked out. Nothing downloaded is ever run: it's images
// and a list of numbers.
import Foundation
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

public enum ArtError: Error, Equatable {
    case badSignature, olderVersion, badPath(String), badHash(String), tooBig(String), notPNG(String), malformed
}

public struct ArtFile: Codable, Sendable, Equatable {
    public let path: String
    public let size: Int
    public let sha256: String
}

public struct ArtWorld: Codable, Sendable {
    public let slug: String
    public let spec: JSONValue
    public let files: [ArtFile]
}

public struct Manifest: Codable, Sendable {
    public let version: Int
    public let tag: String
    public let worlds: [ArtWorld]
    public let shared: [ArtFile]
    var allFiles: [ArtFile] { shared + worlds.flatMap(\.files) }
}

struct Pointer: Codable { let version: Int; let tag: String }

/// A world spec is passed through to the engine as data; any JSON value.
public enum JSONValue: Codable, Sendable {
    case string(String), number(Double), bool(Bool), array([JSONValue]), object([String: JSONValue]), null
    public init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }
    public func encode(to e: Encoder) throws {
        var c = e.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
}

public final class ArtStore: @unchecked Sendable {
    public typealias Fetch = @Sendable (URL, Int) async throws -> Data
    /// Posted on the main thread whenever the available art changes.
    public static let didChange = Notification.Name("ArtStore.didChange")
    private func announce() {
        DispatchQueue.main.async { [self] in NotificationCenter.default.post(name: Self.didChange, object: self) }
    }
    static let maxManifest = 2_000_000
    static let maxFile = 20_000_000 // jsDelivr's own limit

    let support: URL, bundled: URL?, key: Curve25519.Signing.PublicKey, base: URL, fetch: Fetch
    var filesDir: URL { support.appendingPathComponent("art/files") }
    var activeURL: URL { support.appendingPathComponent("art/manifest.json") }

    private let lock = NSLock()
    private var active: Manifest?
    private var bundledFiles: [String: URL] = [:] // sha256 -> bundled file
    private var refreshing = false
    public private(set) var lastError: Error?

    public init(support: URL, bundled: URL?, publicKey: Curve25519.Signing.PublicKey, base: URL, fetch: @escaping Fetch) {
        self.support = support; self.bundled = bundled; key = publicKey; self.base = base; self.fetch = fetch
        try? FileManager.default.createDirectory(at: support.appendingPathComponent("art/files"), withIntermediateDirectories: true)
        // the bundled manifest, then the newest one we downloaded (both re-verified)
        if let b = bundled, let m = try? Self.load(b.appendingPathComponent("manifest.json"), key) {
            active = m
            for f in m.allFiles { let u = b.appendingPathComponent(f.path); if FileManager.default.fileExists(atPath: u.path) { bundledFiles[f.sha256] = u } }
        }
        if let m = try? Self.load(activeURL, key), m.version >= (active?.version ?? 0) { active = m }
    }

    // MARK: what the engine sees

    public var activeVersion: Int { lock.withLock { active?.version ?? 0 } }

    public static func isSafePath(_ p: String) -> Bool {
        p.range(of: #"^[a-z0-9-]+(/[a-z0-9-]+)*\.png$"#, options: .regularExpression) != nil
    }

    /// The file for an art path, if we have its current version.
    public func url(for path: String) -> URL? {
        guard Self.isSafePath(path) else { return nil }
        return lock.withLock { () -> URL? in
            guard let f = active?.allFiles.first(where: { $0.path == path }) else { return nil }
            return have(f)
        }
    }

    private func have(_ f: ArtFile) -> URL? {
        if let b = bundledFiles[f.sha256] { return b }
        let u = filesDir.appendingPathComponent("\(f.sha256).png")
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    /// Worlds whose every file is here and verified.
    public var availableWorlds: [String] {
        lock.withLock { (active?.worlds ?? []).filter { $0.files.allSatisfy { have($0) != nil } }.map(\.slug) }
    }

    /// `{ worlds: [{slug, spec}], files: [path] }` for the page: only what it can load.
    public func engineJSON() -> Data {
        let ready = Set(availableWorlds)
        let (worlds, files): ([[String: JSONValue]], [String]) = lock.withLock {
            let ws = (active?.worlds ?? []).filter { ready.contains($0.slug) }
            let shared = (active?.shared ?? []).filter { have($0) != nil }.map(\.path)
            return (ws.map { ["slug": .string($0.slug), "spec": $0.spec] }, shared + ws.flatMap { $0.files.map(\.path) })
        }
        struct Out: Encodable { let worlds: [[String: JSONValue]]; let files: [String] }
        return (try? JSONEncoder().encode(Out(worlds: worlds, files: files))) ?? Data("{}".utf8)
    }

    // MARK: updating

    /// Check for a newer art release and fetch what's missing. Safe to call often;
    /// errors are kept in `lastError` and the next call tries again.
    public func refresh() async {
        guard lock.withLock({ refreshing ? false : { refreshing = true; return true }() }) else { return }
        defer { lock.withLock { refreshing = false } }
        do {
            try await update()
            lastError = nil
        } catch {
            lastError = error
        }
        try? await download()
    }

    private func update() async throws {
        let ptrData = try await fetch(base.appendingPathComponent("@main/art-latest.json"), 10_000)
        let ptrSig = try await fetch(base.appendingPathComponent("@main/art-latest.json.sig"), 1_000)
        try Self.verify(ptrData, ptrSig, key)
        let ptr = try JSONDecoder().decode(Pointer.self, from: ptrData)
        let current = activeVersion
        if ptr.version < current { throw ArtError.olderVersion }
        if ptr.version == current { return }
        guard ptr.tag.range(of: #"^art-v[0-9]+$"#, options: .regularExpression) != nil else { throw ArtError.malformed }
        let mURL = base.appendingPathComponent("@\(ptr.tag)/assets/manifest.json")
        let data = try await fetch(mURL, Self.maxManifest)
        let sig = try await fetch(mURL.appendingPathExtension("sig"), 1_000)
        let m = try Self.parse(data, sig, key)
        guard m.version == ptr.version, m.tag == ptr.tag else { throw ArtError.malformed }
        try data.write(to: activeURL, options: .atomic)
        try sig.write(to: activeURL.appendingPathExtension("sig"), options: .atomic)
        lock.withLock { active = m }
        announce()
    }

    // shared files first (the carriage, tunnels), then one world at a time
    private func download() async throws {
        guard let m = lock.withLock({ active }) else { return }
        var failed: Error?
        for group in [m.shared] + m.worlds.map(\.files) {
            var got = false
            for f in group where have(f) == nil {
                do { try await fetchFile(f, tag: m.tag); got = true }
                catch { failed = error; break } // leave this world incomplete; try the next
            }
            if got { announce() }
        }
        cleanUp(m)
        if let failed { lastError = failed; throw failed }
    }

    private func fetchFile(_ f: ArtFile, tag: String) async throws {
        guard Self.isSafePath(f.path), f.size <= Self.maxFile else { throw ArtError.badPath(f.path) }
        let data = try await fetch(base.appendingPathComponent("@\(tag)/assets/\(f.path)"), f.size)
        guard data.count == f.size else { throw ArtError.tooBig(f.path) }
        guard Self.hex(SHA256.hash(data: data)) == f.sha256 else { throw ArtError.badHash(f.path) }
        guard Self.isPNG(data) else { throw ArtError.notPNG(f.path) }
        try data.write(to: filesDir.appendingPathComponent("\(f.sha256).png"), options: .atomic)
    }

    // drop downloaded files the current release no longer uses
    private func cleanUp(_ m: Manifest) {
        let keep = Set(m.allFiles.map { "\($0.sha256).png" })
        for name in (try? FileManager.default.contentsOfDirectory(atPath: filesDir.path)) ?? [] where !keep.contains(name) {
            try? FileManager.default.removeItem(at: filesDir.appendingPathComponent(name))
        }
    }

    // MARK: verification

    static func load(_ url: URL, _ key: Curve25519.Signing.PublicKey) throws -> Manifest {
        try parse(try Data(contentsOf: url), try Data(contentsOf: url.appendingPathExtension("sig")), key)
    }

    static func verify(_ data: Data, _ sigB64: Data, _ key: Curve25519.Signing.PublicKey) throws {
        guard let s = String(data: sigB64, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let sig = Data(base64Encoded: s), key.isValidSignature(sig, for: data) else { throw ArtError.badSignature }
    }

    public static func parse(_ data: Data, _ sig: Data, _ key: Curve25519.Signing.PublicKey) throws -> Manifest {
        try verify(data, sig, key)
        let m = try JSONDecoder().decode(Manifest.self, from: data)
        for f in m.allFiles {
            guard isSafePath(f.path) else { throw ArtError.badPath(f.path) }
            guard f.size > 0, f.size <= maxFile else { throw ArtError.tooBig(f.path) }
            guard f.sha256.range(of: #"^[0-9a-f]{64}$"#, options: .regularExpression) != nil else { throw ArtError.malformed }
        }
        for w in m.worlds where w.slug.range(of: #"^[a-z0-9-]+$"#, options: .regularExpression) == nil { throw ArtError.malformed }
        return m
    }

    static func hex<D: Sequence>(_ d: D) -> String where D.Element == UInt8 { d.map { String(format: "%02x", $0) }.joined() }

    static func isPNG(_ data: Data) -> Bool {
        guard data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
              let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetType(src) as String? == UTType.png.identifier,
              CGImageSourceGetCount(src) == 1 else { return false }
        return true
    }
}
