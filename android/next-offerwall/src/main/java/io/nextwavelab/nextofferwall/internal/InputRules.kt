package io.nextwavelab.nextofferwall.internal

/** What the server accepts for two values the app passes in. A value outside is still sent as it is; a log line says what to change. */
internal object InputRules {
    const val USER_ID_MAX = 255
    const val USER_ID_ADVICE = "setUserId: use a user ID of up to 255 characters"
    private val PLACEMENT = Regex("[A-Za-z0-9_.:-]{1,64}")
    private const val SHOWN = 80

    /** Counted as the server counts: in code points, so an emoji is one character. */
    fun userIdTooLong(value: String?): Boolean = value != null && value.codePointCount(0, value.length) > USER_ID_MAX

    /** No user ID: not set, empty, or only spaces. */
    fun noUserId(value: String?): Boolean = value.isNullOrBlank()

    /** The user at the tap and the user now are the same: equal IDs, or no user ID both times. */
    fun sameUser(atTap: String?, now: String?): Boolean =
        if (noUserId(atTap) || noUserId(now)) noUserId(atTap) && noUserId(now) else atTap == now

    const val NO_USER_ID_WEB = "show: call setUserId before show. A web offerwall does not open without a user ID."
    const val USER_CHANGED = "the user changed while the answer was on its way; nothing opens"

    fun placementOk(value: String): Boolean = PLACEMENT.matches(value)

    fun placementAdvice(value: String): String {
        val shown = if (value.codePointCount(0, value.length) > SHOWN) value.substring(0, value.offsetByCodePoints(0, SHOWN)) + "..." else value
        return "show: placement \"$shown\" should be 1-64 characters of A-Z, a-z, 0-9, _ . : -; it is counted as \"default\""
    }
}
