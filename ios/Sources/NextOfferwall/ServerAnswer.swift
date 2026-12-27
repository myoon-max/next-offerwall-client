import Foundation

/// How an answer of the three server calls (settings, decide, events) is read, in one place for all three.
enum ServerAnswer {
    private static let unknownKey = "unknown app or key"

    /// True only for the server's own "it does not know this app ID or app key" answer: HTTP 404 with a JSON body whose
    /// "error" is exactly that text. Any other 404 (a page of the hosting company, an empty body, another JSON) comes
    /// from a deployment or domain mistake and is handled like a server that cannot be reached.
    static func keyRejected(_ r: HttpResult) -> Bool {
        guard r.status == 404, let body = r.body, let o = JSONValue.parseObject(body) else { return false }
        if case .string(let text)? = o["error"] { return text == unknownKey }
        return false
    }

    /// The server calls never follow a redirect. One log line tells the developer what to look at; nothing else changes.
    static func logRedirect(_ r: HttpResult) {
        if r.status >= 300 && r.status <= 399 {
            Log.d("redirect (HTTP \(r.status)): update NextOfferwall to the latest version, or check baseUrl")
        }
    }
}
