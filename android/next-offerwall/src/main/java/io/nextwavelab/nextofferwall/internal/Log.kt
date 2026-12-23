package io.nextwavelab.nextofferwall.internal

/** Developer-facing log lines. All messages are in English. Never throws. */
internal object Log {
    private const val TAG = "NextOfferwall"

    @Volatile
    var verbose: Boolean = false

    fun d(message: String) {
        if (!verbose) return
        try { android.util.Log.d(TAG, message) } catch (_: Throwable) { }
    }

    fun w(message: String) {
        try { android.util.Log.w(TAG, message) } catch (_: Throwable) { }
    }

    fun e(message: String, error: Throwable? = null) {
        try {
            if (error != null) android.util.Log.e(TAG, message, error) else android.util.Log.e(TAG, message)
        } catch (_: Throwable) { }
    }
}
