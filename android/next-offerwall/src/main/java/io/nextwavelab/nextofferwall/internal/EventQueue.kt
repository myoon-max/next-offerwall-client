package io.nextwavelab.nextofferwall.internal

import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.Executor

/**
 * Open events (tap, decided, fallback, open_called ...) waiting to be sent to POST /api/v1/events.
 * Events are kept on the device until the server answers 204, so a failed send or an app exit loses nothing.
 * The offerwall button never waits for this queue.
 *
 * When the server answers 404 (it does not know the app ID or app key), nothing is thrown away: sending stops until
 * the app starts again, new events keep being stored, and the next start sends them with the key the app has then.
 * One thing ends that pause earlier: the settings call had been refused (404) and is answered again ([resumeSending]).
 *
 * At most [MAX_STORED] events are stored. When older ones have to make room, their number is not lost: the event that
 * is recorded next carries it to the server as "queue_dropped" in its detail.
 */
internal class EventQueue(
    private val store: KeyValueStore,
    private val storeKey: String,
    private val executor: Executor,
    private val schedule: (delayMs: Long, task: Runnable) -> Unit,
    private val send: (json: String) -> HttpResult,
    private val identity: () -> Pair<String, String>?,
    private val settings: () -> Pair<Int, Long>
) {
    private val lock = Any()
    private val items = ArrayList<JSONObject>()
    private var flushing = false
    private var scheduled = false

    /** True after a 404 answer: nothing more is sent until the app starts again or [resumeSending]. Events are still stored. */
    @Volatile
    private var sendingPaused = false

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

    init {
        try { dropped = store.get(droppedKey)?.toIntOrNull()?.coerceAtLeast(0) ?: 0 } catch (_: Throwable) { dropped = 0 }
        try {
            val saved = store.get(storeKey)
            if (!saved.isNullOrEmpty()) {
                val arr = JSONArray(saved)
                for (i in 0 until arr.length()) arr.optJSONObject(i)?.let { items.add(it) }
            }
        } catch (_: Throwable) {
            store.remove(storeKey)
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
                while (items.size >= MAX_STORED) dropped += 1 + carried(items.removeAt(0))
                if (dropped > 0) {
                    d.put(DROPPED_FIELD, dropped)
                    dropped = 0
                }
                items.add(o)
                persistLocked()
                size = items.size
            }
            if (sendingPaused) return
            val (batch, flushSec) = settings()
            if (size >= batch) flush() else scheduleFlush(flushSec * 1000L)
        } catch (t: Throwable) {
            Log.e("events: could not record $event", t)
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
                try { drain() } catch (t: Throwable) { Log.e("events: send failed", t) } finally {
                    synchronized(lock) { flushing = false }
                }
            }
        } catch (t: Throwable) {
            synchronized(lock) { flushing = false }
        }
    }

    private fun drain() {
        while (true) {
            val id = identity() ?: return
            val batch: List<JSONObject> = synchronized(lock) { ArrayList(items.subList(0, minOf(items.size, MAX_BATCH))) }
            if (batch.isEmpty()) return
            val arr = JSONArray()
            for (e in batch) arr.put(e)
            val body = JSONObject().put("app", id.first).put("key", id.second).put("events", arr).toString()
            val r = try { send(body) } catch (t: Throwable) { HttpResult(-1, null, t) }
            when {
                r.status == 204 || r.status == 200 -> remove(batch)
                r.status == 400 || r.status == 413 -> {
                    Log.w("events: the server refused a batch (HTTP ${r.status}); it was dropped")
                    remove(batch, keepCarried = true)
                }
                r.status == 404 -> {
                    // The batch stays. A server that answers 404 by mistake for a while must not cost any event.
                    sendingPaused = true
                    Log.w("events: the server did not accept the app ID or app key (HTTP 404). The events stay on this device and are sent after the next start of the app.")
                    return
                }
                else -> {
                    // 503, other errors, or no network: keep the events and try again later.
                    scheduleFlush(settings().second * 1000L)
                    return
                }
            }
        }
    }

    /** [keepCarried]: the removed events did not reach the server, so the numbers they carried must be reported again. */
    private fun remove(sent: List<JSONObject>, keepCarried: Boolean = false) {
        synchronized(lock) {
            for (e in sent) {
                val i = items.indexOfFirst { it === e }
                if (i >= 0) {
                    items.removeAt(i)
                    if (keepCarried) dropped += carried(e)
                }
            }
            persistLocked()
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
    }

    private companion object {
        const val MAX_STORED = 500
        const val MAX_BATCH = 100
        const val DROPPED_FIELD = "queue_dropped"
    }
}
