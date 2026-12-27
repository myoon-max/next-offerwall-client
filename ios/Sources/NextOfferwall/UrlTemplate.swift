import Foundation

/// Fills the placeholders of an offerwall page address on the device.
/// Every platform of NEXT Offerwall Mediation produces the same addresses (shared-tests/address-vectors.json).
enum UrlTemplate {
    private static let unreserved: Set<UInt8> = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-*_".utf8)
    private static let hexDigits = Array("0123456789ABCDEF".utf8)

    /// Percent-encodes a value for use inside an address. Letters, digits and . - * _ stay; a space becomes %20.
    static func encode(_ value: String) -> String {
        var out = [UInt8]()
        out.reserveCapacity(value.utf8.count)
        for b in value.utf8 {
            if unreserved.contains(b) {
                out.append(b)
            } else {
                out.append(UInt8(ascii: "%"))
                out.append(hexDigits[Int(b >> 4)])
                out.append(hexDigits[Int(b & 0x0f)])
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    private static let decisionSlot: NSRegularExpression? = try? NSRegularExpression(pattern: "([?&])[A-Za-z0-9_-]+=\\{decision_id\\}(&|$)")

    /// Removes the parameter that carries the decision ID, the same way the server does it.
    static func dropDecisionSlot(_ template: String) -> String {
        guard let regex = decisionSlot else { return template }
        let text = template as NSString
        var out = ""
        var last = 0
        for m in regex.matches(in: template, range: NSRange(location: 0, length: text.length)) {
            out += text.substring(with: NSRange(location: last, length: m.range.location - last))
            let tail = m.range(at: 2)
            if tail.location != NSNotFound && tail.length > 0 { out += text.substring(with: m.range(at: 1)) }
            last = m.range.location + m.range.length
        }
        out += text.substring(from: last)
        while out.hasSuffix("?") || out.hasSuffix("&") { out.removeLast() }
        return out
    }

    private struct Parts {
        let base: String
        let query: String
        let hash: String
    }

    /// The address split at the first "?" and the first "#" after it. nil when there is no "?".
    private static func parts(_ url: String) -> Parts? {
        guard let q = url.firstIndex(of: "?") else { return nil }
        let afterQ = url.index(after: q)
        let rest = url[afterQ...]
        if let h = rest.firstIndex(of: "#") {
            return Parts(base: String(url[..<q]), query: String(url[afterQ..<h]), hash: String(url[h...]))
        }
        return Parts(base: String(url[..<q]), query: String(rest), hash: "")
    }

    private static func hexValue(_ c: UInt8) -> Int? {
        switch c {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): return Int(c) - 48
        case UInt8(ascii: "a")...UInt8(ascii: "f"): return Int(c) - 87
        case UInt8(ascii: "A")...UInt8(ascii: "F"): return Int(c) - 55
        default: return nil
        }
    }

    /// Percent-decoding that fails (nil) on anything that is not valid, the way the server's decoding does.
    private static func strictDecode(_ text: String) -> String? {
        let u = Array(text.utf8)
        let percent = UInt8(ascii: "%")
        if !u.contains(percent) { return text }
        var out = [UInt8]()
        out.reserveCapacity(u.count)
        var i = 0
        while i < u.count {
            if u[i] != percent {
                out.append(u[i])
                i += 1
                continue
            }
            var bytes = [UInt8]()
            while i < u.count && u[i] == percent {
                if i + 2 >= u.count { return nil }
                guard let hi = hexValue(u[i + 1]), let lo = hexValue(u[i + 2]) else { return nil }
                bytes.append(UInt8((hi << 4) | lo))
                i += 3
            }
            // The decoded bytes must be valid UTF-8 on their own.
            var decoder = UTF8()
            var iterator = bytes.makeIterator()
            scan: while true {
                switch decoder.decode(&iterator) {
                case .scalarValue: continue
                case .emptyInput: break scan
                case .error: return nil
                }
            }
            out.append(contentsOf: bytes)
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// The name of one "name=value" piece of an address, read the same way the server reads it.
    static func paramName(_ piece: String) -> String {
        let key: String
        if let eq = piece.firstIndex(of: "=") { key = String(piece[..<eq]) } else { key = piece }
        return strictDecode(key.replacingOccurrences(of: "+", with: " ")) ?? key
    }

    /// Removes the named parameters from an address. Other parameters, their order, placeholders and the part after "#" stay.
    /// Same rule as the server uses for a user who limited ad tracking, so both produce the same address.
    static func dropParams(_ url: String, _ names: [String]) -> String {
        if url.isEmpty || names.isEmpty { return url }
        guard let p = parts(url) else { return url }
        let keep = p.query.components(separatedBy: "&").filter { !$0.isEmpty && !names.contains(paramName($0)) }
        return p.base + (keep.isEmpty ? "" : "?" + keep.joined(separator: "&")) + p.hash
    }

    /// The advertising ID placeholders this version fills. The one list for filling an address, for finding a
    /// placeholder in it, and for telling the server which ones this version knows (slotsParam).
    static let adSlots = ["gaid", "idfa", "ad_id", "ad_id_32", "ad_id_upper", "ad_id_32_upper"]

    /// The value of "slots" in the settings and decide requests.
    static let slotsParam = adSlots.joined(separator: ",")

    /// What one placeholder of adSlots is filled with.
    private static func adValue(_ slot: String, _ raw: String, _ os: OSKind) -> String {
        switch slot {
        case "gaid": return os == .android ? raw : ""
        case "idfa": return os == .ios ? raw : ""
        case "ad_id": return raw
        case "ad_id_32": return raw.replacingOccurrences(of: "-", with: "")
        case "ad_id_upper": return raw.uppercased()
        case "ad_id_32_upper": return raw.uppercased().replacingOccurrences(of: "-", with: "")
        default: return ""
        }
    }

    private static func fillAd(_ text: String, _ raw: String, _ os: OSKind) -> String {
        var out = text
        for slot in adSlots { out = out.replacingOccurrences(of: "{" + slot + "}", with: adValue(slot, raw, os)) }
        return out
    }

    private static func hasAdSlot(_ value: String) -> Bool {
        adSlots.contains { value.contains("{" + $0 + "}") }
    }

    /// Removes every parameter whose value is an advertising ID placeholder that would be filled with nothing.
    private static func dropEmptyAdSlots(_ url: String, _ raw: String, _ os: OSKind) -> String {
        guard let p = parts(url) else { return url }
        var keep = [String]()
        var dropped = false
        for piece in p.query.components(separatedBy: "&") {
            let value: String
            if let eq = piece.firstIndex(of: "=") { value = String(piece[piece.index(after: eq)...]) } else { value = piece }
            if hasAdSlot(value) && fillAd(value, raw, os).isEmpty { dropped = true } else { keep.append(piece) }
        }
        if !dropped { return url }
        let rest = keep.filter { !$0.isEmpty }
        return p.base + (rest.isEmpty ? "" : "?" + rest.joined(separator: "&")) + p.hash
    }

    /// {user_id}  the app's own user ID, unchanged
    /// {idfa}     the advertising ID on iOS
    /// {gaid}     nothing on iOS
    /// {ad_id}    same value as {idfa} on iOS
    /// {ad_id_32}        the advertising ID without hyphens (32 characters, lower case)
    /// {ad_id_upper}     the advertising ID in upper case (36 characters, with hyphens)
    /// {ad_id_32_upper}  the advertising ID in upper case without hyphens (32 characters)
    /// {decision_id} normally filled by the server already; filled here only if it is still present
    ///
    /// No empty advertising ID is ever sent to an offerwall:
    ///  - without an advertising ID (not set, not valid, or ad tracking limited) the parameters the server listed for this
    ///    address (adIdParams) are removed;
    ///  - a parameter whose advertising ID placeholder would be filled with nothing is removed, with or without that list.
    static func fill(_ template: String, userId: String, ad: AdId.Parsed, decisionId: String?, adIdParams: [String] = [], os: OSKind = .ios) -> String {
        let raw = ad.status == .ok ? encode(ad.raw ?? "") : ""
        let noDecision = decisionId == nil || decisionId == ""
        var base = noDecision ? dropDecisionSlot(template) : template
        if raw.isEmpty { base = dropParams(base, adIdParams) }
        base = dropEmptyAdSlots(base, raw, os)
        return fillAd(base.replacingOccurrences(of: "{user_id}", with: encode(userId)), raw, os)
            .replacingOccurrences(of: "{decision_id}", with: encode(decisionId ?? ""))
    }
}
