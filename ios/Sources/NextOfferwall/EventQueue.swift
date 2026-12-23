import Foundation

/// Open events (tap, decided, fallback, open_called ...) waiting to be sent to POST /api/v1/events.
/// Events are kept on the device until the server answers 204, so a failed send or an app exit loses nothing.
/// The offerwall button never waits for this queue.
///
/// When the server answers 404 (it does not know the app ID or app key), nothing is thrown away: sending stops until
/// the app starts again, new events keep being stored, and the next start sends them with the key the app has then.
///
/// At most `maxStored` events are stored. When older ones have to make room, their number is not lost: the event that
/// is recorded next carries it to the server as "queue_dropped" in its detail.
final class EventQueue {
    private static let maxStored = 500
    private static let maxBatch = 100
    private static let droppedField = "queue_dropped"

    private let store: KeyValueStore
    private let storeKey: String
    private let queue: DispatchQueue
    private let schedule: (_ delayMs: Int64, _ task: @escaping () -> Void) -> Void
    private let send: (_ json: String) -> HttpResult
    private let identity: () -> (app: String, key: String)?
    private let settings: () -> (batch: Int, flushSec: Int64)

    private let lock = NSLock()
    /// Each event as JSON text, with a number that tells two equal texts apart,
    /// and the number of dropped events this event reports ("queue_dropped" in its detail, 0 when it has none).
    private var items = [(n: Int, json: String, carried: Int)]()
    private var counter = 0
    private var flushing = false
    private var scheduled = false
    /// True after a 404 answer: nothing more is sent until the app starts again, or until the settings call that was
    /// refused is answered again (resumeSending). Events are still stored.
    private var sendingPaused = false
    /// Events that had to make room and are not yet reported by an event (kept on the device, like the events).
    private var dropped = 0
    private let droppedKey: String

    init(store: KeyValueStore, storeKey: String, queue: DispatchQueue,
         schedule: @escaping (_ delayMs: Int64, _ task: @escaping () -> Void) -> Void,
         send: @escaping (_ json: String) -> HttpResult,
         identity: @escaping () -> (app: String, key: String)?,
         settings: @escaping () -> (batch: Int, flushSec: Int64)) {
        self.store = store
        self.storeKey = storeKey
        self.queue = queue
        self.schedule = schedule
        self.send = send
        self.identity = identity
        self.settings = settings
        self.droppedKey = storeKey + ":dropped"
        if let saved = store.get(droppedKey), let n = Int(saved), n > 0 { dropped = n }
        if let saved = store.get(storeKey), !saved.isEmpty {
            if let data = saved.data(using: .utf8), let list = try? JSONSerialization.jsonObject(with: data) as? [String] {
                for text in list {
                    counter += 1
                    items.append((n: counter, json: text, carried: EventQueue.carried(in: text)))
                }
            } else {
                store.remove(storeKey)
            }
        }
    }

    func size() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return items.count
    }

    func add(decisionId: String?, event: String, wall: String?, detail: [String: Any?]?) {
        var detailOut = [String: Any]()
        if let detail = detail {
            for (k, v) in detail {
                if let v = v { detailOut[k] = v }
            }
        }
        detailOut["eid"] = UUID().uuidString.lowercased()
        var o: [String: Any] = [
            "decision_id": decisionId.map { $0 as Any } ?? NSNull(),
            "event": event,
            "wall": wall.map { $0 as Any } ?? NSNull(),
            "client_ts": Int(Date().timeIntervalSince1970 * 1000)
        ]
        lock.lock()
        // Room is made first, so that this event already reports the events that have to go for it.
        let makeRoom = items.count >= EventQueue.maxStored ? items.count - EventQueue.maxStored + 1 : 0
        var report = dropped
        for old in items.prefix(makeRoom) { report += 1 + old.carried }
        if report > 0 { detailOut[EventQueue.droppedField] = report }
        o["detail"] = detailOut
        guard let text = Json.text(o) else {
            lock.unlock()
            Log.e("events: could not record " + event)
            return
        }
        if makeRoom > 0 { items.removeFirst(makeRoom) }
        dropped = 0
        counter += 1
        items.append((n: counter, json: text, carried: report))
        persistLocked()
        let size = items.count
        let paused = sendingPaused
        lock.unlock()
        if paused { return }
        let s = settings()
        if size >= s.batch { flush() } else { scheduleFlush(s.flushSec * 1000) }
    }

    /// Ends the pause a 404 answer started. Called when the server, after refusing the app key, accepts it again.
    func resumeSending() {
        lock.lock()
        sendingPaused = false
        lock.unlock()
    }

    /// Sends what is waiting, in the background. Safe to call at any time.
    func flush() {
        lock.lock()
        if flushing || sendingPaused || items.isEmpty {
            lock.unlock()
            return
        }
        flushing = true
        lock.unlock()
        queue.async { [weak self] in
            guard let self = self else { return }
            self.drain()
            self.lock.lock()
            self.flushing = false
            self.lock.unlock()
        }
    }

    private func drain() {
        while true {
            guard let id = identity() else { return }
            lock.lock()
            let batch = Array(items.prefix(EventQueue.maxBatch))
            lock.unlock()
            if batch.isEmpty { return }
            // The events are already JSON text; the request body is put together from them as they are.
            let body = "{\"app\":" + quoted(id.app) + ",\"key\":" + quoted(id.key) + ",\"events\":[" + batch.map { $0.json }.joined(separator: ",") + "]}"
            let r = send(body)
            if r.status == 204 || r.status == 200 {
                remove(batch)
            } else if r.status == 400 || r.status == 413 {
                Log.w("events: the server refused a batch (HTTP \(r.status)); it was dropped")
                remove(batch, keepCarried: true)
            } else if r.status == 404 {
                // The batch stays. A server that answers 404 by mistake for a while must not cost any event.
                lock.lock()
                sendingPaused = true
                lock.unlock()
                Log.w("events: the server did not accept the app ID or app key (HTTP 404). The events stay on this device and are sent after the next start of the app.")
                return
            } else {
                // 503, other errors, or no network: keep the events and try again later.
                scheduleFlush(settings().flushSec * 1000)
                return
            }
        }
    }

    private func quoted(_ s: String) -> String {
        // A JSON string. Written through an array because a bare string is not a JSON document for every system version.
        guard let text = Json.text([s]) else { return "\"\"" }
        return String(text.dropFirst().dropLast())
    }

    /// keepCarried: the removed events did not reach the server, so the numbers they carried must be reported again.
    private func remove(_ sent: [(n: Int, json: String, carried: Int)], keepCarried: Bool = false) {
        let numbers = Set(sent.map { $0.n })
        lock.lock()
        if keepCarried {
            for item in items where numbers.contains(item.n) { dropped += item.carried }
        }
        items.removeAll { numbers.contains($0.n) }
        persistLocked()
        lock.unlock()
    }

    /// The number of dropped events that a stored event (JSON text) was going to report.
    private static func carried(in text: String) -> Int {
        guard text.contains(droppedField), let data = text.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let detail = o["detail"] as? [String: Any] else { return 0 }
        if let n = detail[droppedField] as? Int { return max(0, n) }
        if let n = detail[droppedField] as? NSNumber { return max(0, n.intValue) }
        return 0
    }

    private func scheduleFlush(_ delayMs: Int64) {
        lock.lock()
        if scheduled {
            lock.unlock()
            return
        }
        scheduled = true
        lock.unlock()
        schedule(delayMs) { [weak self] in
            guard let self = self else { return }
            self.lock.lock()
            self.scheduled = false
            self.lock.unlock()
            self.flush()
        }
    }

    private func persistLocked() {
        if let text = Json.text(items.map { $0.json }) { store.put(storeKey, text) }
        if dropped > 0 { store.put(droppedKey, String(dropped)) } else { store.remove(droppedKey) }
    }
}
