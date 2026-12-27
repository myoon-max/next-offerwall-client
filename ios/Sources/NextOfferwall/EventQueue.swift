import Foundation

/// Open events (tap, decided, fallback, open_called ...) waiting to be sent to POST /api/v1/events.
/// Events are kept on the device until the server answers 204, so a failed send or an app exit loses nothing.
/// The offerwall button never waits for this queue.
///
/// No answer of the server makes this queue throw events away:
///  - 400 or 413: the same events are sent again in a request half the size (100, 50, 25 ... 1). An event the server
///    refuses even on its own moves to the end of the queue, and the next one is tried. When that one is refused as
///    well (or none is left), the server is taken to be at fault: sending stops for this run and starts again later,
///    one event at a time until a request is accepted.
///  - 404 with the server's "unknown app or key" answer: sending stops until the app starts again, new events keep
///    being stored, and the next start sends them with the key the app has then.
///  - anything else that is not 204 (another 404, 200, a redirect, 429, 503, no network): the events stay and are
///    sent again later.
///
/// A request carries at most `maxBatch` events and at most the number of bytes the settings give.
///
/// At most `maxStored` events are stored. When older ones have to make room, what they were is not lost: the event
/// that is recorded next carries their number as "queue_dropped" and their kinds as "queue_dropped_by" in its detail.
final class EventQueue {
    /// The request body stays at or under this many bytes unless the settings give another number.
    static let defaultMaxBytes: Int64 = 262_144

    private static let maxStored = 500
    private static let maxBatch = 100
    private static let droppedField = "queue_dropped"
    private static let droppedByField = "queue_dropped_by"

    private let store: KeyValueStore
    private let storeKey: String
    private let queue: DispatchQueue
    private let schedule: (_ delayMs: Int64, _ task: @escaping () -> Void) -> Void
    private let send: (_ json: String) -> HttpResult
    private let identity: () -> (app: String, key: String)?
    private let settings: () -> (batch: Int, flushSec: Int64, maxBytes: Int64)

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
    /// True after a run ended because the server refused single events: the next run sends one event at a time. Not saved.
    private var startWithOne = false
    /// Events that had to make room and are not yet reported by an event (kept on the device, like the events).
    private var dropped = 0
    private let droppedKey: String
    /// The same events by kind: "event|offerwall" (nothing after "|" for an event without an offerwall) to their number.
    private var droppedBy = [String: Int]()
    private let droppedByKey: String
    private var droppedBySaved = false

    init(store: KeyValueStore, storeKey: String, queue: DispatchQueue,
         schedule: @escaping (_ delayMs: Int64, _ task: @escaping () -> Void) -> Void,
         send: @escaping (_ json: String) -> HttpResult,
         identity: @escaping () -> (app: String, key: String)?,
         settings: @escaping () -> (batch: Int, flushSec: Int64, maxBytes: Int64)) {
        self.store = store
        self.storeKey = storeKey
        self.queue = queue
        self.schedule = schedule
        self.send = send
        self.identity = identity
        self.settings = settings
        self.droppedKey = storeKey + ":dropped"
        self.droppedByKey = storeKey + ":dropped_by"
        if let saved = store.get(droppedKey), let n = Int(saved), n > 0 { dropped = n }
        if let saved = store.get(droppedByKey) {
            droppedBySaved = true
            if let data = saved.data(using: .utf8), let by = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                EventQueue.addCounts(by, into: &droppedBy)
            }
        }
        if let saved = store.get(storeKey), !saved.isEmpty {
            // Saved text that cannot be read as a whole: the events at its front that are complete stay. The others
            // are counted and reported by the next event, like events that had to make room.
            let found = SavedEvents.read(saved)
            for text in found.events {
                counter += 1
                items.append((n: counter, json: text, carried: EventQueue.carried(in: text)))
            }
            if found.lost > 0 {
                dropped += found.lost
                droppedBy[SavedEvents.unreadable, default: 0] += found.lost
                persistLocked()
                Log.d("events: \(found.lost) saved events could not be read; the next event reports their number")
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
        var reportBy = droppedBy
        for old in items.prefix(makeRoom) {
            report += 1 + old.carried
            EventQueue.count(old.json, into: &reportBy)
        }
        if report > 0 { detailOut[EventQueue.droppedField] = report }
        if !reportBy.isEmpty { detailOut[EventQueue.droppedByField] = reportBy }
        o["detail"] = detailOut
        guard let text = Json.text(o) else {
            lock.unlock()
            Log.d("events: could not record " + event)
            return
        }
        if makeRoom > 0 { items.removeFirst(makeRoom) }
        dropped = 0
        droppedBy = [:]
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

    /// Sends what is waiting on the calling thread, once, and returns how many events still wait.
    /// For the events of another app ID, which are sent once per app start (OtherAppEvents).
    func sendNow() -> Int {
        lock.lock()
        if flushing || items.isEmpty {
            let n = items.count
            lock.unlock()
            return n
        }
        flushing = true
        lock.unlock()
        drain()
        lock.lock()
        flushing = false
        let n = items.count
        lock.unlock()
        return n
    }

    private func drain() {
        lock.lock()
        var limit = startWithOne ? 1 : EventQueue.maxBatch
        lock.unlock()
        var refusedAlone = 0
        while true {
            guard let id = identity() else { return }
            let maxBytes = settings().maxBytes
            // The events are already JSON text; the request body is put together from them as they are.
            let head = "{\"app\":" + quoted(id.app) + ",\"key\":" + quoted(id.key) + ",\"events\":["
            // At most `limit` events, and the whole body (app, key and events together, counted in UTF-8 bytes) at most
            // maxBytes. One event always goes in, also when it alone is larger.
            var batch = [(n: Int, json: String, carried: Int)]()
            var bytes = Int64(head.utf8.count + 2)
            lock.lock()
            for item in items {
                if batch.count >= limit { break }
                let more = Int64(item.json.utf8.count + (batch.isEmpty ? 0 : 1))
                if !batch.isEmpty && bytes + more > maxBytes { break }
                bytes += more
                batch.append(item)
            }
            lock.unlock()
            if batch.isEmpty { return }
            let body = head + batch.map { $0.json }.joined(separator: ",") + "]}"
            let r = send(body)
            if r.status == 204 {
                // Only 204 means "received". A 200 comes from somewhere else (for example a page another address leads to).
                remove(batch)
                refusedAlone = 0
                if batch.count == 1 {
                    limit = EventQueue.maxBatch
                    setStartWithOne(false)
                }
            } else if r.status == 400 || r.status == 413 {
                Log.d("events: kept on this device and sent again (HTTP \(r.status))")
                if batch.count > 1 {
                    limit = (batch.count + 1) / 2
                } else {
                    // Refused on its own: it goes to the end of the queue, so that the events behind it are not held up.
                    let waiting = moveToEnd(batch[0].n)
                    refusedAlone += 1
                    limit = 1
                    if refusedAlone >= 2 || waiting <= 1 {
                        // Two in a row (or the only one): the server is taken to be at fault. Try again later, one event at a time.
                        setStartWithOne(true)
                        scheduleFlush(settings().flushSec * 1000)
                        return
                    }
                }
            } else if ServerAnswer.keyRejected(r) {
                // The batch stays. A server that answers 404 by mistake for a while must not cost any event.
                lock.lock()
                sendingPaused = true
                lock.unlock()
                Log.d("events: waiting for a matching app ID and app key")
                return
            } else {
                // Another 404, 200, a redirect, 429, 503, other errors, or no network: keep the events and try again later.
                ServerAnswer.logRedirect(r)
                scheduleFlush(settings().flushSec * 1000)
                return
            }
        }
    }

    private func setStartWithOne(_ value: Bool) {
        lock.lock()
        startWithOne = value
        lock.unlock()
    }

    /// Moves an event to the end of the queue and returns how many events wait. Every event has its own client_ts, so the order may change.
    private func moveToEnd(_ n: Int) -> Int {
        lock.lock()
        defer { lock.unlock() }
        if let i = items.firstIndex(where: { $0.n == n }), i != items.count - 1 {
            let item = items.remove(at: i)
            items.append(item)
            persistLocked()
        }
        return items.count
    }

    private func quoted(_ s: String) -> String {
        // A JSON string. Written through an array because a bare string is not a JSON document for every system version.
        guard let text = Json.text([s]) else { return "\"\"" }
        return String(text.dropFirst().dropLast())
    }

    private func remove(_ sent: [(n: Int, json: String, carried: Int)]) {
        let numbers = Set(sent.map { $0.n })
        lock.lock()
        items.removeAll { numbers.contains($0.n) }
        persistLocked()
        lock.unlock()
    }

    private static func whole(_ value: Any?) -> Int? {
        if let n = value as? Int { return n }
        if let n = value as? NSNumber { return n.intValue }
        return nil
    }

    /// Adds the numbers of a "queue_dropped_by" object to the counts.
    private static func addCounts(_ by: [String: Any], into counts: inout [String: Int]) {
        for (kind, value) in by {
            if let n = whole(value), n > 0 { counts[kind, default: 0] += n }
        }
    }

    /// An event (JSON text) has to make room: its kind is counted, together with the kinds it was going to report itself.
    private static func count(_ text: String, into counts: inout [String: Int]) {
        guard let data = text.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            counts["|", default: 0] += 1
            return
        }
        let kind = ((o["event"] as? String) ?? "") + "|" + ((o["wall"] as? String) ?? "")
        counts[kind, default: 0] += 1
        if let detail = o["detail"] as? [String: Any], let by = detail[droppedByField] as? [String: Any] { addCounts(by, into: &counts) }
    }

    /// The number of dropped events that a stored event (JSON text) was going to report.
    private static func carried(in text: String) -> Int {
        guard text.contains(droppedField), let data = text.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let detail = o["detail"] as? [String: Any] else { return 0 }
        return max(0, whole(detail[droppedField]) ?? 0)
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
        if !droppedBy.isEmpty, let text = Json.text(droppedBy) {
            store.put(droppedByKey, text)
            droppedBySaved = true
        } else if droppedBySaved {
            store.remove(droppedByKey)
            droppedBySaved = false
        }
    }
}
