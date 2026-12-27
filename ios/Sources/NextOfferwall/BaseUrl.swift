import Foundation

/// The server address the app passed in its options, checked.
enum BaseUrl {
    struct Resolved {
        /// The address to use, without a "/" at the end.
        let url: String
        /// The app passed an address of its own (not the built-in one).
        let custom: Bool
        /// The app passed something that is not an http(s) address; the built-in address is used.
        let refused: Bool
    }

    private static func trimmed(_ value: String) -> String {
        var v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        while v.hasSuffix("/") { v.removeLast() }
        return v
    }

    static func resolve(_ value: String?, builtIn: String) -> Resolved {
        let v = trimmed(value ?? "")
        if v == trimmed(builtIn) { return Resolved(url: builtIn, custom: false, refused: false) }
        let lower = v.lowercased()
        if !(lower.hasPrefix("https://") || lower.hasPrefix("http://")) { return Resolved(url: builtIn, custom: false, refused: true) }
        return Resolved(url: v, custom: true, refused: false)
    }
}
