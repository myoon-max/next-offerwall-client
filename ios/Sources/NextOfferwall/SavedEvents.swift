import Foundation

/// Reads the events saved on the device: a JSON list whose entries are events as JSON text.
/// Text that is damaged (for example cut off while it was written) costs as little as possible.
enum SavedEvents {
    /// The kind under which events that could not be read are reported in "queue_dropped_by".
    static let unreadable = "unreadable|"

    /// The events that can be read, and how many could not be read (0 when the text is whole).
    /// Damaged text: the complete events at its front are kept. The others are counted by the "eid" every event has;
    /// when that gives nothing, 1.
    static func read(_ text: String) -> (events: [String], lost: Int) {
        if let data = text.data(using: .utf8), let list = (try? JSONSerialization.jsonObject(with: data)) as? [Any] {
            var out = [String]()
            var other = 0
            for item in list {
                if let s = item as? String, isEvent(s) { out.append(s) } else { other += 1 }
            }
            return (events: out, lost: other)
        }
        var out = [String]()
        let bytes = Array(text.utf8)
        let quote = UInt8(ascii: "\"")
        var i = 0
        func skipSpace() {
            while i < bytes.count, bytes[i] == 0x20 || bytes[i] == 0x0A || bytes[i] == 0x0D || bytes[i] == 0x09 { i += 1 }
        }
        skipSpace()
        if i < bytes.count, bytes[i] == UInt8(ascii: "[") {
            i += 1
            while true {
                skipSpace()
                guard i < bytes.count, bytes[i] == quote else { break }
                // The end of this entry: the next quote that is not escaped.
                var j = i + 1
                var closed = false
                while j < bytes.count {
                    if bytes[j] == UInt8(ascii: "\\") {
                        j += 2
                        continue
                    }
                    if bytes[j] == quote {
                        closed = true
                        break
                    }
                    j += 1
                }
                guard closed else { break }
                var one = [UInt8(ascii: "[")]
                one.append(contentsOf: bytes[i...j])
                one.append(UInt8(ascii: "]"))
                guard let entry = (try? JSONSerialization.jsonObject(with: Data(one))) as? [String],
                      let event = entry.first, isEvent(event) else { break }
                out.append(event)
                i = j + 1
                skipSpace()
                guard i < bytes.count, bytes[i] == UInt8(ascii: ",") else { break }
                i += 1
            }
        }
        // Inside the list every event is text in quotes, so its "eid" is written with a backslash before each quote.
        let seen = text.components(separatedBy: "\\\"eid\\\":").count - 1
        return (events: out, lost: max(1, seen - out.count))
    }

    private static func isEvent(_ text: String) -> Bool {
        guard let data = text.data(using: .utf8) else { return false }
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) != nil
    }
}
