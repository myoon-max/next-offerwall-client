package io.nextwavelab.nextofferwall.internal

import android.content.Context

internal interface KeyValueStore {
    fun get(key: String): String?
    fun put(key: String, value: String)
    fun remove(key: String)
    fun clear()
    /** The names of everything that is saved. */
    fun keys(): Set<String>
}

/**
 * Small private storage for the last settings and events that were not sent yet. No user data besides events.
 * Next to the events of an app ID is the app key they were recorded with (the key the app passes to init).
 */
internal class PrefsStore(context: Context) : KeyValueStore {
    private val prefs = context.applicationContext.getSharedPreferences(NAME, Context.MODE_PRIVATE)

    override fun get(key: String): String? = try { prefs.getString(key, null) } catch (_: Throwable) { null }

    override fun put(key: String, value: String) {
        try { prefs.edit().putString(key, value).apply() } catch (_: Throwable) { }
    }

    override fun remove(key: String) {
        try { prefs.edit().remove(key).apply() } catch (_: Throwable) { }
    }

    override fun clear() {
        try { prefs.edit().clear().apply() } catch (_: Throwable) { }
    }

    override fun keys(): Set<String> = try { HashSet(prefs.all.keys) } catch (_: Throwable) { emptySet() }

    private companion object {
        const val NAME = "io.nextwavelab.nextofferwall"
    }
}
