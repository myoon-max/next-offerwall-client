package io.nextwavelab.nextofferwall.internal

import java.net.URLEncoder
import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction
import java.util.Locale

/** Fills the placeholders of an offerwall page address on the device. */
internal object UrlTemplate {
    /** Same result as JavaScript encodeURIComponent for the characters that matter in a URL. */
    fun encode(value: String): String =
        URLEncoder.encode(value, "UTF-8").replace("+", "%20")

    private val DECISION_SLOT = Regex("([?&])[A-Za-z0-9_-]+=\\{decision_id\\}(&|$)")
    /**
     * The advertising ID placeholders this version fills. The one list for filling an address, for finding a
     * placeholder in it, and for telling the server which ones this version knows ([SLOTS_PARAM]).
     */
    val AD_SLOTS: List<String> = listOf("gaid", "idfa", "ad_id", "ad_id_32", "ad_id_upper", "ad_id_32_upper")

    /** The value of "slots" in the settings and decide requests. */
    val SLOTS_PARAM: String = AD_SLOTS.joinToString(",")

    private val AD_SLOT = Regex("\\{(" + AD_SLOTS.joinToString("|") + ")\\}")

    internal fun dropDecisionSlot(template: String): String =
        DECISION_SLOT.replace(template) { m -> if (m.groupValues[2].isNotEmpty()) m.groupValues[1] else "" }.trimEnd('?', '&')

    private class Parts(val base: String, val query: String, val hash: String)

    /** The address split at the first "?" and the first "#" after it. null when there is no "?". */
    private fun parts(url: String): Parts? {
        val q = url.indexOf('?')
        if (q < 0) return null
        val h = url.indexOf('#', q)
        return Parts(url.substring(0, q), if (h < 0) url.substring(q + 1) else url.substring(q + 1, h), if (h < 0) "" else url.substring(h))
    }

    /** Percent-decoding that fails (null) on anything that is not valid, the way the server's decoding does. */
    private fun strictDecode(text: String): String? {
        if (text.indexOf('%') < 0) return text
        val out = StringBuilder(text.length)
        var i = 0
        while (i < text.length) {
            if (text[i] != '%') { out.append(text[i]); i++; continue }
            val bytes = ArrayList<Byte>()
            while (i < text.length && text[i] == '%') {
                if (i + 2 >= text.length) return null
                val hi = Character.digit(text[i + 1], 16)
                val lo = Character.digit(text[i + 2], 16)
                if (hi < 0 || lo < 0) return null
                bytes.add(((hi shl 4) or lo).toByte())
                i += 3
            }
            try {
                val decoder = Charsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT)
                out.append(decoder.decode(ByteBuffer.wrap(bytes.toByteArray())))
            } catch (_: Throwable) {
                return null
            }
        }
        return out.toString()
    }

    /** The name of one "name=value" piece of an address, read the same way the server reads it. */
    internal fun paramName(piece: String): String {
        val key = piece.substringBefore('=')
        return strictDecode(key.replace('+', ' ')) ?: key
    }

    /**
     * Removes the named parameters from an address. Other parameters, their order, placeholders and the part after "#" stay.
     * Same rule as the server uses for a user who limited ad tracking, so both produce the same address.
     */
    internal fun dropParams(url: String, names: List<String>): String {
        if (url.isEmpty() || names.isEmpty()) return url
        val p = parts(url) ?: return url
        val keep = p.query.split('&').filter { it.isNotEmpty() && !names.contains(paramName(it)) }
        return p.base + (if (keep.isNotEmpty()) "?" + keep.joinToString("&") else "") + p.hash
    }

    /** What one placeholder of [AD_SLOTS] is filled with on Android. */
    private fun adValue(slot: String, raw: String): String = when (slot) {
        "gaid", "ad_id" -> raw
        "ad_id_32" -> raw.replace("-", "")
        "ad_id_upper" -> raw.uppercase(Locale.ROOT)
        "ad_id_32_upper" -> raw.uppercase(Locale.ROOT).replace("-", "")
        else -> ""   // {idfa}: nothing on Android
    }

    private fun fillAd(text: String, raw: String): String {
        var out = text
        for (slot in AD_SLOTS) out = out.replace("{$slot}", adValue(slot, raw))
        return out
    }

    /** Removes every parameter whose value is an advertising ID placeholder that would be filled with nothing. Unchanged when there is none. */
    private fun dropEmptyAdSlots(url: String, raw: String): String {
        val p = parts(url) ?: return url
        val keep = ArrayList<String>()
        var dropped = false
        for (piece in p.query.split('&')) {
            val value = piece.substring(piece.indexOf('=') + 1)
            if (AD_SLOT.containsMatchIn(value) && fillAd(value, raw).isEmpty()) dropped = true else keep.add(piece)
        }
        if (!dropped) return url
        val rest = keep.filter { it.isNotEmpty() }
        return p.base + (if (rest.isNotEmpty()) "?" + rest.joinToString("&") else "") + p.hash
    }

    /**
     * {user_id}  the app's own user ID, unchanged
     * {gaid}     the advertising ID on Android
     * {idfa}     nothing on Android
     * {ad_id}    same value as {gaid} on Android
     * {ad_id_32}        the advertising ID without hyphens (32 characters, lower case)
     * {ad_id_upper}     the advertising ID in upper case (36 characters, with hyphens)
     * {ad_id_32_upper}  the advertising ID in upper case without hyphens (32 characters)
     * {decision_id} normally filled by the server already; filled here only if it is still present
     *
     * No empty advertising ID is ever sent to an offerwall:
     *  - without an advertising ID (not set, not valid, or ad tracking limited) the parameters the server listed for this
     *    address (adIdParams) are removed;
     *  - a parameter whose advertising ID placeholder would be filled with nothing is removed, with or without that list.
     * With an advertising ID and placeholders for this platform, the address is filled exactly as before.
     */
    fun fill(template: String, userId: String, ad: AdId.Parsed, decisionId: String?, adIdParams: List<String> = emptyList()): String {
        val raw = if (ad.status == AdId.Status.OK) encode(ad.raw ?: "") else ""
        // Without a decision, the parameter that carries the decision ID is removed, the same way the server does it.
        var base = if (decisionId.isNullOrEmpty()) dropDecisionSlot(template) else template
        if (raw.isEmpty()) base = dropParams(base, adIdParams)
        base = dropEmptyAdSlots(base, raw)
        return fillAd(base.replace("{user_id}", encode(userId)), raw)
            .replace("{decision_id}", encode(decisionId ?: ""))
    }
}
