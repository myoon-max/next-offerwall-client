package io.nextwavelab.nextofferwall.internal

import java.util.concurrent.Executor

/**
 * Events recorded under an app ID the app no longer passes to init. Without this they would wait on the device for good.
 * Next to the events of an app ID the key they were recorded with is saved ("events:<app ID>:key"). At an app start
 * with another app ID they are sent once, with their own app ID and key:
 *  - everything accepted (204): the events and the key are removed.
 *  - anything else (the server does not know that app any more, no network): they stay and are tried at the next start.
 * Events saved by version 1.0.0 have no key next to them and stay as they are.
 */
internal object OtherAppEvents {
    private const val PREFIX = "events:"
    private const val KEY_SUFFIX = ":key"

    fun keyName(appId: String): String = PREFIX + appId + KEY_SUFFIX

    /** Saves the key the events of [appId] are recorded with. */
    fun remember(store: KeyValueStore, appId: String, appKey: String) {
        try {
            if (store.get(keyName(appId)) != appKey) store.put(keyName(appId), appKey)
        } catch (_: Throwable) {
        }
    }

    /** The app IDs other than [current] that have a saved key, with that key. */
    fun others(store: KeyValueStore, current: String): List<Pair<String, String>> {
        val out = ArrayList<Pair<String, String>>()
        for (name in store.keys().sorted()) {
            if (!name.startsWith(PREFIX) || !name.endsWith(KEY_SUFFIX) || name.length <= PREFIX.length + KEY_SUFFIX.length) continue
            val id = name.substring(PREFIX.length, name.length - KEY_SUFFIX.length)
            if (id == current) continue
            val key = store.get(name)
            if (!key.isNullOrEmpty()) out.add(Pair(id, key))
        }
        return out
    }

    /** Sends the events of every other app ID once, on the calling thread. */
    fun sendOnce(store: KeyValueStore, current: String, send: (json: String) -> HttpResult, settings: () -> QueueSettings) {
        val here = Executor { it.run() }
        for ((id, key) in others(store, current)) {
            val line = PREFIX + id
            // Nothing is scheduled for later: one try per app start.
            val queue = EventQueue(store, line, here, { _, _ -> }, send, { Pair(id, key) }, settings)
            val left = queue.sendNow()
            if (left == 0) {
                store.remove(line)
                store.remove(keyName(id))
                Log.d("events of the app ID used before: sent")
            } else {
                Log.d("events of the app ID used before: $left kept for the next app start")
            }
        }
    }
}
