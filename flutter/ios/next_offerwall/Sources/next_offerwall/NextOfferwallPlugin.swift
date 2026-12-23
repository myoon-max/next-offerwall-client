import Flutter
import NextOfferwall
import UIKit

/// Passes the calls of the Dart side on to NEXT Offerwall Mediation for iOS and asks the Dart side to run
/// the app's open calls. It decides nothing itself.
public class NextOfferwallPlugin: NSObject, FlutterPlugin {
    private let channel: FlutterMethodChannel

    init(channel: FlutterMethodChannel) {
        self.channel = channel
        super.init()
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "io.nextwavelab.nextofferwall/flutter", binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(NextOfferwallPlugin(channel: channel), channel: channel)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let a = call.arguments as? [String: Any] ?? [:]
        result(handle(call.method, a))
    }

    /// True when the call was passed on.
    private func handle(_ method: String, _ a: [String: Any]) -> Bool {
        switch method {
        case "init":
            NextOfferwallLayer.configure(
                appId: a["appId"] as? String ?? "", appKey: a["appKey"] as? String ?? "",
                baseUrl: a["baseUrl"] as? String, debugLogging: a["debugLogging"] as? Bool ?? false)
            NextOfferwallLayer.setOpenCancelHandler { [weak self] requestId, _ in
                self?.send("cancel", ["id": NSNumber(value: requestId)])
            }
            return true
        case "setUserId":
            NextOfferwallLayer.setUserId(a["userId"] as? String)
            return true
        case "setAdvertisingId":
            NextOfferwallLayer.setAdvertisingId(a["advertisingId"] as? String)
            return true
        case "registerSdkWall":
            let number = NextOfferwallPlugin.number(a["number"])
            NextOfferwallLayer.registerSdkWall(a["wall"] as? String ?? "", isDefault: a["isDefault"] as? Bool ?? false) { [weak self] request in
                self?.send("open", [
                    "id": NSNumber(value: request.id),
                    "number": NSNumber(value: number),
                    "tagNumber": NSNumber(value: request.tagToken),
                    "decisionId": request.decisionId,
                ])
            }
            return true
        case "setTag":
            NextOfferwallLayer.setTag(a["wall"] as? String ?? "", token: NextOfferwallPlugin.number(a["number"]))
            return true
        case "opened":
            NextOfferwallLayer.opened(NextOfferwallPlugin.number(a["id"]))
            return true
        case "failed":
            NextOfferwallLayer.failed(NextOfferwallPlugin.number(a["id"]), reason: a["reason"] as? String)
            return true
        case "show":
            NextOfferwallLayer.show(placement: a["placement"] as? String, defaultWall: a["defaultWall"] as? String)
            return true
        default:
            return false
        }
    }

    private func send(_ method: String, _ message: [String: Any]) {
        let channel = self.channel
        if Thread.isMainThread {
            channel.invokeMethod(method, arguments: message)
        } else {
            DispatchQueue.main.async { channel.invokeMethod(method, arguments: message) }
        }
    }

    private static func number(_ value: Any?) -> Int64 {
        (value as? NSNumber)?.int64Value ?? 0
    }
}
