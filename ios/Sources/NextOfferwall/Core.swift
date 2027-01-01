import Foundation
import Dispatch

/// The app's own open call failed. Carries the original error.
struct OpenerFailure: Error {
    let original: Error
}

/// What the web page screen needs to show one offerwall page.
struct WebScreenRequest {
    let url: String
    let wall: String
    let decisionId: String?
    let isDefault: Bool
    let externalRules: [ExternalRule]
    let blockSchemes: [String]
    let closeOnBack: [String]
}

/// The parts of the flow that need the screen. The decision flow itself has no screen classes,
/// so the same flow is tested on any machine.
protocol CorePlatform: AnyObject {
    /// True when this screen is the one the user sees right now (the app is in front and nothing covers the screen).
    func isOnScreen(_ host: AnyObject) -> Bool
    /// Name of what is in front, for log lines only.
    func frontName() -> String
    func openWebScreen(from host: AnyObject, request: WebScreenRequest) throws
    /// Opens an address in the default browser (open_mode = external).
    func openInBrowser(_ url: String) throws
}

typealias WallOpener = (AnyObject) throws -> Void
typealias WallTagger = (String) throws -> Void
/// An open call that lives in Unity, Flutter or React Native code: it gets the request and answers it later.
typealias LayerWallOpener = (AnyObject, LayerOpenTicket) throws -> Void

/// What the core hands to an open call that answers later.
struct LayerOpenTicket {
    let id: Int64
    let wall: String
    /// Empty when the offerwall opens without a decision.
    let decisionId: String
    /// The number the package gave for this offerwall's tag call, or 0 when the app set none.
    let tagToken: Int64
}

/// Decision flow. Rule number one: the offerwall button must never be blocked.
/// Whatever goes wrong (settings off, time-out, no network, bad answer, unknown wall), the default offerwall opens.
final class Core {
    static let version = "1.0.2"
    static let defaultBaseUrl = "https://nextofferwall.com"

    private static let configTimeoutMs = 10_000
    private static let configRetryMs: Int64 = 60_000
    private static let rejectedRetryMs: Int64 = 3_600_000
    private static let eventsTimeoutMs = 15_000
    private static let afterWebviewWindowMs: Int64 = 5_000
    private static let adParam = "gaid_hash"
    private static let adLimitedParam = "ad_limited"

    private struct State {
        var started = false
        var appId: String?
        var appKey: String?
        var baseUrl = Core.defaultBaseUrl
        var userId: String?
        var advertisingId: String?
        var config: RemoteConfig?
        /// The one web offerwall the server gave most recently (settings answer, or a decide answer without a decision).
        /// Saved on the device; opened when there is no mediation and the app registered no default offerwall of its own.
        var savedFallback: WallConfig?
        /// On the clock of sinceBootMs. Not saved: a new app start asks at once.
        var nextConfigFetchAt = Int64.min
        var configFetching = false
        var keyRejected = false
        var events: EventQueue?
        var localDefault: String?
        var sdkWalls = [String: WallOpener]()
        /// Offerwalls whose open call lives in Unity, Flutter or React Native code. A name is in this map or in sdkWalls, never both.
        var layerWalls = [String: LayerWallOpener]()
        var layerCancel: ((Int64, String) -> Void)?
        var layerTags = [String: Int64]()
        var taggers = [String: WallTagger]()
        var configFetchCount = 0
    }

    private final class Pending {
        weak var host: AnyObject?
        let config: RemoteConfig
        let userId: String
        let ad: AdId.Parsed
        let startedAt: Int64
        /// The offerwall this button opened before the integration (show's defaultWall), cleaned; nil when not given.
        /// It stays with the tap until the tap is over.
        let tapDefault: String?
        /// The app ID and app key the question was asked with.
        let appId: String?
        let appKey: String?
        var timeout: DispatchWorkItem?

        init(host: AnyObject, config: RemoteConfig, userId: String, ad: AdId.Parsed, startedAt: Int64, tapDefault: String?,
             appId: String?, appKey: String?) {
            self.host = host
            self.config = config
            self.userId = userId
            self.ad = ad
            self.startedAt = startedAt
            self.tapDefault = tapDefault
            self.appId = appId
            self.appKey = appKey
        }
    }

    private final class AfterWebview {
        weak var host: AnyObject?
        let failedWall: String
        let at: Int64
        let tapDefault: String?
        /// The user ID at the tap of the web page screen.
        let userId: String?

        init(host: AnyObject, failedWall: String, at: Int64, tapDefault: String?, userId: String?) {
            self.host = host
            self.failedWall = failedWall
            self.at = at
            self.tapDefault = tapDefault
            self.userId = userId
        }
    }

    private final class AwaitingAck {
        let id: Int64
        weak var host: AnyObject?
        let config: RemoteConfig
        let wall: String
        let decisionId: String?
        let isDefault: Bool
        let answer: Decision?
        let tapDefault: String?
        /// The user ID when the open call was asked for: the tap's user.
        let userId: String?
        var timeout: DispatchWorkItem?

        init(id: Int64, host: AnyObject, config: RemoteConfig, wall: String, decisionId: String?, isDefault: Bool, answer: Decision?, tapDefault: String?,
             userId: String?) {
            self.id = id
            self.host = host
            self.config = config
            self.wall = wall
            self.decisionId = decisionId
            self.isDefault = isDefault
            self.answer = answer
            self.tapDefault = tapDefault
            self.userId = userId
        }
    }

    private enum DefaultWall {
        case sdk(String, WallOpener)
        case layer(String, LayerWallOpener)
        case web(WallConfig)
    }

    private let platform: CorePlatform
    private let transport: Transport
    private let store: KeyValueStore
    private let main: DispatchQueue
    private let ioQueue = DispatchQueue(label: "io.nextwavelab.nextofferwall.io", attributes: .concurrent)
    private let backgroundQueue = DispatchQueue(label: "io.nextwavelab.nextofferwall.bg")
    private static let mainKey = DispatchSpecificKey<Bool>()

    private let lock = NSLock()
    private var state = State()

    // Flow queue ("main") only.
    private var pending: Pending?
    private var afterWebview: AfterWebview?
    private weak var webviewHost: AnyObject?
    /// The tap's own default offerwall of the web page screen that is open (see Pending.tapDefault).
    private var webviewTapDefault: String?
    /// The user ID at the tap of the web page screen that is open.
    private var webviewUserId: String?
    /// True once an open call (the developer's own, or our web page screen) was made for the current tap.
    private var openAttempted = false
    /// An open call in Unity, Flutter or React Native code was asked for and has not answered yet.
    private var awaitingAck: AwaitingAck?
    private var ackSeq: Int64 = 0
    /// Requests whose wait ended without an answer (request ID and offerwall name), kept to recognise an answer that comes late.
    private var endedAcks = [(id: Int64, wall: String)]()

    // Tests only.
    private var traceLines = [String]()
    private var traceOn = false

    init(platform: CorePlatform, transport: Transport, store: KeyValueStore, main: DispatchQueue = .main) {
        self.platform = platform
        self.transport = transport
        self.store = store
        self.main = main
        main.setSpecific(key: Core.mainKey, value: true)
    }

    private func read<T>(_ body: (State) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(state)
    }

    private func write(_ body: (inout State) -> Void) {
        lock.lock()
        body(&state)
        lock.unlock()
    }

    private var onMain: Bool {
        if DispatchQueue.getSpecific(key: Core.mainKey) == true { return true }
        return main === DispatchQueue.main && Thread.isMainThread
    }

    private func runOnMain(_ block: @escaping () -> Void) {
        if onMain { block() } else { main.async(execute: block) }
    }

    /// The time since the device started, sleep included, in milliseconds. It never jumps: the clock the user can set
    /// is not used for "when are the settings asked for again", so setting the device time forward and back again
    /// cannot keep the settings from being asked for. (DispatchTime, used by uptimeMs, stands still while the device sleeps.)
    static func sinceBootMs() -> Int64 {
        var t = timespec()
        _ = clock_gettime(CLOCK_MONOTONIC, &t)
        return Int64(t.tv_sec) * 1000 + Int64(t.tv_nsec) / 1_000_000
    }

    /// Tests put their own clock here.
    var bootClock: () -> Int64 = Core.sinceBootMs

    private func uptimeMs() -> Int64 { Int64(DispatchTime.now().uptimeNanoseconds / 1_000_000) }

    // ------------------------------------------------------------------ setup

    func configure(appId id: String, appKey key: String, baseUrl: String?, debugLogging: Bool?) {
        let newId = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let newKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if newId.isEmpty || newKey.isEmpty {
            Log.e("configure: appId and appKey are required. Copy both from the portal.")
            return
        }
        if let debugLogging = debugLogging { Log.verbose = debugLogging }
        var same = false
        var address: BaseUrl.Resolved?
        write { s in
            if s.started && s.appId == newId && s.appKey == newKey {
                same = true
                return
            }
            if let b = baseUrl {
                let resolved = BaseUrl.resolve(b, builtIn: Core.defaultBaseUrl)
                s.baseUrl = resolved.url
                address = resolved
            }
            s.appId = newId
            s.appKey = newKey
            s.keyRejected = false
            s.configFetching = false
            s.nextConfigFetchAt = Int64.min
            s.config = store.get("config:" + newId).flatMap { RemoteConfig.parse($0) }
            let saved = WallConfig.parse(text: store.get("fallback_wall:" + newId))
            s.savedFallback = (saved?.isOpenableWebPage ?? false) ? saved : nil
            let base = s.baseUrl
            s.events = EventQueue(
                store: store, storeKey: "events:" + newId, queue: backgroundQueue,
                schedule: { [weak self] delayMs, task in
                    self?.main.asyncAfter(deadline: .now() + .milliseconds(Int(delayMs)), execute: task)
                },
                send: { [weak self] json in
                    guard let self = self else { return HttpResult(status: -1, body: nil) }
                    return self.transport.postJson(base + "/api/v1/events", json: json, timeoutMs: Core.eventsTimeoutMs)
                },
                identity: { [weak self] in
                    guard let self = self else { return nil }
                    return self.read { st -> (app: String, key: String)? in
                        // Events recorded for one app are never sent with another app's key.
                        // A key the settings call was refused for is still used here: the events endpoint knows the key
                        // an app had before a key change and keeps what is sent with it.
                        if st.appId == newId, let k = st.appKey, k == newKey { return (app: newId, key: k) }
                        return nil
                    }
                },
                settings: { [weak self] in
                    let c = self?.read { $0.config } ?? RemoteConfig.builtIn
                    return (batch: c.eventsBatch, flushSec: c.eventsFlushSec, maxBytes: c.eventsMaxBytes)
                }
            )
            OtherAppEvents.remember(store, appId: newId, appKey: newKey)
            s.started = true
        }
        if let address = address {
            if address.refused {
                Log.e("configure: baseUrl must start with https:// or http://. It is ignored.")
            } else if address.custom {
                Log.w("using a custom baseUrl (\(address.url)). Remove it from release builds.")
            }
        }
        if !same {
            // Events recorded under an app ID the app no longer uses: sent once per app start, with their own app ID and key.
            let base = read { $0.baseUrl }
            ioQueue.async { [weak self] in
                guard let self = self else { return }
                OtherAppEvents.sendOnce(
                    self.store, current: newId,
                    send: { json in self.transport.postJson(base + "/api/v1/events", json: json, timeoutMs: Core.eventsTimeoutMs) },
                    settings: {
                        let c = self.read { $0.config } ?? RemoteConfig.builtIn
                        return (batch: c.eventsBatch, flushSec: c.eventsFlushSec, maxBytes: c.eventsMaxBytes)
                    }
                )
            }
            fetchConfig()
        }
    }

    func setUserId(_ value: String?) {
        write { $0.userId = value }
        if InputRules.userIdTooLong(value) { Log.w(InputRules.userIdAdvice) }
    }

    func setAdvertisingId(_ value: String?) {
        write { $0.advertisingId = value }
    }

    private static func isWallName(_ name: String) -> Bool {
        let u = Array(name.utf8)
        if u.count < 2 || u.count > 32 { return false }
        for c in u {
            let ok = (c >= UInt8(ascii: "a") && c <= UInt8(ascii: "z")) || (c >= UInt8(ascii: "0") && c <= UInt8(ascii: "9"))
                || c == UInt8(ascii: "_") || c == UInt8(ascii: "-")
            if !ok { return false }
        }
        return true
    }

    func registerSdkWall(_ wall: String, isDefault: Bool, opener: @escaping WallOpener) {
        let name = wall.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if name.isEmpty {
            Log.e("registerSdkWall: the offerwall name is empty")
            return
        }
        if !Core.isWallName(name) {
            Log.w("registerSdkWall: \"\(wall)\" should be 2-32 characters of a-z, 0-9, _ or - to match the name set on the server")
        }
        write { s in
            s.sdkWalls[name] = opener
            s.layerWalls[name] = nil
            if isDefault { s.localDefault = name }
        }
    }

    /// The same as registerSdkWall, for an open call that runs in another language and reports back later.
    func registerLayerSdkWall(_ wall: String, isDefault: Bool, opener: @escaping LayerWallOpener) {
        let name = wall.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if name.isEmpty {
            Log.e("registerSdkWall: the offerwall name is empty")
            return
        }
        if !Core.isWallName(name) {
            Log.w("registerSdkWall: \"\(wall)\" should be 2-32 characters of a-z, 0-9, _ or - to match the name set on the server")
        }
        write { s in
            s.layerWalls[name] = opener
            s.sdkWalls[name] = nil
            if isDefault { s.localDefault = name }
        }
    }

    func setLayerTag(_ wall: String, token: Int64) {
        let name = wall.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        write { $0.layerTags[name] = token }
    }

    func setLayerCancelHandler(_ handler: ((Int64, String) -> Void)?) {
        write { $0.layerCancel = handler }
    }

    func setTag(_ wall: String, tagger: @escaping WallTagger) {
        let name = wall.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        write { $0.taggers[name] = tagger }
    }

    private func fetchConfig() {
        var go = false
        var id = "", key = "", base = ""
        let now = bootClock()
        write { s in
            guard let i = s.appId, let k = s.appKey, !s.configFetching else { return }
            s.configFetching = true
            s.nextConfigFetchAt = now + Core.configRetryMs
            go = true
            id = i
            key = k
            base = s.baseUrl
        }
        if !go { return }
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let url = base + "/api/v1/config?app=" + UrlTemplate.encode(id) + "&key=" + UrlTemplate.encode(key)
                + "&os=ios&sdk_ver=" + UrlTemplate.encode(Core.version) + "&slots=" + UrlTemplate.slotsParam
            let r = self.transport.get(url, timeoutMs: Core.configTimeoutMs)
            var lines = [(String, String)]()
            var flush: EventQueue?
            var resume: EventQueue?
            self.write { s in
                // An answer for an app ID or key that was replaced in the meantime is dropped.
                guard s.appId == id, s.appKey == key else { return }
                let at = self.bootClock()
                // Next settings call: after the time the server asked for, or after a short pause when it could not be reached.
                s.nextConfigFetchAt = at + Core.configRetryMs
                if ServerAnswer.keyRejected(r) {
                    s.keyRejected = true
                    s.nextConfigFetchAt = at + Core.rejectedRetryMs
                    lines.append(("e", "check the app ID and app key: copy both from the portal. Until they match, the button opens your default offerwall."))
                } else if r.status == 200, let body = r.body {
                    if let parsed = RemoteConfig.parse(body) {
                        s.config = parsed
                        s.nextConfigFetchAt = at + parsed.configTtlSec * 1000
                        // The key was refused and is accepted again: events that could not be sent meanwhile may go now.
                        if s.keyRejected { resume = s.events }
                        s.keyRejected = false
                        self.store.put("config:" + id, body)
                        // The newest answer decides: an app that no longer has a web offerwall must not keep opening an old one.
                        self.saveFallbackLocked(&s, id, parsed.fallbackWall)
                        lines.append(("d", "settings loaded: enabled=\(parsed.enabled), walls=\(parsed.walls.count)"))
                        // Also when the answer turns the settings off: events recorded before that are still sent. No new ones are recorded.
                        flush = s.events
                    } else {
                        lines.append(("d", "settings: using the saved copy (unreadable answer)"))
                    }
                } else {
                    lines.append(("d", "settings: using the saved copy (status \(r.status))"))
                }
                s.configFetching = false
                s.configFetchCount += 1
            }
            ServerAnswer.logRedirect(r)
            for (level, text) in lines {
                if level == "e" { Log.e(text) } else if level == "w" { Log.w(text) } else { Log.d(text) }
            }
            resume?.resumeSending()
            flush?.flush()
        }
    }

    private func saveFallbackLocked(_ s: inout State, _ id: String, _ wall: WallConfig?) {
        s.savedFallback = wall
        if let wall = wall, let text = wall.toJson() { store.put("fallback_wall:" + id, text) } else { store.remove("fallback_wall:" + id) }
    }

    private func saveFallback(_ id: String, _ wall: WallConfig?) {
        write { s in self.saveFallbackLocked(&s, id, wall) }
    }

    private func refreshConfigIfOld() {
        let now = bootClock()
        let due = read { $0.started && now >= $0.nextConfigFetchAt }
        if due { fetchConfig() }
    }

    // ------------------------------------------------------------------ show

    /// Throws only when the app's own open call fails while it is called directly inside this call
    /// (no server answer was needed). The error is the app's own, unchanged.
    func show(from host: AnyObject, placement: String?, defaultWall: String? = nil) throws {
        if !onMain {
            main.async { [weak self] in
                do { try self?.show(from: host, placement: placement, defaultWall: defaultWall) } catch { Log.e("the open call your app registered threw an error", error) }
            }
            return
        }
        if pending != nil {
            Log.d("show: a decision is already on its way; this tap is ignored")
            return
        }
        if awaitingAck != nil {
            Log.d("show: the app's own code is opening an offerwall right now; this tap is ignored")
            return
        }
        let s = read { $0 }
        let cfg = s.config ?? RemoteConfig.builtIn
        let tapDefault = Core.tapDefaultName(defaultWall)
        openAttempted = false
        do {
            if !s.started {
                Log.w("show: call configure once before show. Opening your default offerwall.")
                try openDefault(host, cfg, nil, tapDefault)
                return
            }
            if !cfg.enabled {
                refreshConfigIfOld()
                try openDefault(host, cfg, nil, tapDefault)
                return
            }
            refreshConfigIfOld()
            let place = (placement ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !InputRules.placementOk(place) { Log.w(InputRules.placementAdvice(place)) }
            if let own = tapDefault {
                event(nil, "tap", nil, ["placement": place, "placement_default": own])
            } else {
                event(nil, "tap", nil, ["placement": place])
            }
            if s.keyRejected {
                // The server refused the app ID or app key: no decision is asked for. The open is still recorded.
                try fallback(host, cfg, "key_rejected", nil, nil, nil, tapDefault)
                return
            }
            guard let uid = s.userId, !InputRules.noUserId(uid) else {
                // An offerwall the app opens itself uses the app's own user ID and opens as before.
                // A web offerwall is not opened without a user ID (openDefault says so in the log).
                var opensWeb = false
                if case .web(_)? = resolveDefault(cfg, nil, tapDefault) { opensWeb = true }
                if !opensWeb { Log.e("show: call setUserId before show. Opening your default offerwall.") }
                try fallback(host, cfg, "user_id_missing", nil, nil, nil, tapDefault)
                return
            }
            let ad = AdId.parse(s.advertisingId)
            if ad.status == .missing || ad.status == .invalid {
                let missing = ad.status == .missing
                Log.e(missing
                    ? "show: call setAdvertisingId before show. Opening your default offerwall."
                    : "show: pass the advertising ID as the system gives it (xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx). Opening your default offerwall.")
                try fallback(host, cfg, missing ? "ad_id_required" : "ad_id_invalid", nil, nil, nil, tapDefault)
                return
            }
            let url = decideUrl(s, place, uid, ad, tapDefault)
            let p = Pending(host: host, config: cfg, userId: uid, ad: ad, startedAt: uptimeMs(), tapDefault: tapDefault,
                            appId: s.appId, appKey: s.appKey)
            let timeout = DispatchWorkItem { [weak self, weak p] in
                if let self = self, let p = p { self.onDecideTimeout(p) }
            }
            p.timeout = timeout
            pending = p
            Log.d("decide: asking the server (waits up to \(cfg.decideTimeoutMs) ms)")
            main.asyncAfter(deadline: .now() + .milliseconds(Int(cfg.decideTimeoutMs)), execute: timeout)
            let socketTimeout = Int(cfg.decideTimeoutMs)
            ioQueue.async { [weak self] in
                guard let self = self else { return }
                let r = self.transport.get(url, timeoutMs: socketTimeout)
                self.main.async { self.onDecideResult(p, r) }
            }
        } catch let f as OpenerFailure {
            throw f.original
        } catch {
            Log.d("show: unexpected error (\(error))")
            clearPending()
            if !openAttempted { try openDefaultRethrowing(host, cfg, tapDefault) }
        }
    }

    /// show's defaultWall as it is used: trimmed, lower case. nil when it was not given or is not an offerwall name
    /// (the server's rule: 2-32 characters of a-z, 0-9, _ or -); the tap then runs exactly as without it.
    static func tapDefaultName(_ value: String?) -> String? {
        let name = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if name.isEmpty { return nil }
        let allowed = "abcdefghijklmnopqrstuvwxyz0123456789_-"
        let count = name.unicodeScalars.count
        if count < 2 || count > 32 || !name.unicodeScalars.allSatisfy({ allowed.unicodeScalars.contains($0) }) {
            Log.w("show: defaultWall \"\(value ?? "")\" is not an offerwall name (2-32 characters of a-z, 0-9, _ or -); it is ignored")
            return nil
        }
        return name
    }

    private func decideUrl(_ s: State, _ placement: String, _ uid: String, _ ad: AdId.Parsed, _ tapDefault: String?) -> String {
        var u = s.baseUrl + "/api/v1/decide?app=" + UrlTemplate.encode(s.appId ?? "") + "&key=" + UrlTemplate.encode(s.appKey ?? "")
        if !placement.isEmpty { u += "&placement=" + UrlTemplate.encode(placement) }
        // The offerwall this button opened before the integration. The server answers with it when it does not decide.
        if let own = tapDefault { u += "&placement_default=" + UrlTemplate.encode(own) }
        u += "&user_id=" + UrlTemplate.encode(uid) + "&os=ios&sdk_ver=" + UrlTemplate.encode(Core.version)
        if ad.status == .ok, let hash = ad.hash { u += "&" + Core.adParam + "=" + hash } else { u += "&" + Core.adLimitedParam + "=1" }
        // Always sent, also when empty: the server then never picks an offerwall this app cannot open.
        u += "&sdk_walls=" + (Array(s.sdkWalls.keys) + Array(s.layerWalls.keys)).sorted().map { UrlTemplate.encode($0) }.joined(separator: ",")
        // Last: the advertising ID placeholders this version can fill (UrlTemplate.adSlots).
        return u + "&slots=" + UrlTemplate.slotsParam
    }

    private func clearPending() {
        guard let p = pending else { return }
        pending = nil
        p.timeout?.cancel()
    }

    private func onDecideTimeout(_ p: Pending) {
        if pending !== p { return }
        pending = nil
        guard let host = p.host, platform.isOnScreen(host) else {
            Log.d("decide: time-out while the screen that asked is not in front; nothing opens (in front: \(platform.frontName()))")
            return
        }
        if !InputRules.sameUser(p.userId, read({ $0.userId })) {
            Log.d("decide: " + InputRules.userChanged)
            return
        }
        guarded(host, p.config, p.tapDefault) { try self.fallback(host, p.config, "timeout", nil, nil, nil, p.tapDefault) }
    }

    /// The answer arrived after the wait for it was over (time-out, or a newer tap). Nothing opens and no decision is
    /// used. An answer without a decision that names the server's default web offerwall is kept for the next tap, so
    /// that a device on a slow network has something to open. Only for the app ID and app key in use now.
    private func keepLateDefault(_ p: Pending, _ r: HttpResult) {
        let d = Decision.from(r)
        if d.keyRejected || d.decisionId != nil { return }
        guard let web = d.webDefault(), let askedId = p.appId, let askedKey = p.appKey else { return }
        var kept = false
        write { s in
            guard s.appId == askedId, s.appKey == askedKey else { return }
            self.saveFallbackLocked(&s, askedId, web)
            kept = true
        }
        if kept { Log.d("decide: the answer arrived after the wait was over; nothing opens. Its web offerwall is kept for the next tap.") }
    }

    private func onDecideResult(_ p: Pending, _ r: HttpResult) {
        if pending !== p {
            keepLateDefault(p, r)
            return
        }
        clearPending()
        guard let host = p.host, platform.isOnScreen(host) else {
            Log.d("decide: the answer arrived while the screen that asked is not in front; nothing opens (in front: \(platform.frontName()))")
            return
        }
        // The user logged out or another user logged in after the tap: an offerwall opened now would pay the wrong user.
        if !InputRules.sameUser(p.userId, read({ $0.userId })) {
            Log.d("decide: " + InputRules.userChanged)
            return
        }
        guarded(host, p.config, p.tapDefault) {
            ServerAnswer.logRedirect(r)
            let d = Decision.from(r)
            if d.keyRejected {
                self.write { $0.keyRejected = true }
                Log.e("check the app ID and app key: copy both from the portal. Until they match, the button opens your default offerwall.")
                try self.fallback(host, p.config, "key_rejected", nil, nil, nil, p.tapDefault)
                return
            }
            guard let id = d.decisionId, let wall = d.wall else {
                // No decision. The answer may name the server's default web offerwall; keep it for later, too.
                if let web = d.webDefault(), let appId = self.read({ $0.appId }) { self.saveFallback(appId, web) }
                try self.fallback(host, p.config, d.reason ?? "no_decision", nil, nil, d, p.tapDefault)
                return
            }
            self.event(id, "decided", wall, ["type": d.type, "reason": d.reason, "ms": Int(self.uptimeMs() - p.startedAt)])
            if d.type == RemoteConfig.typeSdk {
                if let opener = self.read({ $0.sdkWalls[wall] }) {
                    try self.openSdk(host, p.config, wall, id, opener, false, p.tapDefault)
                } else if let opener = self.read({ $0.layerWalls[wall] }) {
                    self.openLayer(host, p.config, wall, id, opener, false, nil, p.tapDefault)
                } else {
                    Log.w("show: add registerSdkWall(\"\(wall)\") so that \"\(wall)\" can open. Opening your default offerwall.")
                    try self.fallback(host, p.config, "not_registered", id, wall, nil, p.tapDefault)
                }
            } else if d.type == RemoteConfig.typeWebview {
                if let template = d.urlTemplate, !template.isEmpty {
                    try self.openWebview(host, p.config, wall, id, template, self.decidedWebSettings(p.config, wall, d), p.userId, p.ad, false, p.tapDefault)
                } else {
                    try self.fallback(host, p.config, "no_url", id, wall, nil, p.tapDefault)
                }
            } else {
                try self.fallback(host, p.config, "unknown_type", id, wall, nil, p.tapDefault)
            }
        }
    }

    /// Runs a step that happens after the server was asked (answer, time-out, a web page that failed to load).
    /// Our own errors end in the default offerwall. If the app's own open call fails here, nothing is thrown:
    /// the button code that called show is no longer on the call stack. The failure is logged and reported
    /// with an open_failed event (sent where the open call failed).
    private func guarded(_ host: AnyObject, _ cfg: RemoteConfig, _ tapDefault: String?, _ block: () throws -> Void) {
        openAttempted = false
        do {
            try block()
        } catch let f as OpenerFailure {
            Log.e("the open call your app registered threw an error", f.original)
        } catch {
            Log.d("unexpected error; opening the default offerwall (\(error))")
            if !openAttempted {
                do {
                    try openDefault(host, cfg, nil, tapDefault)
                } catch let f as OpenerFailure {
                    Log.e("the open call your app registered threw an error", f.original)
                } catch {
                    Log.e("the default offerwall could not be opened", error)
                }
            }
        }
    }

    private func openDefaultRethrowing(_ host: AnyObject, _ cfg: RemoteConfig, _ tapDefault: String?) throws {
        do {
            try openDefault(host, cfg, nil, tapDefault)
        } catch let f as OpenerFailure {
            throw f.original
        } catch {
            Log.e("the default offerwall could not be opened", error)
        }
    }

    // ------------------------------------------------------------------ opening

    private func fallback(_ host: AnyObject, _ cfg: RemoteConfig, _ reason: String, _ decisionId: String?, _ wall: String?, _ answer: Decision?,
                          _ tapDefault: String?) throws {
        // The button named its own default offerwall and it cannot be opened here: the record says which name was passed over.
        if let own = tapDefault, tapDefaultWall(own, answer) == nil {
            event(decisionId, "fallback", wall, ["reason": reason, "placement_default_skipped": own])
        } else {
            event(decisionId, "fallback", wall, ["reason": reason])
        }
        Log.d("fallback (\(reason)): opening the default offerwall")
        try openDefault(host, cfg, answer, tapDefault)
    }

    /// The tap's own default offerwall (show's defaultWall), when this device can open it:
    /// an offerwall the app registered an open call for, or a web offerwall whose address the server gave this device
    /// (in this decide answer, or the saved one) under the same name. No address is ever built here. nil otherwise.
    private func tapDefaultWall(_ tapDefault: String?, _ answer: Decision?) -> DefaultWall? {
        guard let name = tapDefault else { return nil }
        let s = read { $0 }
        if let opener = s.sdkWalls[name] { return .sdk(name, opener) }
        if let opener = s.layerWalls[name] { return .layer(name, opener) }
        for web in [answer?.webDefault(), s.savedFallback] {
            if let web = web, web.wall == name, web.isOpenableWebPage { return .web(web) }
        }
        return nil
    }

    /// What opens when there is no decision. One order everywhere:
    ///  0. the offerwall this button opened before the integration (show's defaultWall), when this device can open it;
    ///  1. the default offerwall the app registered in its code (isDefault: true);
    ///     if the app marked none, the offerwall the server names as default, when the app registered an open call for it;
    ///  2. a web offerwall given by the server: the one in this decide answer if it has one, otherwise the saved one;
    ///  3. nothing (logged and reported; never an error for the app).
    /// Without defaultWall the order is 1, 2, 3, exactly as before.
    private func resolveDefault(_ cfg: RemoteConfig, _ answer: Decision?, _ tapDefault: String?) -> DefaultWall? {
        if let own = tapDefaultWall(tapDefault, answer) { return own }
        let s = read { $0 }
        if let local = s.localDefault {
            if let opener = s.sdkWalls[local] { return .sdk(local, opener) }
            if let opener = s.layerWalls[local] { return .layer(local, opener) }
        }
        for name in [answer?.wall, cfg.defaultWall] {
            if let name = name {
                if let opener = s.sdkWalls[name] { return .sdk(name, opener) }
                if let opener = s.layerWalls[name] { return .layer(name, opener) }
            }
        }
        if let web = answer?.webDefault() ?? s.savedFallback, web.isOpenableWebPage { return .web(web) }
        return nil
    }

    /// Settings for a decided web offerwall: outside-browser rules and advertising ID parameter names from the answer
    /// when it carries them (each on its own), the rest from the settings.
    private func decidedWebSettings(_ cfg: RemoteConfig, _ wall: String, _ d: Decision) -> WallConfig? {
        let known = cfg.wall(wall)
        if !d.hasExternalRules && !d.hasAdIdParams { return known }
        return WallConfig(
            wall: wall, type: RemoteConfig.typeWebview, openMode: known?.openMode ?? RemoteConfig.modeInApp, urlTemplate: d.urlTemplate,
            externalRules: d.hasExternalRules ? d.externalRules : (known?.externalRules ?? []),
            blockSchemes: known?.blockSchemes ?? [], closeOnBackContains: known?.closeOnBackContains ?? [], screenClass: known?.screenClass,
            adIdParams: d.hasAdIdParams ? d.adIdParams : (known?.adIdParams ?? [])
        )
    }

    private func openDefault(_ host: AnyObject, _ cfg: RemoteConfig, _ answer: Decision?, _ tapDefault: String?) throws {
        if let own = tapDefault, tapDefaultWall(own, answer) == nil {
            Log.w("show: \"\(own)\" has no open call and no web view address on this device yet. Add registerSdkWall(\"\(own)\"), or turn on \"\(own)\" as a web view offerwall in the portal. Opening your default offerwall.")
        }
        guard let def = resolveDefault(cfg, answer, tapDefault) else {
            Log.e("No default offerwall to open. Register the offerwall your button opens today: registerSdkWall(name, isDefault: true) { ... }")
            event(nil, "open_failed", nil, ["reason": "no_default_wall"])
            return
        }
        switch def {
        case .sdk(let wall, let opener):
            try openSdk(host, cfg, wall, nil, opener, true, tapDefault)
        case .layer(let wall, let opener):
            openLayer(host, cfg, wall, nil, opener, true, answer, tapDefault)
        case .web(let w):
            let s = read { $0 }
            // The page address carries the user ID. Without one, the reward of a finished offer has no user to go to.
            guard let uid = s.userId, !InputRules.noUserId(uid) else {
                Log.e(InputRules.noUserIdWeb)
                return
            }
            try openWebview(host, cfg, w.wall, nil, w.urlTemplate ?? "", w, uid, AdId.parse(s.advertisingId), true, tapDefault)
        }
    }

    private func openSdk(_ host: AnyObject, _ cfg: RemoteConfig, _ wall: String, _ decisionId: String?, _ opener: WallOpener, _ isDefault: Bool,
                         _ tapDefault: String?) throws {
        if let tagger = read({ $0.taggers[wall] }) {
            do { try tagger(decisionId ?? "") } catch { Log.w("setTag for \"\(wall)\" failed: \(error)") }
        }
        let called: [String: Any?] = ["type": RemoteConfig.typeSdk, "default": isDefault ? true : nil]
        event(decisionId, "open_called", wall, called)
        do {
            openAttempted = true
            try opener(host)
        } catch {
            openAttempted = false
            event(decisionId, "open_failed", wall, ["error": String(describing: type(of: error))])
            if isDefault { throw OpenerFailure(original: error) }
            if case .sdk(let name, _)? = resolveDefault(cfg, nil, tapDefault), name == wall { throw OpenerFailure(original: error) }
            Log.w("the open call of \"\(wall)\" threw an error (\(error)). Opening your default offerwall.")
            try fallback(host, cfg, "open_failed", decisionId, wall, nil, tapDefault)
        }
    }

    // ------------------------------------------------------------------ open calls that answer later (Unity, Flutter, React Native)

    /// Asks the app's code in another language to open the offerwall and waits up to open_ack_timeout_ms for its answer.
    /// "opened" in time: open_called, done. "failed", or no answer in time: the default offerwall, once.
    private func openLayer(_ host: AnyObject, _ cfg: RemoteConfig, _ wall: String, _ decisionId: String?, _ opener: LayerWallOpener,
                           _ isDefault: Bool, _ answer: Decision?, _ tapDefault: String?) {
        ackSeq += 1
        let a = AwaitingAck(id: ackSeq, host: host, config: cfg, wall: wall, decisionId: decisionId, isDefault: isDefault, answer: answer, tapDefault: tapDefault,
                            userId: read({ $0.userId }))
        let timeout = DispatchWorkItem { [weak self] in self?.onLayerTimeout(a) }
        a.timeout = timeout
        awaitingAck = a
        openAttempted = true
        main.asyncAfter(deadline: .now() + .milliseconds(Int(cfg.openAckTimeoutMs)), execute: timeout)
        Log.d("open: asked the app's own code to open \"\(wall)\" (waits up to \(cfg.openAckTimeoutMs) ms for its answer)")
        do {
            let token = read { $0.layerTags[wall] } ?? 0
            try opener(host, LayerOpenTicket(id: a.id, wall: wall, decisionId: decisionId ?? "", tagToken: token))
        } catch {
            if awaitingAck === a {
                clearAck()
                layerOpenEnded(a, String(describing: type(of: error)), false)
            }
        }
    }

    private func clearAck() {
        awaitingAck?.timeout?.cancel()
        awaitingAck = nil
    }

    private func forgetEnded(_ id: Int64) -> String? {
        guard let i = endedAcks.firstIndex(where: { $0.id == id }) else { return nil }
        return endedAcks.remove(at: i).wall
    }

    func layerOpened(_ requestId: Int64) {
        runOnMain {
            guard let a = self.awaitingAck, a.id == requestId else {
                if let wall = self.forgetEnded(requestId) {
                    Log.d("the open call of \"\(wall)\" answered after the wait for it had ended; nothing more is opened")
                }
                return
            }
            self.clearAck()
            self.event(a.decisionId, "open_called", a.wall, ["type": RemoteConfig.typeSdk, "default": a.isDefault ? true : nil])
        }
    }

    func layerFailed(_ requestId: Int64, reason: String?) {
        runOnMain {
            guard let a = self.awaitingAck, a.id == requestId else {
                _ = self.forgetEnded(requestId)
                return
            }
            self.clearAck()
            let r = reason ?? ""
            self.layerOpenEnded(a, r.isEmpty ? "error" : String(r.prefix(60)), false)
        }
    }

    private func onLayerTimeout(_ a: AwaitingAck) {
        guard awaitingAck === a else { return }
        awaitingAck = nil
        endedAcks.append((id: a.id, wall: a.wall))
        while endedAcks.count > 16 { endedAcks.removeFirst() }
        // An open call that has not started yet is skipped, so that nothing opens after the default offerwall did.
        let cancel = read { $0.layerCancel }
        cancel?(a.id, a.wall)
        layerOpenEnded(a, "open_ack_timeout", true)
    }

    /// The open call failed or did not answer. Opens the default offerwall once, or the next one in the order when it was the default itself.
    private func layerOpenEnded(_ a: AwaitingAck, _ error: String, _ timedOut: Bool) {
        openAttempted = false
        let inFront = a.host.map { platform.isOnScreen($0) } ?? false
        // in_front=false: another screen covers the one that asked, so the offerwall most likely did open.
        event(a.decisionId, "open_failed", a.wall, ["error": error, "in_front": inFront ? nil : false])
        let how = timedOut ? "did not answer in time" : "failed (\(error))"
        guard let host = a.host, inFront else {
            // Another screen is in front: most likely the offerwall did open and only its answer is missing. Nothing is put on top of it.
            Log.d("the open call of \"\(a.wall)\" \(how) while the screen that asked is not in front; nothing more opens (in front: \(platform.frontName()))")
            return
        }
        if !InputRules.sameUser(a.userId, read({ $0.userId })) {
            Log.d("open: " + InputRules.userChanged)
            return
        }
        let reason = timedOut ? "open_ack_timeout" : "open_failed"
        guarded(host, a.config, a.tapDefault) {
            var wasTheDefault = a.isDefault
            if case .layer(let name, _)? = resolveDefault(a.config, a.answer, a.tapDefault), name == a.wall { wasTheDefault = true }
            if !wasTheDefault {
                Log.w(timedOut
                    ? "finish the open call of \"\(a.wall)\" within \(LogText.withinSeconds(a.config.openAckTimeoutMs)). Opening your default offerwall."
                    : "the open call of \"\(a.wall)\" threw an error (\(error)). Opening your default offerwall.")
                try fallback(host, a.config, reason, a.decisionId, a.wall, a.answer, a.tapDefault)
                return
            }
            // The default offerwall itself could not be opened by the app's code: next in the order is a web offerwall given by the server.
            let s = read { $0 }
            if let web = a.answer?.webDefault() ?? s.savedFallback, web.isOpenableWebPage {
                guard let uid = s.userId, !InputRules.noUserId(uid) else {
                    Log.e(LogText.defaultOpenCallAdvice(a.wall, timedOut, error, a.config.openAckTimeoutMs) + " " + InputRules.noUserIdWeb)
                    return
                }
                Log.w(LogText.defaultOpenCallAdvice(a.wall, timedOut, error, a.config.openAckTimeoutMs) + " Opening a web offerwall.")
                event(nil, "fallback", a.wall, ["reason": reason])
                try openWebview(host, a.config, web.wall, nil, web.urlTemplate ?? "", web, uid, AdId.parse(s.advertisingId), true, a.tapDefault)
            } else {
                Log.e(LogText.defaultOpenCallAdvice(a.wall, timedOut, error, a.config.openAckTimeoutMs) + " Turn on at least one web view offerwall in the portal, too.")
            }
        }
    }

    private func openWebview(_ host: AnyObject, _ cfg: RemoteConfig, _ wall: String, _ decisionId: String?, _ template: String,
                             _ w: WallConfig?, _ uid: String, _ ad: AdId.Parsed, _ isDefault: Bool, _ tapDefault: String?) throws {
        let url = UrlTemplate.fill(template, userId: uid, ad: ad, decisionId: decisionId, adIdParams: w?.adIdParams ?? [], os: .ios)
        let external = w?.openMode == RemoteConfig.modeExternal
        let called: [String: Any?] = ["type": RemoteConfig.typeWebview, "default": isDefault ? true : nil]
        event(decisionId, "open_called", wall, called)
        do {
            openAttempted = true
            if external {
                try platform.openInBrowser(url)
                event(decisionId, "external_open", wall, ["mode": "external"])
            } else {
                afterWebview = nil
                webviewHost = host
                webviewTapDefault = tapDefault
                webviewUserId = uid
                try platform.openWebScreen(from: host, request: WebScreenRequest(
                    url: url, wall: wall, decisionId: decisionId, isDefault: isDefault,
                    externalRules: w?.externalRules ?? [], blockSchemes: w?.blockSchemes ?? [], closeOnBack: w?.closeOnBackContains ?? []
                ))
            }
        } catch {
            openAttempted = false
            event(decisionId, "open_failed", wall, ["error": String(describing: type(of: error))])
            if isDefault {
                Log.e("the default offerwall page could not be opened", error)
            } else {
                try fallback(host, cfg, "open_failed", decisionId, wall, nil, tapDefault)
            }
        }
    }

    // ------------------------------------------------------------------ callbacks from the web page screen

    func onWebviewEvent(_ decisionId: String?, _ name: String, _ wall: String, _ detail: [String: Any?]?) {
        runOnMain { self.event(decisionId, name, wall, detail) }
    }

    /// The first page of a web offerwall did not load. The screen closes itself; the default offerwall opens
    /// when the screen that asked is visible again (see webScreenClosed).
    func onWebviewPageError(wall: String, decisionId: String?, isDefault: Bool, reason: String) {
        runOnMain {
            self.event(decisionId, "page_error", wall, ["reason": reason])
            if !isDefault, let host = self.webviewHost {
                self.afterWebview = AfterWebview(host: host, failedWall: wall, at: self.uptimeMs(), tapDefault: self.webviewTapDefault,
                                                 userId: self.webviewUserId)
            }
        }
    }

    /// The web page screen is gone and the screen under it is visible again.
    func webScreenClosed() {
        runOnMain {
            guard let a = self.afterWebview else { return }
            self.afterWebview = nil
            guard let host = a.host else { return }
            if self.uptimeMs() - a.at >= Core.afterWebviewWindowMs { return }
            if !InputRules.sameUser(a.userId, self.read({ $0.userId })) {
                Log.d("page: " + InputRules.userChanged)
                return
            }
            let cfg = self.read { $0.config } ?? RemoteConfig.builtIn
            self.guarded(host, cfg, a.tapDefault) {
                if case .web(let w)? = self.resolveDefault(cfg, nil, a.tapDefault), w.wall == a.failedWall { return }
                try self.fallback(host, cfg, "page_error", nil, a.failedWall, nil, a.tapDefault)
            }
        }
    }

    /// The app left the foreground: send what is waiting.
    func appWentToBackground() {
        read { $0.events }?.flush()
    }

    // ------------------------------------------------------------------ events

    private func event(_ decisionId: String?, _ name: String, _ wall: String?, _ detail: [String: Any?]?) {
        if traceOn, traceLines.count < 5000 {
            traceLines.append(name + "|" + (wall ?? "") + "|" + (decisionId ?? "") + "|" + String(uptimeMs()))
        }
        let s = read { $0 }
        if !s.started { return }
        let cfg = s.config ?? RemoteConfig.builtIn
        if !cfg.enabled { return }
        // While the server refuses the key the opens are still recorded, marked so that they can be told apart.
        var marked = detail
        if s.keyRejected {
            var d = detail ?? [:]
            d["key_rejected"] = true
            marked = d
        }
        s.events?.add(decisionId: decisionId, event: name, wall: wall, detail: marked)
    }

    // ------------------------------------------------------------------ for tests

    var traceEnabled: Bool {
        get { traceOn }
        set { runOnMain { self.traceOn = newValue } }
    }

    func traceSnapshot() -> [String] { traceLines }

    func stateName() -> String {
        read { s -> String in
            if !s.started { return "not_initialized" }
            if s.keyRejected { return "rejected" }
            guard let c = s.config else { return "defaults" }
            return c.enabled ? "enabled" : "disabled"
        }
    }

    var configFetchCount: Int { read { $0.configFetchCount } }

    /// Drops a decision that is on its way, so that an instance that is being replaced opens nothing later.
    func cancelPending() {
        runOnMain {
            self.clearPending()
            self.clearAck()
        }
    }

    func flushEvents() { read { $0.events }?.flush() }

    /// For tests: the next tap asks for the settings again, as it does when the waiting time is over.
    func makeSettingsDueForTests() { write { $0.nextConfigFetchAt = Int64.min } }

    func pendingEvents() -> Int { read { $0.events }?.size() ?? 0 }
}
