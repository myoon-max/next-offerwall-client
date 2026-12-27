package io.nextwavelab.nextofferwall

import android.app.Activity
import android.content.Context
import io.nextwavelab.nextofferwall.internal.Core
import io.nextwavelab.nextofferwall.internal.Log

/** Opens an offerwall you already integrated. Receives the Activity that was passed to [NextOfferwall.show]. */
fun interface SdkWallOpener {
    fun open(activity: Activity)
}

/**
 * Optional. Passes the decision ID to an offerwall that accepts a custom tag, right before that offerwall opens.
 * It is called with an empty string when the offerwall opens without a decision, so an old tag is never reused.
 */
fun interface DecisionTagger {
    fun tag(decisionId: String)
}

/** Optional settings for [NextOfferwall.init]. */
class NextOfferwallOptions @JvmOverloads constructor(
    /** Server address. Change it only for tests against a local mock server. Leave it out of release builds. */
    val baseUrl: String = NextOfferwall.DEFAULT_BASE_URL,
    /** Prints detailed log lines with the tag "NextOfferwall". */
    val debugLogging: Boolean = false
)

/**
 * NEXT Offerwall Mediation.
 *
 * It asks the server which offerwall to open for this tap and opens it:
 * a web page offerwall in its own full-screen screen, or an offerwall you already
 * integrated, through the open call you registered. When none is chosen, your default offerwall opens.
 *
 * ```
 * NextOfferwall.init(context, appId = "YOUR_APP_ID", appKey = "YOUR_APP_KEY")
 * NextOfferwall.setUserId(userId)
 * NextOfferwall.setAdvertisingId(gaid)
 * NextOfferwall.registerSdkWall("tapjoy", isDefault = true) { activity -> /* the open call your app already uses */ }
 * NextOfferwall.show(activity, "main")
 * ```
 */
object NextOfferwall {
    const val VERSION = "1.0.1"
    const val DEFAULT_BASE_URL = "https://nextofferwall.com"

    /** Call once when the app starts. Loads the remote settings in the background. */
    @JvmStatic
    @JvmOverloads
    fun init(context: Context, appId: String, appKey: String, options: NextOfferwallOptions? = null) {
        try {
            Core.init(context, appId, appKey, options)
        } catch (t: Throwable) {
            Log.e("init failed; the default offerwall will open", t)
        }
    }

    /** Your own user ID, unchanged. It is passed to the offerwall as is. Required. */
    @JvmStatic
    fun setUserId(userId: String?) {
        try { Core.setUserId(userId) } catch (t: Throwable) { Log.e("setUserId failed", t) }
    }

    /**
     * The device advertising ID (GAID). Required.
     * If the user turned off ad tracking, pass the all-zero value the system gives you, as is.
     */
    @JvmStatic
    fun setAdvertisingId(advertisingId: String?) {
        try { Core.setAdvertisingId(advertisingId) } catch (t: Throwable) { Log.e("setAdvertisingId failed", t) }
    }

    /**
     * Registers the open call of an offerwall your app already integrated.
     * Mark the offerwall your button opens today with isDefault = true: it opens whenever a decision is not available.
     */
    @JvmStatic
    @JvmOverloads
    fun registerSdkWall(wall: String, isDefault: Boolean = false, opener: SdkWallOpener) {
        try { Core.registerSdkWall(wall, isDefault, opener) } catch (t: Throwable) { Log.e("registerSdkWall failed", t) }
    }

    /** Optional. See [DecisionTagger]. */
    @JvmStatic
    fun setTag(wall: String, tagger: DecisionTagger) {
        try { Core.setTag(wall, tagger) } catch (t: Throwable) { Log.e("setTag failed", t) }
    }

    /**
     * Call from your offerwall button. Opens the chosen offerwall, or your default offerwall when none is chosen.
     * Taps made while a decision is on its way are ignored.
     *
     * If your own open call throws:
     * - when it is called directly inside this call (no server answer was needed), the error reaches you unchanged,
     *   exactly as before the integration;
     * - when it is called after the server was asked, the error is logged and reported and nothing is thrown,
     *   because your button code is no longer on the call stack to handle it.
     *
     * An app with more than one offerwall button passes [defaultWall]: the name of the offerwall this button opened
     * before the integration. That offerwall opens for this button whenever a decision is not available
     * (instead of the one marked isDefault). Leave it out for an app with one button.
     *
     * ```
     * NextOfferwall.show(activity, placement = "p2", defaultWall = "tapjoy")
     * ```
     */
    @JvmStatic
    @JvmOverloads
    fun show(activity: Activity, placement: String = "default", defaultWall: String? = null) {
        Core.show(activity, placement, defaultWall)
    }
}
