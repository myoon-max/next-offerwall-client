import Foundation

/// The platform an address is filled for. iOS in the app; Android only in the shared address tests.
enum OSKind: String {
    case ios
    case android
}

/// Advertising ID handling (IDFA on iOS).
/// The raw value never leaves the device towards our server: the server receives SHA-256 of the
/// trimmed, lower-cased value. The raw value is only placed into the offerwall's own page address.
enum AdId {
    static let zero = "00000000-0000-0000-0000-000000000000"

    enum Status { case missing, invalid, limited, ok }

    struct Parsed {
        let status: Status
        let raw: String?
        let hash: String?
    }

    static func parse(_ input: String?) -> Parsed {
        let v = (input ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if v.isEmpty { return Parsed(status: .missing, raw: nil, hash: nil) }
        if !isUuid(v) { return Parsed(status: .invalid, raw: nil, hash: nil) }
        if v == zero { return Parsed(status: .limited, raw: nil, hash: nil) }
        return Parsed(status: .ok, raw: v, hash: Sha256.hex(v))
    }

    /// xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx with lower-case hexadecimal digits.
    private static func isUuid(_ v: String) -> Bool {
        let u = Array(v.utf8)
        if u.count != 36 { return false }
        for (i, c) in u.enumerated() {
            if i == 8 || i == 13 || i == 18 || i == 23 {
                if c != UInt8(ascii: "-") { return false }
            } else {
                let digit = c >= UInt8(ascii: "0") && c <= UInt8(ascii: "9")
                let letter = c >= UInt8(ascii: "a") && c <= UInt8(ascii: "f")
                if !digit && !letter { return false }
            }
        }
        return true
    }
}
