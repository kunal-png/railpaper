// Serves railpaper://app/... to the web views from Routes (the engine in the
// app bundle, and verified art). Nothing else is reachable.
import WebKit
import RailpaperCore

final class SchemeHandler: NSObject, WKURLSchemeHandler {
    let routes: Routes
    init(routes: Routes) { self.routes = routes }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, url.host == "app", let r = routes.resolve(url.path) else {
            task.didReceive(HTTPURLResponse(url: task.request.url!, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!)
            task.didFinish()
            return
        }
        let data: Data
        switch r.body {
        case .data(let d): data = d
        case .file(let u):
            guard let d = try? Data(contentsOf: u, options: .mappedIfSafe) else { task.didFailWithError(URLError(.fileDoesNotExist)); return }
            data = d
        }
        let head = ["Content-Type": r.mime, "Content-Length": "\(data.count)", "Cache-Control": "no-store",
                    "Content-Security-Policy": "default-src railpaper:; script-src railpaper:; img-src railpaper: blob: data:; worker-src railpaper: blob:; connect-src railpaper:; style-src 'unsafe-inline' railpaper:"]
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: head)!)
        task.didReceive(data)
        task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
