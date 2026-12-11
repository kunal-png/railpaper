// What railpaper://app/<path> serves: the engine built into the app, the art
// (built-in or downloaded and verified), and the list of art the engine can use.
// Anything else is refused; there's no local server and no open port.
import Foundation

public struct Routes: Sendable {
    public enum Body: Sendable { case file(URL), data(Data) }
    public struct Response: Sendable { public let body: Body; public let mime: String }

    let web: URL
    let art: ArtStore
    public init(web: URL, art: ArtStore) { self.web = web; self.art = art }

    public func resolve(_ path: String) -> Response? {
        if path == "/" || path == "/index.html" { return file(web.appendingPathComponent("index.html"), "text/html") }
        if path.range(of: #"^/src/[a-z0-9-]+\.js$"#, options: .regularExpression) != nil {
            return file(web.appendingPathComponent(String(path.dropFirst())), "text/javascript")
        }
        if path == "/assets/railpaper.json" { return Response(body: .data(art.engineJSON()), mime: "application/json") }
        if path.hasPrefix("/assets/"), let u = art.url(for: String(path.dropFirst("/assets/".count))) {
            return Response(body: .file(u), mime: "image/png")
        }
        return nil
    }

    private func file(_ u: URL, _ mime: String) -> Response? {
        FileManager.default.fileExists(atPath: u.path) ? Response(body: .file(u), mime: mime) : nil
    }
}
