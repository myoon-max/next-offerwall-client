#if canImport(UIKit)
import UIKit

/// One request to open an offerwall whose open call lives in Unity, Flutter or React Native code.
///
/// Answer it once, from any thread, within the time the server set (open_ack_timeout_ms):
/// `opened()` when the app's open call has run, `failed(_:)` when it threw or is not there.
/// Without an answer in time the default offerwall opens instead, and an answer that arrives later opens nothing.
@objc(NextOfferwallLayerOpenRequest)
public final class NextOfferwallLayerOpenRequest: NSObject {
    /// Identifies this request in `NextOfferwallLayer.opened(_:)`, `failed(_:reason:)` and the cancel handler.
    @objc(requestId) public let id: Int64
    /// The name the offerwall was registered with.
    @objc public let wall: String
    /// The decision ID to hand to the app's tag call before its open call. Empty when the offerwall opens without a decision.
    @objc public let decisionId: String
    /// The number given to `NextOfferwallLayer.setTag(_:token:)` for this offerwall, or 0 when the app set no tag call for it.
    @objc public let tagToken: Int64

    init(id: Int64, wall: String, decisionId: String, tagToken: Int64) {
        self.id = id
        self.wall = wall
        self.decisionId = decisionId
        self.tagToken = tagToken
    }

    @objc public func opened() { NextOfferwallLayer.opened(id) }

    @objc public func failed(_ reason: String?) { NextOfferwallLayer.failed(id, reason: reason) }
}

/// For the Unity, Flutter and React Native packages of NEXT Offerwall Mediation only.
///
/// Apps written for iOS do not use this type: they call `NextOfferwall`, whose open calls open the offerwall
/// right inside the call. In the three packages the open call runs in another language (C#, Dart, JavaScript)
/// and ends later, so it reports back when it is done. Everything here can also be called from Objective-C.
@objc(NextOfferwallLayer)
public final class NextOfferwallLayer: NSObject {
    /// The version of the core, as sent to the server in sdk_ver.
    @objc public static var coreVersion: String { Core.version }

    /// `baseUrl` nil or empty: the address built into this version.
    @objc public static func configure(appId: String, appKey: String, baseUrl: String?, debugLogging: Bool) {
        let url = (baseUrl ?? "").isEmpty ? nil : baseUrl
        NextOfferwall.core.configure(appId: appId, appKey: appKey, baseUrl: url, debugLogging: debugLogging)
    }

    @objc public static func setUserId(_ userId: String?) {
        NextOfferwall.core.setUserId(userId)
    }

    @objc public static func setAdvertisingId(_ advertisingId: String?) {
        NextOfferwall.core.setAdvertisingId(advertisingId)
    }

    /// Registers an offerwall whose open call answers later. Called on the main thread; it must not block.
    @objc public static func registerSdkWall(_ wall: String, isDefault: Bool, opener: @escaping (NextOfferwallLayerOpenRequest) -> Void) {
        NextOfferwall.core.registerLayerSdkWall(wall, isDefault: isDefault) { _, ticket in
            opener(NextOfferwallLayerOpenRequest(id: ticket.id, wall: ticket.wall, decisionId: ticket.decisionId, tagToken: ticket.tagToken))
        }
    }

    /// Remembers that the app set a tag call for this offerwall. The package keeps the call itself under `token` (not 0);
    /// every later request for that offerwall carries the number, and the package runs the call before the open call.
    @objc public static func setTag(_ wall: String, token: Int64) {
        NextOfferwall.core.setLayerTag(wall, token: token)
    }

    /// Told (request ID, offerwall name) when the wait for an answer ended without one.
    /// An open call that has not started yet must be skipped.
    @objc public static func setOpenCancelHandler(_ handler: ((Int64, String) -> Void)?) {
        NextOfferwall.core.setLayerCancelHandler(handler)
    }

    /// The app's open call for this request has run.
    @objc public static func opened(_ requestId: Int64) {
        NextOfferwall.core.layerOpened(requestId)
    }

    /// The app's open call for this request threw, or there is none.
    @objc public static func failed(_ requestId: Int64, reason: String?) {
        NextOfferwall.core.layerFailed(requestId, reason: reason)
    }

    /// Opens the offerwall from the screen that is in front.
    @objc public static func show(placement: String?) {
        show(placement: placement, defaultWall: nil)
    }

    /// The same, for a button that names the offerwall it opened before the integration (nil or empty: not given).
    @objc public static func show(placement: String?, defaultWall: String?) {
        let work = {
            guard let screen = frontViewController() else {
                Log.e("show: no screen of this app is in front; nothing was opened")
                return
            }
            show(from: screen, placement: placement, defaultWall: defaultWall)
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    @objc public static func show(from viewController: UIViewController, placement: String?) {
        show(from: viewController, placement: placement, defaultWall: nil)
    }

    @objc public static func show(from viewController: UIViewController, placement: String?, defaultWall: String?) {
        let place = (placement ?? "").isEmpty ? "default" : (placement ?? "default")
        do {
            try NextOfferwall.core.show(from: viewController, placement: place, defaultWall: defaultWall)
        } catch {
            Log.e("show: the app's own offerwall open call failed; nothing was opened", error)
        }
    }

    private static func frontViewController() -> UIViewController? {
        var window: UIWindow?
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let active = scenes.filter { $0.activationState == .foregroundActive }
        for scene in (active.isEmpty ? scenes : active) {
            window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first(where: { !$0.isHidden })
            if window != nil { break }
        }
        if window == nil, let w = UIApplication.shared.delegate?.window { window = w }
        var screen = window?.rootViewController
        while let next = screen?.presentedViewController, !next.isBeingDismissed { screen = next }
        return screen
    }
}
#endif
