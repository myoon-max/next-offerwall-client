import Foundation

struct WallConfig {
    let wall: String
    let type: String
    let openMode: String
    let urlTemplate: String?
    let externalRules: [ExternalRule]
    let blockSchemes: [String]
    let closeOnBackContains: [String]
    let screenClass: String?
    /// Names of the address parameters that only make sense with an advertising ID. Sent by the server; removed when there is no ID.
    let adIdParams: [String]

    /// Saved as text so the one web offerwall the server gave last can be opened later without the server.
    func toJson() -> String? {
        var rules = [[String: Any]]()
        for r in externalRules {
            rules.append(["host": r.host, "path_contains": r.pathContains.map { $0 as Any } ?? NSNull()])
        }
        let o: [String: Any] = [
            "wall": wall, "type": type, "open_mode": openMode,
            "url_template": urlTemplate.map { $0 as Any } ?? NSNull(),
            "external_rules": rules, "block_schemes": blockSchemes,
            "close_on_back_contains": closeOnBackContains,
            "screen_class": screenClass.map { $0 as Any } ?? NSNull(),
            "ad_id_params": adIdParams
        ]
        return Json.text(o)
    }

    var isOpenableWebPage: Bool { type == RemoteConfig.typeWebview && !(urlTemplate ?? "").isEmpty }

    /// One offerwall entry as the server sends it. nil when the name or the type is missing or unknown.
    static func parse(_ w: [String: JSONValue]?) -> WallConfig? {
        guard let w = w, let name = w.string("wall"), let type = w.string("type") else { return nil }
        if type != RemoteConfig.typeSdk && type != RemoteConfig.typeWebview { return nil }
        return WallConfig(
            wall: name, type: type,
            openMode: w.string("open_mode") == RemoteConfig.modeExternal ? RemoteConfig.modeExternal : RemoteConfig.modeInApp,
            urlTemplate: w.string("url_template"),
            externalRules: Json.rules(w.array("external_rules")),
            blockSchemes: Json.strings(w.array("block_schemes")),
            closeOnBackContains: Json.strings(w.array("close_on_back_contains")),
            screenClass: w.string("screen_class"),
            adIdParams: Json.strings(w.array("ad_id_params"))
        )
    }

    static func parse(text: String?) -> WallConfig? {
        guard let text = text, !text.isEmpty else { return nil }
        return parse(JSONValue.parseObject(text))
    }
}

/// Remote settings (GET /api/v1/config). Unknown fields are ignored; wrong values fall back to defaults.
struct RemoteConfig {
    let enabled: Bool
    let disabledReason: String?
    let decideTimeoutMs: Int64
    let defaultWall: String?
    let walls: [WallConfig]
    let eventsBatch: Int
    let eventsFlushSec: Int64
    let configTtlSec: Int64
    let openAckTimeoutMs: Int64
    /// The one web offerwall to open when there is no mediation and the app registered no default of its own.
    /// It is the server's "fallback_wall" and nothing else: the server alone picks it. nil when the answer has none;
    /// the device never picks one from the list.
    let fallbackWall: WallConfig?
    /// The request body of the events call stays at or under this many bytes ("events.max_bytes" of the settings).
    var eventsMaxBytes: Int64 = EventQueue.defaultMaxBytes

    func wall(_ name: String?) -> WallConfig? {
        guard let name = name else { return nil }
        for w in walls where w.wall == name { return w }
        return nil
    }

    static let typeSdk = "sdk"
    static let typeWebview = "webview"
    static let modeExternal = "external"
    static let modeInApp = "in_app"

    /// Used until the first answer from the server arrives and nothing was saved before.
    static let builtIn = RemoteConfig(
        enabled: true, disabledReason: nil, decideTimeoutMs: 1500, defaultWall: nil, walls: [],
        eventsBatch: 20, eventsFlushSec: 30, configTtlSec: 3600, openAckTimeoutMs: 3000, fallbackWall: nil
    )

    /// nil when the text is not a JSON object.
    static func parse(_ text: String) -> RemoteConfig? {
        guard let o = JSONValue.parseObject(text) else { return nil }
        var walls = [WallConfig]()
        for item in o.array("walls") ?? [] {
            if let w = WallConfig.parse(item.asObject) { walls.append(w) }
        }
        var fallback = WallConfig.parse(o.object("fallback_wall"))
        if let f = fallback, !f.isOpenableWebPage { fallback = nil }
        let ev = o.object("events")
        return RemoteConfig(
            enabled: o.bool("enabled", false),
            disabledReason: o.string("reason"),
            decideTimeoutMs: Json.clamp(o.long("decide_timeout_ms", 1500), 200, 5000),
            defaultWall: o.string("default_wall"),
            walls: walls,
            eventsBatch: Int(Json.clamp(ev?.long("batch", 20) ?? 20, 1, 100)),
            eventsFlushSec: Json.clamp(ev?.long("flush_sec", 30) ?? 30, 5, 3600),
            configTtlSec: Json.clamp(o.long("config_ttl_sec", 3600), 60, 86400),
            openAckTimeoutMs: Json.clamp(o.long("open_ack_timeout_ms", 3000), 500, 15000),
            fallbackWall: fallback,
            eventsMaxBytes: maxBytes(ev)
        )
    }

    /// "events.max_bytes" when it is a whole number of 1 or more; otherwise the built-in limit.
    private static func maxBytes(_ ev: [String: JSONValue]?) -> Int64 {
        if case .number(let d)? = ev?["max_bytes"], d >= 1, d <= 9.0e15, d == d.rounded(.down) { return Int64(d) }
        return EventQueue.defaultMaxBytes
    }
}

/// status < 0 means no HTTP answer at all (no network, time-out, connection closed).
struct HttpResult {
    let status: Int
    let body: String?
    let error: Error?

    init(status: Int, body: String?, error: Error? = nil) {
        self.status = status
        self.body = body
        self.error = error
    }
}

/// One answer of GET /api/v1/decide.
/// decisionId == nil means "no decision: open the default offerwall". Such an answer may still name the server's default
/// offerwall and, when that is a web one, carry its address, outside-browser rules and advertising ID parameter names.
struct Decision {
    let decisionId: String?
    let wall: String?
    let type: String?
    let urlTemplate: String?
    let reason: String?
    let keyRejected: Bool
    var externalRules: [ExternalRule] = []
    var hasExternalRules = false
    var adIdParams: [String] = []
    var hasAdIdParams = false

    /// The web offerwall named by an answer without a decision, or nil.
    func webDefault() -> WallConfig? {
        guard let name = wall, decisionId == nil, type == RemoteConfig.typeWebview, let url = urlTemplate, !url.isEmpty else { return nil }
        return WallConfig(
            wall: name, type: RemoteConfig.typeWebview, openMode: RemoteConfig.modeInApp, urlTemplate: url,
            externalRules: externalRules, blockSchemes: [], closeOnBackContains: [], screenClass: nil, adIdParams: adIdParams
        )
    }

    private static func none(_ reason: String, keyRejected: Bool = false) -> Decision {
        Decision(decisionId: nil, wall: nil, type: nil, urlTemplate: nil, reason: reason, keyRejected: keyRejected)
    }

    static func from(_ result: HttpResult) -> Decision {
        // Only the server's own "unknown app or key" answer. Any other 404 is a server that cannot be reached ("http_404").
        if ServerAnswer.keyRejected(result) { return none("unknown_app_or_key", keyRejected: true) }
        guard result.status == 200, let body = result.body else {
            return none(result.status < 0 ? "network" : "http_\(result.status)")
        }
        guard let o = JSONValue.parseObject(body) else { return none("bad_json") }
        let id = o.string("decision_id")
        let wall = o.string("wall")
        let rulesArray = o.array("external_rules")
        let adArray = o.array("ad_id_params")
        let noDecision = id == nil || wall == nil
        return Decision(
            decisionId: noDecision ? nil : id, wall: wall, type: o.string("type"), urlTemplate: o.string("url_template"),
            reason: noDecision ? (o.string("reason") ?? "no_decision") : o.string("reason"), keyRejected: false,
            externalRules: Json.rules(rulesArray), hasExternalRules: rulesArray != nil,
            adIdParams: Json.strings(adArray), hasAdIdParams: adArray != nil
        )
    }
}
