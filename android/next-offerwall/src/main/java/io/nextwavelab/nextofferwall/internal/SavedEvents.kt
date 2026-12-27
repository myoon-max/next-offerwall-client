package io.nextwavelab.nextofferwall.internal

import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener

/** Reads the events saved on the device. Text that is damaged (for example cut off while it was written) costs as little as possible. */
internal object SavedEvents {
    /** The kind under which events that could not be read are reported in "queue_dropped_by". */
    const val UNREADABLE = "unreadable|"

    /**
     * Adds the events that can be read to [into] and returns how many could not be read (0 when the text is whole).
     * Damaged text: the complete events at its front are kept. The others are counted by the "eid" every event has;
     * when that gives nothing, 1.
     */
    fun read(text: String, into: MutableList<JSONObject>): Int {
        try {
            val arr = JSONArray(text)
            var other = 0
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i)
                if (o != null) into.add(o) else other++
            }
            return other
        } catch (_: Throwable) {
        }
        var kept = 0
        try {
            val t = JSONTokener(text)
            if (t.nextClean() == '[') {
                while (true) {
                    val v = t.nextValue()   // throws at the first event that is not complete
                    if (v !is JSONObject) break
                    into.add(v)
                    kept++
                    if (t.nextClean() != ',') break
                }
            }
        } catch (_: Throwable) {
        }
        return maxOf(1, count(text, "\"eid\":") - kept)
    }

    private fun count(text: String, part: String): Int {
        var n = 0
        var i = text.indexOf(part)
        while (i >= 0) {
            n++
            i = text.indexOf(part, i + part.length)
        }
        return n
    }
}
