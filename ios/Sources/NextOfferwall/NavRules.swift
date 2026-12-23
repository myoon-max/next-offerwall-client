import Foundation

struct ExternalRule: Equatable {
    let host: String
    let pathContains: String?
}

enum Nav: Equatable {
    case inApp
    case external
    case block
}

/// Decides where a link inside the offerwall page goes. Pure logic, no screen classes.
enum NavRules {
    private static let storeHosts: Set<String> = ["play.google.com", "apps.apple.com", "itunes.apple.com"]
    private static let pageSchemes: Set<String> = ["about", "data", "blob", "javascript"]

    static func scheme(_ url: String) -> String {
        guard let colon = url.firstIndex(of: ":"), colon != url.startIndex else { return "" }
        let s = url[..<colon]
        for c in s where !(c.isLetter || c.isNumber || c == "+" || c == "-" || c == ".") { return "" }
        return s.lowercased()
    }

    private static func afterScheme(_ url: String) -> Substring? {
        guard let r = url.range(of: "://") else { return nil }
        return url[r.upperBound...]
    }

    /// Host of an http(s) address, lower-cased, without user info and port. Empty when not found.
    static func host(_ url: String) -> String {
        guard var rest = afterScheme(url) else { return "" }
        if let end = rest.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) { rest = rest[..<end] }
        if let at = rest.lastIndex(of: "@") { rest = rest[rest.index(after: at)...] }
        if let colon = rest.lastIndex(of: ":"), !rest.hasSuffix("]") { rest = rest[..<colon] }
        return rest.lowercased()
    }

    /// Everything after the host: path, query and fragment.
    static func pathAndQuery(_ url: String) -> String {
        guard let rest = afterScheme(url) else { return "" }
        guard let end = rest.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) else { return "" }
        return String(rest[end...])
    }

    private static func removeSuffix(_ s: String, _ suffix: String) -> String {
        s.hasSuffix(suffix) ? String(s.dropLast(suffix.count)) : s
    }

    static func decide(_ url: String, externalRules: [ExternalRule], blockSchemes: [String]) -> Nav {
        let sch = NavRules.scheme(url)
        // 1. Blocked schemes are dropped silently.
        for b in blockSchemes {
            let name = removeSuffix(removeSuffix(b.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), "://"), ":")
            if !name.isEmpty && name == sch { return .block }
        }
        // 2. Anything that is not a web address (itms-apps:, tel: ...) goes to the system.
        if sch != "http" && sch != "https" {
            return (sch.isEmpty || pageSchemes.contains(sch)) ? .inApp : .external
        }
        // 3. App store pages always leave the app.
        let hostName = NavRules.host(url)
        if storeHosts.contains(hostName) { return .external }
        // 4. Rules sent by the server.
        let tail = pathAndQuery(url)
        for r in externalRules {
            let h = r.host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if h.isEmpty { continue }
            if hostName == h || hostName.hasSuffix("." + h) {
                if let p = r.pathContains, !p.isEmpty {
                    if tail.contains(p) { return .external }
                } else {
                    return .external
                }
            }
        }
        // 5. Everything else stays inside.
        return .inApp
    }
}
