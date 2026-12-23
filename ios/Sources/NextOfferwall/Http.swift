import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

protocol Transport: AnyObject {
    /// Blocks the calling thread until the answer is there. Never called on the main thread.
    func get(_ url: String, timeoutMs: Int) -> HttpResult
    func postJson(_ url: String, json: String, timeoutMs: Int) -> HttpResult
}

final class UrlSessionTransport: NSObject, Transport, URLSessionTaskDelegate {
    private static let maxBody = 1024 * 1024
    private let userAgent: String
    private var session: URLSession?
    private let lock = NSLock()

    init(userAgent: String) {
        self.userAgent = userAgent
        super.init()
    }

    private func currentSession() -> URLSession {
        lock.lock()
        defer { lock.unlock() }
        if let s = session { return s }
        let c = URLSessionConfiguration.ephemeral
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        let s = URLSession(configuration: c, delegate: self, delegateQueue: nil)
        session = s
        return s
    }

    func get(_ url: String, timeoutMs: Int) -> HttpResult { request("GET", url, nil, timeoutMs) }

    func postJson(_ url: String, json: String, timeoutMs: Int) -> HttpResult { request("POST", url, json, timeoutMs) }

    /// Redirects are not followed: the three server calls never redirect.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    private func request(_ method: String, _ url: String, _ body: String?, _ timeoutMs: Int) -> HttpResult {
        guard let u = URL(string: url) else { return HttpResult(status: -1, body: nil) }
        let seconds = max(0.2, Double(timeoutMs) / 1000.0)
        var r = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: seconds)
        r.httpMethod = method
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body = body {
            r.httpBody = body.data(using: .utf8)
            r.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        let done = DispatchSemaphore(value: 0)
        var result = HttpResult(status: -1, body: nil)
        let task = currentSession().dataTask(with: r) { data, response, error in
            if let http = response as? HTTPURLResponse {
                var text = ""
                if let data = data {
                    let cut = data.count > UrlSessionTransport.maxBody ? data.prefix(UrlSessionTransport.maxBody) : data
                    text = String(decoding: cut, as: UTF8.self)
                }
                result = HttpResult(status: http.statusCode, body: text)
            } else {
                result = HttpResult(status: -1, body: nil, error: error)
            }
            done.signal()
        }
        task.resume()
        // The request has its own time-out; this second limit only makes sure the calling thread is never held for good.
        if done.wait(timeout: .now() + seconds * 2 + 5) == .timedOut {
            task.cancel()
            return HttpResult(status: -1, body: nil)
        }
        return result
    }
}
