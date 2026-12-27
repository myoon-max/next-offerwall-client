package io.nextwavelab.nextofferwall.internal

import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.Executor

/** The request body of the events call is kept at or under this many bytes unless the settings give another number. */
internal const val EVENTS_DEFAULT_MAX_BYTES = 262_144L

/** What the queue needs from the settings: send when this many events wait, try again after this many seconds, body size limit. */
internal class QueueSettings(val batch: Int, val flushSec: Long, val maxBytes: Long = EVENTS_DEFAULT_MAX_BYTES)

/**
 * Open events (tap, decided, fallback, open_called ...) waiting to be sent to POST /api/v1/events.
 * Events are kept on the device until the server answers 204, so a failed send or an app exit loses nothing.
 * The offerwall button never waits for this queue.
 *
 * No answer of the server makes this queue throw events away:
 *  - 400 or 413: the same events are sent again in a request half the size (100, 50, 25 ... 1). An event the server
 *    refuses even on its own moves to the end of the queue, and the next one is tried. When that one is refused as
 *    well (or none is left), the server is taken to be at fault: sending stops for this run and starts again later,
 *    one event at a time until a request is accepted.
 *  - 404 with the server's "unknown app or key" answer: sending stops until the app starts again, new events keep
 *    being stored, and the next start sends them with the key the app has then. One thing ends that pause earlier:
 *    the settings call had been refused and is answered again ([resumeSending]).
 *  - saved text that cannot be read after an app start: the complete events at its front stay, the others are
 *    counted ("unreadable|" in "queue_dropped_by").
 *  - anything else that is not 204 (another 404, 200, a redirect, 429, 503, no network): the events stay and are
 *    sent again later.
 *
 * A request carries at most [MAX_BATCH] events and at most the number of bytes the settings give.
 *
 * At most [MAX_STORED] events are stored. When older ones have to make room, what they were is not lost: the event
 * that is recorded next carries their number as "queue_dropped" and their kinds as "queue_dropped_by" in its detail.
 */
internal class EventQueue(
    private val store: KeyValueStore,
    private val storeKey: String,
    private val executor: Executor,
    private val schedule: (delayMs: Long, task: Runnable) -> Unit,
    private val send: (json: String) -> HttpResult,
    private val identity: () -> Pair<String, String>?,
    private val settings: () -> QueueSettings
) {
    private val lock = Any()
    private val items = ArrayList<JSONObject>()
    private var flushing = false
    private var scheduled = false

    /** True after the server's "unknown app or key" answer: nothing more is sent until the app starts again or [resumeSending]. Events are still stored. */
    @Volatile
    private var sendingPaused = false

    /** True after a run ended because the server refused single events: the next run sends one event at a time. Not saved. */
    @Volatile
    private var startWithOne = false

    /**
     * The settings call was refused (404) and is answered again, so the server knows this app ID and app key: events
     * that got a 404 in between may be sent again. Called for that one change only; an events 404 while the settings
     * call is answered normally still pauses sending until the next start.
     */
    fun resumeSending() {
        sendingPaused = false
    }

    /** Events that had to make room and are not yet reported by an event (kept on the device, like the events). */
    private var dropped = 0
    private val droppedKey = "$storeKey:dropped"

    /** The same events by kind: "event|offerwall" (nothing after "|" for an event without an offerwall) to their number. */
    private val droppedBy = LinkedHashMap<String, Int>()
    private val droppedByKey = "$storeKey:dropped_by"
    private var droppedBySaved = false

    init {
        try { dropped = store.get(droppedKey)?.toIntOrNull()?.coerceAtLeast(0) ?: 0 } catch (_: Throwable) { dropped = 0 }
        try {
            store.get(droppedByKey)?.let {
                droppedBySaved = true
                if (it.isNotEmpty()) addCounts(JSONObject(it))
            }
        } catch (_: Throwable) {
            droppedBy.clear()
        }
        try {
            val saved = store.get(storeKey)
            if (!saved.isNullOrEmpty()) {
                // Saved text that cannot be read as a whole: the events at its front that are complete stay. The others
                // are counted and reported by the next event, like events that had to make room.
                val lost = SavedEvents.read(saved, items)
                if (lost > 0) {
                    dropped += lost
                    droppedBy[SavedEvents.UNREADABLE] = (droppedBy[SavedEvents.UNREADABLE] ?: 0) + lost
                    persistLocked()
                    Log.d("events: $lost saved events could not be read; the next event reports their number")
                }
            }
        } catch (t: Throwable) {
            Log.d("events: the saved events could not be read ($t)")
        }
    }

    fun size(): Int = synchronized(lock) { items.size }

    fun add(decisionId: String?, event: String, wall: String?, detail: Map<String, Any?>?) {
        try {
            val d = JSONObject()
            detail?.forEach { (k, v) -> if (v != null) d.put(k, v) }
            d.put("eid", UUID.randomUUID().toString())
            val o = JSONObject()
            o.put("decision_id", decisionId ?: JSONObject.NULL)
            o.put("event", event)
            o.put("wall", wall ?: JSONObject.NULL)
            o.put("detail", d)
            o.put("client_ts", System.currentTimeMillis())
            val size: Int
            synchronized(lock) {
                // Make room first, so that this event already reports the events that had to go for it.
                while (items.size >= MAX_STORED) noteDropped(items.removeAt(0))
                if (dropped > 0) {
                    d.put(DROPPED_FIELD, dropped)
                    dropped = 0
                }
                if (droppedBy.isNotEmpty()) {
                    val by = JSONObject()
                    for ((kind, n) in droppedBy) by.put(kind, n)
                    d.put(DROPPED_BY_FIELD, by)
                    droppedBy.clear()
                }
                items.add(o)
                persistLocked()
                size = items.size
            }
            if (sendingPaused) return
            val s = settings()
            if (size >= s.batch) flush() else scheduleFlush(s.flushSec * 1000L)
        } catch (t: Throwable) {
            Log.d("events: could not record $event ($t)")
        }
    }

    /** Sends what is waiting, in the background. Safe to call at any time. */
    fun flush() {
        synchronized(lock) {
            if (flushing || sendingPaused || items.isEmpty()) return
            flushing = true
        }
        try {
            executor.execute {
                try { drain() } catch (t: Throwable) { Log.d("events: send failed ($t)") } finally {
                    synchronized(lock) { flushing = false }
                }
            }
        } catch (t: Throwable) {
            synchronized(lock) { flushing = false }
        }
    }

    /**
     * Sends what is waiting on the calling thread, once, and returns how many events still wait.
     * For the events of another app ID, which are sent once per app start (OtherAppEvents).
     */
    fun sendNow(): Int {
        synchronized(lock) {
            if (flushing || items.isEmpty()) return items.size
            flushing = true
        }
        try { drain() } catch (t: Throwable) { Log.d("events: send failed ($t)") } finally {
            synchronized(lock) { flushing = false }
        }
        return size()
    }

    private fun drain() {
        var limit = if (startWithOne) 1 else MAX_BATCH
        var refusedAlone = 0
        while (true) {
            val id = identity() ?: return
            val maxBytes = settings().maxBytes
            val batch = ArrayList<JSONObject>()
            val body = synchronized(lock) { bodyLocked(id, limit, maxBytes, batch) }
            if (batch.isEmpty()) return
            val r = try { send(body) } catch (t: Throwable) { HttpResult(-1, null, t) }
            when {
                // Only 204 means "received". A 200 comes from somewhere else (for example a page another address leads to).
                r.status == 204 -> {
                    remove(batch)
                    refusedAlone = 0
                    if (batch.size == 1) {
                        limit = MAX_BATCH
                        startWithOne = false
                    }
                }
                r.status == 400 || r.status == 413 -> {
                    Log.d("events: kept on this device and sent again (HTTP ${r.status})")
                    if (batch.size > 1) {
                        limit = (batch.size + 1) / 2
                    } else {
                        // Refused on its own: it goes to the end of the queue, so that the events behind it are not held up.
                        val waiting = moveToEnd(batch[0])
                        refusedAlone++
                        limit = 1
                        if (refusedAlone >= 2 || waiting <= 1) {
                            // Two in a row (or the only one): the server is taken to be at fault. Try again later, one event at a time.
                            startWithOne = true
                            scheduleFlush(settings().flushSec * 1000L)
                            return
                        }
                    }
                }
                ServerAnswer.keyRejected(r) -> {
                    // The batch stays. A server that answers 404 by mistake for a while must not cost any event.
                    sendingPaused = true
                    Log.d("events: waiting for a matching app ID and app key")
                    return
                }
                else -> {
                    // Another 404, 200, a redirect, 429, 503, other errors, or no network: keep the events and try again later.
                    ServerAnswer.logRedirect(r)
                    scheduleFlush(settings().flushSec * 1000L)
                    return
                }
            }
        }
    }

    /**
     * The request body for the first events of the queue: at most [limit] events, and the whole body (app, key and
     * events together, counted in UTF-8 bytes) at most [maxBytes]. One event always goes in, also when it alone is larger.
     * The events that went in are added to [batch].
     */
    private fun bodyLocked(id: Pair<String, String>, limit: Int, maxBytes: Long, batch: MutableList<JSONObject>): String {
        val sb = StringBuilder("{\"app\":").append(JSONObject.quote(id.first)).append(",\"key\":").append(JSONObject.quote(id.second)).append(",\"events\":[")
        var bytes = utf8Length(sb) + 2L
        for (e in items) {
            if (batch.size >= limit) break
            val text = e.toString()
            val more = utf8Length(text) + if (batch.isEmpty()) 0 else 1
            if (batch.isNotEmpty() && bytes + more > maxBytes) break
            if (batch.isNotEmpty()) sb.append(',')
            sb.append(text)
            bytes += more
            batch.add(e)
        }
        return sb.append("]}").toString()
    }

    private fun utf8Length(text: CharSequence): Int = text.toString().toByteArray(Charsets.UTF_8).size

    private fun remove(sent: List<JSONObject>) {
        synchronized(lock) {
            for (e in sent) {
                val i = items.indexOfFirst { it === e }
                if (i >= 0) items.removeAt(i)
            }
            persistLocked()
        }
    }

    /** Moves an event to the end of the queue and returns how many events wait. Every event has its own client_ts, so the order may change. */
    private fun moveToEnd(event: JSONObject): Int = synchronized(lock) {
        val i = items.indexOfFirst { it === event }
        if (i >= 0 && i != items.size - 1) {
            items.removeAt(i)
            items.add(event)
            persistLocked()
        }
        items.size
    }

    /** An event has to make room: it is counted, together with what it was going to report itself. */
    private fun noteDropped(event: JSONObject) {
        dropped += 1 + carried(event)
        val kind = event.optString("event", "") + "|" + (if (event.isNull("wall")) "" else event.optString("wall", ""))
        droppedBy[kind] = (droppedBy[kind] ?: 0) + 1
        try { event.optJSONObject("detail")?.optJSONObject(DROPPED_BY_FIELD)?.let { addCounts(it) } } catch (_: Throwable) { }
    }

    private fun addCounts(by: JSONObject) {
        val keys = by.keys()
        while (keys.hasNext()) {
            val kind = keys.next()
            val n = by.optInt(kind, 0)
            if (n > 0) droppedBy[kind] = (droppedBy[kind] ?: 0) + n
        }
    }

    /** The number of dropped events that [event] was going to report. */
    private fun carried(event: JSONObject): Int =
        try { (event.optJSONObject("detail")?.optInt(DROPPED_FIELD, 0) ?: 0).coerceAtLeast(0) } catch (_: Throwable) { 0 }

    private fun scheduleFlush(delayMs: Long) {
        synchronized(lock) {
            if (scheduled) return
            scheduled = true
        }
        try {
            schedule(delayMs, Runnable {
                synchronized(lock) { scheduled = false }
                flush()
            })
        } catch (t: Throwable) {
            synchronized(lock) { scheduled = false }
        }
    }

    private fun persistLocked() {
        val arr = JSONArray()
        for (e in items) arr.put(e)
        store.put(storeKey, arr.toString())
        if (dropped > 0) store.put(droppedKey, dropped.toString()) else store.remove(droppedKey)
        if (droppedBy.isNotEmpty()) {
            val by = JSONObject()
            for ((kind, n) in droppedBy) by.put(kind, n)
            store.put(droppedByKey, by.toString())
            droppedBySaved = true
        } else if (droppedBySaved) {
            store.remove(droppedByKey)
            droppedBySaved = false
        }
    }

    private companion object {
        const val MAX_STORED = 500
        const val MAX_BATCH = 100
        const val DROPPED_FIELD = "queue_dropped"
        const val DROPPED_BY_FIELD = "queue_dropped_by"
    }
}
