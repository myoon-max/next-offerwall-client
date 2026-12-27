package io.nextwavelab.nextofferwall.internal

import java.util.Locale

/** Pieces of log lines that are built from values. */
internal object LogText {
    /** "3 seconds", "1 second", "2.5 seconds": the time the settings give an open call. */
    fun withinSeconds(ms: Long): String {
        val text = if (ms % 1000L == 0L) (ms / 1000L).toString() else String.format(Locale.US, "%.1f", ms / 1000.0)
        return if (text == "1") "1 second" else "$text seconds"
    }

    /** What to do about the open call of the app's default offerwall: it took too long, or it threw. */
    fun defaultOpenCallAdvice(wall: String, timedOut: Boolean, error: String?, ackMs: Long): String =
        if (timedOut) "finish the open call of your default offerwall \"$wall\" within ${withinSeconds(ackMs)}."
        else "check the open call of your default offerwall \"$wall\" ($error)."
}
