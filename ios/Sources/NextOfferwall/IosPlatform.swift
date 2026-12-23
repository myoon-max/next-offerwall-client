#if canImport(UIKit)
import UIKit

struct PlatformError: Error {
    let message: String
}

/// The screen side of the decision flow on iOS.
final class IosPlatform: CorePlatform {
    private weak var core: Core?
    private var observer: NSObjectProtocol?
    /// Opens an address outside the app. Replaced in tests, where nothing must really leave the app.
    var openUrl: (URL, @escaping (Bool) -> Void) -> Void = { url, done in
        UIApplication.shared.open(url, options: [:], completionHandler: done)
    }

    func attach(_ core: Core) {
        self.core = core
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in
                self?.core?.appWentToBackground()
            }
        }
    }

    func isOnScreen(_ host: AnyObject) -> Bool {
        guard let vc = host as? UIViewController else { return false }
        if UIApplication.shared.applicationState != .active { return false }
        if vc.viewIfLoaded?.window == nil { return false }
        // Another screen on top of it (its own or one of a parent) means the user is no longer looking at this one.
        return vc.presentedViewController == nil
    }

    func frontName() -> String {
        if UIApplication.shared.applicationState != .active { return "the app is not in front" }
        return "another screen"
    }

    func openWebScreen(from host: AnyObject, request: WebScreenRequest) throws {
        guard let vc = host as? UIViewController else { throw PlatformError(message: "the screen that asked is not a view controller") }
        guard let url = URL(string: request.url) else { throw PlatformError(message: "the offerwall address is not a valid address") }
        let screen = NextOfferwallViewController(request: request, url: url, core: core, platform: self)
        screen.modalPresentationStyle = .fullScreen
        vc.present(screen, animated: true, completion: nil)
    }

    func openInBrowser(_ url: String) throws {
        guard let u = URL(string: url) else { throw PlatformError(message: "the offerwall address is not a valid address") }
        openUrl(u) { _ in }
    }
}
#endif
