package io.nextwavelab.nextofferwall.internal

import org.json.JSONObject

/** How an answer of the three server calls (settings, decide, events) is read, in one place for all three. */
internal object ServerAnswer {
    private const val UNKNOWN_KEY = "unknown app or key"

    /**
     * True only for the server's own "it does not know this app ID or app key" answer: HTTP 404 with a JSON body whose
     * "error" is exactly that text. Any other 404 (a page of the hosting company, an empty body, another JSON) comes
     * from a deployment or domain mistake and is handled like a server that cannot be reached.
     */
    fun keyRejected(r: HttpResult): Boolean {
        if (r.status != 404) return false
        val body = r.body ?: return false
        return try { JSONObject(body).opt("error") == UNKNOWN_KEY } catch (_: Throwable) { false }
    }

    /** The server calls never follow a redirect. One log line tells the developer what to look at; nothing else changes. */
    fun logRedirect(r: HttpResult) {
        if (r.status in 300..399) Log.d("redirect (HTTP ${r.status}): update NextOfferwall to the latest version, or check baseUrl")
    }
}
