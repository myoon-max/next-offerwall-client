package io.nextwavelab.nextofferwall.internal

import java.security.MessageDigest
import java.util.Locale

/**
 * Advertising ID handling (GAID on Android).
 * The raw value never leaves the device towards our server: the server receives SHA-256 of the
 * trimmed, lower-cased value. The raw value is only placed into the offerwall's own page address.
 */
internal object AdId {
    const val ZERO = "00000000-0000-0000-0000-000000000000"
    private val UUID = Regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")

    enum class Status { MISSING, INVALID, LIMITED, OK }

    class Parsed(val status: Status, val raw: String?, val hash: String?)

    fun parse(input: String?): Parsed {
        val v = (input ?: "").trim().lowercase(Locale.ROOT)
        if (v.isEmpty()) return Parsed(Status.MISSING, null, null)
        if (!UUID.matches(v)) return Parsed(Status.INVALID, null, null)
        if (v == ZERO) return Parsed(Status.LIMITED, null, null)
        return Parsed(Status.OK, v, sha256Hex(v))
    }

    fun sha256Hex(value: String): String {
        val bytes = MessageDigest.getInstance("SHA-256").digest(value.toByteArray(Charsets.UTF_8))
        val sb = StringBuilder(bytes.size * 2)
        for (b in bytes) {
            val i = b.toInt() and 0xff
            sb.append(HEX[i ushr 4]).append(HEX[i and 0x0f])
        }
        return sb.toString()
    }

    private val HEX = "0123456789abcdef".toCharArray()
}
