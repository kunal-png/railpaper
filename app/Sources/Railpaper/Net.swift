// Downloads for the art store: HTTPS to the art host only, never redirected
// elsewhere, never cached, size-limited.
import Foundation
import RailpaperCore

final class CDN: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = CDN()
    lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 60
        c.httpMaximumConnectionsPerHost = 2
        c.waitsForConnectivity = false
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    static func allowed(_ u: URL?) -> Bool { u?.scheme == "https" && u?.host == Keys.artHost }

    func fetch(_ url: URL, _ max: Int) async throws -> Data {
        guard Self.allowed(url) else { throw URLError(.badURL) }
        let (data, resp) = try await session.data(from: url)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200, Self.allowed(http.url) else { throw URLError(.badServerResponse) }
        guard data.count <= max else { throw ArtError.tooBig(url.path) }
        return data
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? {
        Self.allowed(newRequest.url) ? newRequest : nil
    }
}
