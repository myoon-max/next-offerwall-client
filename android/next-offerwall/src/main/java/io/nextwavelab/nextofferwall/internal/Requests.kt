package io.nextwavelab.nextofferwall.internal

import io.nextwavelab.nextofferwall.NextOfferwall

/** The addresses of the settings and decide requests. */
internal object Requests {
    private const val AD_PARAM = "gaid_hash"
    private const val AD_LIMITED_PARAM = "ad_limited"

    /** "slots" comes last in both: the advertising ID placeholders this version can fill (UrlTemplate.AD_SLOTS). */
    private fun slots(): String = "&slots=" + UrlTemplate.SLOTS_PARAM

    fun configUrl(baseUrl: String, appId: String, appKey: String, version: String = NextOfferwall.VERSION): String =
        "$baseUrl/api/v1/config?app=${UrlTemplate.encode(appId)}&key=${UrlTemplate.encode(appKey)}" +
            "&os=android&sdk_ver=${UrlTemplate.encode(version)}" + slots()

    /** [registered]: the names of the offerwalls the app registered an open call for, sorted and joined with commas. */
    fun decideUrl(
        baseUrl: String, appId: String, appKey: String, placement: String, tapDefault: String?, userId: String, ad: AdId.Parsed,
        registered: String, version: String = NextOfferwall.VERSION
    ): String {
        val sb = StringBuilder(baseUrl).append("/api/v1/decide?app=").append(UrlTemplate.encode(appId))
            .append("&key=").append(UrlTemplate.encode(appKey))
        if (placement.isNotEmpty()) sb.append("&placement=").append(UrlTemplate.encode(placement))
        // The offerwall this button opened before the integration. The server answers with it when it does not decide.
        if (tapDefault != null) sb.append("&placement_default=").append(UrlTemplate.encode(tapDefault))
        sb.append("&user_id=").append(UrlTemplate.encode(userId))
            .append("&os=android&sdk_ver=").append(UrlTemplate.encode(version))
        if (ad.status == AdId.Status.OK) sb.append('&').append(AD_PARAM).append('=').append(ad.hash)
        else sb.append('&').append(AD_LIMITED_PARAM).append("=1")
        // Always sent, also when empty: the server then never picks an offerwall this app cannot open.
        sb.append("&sdk_walls=").append(registered)
        return sb.append(slots()).toString()
    }
}

/** The server address the app passed in its options, checked. */
internal object BaseUrl {
    class Resolved(
        /** The address to use, without a "/" at the end. */
        val url: String,
        /** The app passed an address of its own (not the built-in one). */
        val custom: Boolean,
        /** The app passed something that is not an http(s) address; the built-in address is used. */
        val refused: Boolean
    )

    fun resolve(value: String?, builtIn: String): Resolved {
        val v = (value ?: "").trim().trimEnd('/')
        if (v == builtIn.trim().trimEnd('/')) return Resolved(builtIn, false, false)
        val http = v.startsWith("https://", ignoreCase = true) || v.startsWith("http://", ignoreCase = true)
        if (!http) return Resolved(builtIn, false, true)
        return Resolved(v, true, false)
    }

    /**
     * The address for Android 7.0 and lower (API 24 and lower). It is the same server. The system TLS of Android 7.0
     * cannot connect to [NextOfferwall.DEFAULT_BASE_URL] (the handshake fails); Android 7.1.1 and later can.
     */
    const val UP_TO_ANDROID_7_0 = "https://next-offerwall.vercel.app"
    private const val LAST_API_WITH_THE_OLD_ADDRESS = 24

    /** The address this device uses when the app passes none: [sdkInt] is Build.VERSION.SDK_INT. */
    fun builtIn(sdkInt: Int): String =
        if (sdkInt <= LAST_API_WITH_THE_OLD_ADDRESS) UP_TO_ANDROID_7_0 else NextOfferwall.DEFAULT_BASE_URL

    /**
     * The address of the options on a device with this API level. NextOfferwallOptions has
     * [NextOfferwall.DEFAULT_BASE_URL] as its default, so that value is "no address of the app's own" on every
     * device: the device's built-in address is used and nothing is logged. Any other address is used as it is.
     */
    fun resolve(value: String?, sdkInt: Int): Resolved {
        val own = builtIn(sdkInt)
        val v = (value ?: "").trim().trimEnd('/')
        if (v == NextOfferwall.DEFAULT_BASE_URL) return Resolved(own, false, false)
        return resolve(value, own)
    }
}
