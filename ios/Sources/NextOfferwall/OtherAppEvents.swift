import Foundation

/// Events recorded under an app ID the app no longer passes to configure. Without this they would wait on the device for good.
/// Next to the events of an app ID the key they were recorded with is saved ("events:<app ID>:key"). At an app start
/// with another app ID they are sent once, with their own app ID and key:
///  - everything accepted (204): the events and the key are removed.
///  - anything else (the server does not know that app any more, no network): they stay and are tried at the next start.
/// Events saved by version 1.0.0 have no key next to them and stay as they are.
enum OtherAppEvents {
    private static let prefix = "events:"
    private static let keySuffix = ":key"

    static func keyName(_ appId: String) -> String { prefix + appId + keySuffix }

    /// Saves the key the events of `appId` are recorded with.
    static func remember(_ store: KeyValueStore, appId: String, appKey: String) {
        if store.get(keyName(appId)) != appKey { store.put(keyName(appId), appKey) }
    }

    /// The app IDs other than `current` that have a saved key, with that key.
    static func others(_ store: KeyValueStore, current: String) -> [(app: String, key: String)] {
        var out = [(app: String, key: String)]()
        for name in store.keys().sorted() {
            guard name.hasPrefix(prefix), name.hasSuffix(keySuffix), name.count > prefix.count + keySuffix.count else { continue }
            let id = String(name.dropFirst(prefix.count).dropLast(keySuffix.count))
            if id == current { continue }
            if let key = store.get(name), !key.isEmpty { out.append((app: id, key: key)) }
        }
        return out
    }

    /// Sends the events of every other app ID once, on the calling thread.
    static func sendOnce(_ store: KeyValueStore, current: String, send: @escaping (_ json: String) -> HttpResult,
                         settings: @escaping () -> (batch: Int, flushSec: Int64, maxBytes: Int64)) {
        for other in others(store, current: current) {
            let line = prefix + other.app
            // Nothing is scheduled for later: one try per app start.
            let queue = EventQueue(
                store: store, storeKey: line, queue: DispatchQueue(label: "io.nextwavelab.nextofferwall.other"),
                schedule: { _, _ in }, send: send,
                identity: { (app: other.app, key: other.key) }, settings: settings
            )
            let left = queue.sendNow()
            if left == 0 {
                store.remove(line)
                store.remove(keyName(other.app))
                Log.d("events of the app ID used before: sent")
            } else {
                Log.d("events of the app ID used before: \(left) kept for the next app start")
            }
        }
    }
}
