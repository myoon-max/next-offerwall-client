package io.nextwavelab.nextofferwall.internal

import android.content.Context

internal interface KeyValueStore {
    fun get(key: String): String?
    fun put(key: String, value: String)
    fun remove(key: String)
    fun clear()
}

/** Small private storage for the last settings and events that were not sent yet. No user data besides events. */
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

    private companion object {
        const val NAME = "io.nextwavelab.nextofferwall"
    }
}
