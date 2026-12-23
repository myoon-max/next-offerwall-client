import Foundation

protocol KeyValueStore: AnyObject {
    func get(_ key: String) -> String?
    func put(_ key: String, _ value: String)
    func remove(_ key: String)
    func clear()
}

/// Small private storage for the last settings and events that were not sent yet. No user data besides events.
final class DefaultsStore: KeyValueStore {
    static let suiteName = "io.nextwavelab.nextofferwall"
    private let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: DefaultsStore.suiteName) ?? UserDefaults.standard
    }

    private func name(_ key: String) -> String { DefaultsStore.suiteName + "." + key }

    func get(_ key: String) -> String? { defaults.string(forKey: name(key)) }

    func put(_ key: String, _ value: String) { defaults.set(value, forKey: name(key)) }

    func remove(_ key: String) { defaults.removeObject(forKey: name(key)) }

    func clear() {
        let prefix = DefaultsStore.suiteName + "."
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            defaults.removeObject(forKey: key)
        }
    }
}

/// Storage in memory only. Used by tests.
final class MemoryStore: KeyValueStore {
    private let lock = NSLock()
    private var map = [String: String]()

    func get(_ key: String) -> String? { lock.lock(); defer { lock.unlock() }; return map[key] }
    func put(_ key: String, _ value: String) { lock.lock(); map[key] = value; lock.unlock() }
    func remove(_ key: String) { lock.lock(); map[key] = nil; lock.unlock() }
    func clear() { lock.lock(); map.removeAll(); lock.unlock() }
    func snapshot() -> [String: String] { lock.lock(); defer { lock.unlock() }; return map }
}
