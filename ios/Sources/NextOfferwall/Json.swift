import Foundation

/// A JSON value read from the server. Kept apart from Foundation's number types so that
/// `true` and `1` are never mixed up, on every platform.
enum JSONValue: Decodable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? c.decode(Double.self) {
            self = .number(n)
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let a = try? c.decode([JSONValue].self) {
            self = .array(a)
        } else if let o = try? c.decode([String: JSONValue].self) {
            self = .object(o)
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "not a JSON value")
        }
    }

    /// The text as a JSON object. nil when the text is not a JSON object.
    static func parseObject(_ text: String) -> [String: JSONValue]? {
        guard let data = text.data(using: .utf8), let v = try? JSONDecoder().decode(JSONValue.self, from: data) else { return nil }
        if case .object(let o) = v { return o }
        return nil
    }

    var asObject: [String: JSONValue]? {
        if case .object(let o) = self { return o }
        return nil
    }
}

extension Dictionary where Key == String, Value == JSONValue {
    /// A non-empty string value, or nil when the key is absent, JSON null, empty or not a string.
    func string(_ key: String) -> String? {
        if case .string(let s)? = self[key], !s.isEmpty { return s }
        return nil
    }

    /// A whole number. A number written as text is read too; anything else gives the fallback.
    func long(_ key: String, _ fallback: Int64) -> Int64 {
        switch self[key] {
        case .number(let d)?: return Json.whole(d)
        case .string(let s)?:
            if let d = Double(s.trimmingCharacters(in: .whitespaces)) { return Json.whole(d) }
            return fallback
        default: return fallback
        }
    }

    func bool(_ key: String, _ fallback: Bool) -> Bool {
        switch self[key] {
        case .bool(let b)?: return b
        case .string(let s)?:
            let t = s.lowercased()
            if t == "true" { return true }
            if t == "false" { return false }
            return fallback
        default: return fallback
        }
    }

    func object(_ key: String) -> [String: JSONValue]? {
        if case .object(let o)? = self[key] { return o }
        return nil
    }

    /// nil when the key is absent or not a list. An empty list is not nil.
    func array(_ key: String) -> [JSONValue]? {
        if case .array(let a)? = self[key] { return a }
        return nil
    }
}

enum Json {
    static func whole(_ d: Double) -> Int64 {
        if d.isNaN { return 0 }
        if d >= 9.2e18 { return Int64.max }
        if d <= -9.2e18 { return Int64.min }
        return Int64(d)
    }

    static func clamp(_ v: Int64, _ lo: Int64, _ hi: Int64) -> Int64 { v < lo ? lo : (v > hi ? hi : v) }

    static func rules(_ a: [JSONValue]?) -> [ExternalRule] {
        guard let a = a else { return [] }
        var out = [ExternalRule]()
        for item in a {
            guard let r = item.asObject, let host = r.string("host") else { continue }
            out.append(ExternalRule(host: host, pathContains: r.string("path_contains")))
        }
        return out
    }

    static func strings(_ a: [JSONValue]?) -> [String] {
        guard let a = a else { return [] }
        var out = [String]()
        for item in a {
            if case .string(let s) = item, !s.isEmpty { out.append(s) }
        }
        return out
    }

    /// JSON text of a dictionary made of String, Int, Int64, Bool, NSNull, arrays and dictionaries. nil when it cannot be written.
    static func text(_ object: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(object), let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
