package io.nextwavelab.nextofferwall.internal

/** Developer-facing log lines. All messages are in English. Never throws. */
internal object Log {
    private const val TAG = "NextOfferwall"

    @Volatile
    var verbose: Boolean = false

    /** Where the lines go ("D ...", "W ...", "E ..."). null = the system log. This repository's tests set their own. */
    @Volatile
    var sink: ((String) -> Unit)? = null

    fun d(message: String) {
        if (!verbose) return
        try { sink?.let { it("D $message"); return }; android.util.Log.d(TAG, message) } catch (_: Throwable) { }
    }

    fun w(message: String) {
        try { sink?.let { it("W $message"); return }; android.util.Log.w(TAG, message) } catch (_: Throwable) { }
    }

    fun e(message: String, error: Throwable? = null) {
        try {
            sink?.let { it(if (error != null) "E $message ($error)" else "E $message"); return }
            if (error != null) android.util.Log.e(TAG, message, error) else android.util.Log.e(TAG, message)
        } catch (_: Throwable) { }
    }
}
