import Foundation

/// What the server accepts for two values the app passes in. A value outside is still sent as it is; a log line says what to change.
enum InputRules {
    static let userIdMax = 255
    static let userIdAdvice = "setUserId: use a user ID of up to 255 characters"
    private static let shown = 80

    /// Counted as the server counts: in code points, so an emoji is one character.
    static func userIdTooLong(_ value: String?) -> Bool {
        guard let value = value else { return false }
        return value.unicodeScalars.count > userIdMax
    }

    /// No user ID: not set, empty, or only spaces.
    static func noUserId(_ value: String?) -> Bool {
        guard let value = value else { return true }
        return value.unicodeScalars.allSatisfy { CharacterSet.whitespacesAndNewlines.contains($0) }
    }

    /// The user at the tap and the user now are the same: equal IDs, or no user ID both times.
    static func sameUser(_ atTap: String?, _ now: String?) -> Bool {
        if noUserId(atTap) || noUserId(now) { return noUserId(atTap) && noUserId(now) }
        return atTap == now
    }

    static let noUserIdWeb = "show: call setUserId before show. A web offerwall does not open without a user ID."
    static let userChanged = "the user changed while the answer was on its way; nothing opens"

    /// 1 to 64 characters of A-Z, a-z, 0-9, _ . : -
    static func placementOk(_ value: String) -> Bool {
        let u = Array(value.utf8)
        if u.isEmpty || u.count > 64 { return false }
        for c in u {
            let ok = (c >= UInt8(ascii: "a") && c <= UInt8(ascii: "z")) || (c >= UInt8(ascii: "A") && c <= UInt8(ascii: "Z"))
                || (c >= UInt8(ascii: "0") && c <= UInt8(ascii: "9"))
                || c == UInt8(ascii: "_") || c == UInt8(ascii: ".") || c == UInt8(ascii: ":") || c == UInt8(ascii: "-")
            if !ok { return false }
        }
        return true
    }

    static func placementAdvice(_ value: String) -> String {
        let scalars = value.unicodeScalars
        var text = value
        if scalars.count > shown {
            var cut = String.UnicodeScalarView()
            cut.append(contentsOf: scalars.prefix(shown))
            text = String(cut) + "..."
        }
        return "show: placement \"" + text + "\" should be 1-64 characters of A-Z, a-z, 0-9, _ . : -; it is counted as \"default\""
    }
}
