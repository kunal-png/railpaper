import CryptoKit
import Foundation

enum Keys {
    /// Public half of the key that signs art releases (scripts/art-key.mjs).
    static let art = try! Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: "HRSteC/Ii5z54SLadhiA6hWkXvdE3g5xRQ8TkmXZEJU=")!)
    /// Where art releases are published (the website's Cloudflare Pages host, scripts/build-site.sh).
    static let artHost = "railpaper.pages.dev"
    static let artBase = URL(string: "https://\(artHost)/art")!
}
