#if canImport(UIKit)
import UIKit

/// Optional settings for `NextOfferwall.configure`.
public struct NextOfferwallOptions {
    /// Server address. Change it only for tests against a local mock server.
    public var baseUrl: String
    /// Prints detailed log lines that start with "[NextOfferwall]".
    public var debugLogging: Bool

    public init(baseUrl: String = NextOfferwall.defaultBaseUrl, debugLogging: Bool = false) {
        self.baseUrl = baseUrl
        self.debugLogging = debugLogging
    }
}

/// NEXT Offerwall Mediation.
///
/// It asks the server which offerwall to open for this tap and opens it:
/// a web page offerwall in its own full-screen screen, or an offerwall you already
/// integrated, through the open call you registered. If anything fails, your default offerwall opens.
///
/// ```swift
/// NextOfferwall.configure(appId: "YOUR_APP_ID", appKey: "YOUR_APP_KEY")
/// NextOfferwall.setUserId(userId)
/// NextOfferwall.setAdvertisingId(idfa)   // the all-zero value for users who declined tracking, as is
/// NextOfferwall.registerSdkWall("tapjoy", isDefault: true) { vc in /* the open call your app already uses */ }
/// NextOfferwall.show(from: vc, placement: "main")
/// ```
///
/// NEXT Offerwall Mediation never shows the tracking permission prompt and never reads the advertising ID itself.
public final class NextOfferwall: NSObject {
    public static let version: String = Core.version
    public static let defaultBaseUrl: String = Core.defaultBaseUrl

    private static let platform = IosPlatform()
    private static let lock = NSLock()
    private static var coreValue: Core?

    /// The one decision flow of the app, created on first use.
    static var core: Core {
        lock.lock()
        defer { lock.unlock() }
        if let c = coreValue { return c }
        let c = Core(platform: platform, transport: UrlSessionTransport(userAgent: "NextOfferwall/" + Core.version + " (iOS)"), store: DefaultsStore())
        platform.attach(c)
        coreValue = c
        return c
    }

    /// Call once when the app starts. Loads the remote settings in the background.
    public static func configure(appId: String, appKey: String, options: NextOfferwallOptions? = nil) {
        core.configure(appId: appId, appKey: appKey, baseUrl: options?.baseUrl, debugLogging: options?.debugLogging)
    }

    /// Your own user ID, unchanged. It is passed to the offerwall as is. Required.
    public static func setUserId(_ userId: String?) {
        core.setUserId(userId)
    }

    /// The device advertising ID (IDFA). Required.
    /// If the user declined tracking, pass the all-zero value the system gives you, as is.
    public static func setAdvertisingId(_ advertisingId: String?) {
        core.setAdvertisingId(advertisingId)
    }

    /// Registers the open call of an offerwall your app already integrated.
    /// Mark the offerwall your button opens today with `isDefault: true`: it opens whenever a decision is not available.
    ///
    /// The open call may throw. If it does, your default offerwall opens once instead; if the default
    /// itself throws, the failure is logged and reported and nothing opens. `show` never throws.
    public static func registerSdkWall(_ wall: String, isDefault: Bool = false, opener: @escaping (UIViewController) throws -> Void) {
        core.registerSdkWall(wall, isDefault: isDefault) { host in
            guard let viewController = host as? UIViewController else { return }
            try opener(viewController)
        }
    }

    /// Optional. Passes the decision ID to an offerwall that accepts a custom tag, right before that offerwall opens.
    /// It is called with an empty string when the offerwall opens without a decision, so an old tag is never reused.
    public static func setTag(_ wall: String, tagger: @escaping (String) throws -> Void) {
        core.setTag(wall, tagger: tagger)
    }

    /// Call from your offerwall button. Opens the decided offerwall, or your default offerwall if no decision arrives in time.
    /// Taps made while a decision is on its way are ignored.
    public static func show(from viewController: UIViewController, placement: String = "default") {
        do {
            try core.show(from: viewController, placement: placement)
        } catch {
            Log.e("show: the app's own offerwall open call failed; nothing was opened", error)
        }
    }

    /// For an app with more than one offerwall button. `defaultWall` is the name of the offerwall this button opened
    /// before the integration: it opens for this button whenever a decision is not available (instead of the one
    /// registered with isDefault: true). An app with one button uses `show(from:placement:)`.
    ///
    /// ```swift
    /// NextOfferwall.show(from: vc, placement: "p2", defaultWall: "tapjoy")
    /// ```
    public static func show(from viewController: UIViewController, placement: String = "default", defaultWall: String?) {
        do {
            try core.show(from: viewController, placement: placement, defaultWall: defaultWall)
        } catch {
            Log.e("show: the app's own offerwall open call failed; nothing was opened", error)
        }
    }

    #if NEXT_OFFERWALL_TESTING
    /// Tests only: answers every server call with "no connection" while it is true.
    static var offlineForTests = false

    /// Tests only: starts over with a new decision flow, as after an app start.
    static func resetForTests(clearStorage: Bool) {
        lock.lock()
        defer { lock.unlock() }
        coreValue?.cancelPending()
        let store = DefaultsStore()
        if clearStorage { store.clear() }
        offlineForTests = false
        let real = UrlSessionTransport(userAgent: "NextOfferwall/" + Core.version + " (iOS)")
        let c = Core(platform: platform, transport: SwitchableTransport(real: real), store: store)
        platform.attach(c)
        coreValue = c
    }

    static func setOutsideOpenerForTests(_ opener: ((URL, @escaping (Bool) -> Void) -> Void)?) {
        if let opener = opener {
            platform.openUrl = opener
        } else {
            platform.openUrl = { url, done in UIApplication.shared.open(url, options: [:], completionHandler: done) }
        }
    }
    #endif
}

#if NEXT_OFFERWALL_TESTING
/// Tests only: the real transport, with a switch that makes every call fail as it does without a network connection.
final class SwitchableTransport: Transport {
    private let real: Transport

    init(real: Transport) {
        self.real = real
    }

    private var offline: HttpResult? {
        NextOfferwall.offlineForTests ? HttpResult(status: -1, body: nil, error: URLError(.notConnectedToInternet)) : nil
    }

    func get(_ url: String, timeoutMs: Int) -> HttpResult { offline ?? real.get(url, timeoutMs: timeoutMs) }

    func postJson(_ url: String, json: String, timeoutMs: Int) -> HttpResult { offline ?? real.postJson(url, json: json, timeoutMs: timeoutMs) }
}
#endif
#endif
