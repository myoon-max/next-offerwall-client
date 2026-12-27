import Foundation

/// Pieces of log lines that are built from values.
enum LogText {
    /// "3 seconds", "1 second", "2.5 seconds": the time the settings give an open call.
    static func withinSeconds(_ ms: Int64) -> String {
        let text = ms % 1000 == 0 ? String(ms / 1000) : String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), Double(ms) / 1000.0)
        return text == "1" ? "1 second" : text + " seconds"
    }

    /// What to do about the open call of the app's default offerwall: it took too long, or it threw.
    static func defaultOpenCallAdvice(_ wall: String, _ timedOut: Bool, _ error: String, _ ackMs: Int64) -> String {
        timedOut ? "finish the open call of your default offerwall \"\(wall)\" within \(withinSeconds(ackMs))."
                 : "check the open call of your default offerwall \"\(wall)\" (\(error))."
    }
}
