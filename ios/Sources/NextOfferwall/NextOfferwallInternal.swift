#if NEXT_OFFERWALL_TESTING && canImport(UIKit)
import UIKit
import WebKit

/// Test hooks. They exist only in this repository's own test builds (NEXT_OFFERWALL_TESTING).
/// A normal build and the XCFramework do not contain this type.
public enum NextOfferwallInternal {
    /// The web view of the web page screen that is open, or nil.
    public static var webView: WKWebView? { NextOfferwallViewController.current?.webView }

    /// The web page screen that is open, or nil.
    public static var webScreen: UIViewController? { NextOfferwallViewController.current }

    /// The same as a tap on the button at the top of the web page screen.
    public static func pressBack() { NextOfferwallViewController.current?.handleBack() }

    /// Starts over as after an app start. With clearStorage, as after a first install.
    public static func reset(clearStorage: Bool) { NextOfferwall.resetForTests(clearStorage: clearStorage) }

    /// Replaces what opens an address outside the app (nil = the real system call).
    public static func setOutsideOpener(_ opener: ((URL, @escaping (Bool) -> Void) -> Void)?) {
        NextOfferwall.setOutsideOpenerForTests(opener)
    }

    /// While true, every call to the server fails as it does without a network connection.
    public static var offline: Bool {
        get { NextOfferwall.offlineForTests }
        set { NextOfferwall.offlineForTests = newValue }
    }

    public static func flushEvents() { NextOfferwall.core.flushEvents() }
    public static func pendingEvents() -> Int { NextOfferwall.core.pendingEvents() }
    public static func state() -> String { NextOfferwall.core.stateName() }
    public static func settingsAnswers() -> Int { NextOfferwall.core.configFetchCount }
    /// The next tap asks for the settings again, as it does when the waiting time is over.
    public static func makeSettingsDue() { NextOfferwall.core.makeSettingsDueForTests() }
}
#endif
