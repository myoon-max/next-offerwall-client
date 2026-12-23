import Foundation

/// Developer-facing log lines. All messages are in English. Never fails.
enum Log {
    private static let lock = NSLock()
    private static var verboseValue = false
    private static var sinkValue: ((String) -> Void)?

    static var verbose: Bool {
        get { lock.lock(); defer { lock.unlock() }; return verboseValue }
        set { lock.lock(); verboseValue = newValue; lock.unlock() }
    }

    /// Where the lines go. nil = the system log. Tests set their own.
    static var sink: ((String) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return sinkValue }
        set { lock.lock(); sinkValue = newValue; lock.unlock() }
    }

    static func d(_ message: String) {
        if verbose { write("D", message) }
    }

    static func w(_ message: String) {
        write("W", message)
    }

    static func e(_ message: String, _ error: Error? = nil) {
        if let error = error { write("E", message + " (" + String(describing: error) + ")") } else { write("E", message) }
    }

    private static func write(_ level: String, _ message: String) {
        let line = "[NextOfferwall] " + level + " " + message
        if let s = sink { s(line) } else { NSLog("%@", line) }
    }
}
