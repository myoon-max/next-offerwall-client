package io.nextwavelab.nextofferwall.layer

import android.app.Activity
import io.nextwavelab.nextofferwall.internal.Core
import io.nextwavelab.nextofferwall.internal.Log

/**
 * One request to open an offerwall whose open call lives in Unity, Flutter or React Native code.
 *
 * Answer it once, from any thread, within the time the server set (open_ack_timeout_ms):
 * [opened] when the app's open call has run, [failed] when it threw or is not there.
 * Without an answer in time the default offerwall opens instead, and an answer that arrives later opens nothing.
 */
class LayerOpenRequest internal constructor(
    /** Identifies this request in [NextOfferwallLayer.opened], [NextOfferwallLayer.failed] and [LayerOpenCancelListener]. */
    val id: Long,
    /** The name the offerwall was registered with. */
    val wall: String,
    /** The decision ID to hand to the app's tag call before its open call. Empty when the offerwall opens without a decision. */
    val decisionId: String,
    /** The number given to [NextOfferwallLayer.setTag] for this offerwall, or 0 when the app set no tag call for it. */
    val tagToken: Long
) {
    fun opened() = NextOfferwallLayer.opened(id)
    fun failed(reason: String?) = NextOfferwallLayer.failed(id, reason)
}

/** Called on the main thread. It must not block: pass the request on to the other language and return. */
fun interface LayerSdkWallOpener {
    fun open(activity: Activity, request: LayerOpenRequest)
}

/** Told when the wait for an answer ended without one. An open call that has not started yet must be skipped. */
fun interface LayerOpenCancelListener {
    fun onOpenCancelled(requestId: Long, wall: String)
}

/**
 * For the Unity, Flutter and React Native packages of NEXT Offerwall Mediation only.
 *
 * Apps written for Android do not use this: they register their open calls with
 * [io.nextwavelab.nextofferwall.NextOfferwall.registerSdkWall], which opens the offerwall right inside the call.
 * In the three packages the open call runs in another language (C#, Dart, JavaScript) and ends later,
 * so it reports back when it is done.
 */
object NextOfferwallLayer {
    @JvmStatic
    fun registerSdkWall(wall: String, isDefault: Boolean, opener: LayerSdkWallOpener) {
        try { Core.registerLayerSdkWall(wall, isDefault, opener) } catch (t: Throwable) { Log.e("registerSdkWall failed", t) }
    }

    /**
     * Remembers that the app set a tag call for [wall]. The package keeps the call itself under [token] (not 0);
     * every later [LayerOpenRequest] for that offerwall carries the number, and the package runs the call before the open call.
     */
    @JvmStatic
    fun setTag(wall: String, token: Long) {
        try { Core.setLayerTag(wall, token) } catch (t: Throwable) { Log.e("setTag failed", t) }
    }

    @JvmStatic
    fun setOpenCancelListener(listener: LayerOpenCancelListener?) {
        try { Core.setLayerCancelListener(listener) } catch (t: Throwable) { Log.e("setOpenCancelListener failed", t) }
    }

    /** The app's open call for request [requestId] has run. */
    @JvmStatic
    fun opened(requestId: Long) {
        try { Core.layerOpened(requestId) } catch (t: Throwable) { Log.e("opened failed", t) }
    }

    /** The app's open call for request [requestId] threw, or there is none. */
    @JvmStatic
    fun failed(requestId: Long, reason: String?) {
        try { Core.layerFailed(requestId, reason) } catch (t: Throwable) { Log.e("failed failed", t) }
    }
}
