package io.nextwavelab.nextofferwall.internal

import android.app.Activity
import android.app.Application
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.nextwavelab.nextofferwall.DecisionTagger
import io.nextwavelab.nextofferwall.NextOfferwall
import io.nextwavelab.nextofferwall.NextOfferwallActivity
import io.nextwavelab.nextofferwall.NextOfferwallOptions
import io.nextwavelab.nextofferwall.SdkWallOpener
import io.nextwavelab.nextofferwall.layer.LayerOpenCancelListener
import io.nextwavelab.nextofferwall.layer.LayerOpenRequest
import io.nextwavelab.nextofferwall.layer.LayerSdkWallOpener
import java.lang.ref.WeakReference
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.ThreadFactory

/** The app's own open call failed. Carries the original error so that show can re-throw it unchanged when it was called directly inside show. */
internal class OpenerFailure(val original: Throwable) : RuntimeException(original)

/**
 * Decision flow. Rule number one: the offerwall button must never be blocked.
 * Whatever goes wrong (settings off, time-out, no network, bad answer, unknown wall), the default offerwall opens.
 */
internal object Core {
    private const val CONFIG_TIMEOUT_MS = 10_000
    private const val CONFIG_RETRY_MS = 60_000L
    private const val REJECTED_RETRY_MS = 3_600_000L
    private const val EVENTS_TIMEOUT_MS = 15_000
    private const val SDK_SCREEN_WINDOW_MS = 30_000L
    private const val AFTER_WEBVIEW_WINDOW_MS = 5_000L
    private val WALL_NAME = Regex("^[a-z0-9_-]{2,32}$")

    private val main = Handler(Looper.getMainLooper())
    private val ioExecutor: ExecutorService = Executors.newCachedThreadPool(threads("next-offerwall-io"))
    private val backgroundExecutor: ExecutorService = Executors.newSingleThreadExecutor(threads("next-offerwall-bg"))

    @Volatile private var app: Application? = null
    @Volatile private var appId: String? = null
    @Volatile private var appKey: String? = null
    @Volatile private var baseUrl: String = BaseUrl.builtIn(Build.VERSION.SDK_INT)
    @Volatile private var userId: String? = null
    @Volatile private var advertisingId: String? = null
    @Volatile private var config: RemoteConfig? = null
    /**
     * The one web offerwall the server gave most recently (settings answer, or a decide answer without a decision).
     * Saved on the device; opened when there is no mediation and the app registered no default offerwall of its own.
     */
    @Volatile private var savedFallback: WallConfig? = null
    /** When the settings are asked for again: on the time since the device started (sleep included), not on the clock the user can set. */
    private val nextConfigFetch = NextCheck { SystemClock.elapsedRealtime() }
    @Volatile private var configFetching = false
    @Volatile private var keyRejected = false
    @Volatile private var generation = 0
    @Volatile private var store: KeyValueStore? = null
    @Volatile private var events: EventQueue? = null
    @Volatile private var localDefault: String? = null
    @Volatile var transport: Transport = UrlConnectionTransport("NextOfferwall/" + NextOfferwall.VERSION + " (Android)")
    @Volatile var configFetchCount = 0
        private set
    @Volatile var traceEnabled = false

    private val sdkWalls = ConcurrentHashMap<String, SdkWallOpener>()
    /** Offerwalls whose open call lives in Unity, Flutter or React Native code. A name is in this map or in sdkWalls, never both. */
    private val layerWalls = ConcurrentHashMap<String, LayerSdkWallOpener>()
    @Volatile private var layerCancelListener: LayerOpenCancelListener? = null
    private val layerTags = ConcurrentHashMap<String, Long>()
    private val taggers = ConcurrentHashMap<String, DecisionTagger>()
    private val trace = ArrayList<String>()

    // Main thread only.
    private var pending: Pending? = null
    private var resumed: WeakReference<Activity>? = null
    private var startedCount = 0
    private var sdkScreen: SdkScreen? = null
    private val sdkScreensShown = ArrayList<SdkScreen>()
    private var afterWebview: AfterWebview? = null
    private var webviewHost: WeakReference<Activity>? = null
    /** The tap's own default offerwall of the web page screen that is open (see Pending.tapDefault). */
    private var webviewTapDefault: String? = null
    /** The user ID at the tap of the web page screen that is open. */
    private var webviewUserId: String? = null
    /** True once an open call (the developer's own, or our web page screen) was made for the current tap. */
    private var openAttempted = false
    private var lifecycleRegistered = false
    /** An open call in Unity, Flutter or React Native code was asked for and has not answered yet. */
    private var awaitingAck: AwaitingAck? = null
    private var ackSeq = 0L
    /** Requests whose wait ended without an answer (request ID to offerwall name), kept to recognise an answer that comes late. */
    private val endedAcks = LinkedHashMap<Long, String>()

    /** tapDefault: the offerwall this button opened before the integration (show's defaultWall), cleaned; null when not given. It stays with the tap until the tap is over. */
    private class Pending(
        val activity: WeakReference<Activity>, val config: RemoteConfig, val userId: String, val ad: AdId.Parsed, val startedAt: Long,
        val tapDefault: String?,
        /** Which app ID and app key the question was asked with (Core.generation at the tap). */
        val generation: Int
    ) {
        var timeout: Runnable? = null
    }

    /** A screen of an integrated offerwall we expect to see (screen_class from the settings), then follow until it closes. */
    private class SdkScreen(val wall: String, val decisionId: String?, val screenClass: String, val at: Long) {
        var activity: WeakReference<Activity>? = null
    }

    private class AfterWebview(
        val host: WeakReference<Activity>, val failedWall: String, val at: Long, val tapDefault: String?, val userId: String?
    )

    private class AwaitingAck(
        val id: Long, val activity: WeakReference<Activity>, val config: RemoteConfig, val wall: String,
        val decisionId: String?, val isDefault: Boolean, val answer: Decision?, val tapDefault: String?,
        /** The user ID when the open call was asked for: the tap's user. */
        val userId: String?
    ) {
        var timeout: Runnable? = null
    }

    private sealed class DefaultWall {
        class Sdk(val wall: String, val opener: SdkWallOpener) : DefaultWall()
        class Layer(val wall: String, val opener: LayerSdkWallOpener) : DefaultWall()
        class Web(val config: WallConfig) : DefaultWall()
    }

    // ------------------------------------------------------------------ setup

    fun init(context: Context, id: String, key: String, options: NextOfferwallOptions?) {
        val application = context.applicationContext as? Application
        if (application == null) {
            Log.e("init: pass an application context")
            return
        }
        val newId = id.trim()
        val newKey = key.trim()
        if (newId.isEmpty() || newKey.isEmpty()) {
            Log.e("init: appId and appKey are required. Copy both from the portal.")
            return
        }
        synchronized(this) {
            if (app != null && appId == newId && appKey == newKey) return
            if (app != null) {
                // init again with another app ID or key in the same run: what is on its way for the old one must not
                // reach the new one (the old events queue stops sending, an old settings answer is dropped), and the
                // settings of the new one are asked for at once.
                generation++
                configFetching = false
                nextConfigFetch.atOnce()
            }
            if (options != null) {
                Log.verbose = options.debugLogging
                val address = BaseUrl.resolve(options.baseUrl, Build.VERSION.SDK_INT)
                baseUrl = address.url
                if (address.refused) Log.e("init: baseUrl must start with https:// or http://. It is ignored.")
                else if (address.custom) Log.w("using a custom baseUrl (${address.url}). Remove it from release builds.")
            }
            appId = newId
            appKey = newKey
            keyRejected = false
            val s = PrefsStore(application)
            store = s
            config = loadSavedConfig(s, "config:$newId")
            savedFallback = WallConfig.parse(s.get("fallback_wall:$newId"))?.takeIf { it.isOpenableWebPage }
            val gen = generation
            events = EventQueue(
                s, "events:$newId", backgroundExecutor,
                { delayMs, task -> main.postDelayed(task, delayMs) },
                { json -> transport.postJson("$baseUrl/api/v1/events", json, EVENTS_TIMEOUT_MS) },
                // Also while the key is refused: the events endpoint decides for itself whether it takes them (it stores
                // events sent with the key from before a key change; for a key it does not know it answers 404, and the
                // queue then keeps them and stops sending until the next start).
                { val a = appId; val k = appKey; if (gen == generation && a != null && k != null) Pair(a, k) else null },
                { val c = config ?: RemoteConfig.BUILT_IN; QueueSettings(c.eventsBatch, c.eventsFlushSec, c.eventsMaxBytes) }
            )
            app = application
            OtherAppEvents.remember(s, newId, newKey)
            val address = baseUrl
            // Events recorded under an app ID the app no longer uses: sent once per app start, with their own app ID and key.
            try {
                ioExecutor.execute {
                    try {
                        OtherAppEvents.sendOnce(s, newId, { json -> transport.postJson("$address/api/v1/events", json, EVENTS_TIMEOUT_MS) }) {
                            val c = config ?: RemoteConfig.BUILT_IN
                            QueueSettings(c.eventsBatch, c.eventsFlushSec, c.eventsMaxBytes)
                        }
                    } catch (t: Throwable) {
                        Log.d("events of another app ID: not sent ($t)")
                    }
                }
            } catch (_: Throwable) {
            }
        }
        runOnMain {
            if (!lifecycleRegistered) {
                application.registerActivityLifecycleCallbacks(lifecycle)
                lifecycleRegistered = true
            }
        }
        fetchConfig()
    }

    fun setUserId(value: String?) {
        userId = value
        if (InputRules.userIdTooLong(value)) Log.w(InputRules.USER_ID_ADVICE)
    }

    fun setAdvertisingId(value: String?) {
        advertisingId = value
    }

    fun registerSdkWall(wall: String, isDefault: Boolean, opener: SdkWallOpener) {
        val name = wall.trim().lowercase(Locale.ROOT)
        if (name.isEmpty()) {
            Log.e("registerSdkWall: the offerwall name is empty")
            return
        }
        if (!WALL_NAME.matches(name)) {
            Log.w("registerSdkWall: \"$wall\" should be 2-32 characters of a-z, 0-9, _ or - to match the name set on the server")
        }
        sdkWalls[name] = opener
        layerWalls.remove(name)
        if (isDefault) localDefault = name
    }

    /** The same as [registerSdkWall], for an open call that runs in another language and reports back later. */
    fun registerLayerSdkWall(wall: String, isDefault: Boolean, opener: LayerSdkWallOpener) {
        val name = wall.trim().lowercase(Locale.ROOT)
        if (name.isEmpty()) {
            Log.e("registerSdkWall: the offerwall name is empty")
            return
        }
        if (!WALL_NAME.matches(name)) {
            Log.w("registerSdkWall: \"$wall\" should be 2-32 characters of a-z, 0-9, _ or - to match the name set on the server")
        }
        layerWalls[name] = opener
        sdkWalls.remove(name)
        if (isDefault) localDefault = name
    }

    fun setLayerTag(wall: String, token: Long) {
        layerTags[wall.trim().lowercase(Locale.ROOT)] = token
    }

    fun setLayerCancelListener(listener: LayerOpenCancelListener?) {
        layerCancelListener = listener
    }

    fun setTag(wall: String, tagger: DecisionTagger) {
        taggers[wall.trim().lowercase(Locale.ROOT)] = tagger
    }

    private fun loadSavedConfig(s: KeyValueStore, key: String): RemoteConfig? {
        val text = s.get(key) ?: return null
        return try { RemoteConfig.parse(text) } catch (_: Throwable) { null }
    }

    private fun fetchConfig() {
        val id = appId ?: return
        val key = appKey ?: return
        synchronized(this) {
            if (configFetching) return
            configFetching = true
            nextConfigFetch.inMs(CONFIG_RETRY_MS)
        }
        val gen = generation
        ioExecutor.execute {
            try {
                val r = transport.get(Requests.configUrl(baseUrl, id, key), CONFIG_TIMEOUT_MS)
                if (gen != generation) return@execute
                val body = r.body
                // Next settings call: after the time the server asked for, or after a short pause when it could not be reached.
                nextConfigFetch.inMs(CONFIG_RETRY_MS)
                if (ServerAnswer.keyRejected(r)) {
                    keyRejected = true
                    nextConfigFetch.inMs(REJECTED_RETRY_MS)
                    Log.e("check the app ID and app key: copy both from the portal. Until they match, the button opens your default offerwall.")
                } else if (r.status == 200 && body != null) {
                    val parsed = try { RemoteConfig.parse(body) } catch (_: Throwable) { null }
                    if (parsed != null) {
                        config = parsed
                        nextConfigFetch.inMs(parsed.configTtlSec * 1000L)
                        // The key was refused and is accepted again (for example after a server release that answered
                        // 404 for a while): events that got a 404 in between may be sent again now, not only after the
                        // next start. Nothing else lifts that pause.
                        val wasRejected = keyRejected
                        keyRejected = false
                        if (wasRejected) events?.resumeSending()
                        store?.put("config:$id", body)
                        // The newest answer decides: an app that no longer has a web offerwall must not keep opening an old one.
                        saveFallback(id, parsed.fallbackWall)
                        Log.d("settings loaded: enabled=${parsed.enabled}, walls=${parsed.walls.size}")
                        // Also when the answer turns the settings off: events recorded before that are still sent. No new ones are recorded.
                        events?.flush()
                    } else {
                        Log.d("settings: using the saved copy (unreadable answer)")
                    }
                } else {
                    // Also a 404 that is not the server's own "unknown app or key" answer: asked again after the short pause.
                    ServerAnswer.logRedirect(r)
                    Log.d("settings: using the saved copy (status ${r.status})")
                }
            } catch (t: Throwable) {
                Log.d("settings: using the saved copy ($t)")
            } finally {
                if (gen == generation) {
                    configFetching = false
                    configFetchCount++
                }
            }
        }
    }

    private fun saveFallback(id: String, wall: WallConfig?) {
        savedFallback = wall
        try {
            if (wall == null) store?.remove("fallback_wall:$id") else store?.put("fallback_wall:$id", wall.toJson())
        } catch (t: Throwable) {
            Log.d("the web offerwall for later could not be saved: $t")
        }
    }

    /** Names of the offerwalls the app registered an open call for, sorted, for the decide request. */
    private fun registeredNames(): String = (sdkWalls.keys + layerWalls.keys).sorted().joinToString(",") { UrlTemplate.encode(it) }

    private fun refreshConfigIfOld() {
        if (app != null && nextConfigFetch.due()) fetchConfig()
    }

    // ------------------------------------------------------------------ show

    fun show(activity: Activity, placement: String?, defaultWall: String? = null) {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            main.post { show(activity, placement, defaultWall) }
            return
        }
        if (pending != null) {
            Log.d("show: a decision is already on its way; this tap is ignored")
            return
        }
        if (awaitingAck != null) {
            Log.d("show: the app's own code is opening an offerwall right now; this tap is ignored")
            return
        }
        val cfg = config ?: RemoteConfig.BUILT_IN
        val tapDefault = tapDefaultName(defaultWall)
        openAttempted = false
        try {
            resumed = WeakReference(activity)
            if (app == null) {
                Log.w("show: call init once before show. Opening your default offerwall.")
                openDefault(activity, cfg, null, tapDefault)
                return
            }
            if (!cfg.enabled) {
                refreshConfigIfOld()
                openDefault(activity, cfg, null, tapDefault)
                return
            }
            // What the server said about the key before this tap decides this tap; a settings answer that arrives
            // while it is handled counts from the next tap on.
            val rejected = keyRejected
            refreshConfigIfOld()
            val place = (placement ?: "").trim()
            if (!InputRules.placementOk(place)) Log.w(InputRules.placementAdvice(place))
            event(null, "tap", null, if (tapDefault == null) mapOf("placement" to place) else mapOf("placement" to place, "placement_default" to tapDefault))
            if (rejected) {
                // The server did not accept the app ID or app key. No decision is asked for; the default offerwall
                // opens. The open is recorded like every other open of the default (tap, fallback, open events).
                fallback(activity, cfg, "key_rejected", null, null, null, tapDefault)
                return
            }
            val uid = userId
            if (uid == null || InputRules.noUserId(uid)) {
                // An offerwall the app opens itself uses the app's own user ID and opens as before.
                // A web offerwall is not opened without a user ID (openDefault says so in the log).
                if (resolveDefault(cfg, null, tapDefault) !is DefaultWall.Web) {
                    Log.e("show: call setUserId before show. Opening your default offerwall.")
                }
                fallback(activity, cfg, "user_id_missing", null, null, null, tapDefault)
                return
            }
            val ad = AdId.parse(advertisingId)
            if (ad.status == AdId.Status.MISSING || ad.status == AdId.Status.INVALID) {
                val missing = ad.status == AdId.Status.MISSING
                Log.e(
                    if (missing) "show: call setAdvertisingId before show. Opening your default offerwall."
                    else "show: pass the advertising ID as the system gives it (xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx). Opening your default offerwall."
                )
                fallback(activity, cfg, if (missing) "ad_id_required" else "ad_id_invalid", null, null, null, tapDefault)
                return
            }
            val url = decideUrl(place, uid, ad, tapDefault)
            val p = Pending(WeakReference(activity), cfg, uid, ad, SystemClock.elapsedRealtime(), tapDefault, generation)
            val timeout = Runnable { onDecideTimeout(p) }
            p.timeout = timeout
            pending = p
            Log.d("decide: asking the server (waits up to ${cfg.decideTimeoutMs} ms)")
            main.postDelayed(timeout, cfg.decideTimeoutMs)
            val socketTimeout = cfg.decideTimeoutMs.toInt()
            ioExecutor.execute {
                val r = try { transport.get(url, socketTimeout) } catch (t: Throwable) { HttpResult(-1, null, t) }
                main.post { onDecideResult(p, r) }
            }
        } catch (f: OpenerFailure) {
            throw f.original
        } catch (t: Throwable) {
            Log.d("show: unexpected error ($t)")
            clearPending()
            if (!openAttempted) openDefaultRethrowing(activity, cfg, tapDefault)
        }
    }

    /**
     * show's defaultWall as it is used: trimmed, lower case. null when it was not given or is not an offerwall name
     * (the server's rule: 2-32 characters of a-z, 0-9, _ or -); the tap then runs exactly as without it.
     */
    private fun tapDefaultName(value: String?): String? {
        val name = (value ?: "").trim().lowercase(Locale.ROOT)
        if (name.isEmpty()) return null
        if (!WALL_NAME.matches(name)) {
            Log.w("show: defaultWall \"$value\" is not an offerwall name (2-32 characters of a-z, 0-9, _ or -); it is ignored")
            return null
        }
        return name
    }

    private fun decideUrl(placement: String, uid: String, ad: AdId.Parsed, tapDefault: String?): String =
        Requests.decideUrl(baseUrl, appId ?: "", appKey ?: "", placement, tapDefault, uid, ad, registeredNames())

    private fun clearPending() {
        val p = pending ?: return
        pending = null
        p.timeout?.let { main.removeCallbacks(it) }
    }

    /** True when this activity is the one on screen right now. A result that arrives after the user left is dropped. */
    private fun onScreen(activity: Activity): Boolean {
        if (activity.isFinishing || activity.isDestroyed) return false
        return resumed?.get() === activity
    }

    private fun inFront(): String = resumed?.get()?.javaClass?.simpleName ?: "none"

    private fun onDecideTimeout(p: Pending) {
        if (pending !== p) return
        pending = null
        val activity = p.activity.get()
        if (activity == null || !onScreen(activity)) {
            Log.d("decide: time-out while the screen that asked is not in front; nothing opens (in front: ${inFront()})")
            return
        }
        if (!InputRules.sameUser(p.userId, userId)) {
            Log.d("decide: ${InputRules.USER_CHANGED}")
            return
        }
        guarded(activity, p.config, p.tapDefault) { fallback(activity, p.config, "timeout", null, null, null, p.tapDefault) }
    }

    private fun onDecideResult(p: Pending, r: HttpResult) {
        if (pending !== p) {
            keepLateDefault(p, r)
            return
        }
        clearPending()
        val activity = p.activity.get()
        if (activity == null || !onScreen(activity)) {
            Log.d("decide: the answer arrived while the screen that asked is not in front; nothing opens (in front: ${inFront()})")
            return
        }
        // The user logged out or another user logged in after the tap: an offerwall opened now would pay the wrong user.
        if (!InputRules.sameUser(p.userId, userId)) {
            Log.d("decide: ${InputRules.USER_CHANGED}")
            return
        }
        guarded(activity, p.config, p.tapDefault) {
            ServerAnswer.logRedirect(r)
            val d = Decision.from(r)
            if (d.keyRejected) {
                keyRejected = true
                Log.e("check the app ID and app key: copy both from the portal. Until they match, the button opens your default offerwall.")
                fallback(activity, p.config, "key_rejected", null, null, null, p.tapDefault)
                return@guarded
            }
            val id = d.decisionId
            val wall = d.wall
            if (id == null || wall == null) {
                // No decision. The answer may name the server's default web offerwall; keep it for later, too.
                val web = d.webDefault()
                if (web != null) appId?.let { saveFallback(it, web) }
                fallback(activity, p.config, d.reason ?: "no_decision", null, null, d, p.tapDefault)
                return@guarded
            }
            event(id, "decided", wall, mapOf("type" to d.type, "reason" to d.reason, "ms" to (SystemClock.elapsedRealtime() - p.startedAt)))
            when (d.type) {
                RemoteConfig.TYPE_SDK -> {
                    val opener = sdkWalls[wall]
                    val layerOpener = layerWalls[wall]
                    if (opener != null) {
                        openSdk(activity, p.config, wall, id, opener, false, p.tapDefault)
                    } else if (layerOpener != null) {
                        openLayer(activity, p.config, wall, id, layerOpener, false, null, p.tapDefault)
                    } else {
                        Log.w("show: add registerSdkWall(\"$wall\") so that \"$wall\" can open. Opening your default offerwall.")
                        fallback(activity, p.config, "not_registered", id, wall, null, p.tapDefault)
                    }
                }
                RemoteConfig.TYPE_WEBVIEW -> {
                    val template = d.urlTemplate
                    if (template.isNullOrEmpty()) fallback(activity, p.config, "no_url", id, wall, null, p.tapDefault)
                    else openWebview(activity, p.config, wall, id, template, decidedWebSettings(p.config, wall, d), p.userId, p.ad, false, p.tapDefault)
                }
                else -> fallback(activity, p.config, "unknown_type", id, wall, null, p.tapDefault)
            }
        }
    }

    /**
     * The answer arrived after the wait for it was over (time-out, or a newer tap). Nothing opens and no decision is
     * used. An answer without a decision that names the server's default web offerwall is kept for the next tap, so
     * that a device on a slow network has something to open. Only for the app ID and app key in use now.
     */
    private fun keepLateDefault(p: Pending, r: HttpResult) {
        try {
            if (p.generation != generation) return
            val d = Decision.from(r)
            if (d.keyRejected || d.decisionId != null) return
            val web = d.webDefault() ?: return
            val id = appId ?: return
            saveFallback(id, web)
            Log.d("decide: the answer arrived after the wait was over; nothing opens. Its web offerwall is kept for the next tap.")
        } catch (t: Throwable) {
            Log.d("decide: a late answer could not be read ($t)")
        }
    }

    /**
     * Runs a step that happens after the server was asked (answer, time-out, a web page that failed to load).
     * Our own errors end in the default offerwall. If the app's own open call fails here, nothing is thrown:
     * the button code that called show is no longer on the call stack, so a thrown error could only end the app.
     * The failure is logged and reported with an open_failed event (sent where the open call failed).
     */
    private inline fun guarded(activity: Activity, cfg: RemoteConfig, tapDefault: String?, block: () -> Unit) {
        openAttempted = false
        try {
            block()
        } catch (f: OpenerFailure) {
            Log.e("the open call your app registered threw an error; see the stack trace", f.original)
        } catch (t: Throwable) {
            Log.d("unexpected error; opening the default offerwall ($t)")
            if (!openAttempted) {
                try {
                    openDefault(activity, cfg, null, tapDefault)
                } catch (f: OpenerFailure) {
                    Log.e("the open call your app registered threw an error; see the stack trace", f.original)
                } catch (t2: Throwable) {
                    Log.e("the default offerwall could not be opened", t2)
                }
            }
        }
    }

    private fun openDefaultRethrowing(activity: Activity, cfg: RemoteConfig, tapDefault: String?) {
        try {
            openDefault(activity, cfg, null, tapDefault)
        } catch (f: OpenerFailure) {
            throw f.original
        } catch (t: Throwable) {
            Log.e("the default offerwall could not be opened", t)
        }
    }

    // ------------------------------------------------------------------ opening

    private fun fallback(
        activity: Activity, cfg: RemoteConfig, reason: String, decisionId: String?, wall: String?, answer: Decision?, tapDefault: String?
    ) {
        // The button named its own default offerwall and it cannot be opened here: the record says which name was passed over.
        val skipped = if (tapDefault != null && tapDefaultWall(tapDefault, answer) == null) tapDefault else null
        event(decisionId, "fallback", wall, if (skipped == null) mapOf("reason" to reason) else mapOf("reason" to reason, "placement_default_skipped" to skipped))
        Log.d("fallback ($reason): opening the default offerwall")
        openDefault(activity, cfg, answer, tapDefault)
    }

    /**
     * The tap's own default offerwall (show's defaultWall), when this device can open it:
     * an offerwall the app registered an open call for, or a web offerwall whose address the server gave this device
     * (in this decide answer, or the saved one) under the same name. No address is ever built here. null otherwise.
     */
    private fun tapDefaultWall(tapDefault: String?, answer: Decision?): DefaultWall? {
        val name = tapDefault ?: return null
        sdkWalls[name]?.let { return DefaultWall.Sdk(name, it) }
        layerWalls[name]?.let { return DefaultWall.Layer(name, it) }
        for (web in arrayOf(answer?.webDefault(), savedFallback)) {
            if (web != null && web.wall == name && web.isOpenableWebPage) return DefaultWall.Web(web)
        }
        return null
    }

    /**
     * What opens when there is no decision. One order everywhere:
     *  0. the offerwall this button opened before the integration (show's defaultWall), when this device can open it;
     *  1. the default offerwall the app registered in its code (isDefault = true);
     *     if the app marked none, the offerwall the server names as default, when the app registered an open call for it;
     *  2. a web offerwall given by the server: the one in this decide answer if it has one, otherwise the saved one;
     *  3. nothing (logged and reported; never an error for the app).
     * Without defaultWall the order is 1, 2, 3, exactly as before.
     */
    private fun resolveDefault(cfg: RemoteConfig, answer: Decision?, tapDefault: String?): DefaultWall? {
        tapDefaultWall(tapDefault, answer)?.let { return it }
        val local = localDefault
        if (local != null) {
            sdkWalls[local]?.let { return DefaultWall.Sdk(local, it) }
            layerWalls[local]?.let { return DefaultWall.Layer(local, it) }
        }
        for (name in arrayOf(answer?.wall, cfg.defaultWall)) {
            if (name != null) {
                sdkWalls[name]?.let { return DefaultWall.Sdk(name, it) }
                layerWalls[name]?.let { return DefaultWall.Layer(name, it) }
            }
        }
        (answer?.webDefault() ?: savedFallback)?.let { if (it.isOpenableWebPage) return DefaultWall.Web(it) }
        return null
    }

    /**
     * Settings for a decided web offerwall: outside-browser rules and advertising ID parameter names from the answer when it
     * carries them (each on its own), the rest from the settings.
     */
    private fun decidedWebSettings(cfg: RemoteConfig, wall: String, d: Decision): WallConfig? {
        val known = cfg.wall(wall)
        if (!d.hasExternalRules && !d.hasAdIdParams) return known
        return WallConfig(
            wall, RemoteConfig.TYPE_WEBVIEW, known?.openMode ?: RemoteConfig.MODE_IN_APP, d.urlTemplate,
            if (d.hasExternalRules) d.externalRules else known?.externalRules ?: emptyList(),
            known?.blockSchemes ?: emptyList(), known?.closeOnBackContains ?: emptyList(), known?.screenClass,
            if (d.hasAdIdParams) d.adIdParams else known?.adIdParams ?: emptyList()
        )
    }

    private fun openDefault(activity: Activity, cfg: RemoteConfig, answer: Decision?, tapDefault: String?) {
        if (tapDefault != null && tapDefaultWall(tapDefault, answer) == null) {
            Log.w("show: \"$tapDefault\" has no open call and no web view address on this device yet. Add registerSdkWall(\"$tapDefault\"), or turn on \"$tapDefault\" as a web view offerwall in the portal. Opening your default offerwall.")
        }
        when (val def = resolveDefault(cfg, answer, tapDefault)) {
            null -> {
                Log.e("No default offerwall to open. Register the offerwall your button opens today: registerSdkWall(name, isDefault = true) { ... }")
                event(null, "open_failed", null, mapOf("reason" to "no_default_wall"))
            }
            is DefaultWall.Sdk -> openSdk(activity, cfg, def.wall, null, def.opener, true, tapDefault)
            is DefaultWall.Layer -> openLayer(activity, cfg, def.wall, null, def.opener, true, answer, tapDefault)
            is DefaultWall.Web -> {
                // The page address carries the user ID. Without one, the reward of a finished offer has no user to go to.
                val uid = userId
                if (uid == null || InputRules.noUserId(uid)) {
                    Log.e(InputRules.NO_USER_ID_WEB)
                    return
                }
                openWebview(activity, cfg, def.config.wall, null, def.config.urlTemplate ?: "", def.config, uid, AdId.parse(advertisingId), true, tapDefault)
            }
        }
    }

    private fun openSdk(
        activity: Activity, cfg: RemoteConfig, wall: String, decisionId: String?, opener: SdkWallOpener, isDefault: Boolean, tapDefault: String?
    ) {
        taggers[wall]?.let {
            try { it.tag(decisionId ?: "") } catch (t: Throwable) { Log.w("setTag for \"$wall\" failed: $t") }
        }
        event(decisionId, "open_called", wall, mapOf("type" to RemoteConfig.TYPE_SDK, "default" to if (isDefault) true else null))
        val screenClass = cfg.wall(wall)?.screenClass
        sdkScreen = if (screenClass.isNullOrEmpty()) null else SdkScreen(wall, decisionId, screenClass, SystemClock.elapsedRealtime())
        try {
            openAttempted = true
            opener.open(activity)
        } catch (t: Throwable) {
            sdkScreen = null
            openAttempted = false
            event(decisionId, "open_failed", wall, mapOf("error" to t.javaClass.simpleName))
            if (isDefault) throw OpenerFailure(t)
            val def = resolveDefault(cfg, null, tapDefault)
            if (def is DefaultWall.Sdk && def.wall == wall) throw OpenerFailure(t)
            Log.w("the open call of \"$wall\" threw an error ($t). Opening your default offerwall.")
            fallback(activity, cfg, "open_failed", decisionId, wall, null, tapDefault)
        }
    }

    // ------------------------------------------------------------------ open calls that answer later (Unity, Flutter, React Native)

    /**
     * Asks the app's code in another language to open [wall] and waits up to open_ack_timeout_ms for its answer.
     * "opened" in time: open_called, done. "failed", or no answer in time: the default offerwall, once.
     */
    private fun openLayer(
        activity: Activity, cfg: RemoteConfig, wall: String, decisionId: String?, opener: LayerSdkWallOpener,
        isDefault: Boolean, answer: Decision?, tapDefault: String?
    ) {
        val a = AwaitingAck(++ackSeq, WeakReference(activity), cfg, wall, decisionId, isDefault, answer, tapDefault, userId)
        val timeout = Runnable { onLayerTimeout(a) }
        a.timeout = timeout
        awaitingAck = a
        openAttempted = true
        val screenClass = cfg.wall(wall)?.screenClass
        sdkScreen = if (screenClass.isNullOrEmpty()) null else SdkScreen(wall, decisionId, screenClass, SystemClock.elapsedRealtime())
        main.postDelayed(timeout, cfg.openAckTimeoutMs)
        Log.d("open: asked the app's own code to open \"$wall\" (waits up to ${cfg.openAckTimeoutMs} ms for its answer)")
        try {
            opener.open(activity, LayerOpenRequest(a.id, wall, decisionId ?: "", layerTags[wall] ?: 0L))
        } catch (t: Throwable) {
            if (awaitingAck === a) {
                clearAck()
                layerOpenEnded(a, t.javaClass.simpleName, false)
            }
        }
    }

    private fun clearAck() {
        val a = awaitingAck ?: return
        awaitingAck = null
        a.timeout?.let { main.removeCallbacks(it) }
    }

    fun layerOpened(requestId: Long) = runOnMain {
        val a = awaitingAck
        if (a == null || a.id != requestId) {
            endedAcks.remove(requestId)?.let {
                Log.d("the open call of \"$it\" answered after the wait for it had ended; nothing more is opened")
            }
            return@runOnMain
        }
        clearAck()
        event(a.decisionId, "open_called", a.wall, mapOf("type" to RemoteConfig.TYPE_SDK, "default" to if (a.isDefault) true else null))
    }

    fun layerFailed(requestId: Long, reason: String?) = runOnMain {
        val a = awaitingAck
        if (a == null || a.id != requestId) {
            endedAcks.remove(requestId)
            return@runOnMain
        }
        clearAck()
        layerOpenEnded(a, if (reason.isNullOrEmpty()) "error" else reason.take(60), false)
    }

    private fun onLayerTimeout(a: AwaitingAck) {
        if (awaitingAck !== a) return
        awaitingAck = null
        endedAcks[a.id] = a.wall
        while (endedAcks.size > 16) endedAcks.remove(endedAcks.keys.first())
        // An open call that has not started yet is skipped, so that nothing opens after the default offerwall did.
        try { layerCancelListener?.onOpenCancelled(a.id, a.wall) } catch (t: Throwable) { Log.w("the cancel notice failed: $t") }
        layerOpenEnded(a, "open_ack_timeout", true)
    }

    /** The open call failed or did not answer. Opens the default offerwall once, or the next one in the order when it was the default itself. */
    private fun layerOpenEnded(a: AwaitingAck, error: String, timedOut: Boolean) {
        sdkScreen = null
        openAttempted = false
        val activity = a.activity.get()
        val inFront = activity != null && onScreen(activity)
        // in_front=false: another screen covers the one that asked, so the offerwall most likely did open.
        event(a.decisionId, "open_failed", a.wall, mapOf("error" to error, "in_front" to if (inFront) null else false))
        if (activity == null || !inFront) {
            // Another screen is in front: most likely the offerwall did open and only its answer is missing. Nothing is put on top of it.
            Log.d("the open call of \"${a.wall}\" ${if (timedOut) "did not answer in time" else "failed"} while the screen that asked is not in front; nothing more opens (in front: ${inFront()})")
            return
        }
        if (!InputRules.sameUser(a.userId, userId)) {
            Log.d("open: ${InputRules.USER_CHANGED}")
            return
        }
        val reason = if (timedOut) "open_ack_timeout" else "open_failed"
        guarded(activity, a.config, a.tapDefault) {
            val def = resolveDefault(a.config, a.answer, a.tapDefault)
            val wasTheDefault = a.isDefault || (def is DefaultWall.Layer && def.wall == a.wall)
            if (!wasTheDefault) {
                Log.w(
                    if (timedOut) "finish the open call of \"${a.wall}\" within ${LogText.withinSeconds(a.config.openAckTimeoutMs)}. Opening your default offerwall."
                    else "the open call of \"${a.wall}\" threw an error ($error). Opening your default offerwall."
                )
                fallback(activity, a.config, reason, a.decisionId, a.wall, a.answer, a.tapDefault)
            } else {
                // The default offerwall itself could not be opened by the app's code: next in the order is a web offerwall given by the server.
                val web = a.answer?.webDefault() ?: savedFallback
                val uid = userId
                if (web != null && web.isOpenableWebPage && (uid == null || InputRules.noUserId(uid))) {
                    Log.e("${LogText.defaultOpenCallAdvice(a.wall, timedOut, error, a.config.openAckTimeoutMs)} ${InputRules.NO_USER_ID_WEB}")
                } else if (web != null && web.isOpenableWebPage && uid != null) {
                    Log.w("${LogText.defaultOpenCallAdvice(a.wall, timedOut, error, a.config.openAckTimeoutMs)} Opening a web offerwall.")
                    event(null, "fallback", a.wall, mapOf("reason" to reason))
                    openWebview(activity, a.config, web.wall, null, web.urlTemplate ?: "", web, uid, AdId.parse(advertisingId), true, a.tapDefault)
                } else {
                    Log.e("${LogText.defaultOpenCallAdvice(a.wall, timedOut, error, a.config.openAckTimeoutMs)} Turn on at least one web view offerwall in the portal, too.")
                }
            }
        }
    }

    private fun openWebview(
        activity: Activity, cfg: RemoteConfig, wall: String, decisionId: String?, template: String, w: WallConfig?,
        uid: String, ad: AdId.Parsed, isDefault: Boolean, tapDefault: String?
    ) {
        val url = UrlTemplate.fill(template, uid, ad, decisionId, w?.adIdParams ?: emptyList())
        val external = w?.openMode == RemoteConfig.MODE_EXTERNAL
        event(decisionId, "open_called", wall, mapOf("type" to RemoteConfig.TYPE_WEBVIEW, "default" to if (isDefault) true else null))
        try {
            openAttempted = true
            if (external) {
                activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                event(decisionId, "external_open", wall, mapOf("mode" to "external"))
            } else {
                afterWebview = null
                webviewHost = WeakReference(activity)
                webviewTapDefault = tapDefault
                webviewUserId = uid
                activity.startActivity(NextOfferwallActivity.intent(activity, url, wall, decisionId, w, isDefault))
            }
        } catch (t: Throwable) {
            openAttempted = false
            event(decisionId, "open_failed", wall, mapOf("error" to t.javaClass.simpleName))
            if (isDefault) {
                Log.e("the default offerwall page could not be opened", t)
            } else {
                fallback(activity, cfg, "open_failed", decisionId, wall, null, tapDefault)
            }
        }
    }

    // ------------------------------------------------------------------ callbacks from the web page screen

    fun onWebviewEvent(decisionId: String?, name: String, wall: String, detail: Map<String, Any?>?) {
        runOnMain { event(decisionId, name, wall, detail) }
    }

    /** The first page of a web offerwall did not load. The screen closes itself; the default offerwall opens when the host screen is back. */
    fun onWebviewPageError(wall: String, decisionId: String?, isDefault: Boolean, reason: String) {
        runOnMain {
            event(decisionId, "page_error", wall, mapOf("reason" to reason))
            val host = webviewHost?.get()
            if (!isDefault && host != null) {
                afterWebview = AfterWebview(WeakReference(host), wall, SystemClock.elapsedRealtime(), webviewTapDefault, webviewUserId)
            }
        }
    }

    // ------------------------------------------------------------------ events and lifecycle

    private fun event(decisionId: String?, name: String, wall: String?, detail: Map<String, Any?>?) {
        if (traceEnabled) synchronized(trace) {
            if (trace.size < 5000) trace.add(name + "|" + (wall ?: "") + "|" + (decisionId ?: "") + "|" + SystemClock.elapsedRealtime())
        }
        if (app == null) return
        val cfg = config ?: RemoteConfig.BUILT_IN
        if (!cfg.enabled) return
        // While the server refuses the key, opens are still recorded, marked in their detail. They stay on the device
        // until a server accepts them.
        val marked = if (keyRejected) (detail ?: emptyMap()) + ("key_rejected" to true) else detail
        events?.add(decisionId, name, wall, marked)
    }

    private val lifecycle = object : Application.ActivityLifecycleCallbacks {
        override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {}

        override fun onActivityStarted(activity: Activity) {
            startedCount++
        }

        override fun onActivityResumed(activity: Activity) {
            resumed = WeakReference(activity)
            try {
                val name = activity.javaClass.name
                val s = sdkScreen
                if (s != null && name == s.screenClass && SystemClock.elapsedRealtime() - s.at < SDK_SCREEN_WINDOW_MS) {
                    sdkScreen = null
                    s.activity = WeakReference(activity)
                    sdkScreensShown.add(s)
                    while (sdkScreensShown.size > 8) sdkScreensShown.removeAt(0)
                    event(s.decisionId, "screen_shown", s.wall, null)
                } else {
                    // The same screen came back as a new instance (for example after the device was rotated).
                    sdkScreensShown.firstOrNull { it.activity == null && it.screenClass == name }?.activity = WeakReference(activity)
                }
            } catch (t: Throwable) {
                Log.d("lifecycle error ($t)")
            }
            // A web offerwall whose first page failed has just closed: open the default offerwall on the host screen.
            val a = afterWebview ?: return
            if (a.host.get() !== activity) return
            afterWebview = null
            if (SystemClock.elapsedRealtime() - a.at >= AFTER_WEBVIEW_WINDOW_MS) return
            if (!InputRules.sameUser(a.userId, userId)) {
                Log.d("page: ${InputRules.USER_CHANGED}")
                return
            }
            val cfg = config ?: RemoteConfig.BUILT_IN
            guarded(activity, cfg, a.tapDefault) {
                val def = resolveDefault(cfg, null, a.tapDefault)
                if (!(def is DefaultWall.Web && def.config.wall == a.failedWall)) {
                    fallback(activity, cfg, "page_error", null, a.failedWall, null, a.tapDefault)
                }
            }
        }

        override fun onActivityPaused(activity: Activity) {
            if (resumed?.get() === activity) resumed = null
        }

        override fun onActivityStopped(activity: Activity) {
            if (startedCount > 0) startedCount--
            if (startedCount == 0) {
                try { events?.flush() } catch (_: Throwable) { }
            }
        }

        override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) {}

        override fun onActivityDestroyed(activity: Activity) {
            try {
                val s = sdkScreensShown.firstOrNull { it.activity?.get() === activity }
                if (s != null) {
                    if (activity.isFinishing) {
                        sdkScreensShown.remove(s)
                        event(s.decisionId, "closed", s.wall, null)
                    } else {
                        s.activity = null
                    }
                }
            } catch (t: Throwable) {
                Log.d("lifecycle error ($t)")
            }
        }
    }

    private fun runOnMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            try { block() } catch (t: Throwable) { Log.d("unexpected error ($t)") }
        } else {
            main.post { try { block() } catch (t: Throwable) { Log.d("unexpected error ($t)") } }
        }
    }

    private fun threads(name: String) = ThreadFactory { r -> Thread(r, name).apply { isDaemon = true } }

    // ------------------------------------------------------------------ for this repository's tests only

    fun resetForTests(context: Context, clearStorage: Boolean) {
        val work = Runnable {
            generation++
            pending?.timeout?.let { main.removeCallbacks(it) }
            pending = null
            awaitingAck?.timeout?.let { main.removeCallbacks(it) }
            awaitingAck = null
            endedAcks.clear()
            sdkScreen = null
            sdkScreensShown.clear()
            afterWebview = null
            webviewHost = null
            webviewTapDefault = null
            webviewUserId = null
        }
        if (Looper.myLooper() == Looper.getMainLooper()) work.run() else {
            val done = java.util.concurrent.CountDownLatch(1)
            main.post { work.run(); done.countDown() }
            done.await(5, java.util.concurrent.TimeUnit.SECONDS)
        }
        synchronized(this) {
            app = null; appId = null; appKey = null; userId = null; advertisingId = null
            config = null; savedFallback = null; nextConfigFetch.atOnce(); configFetching = false; keyRejected = false
            events = null; localDefault = null; configFetchCount = 0
            baseUrl = BaseUrl.builtIn(Build.VERSION.SDK_INT)
            sdkWalls.clear(); layerWalls.clear(); layerTags.clear(); layerCancelListener = null; taggers.clear()
            synchronized(trace) { trace.clear() }
            if (clearStorage) PrefsStore(context).clear()
            store = null
        }
    }

    /** The settings are asked for again at the next tap, as if the wait until the next settings call were over. */
    fun makeSettingsDueForTests() {
        nextConfigFetch.atOnce()
    }

    fun stateName(): String = when {
        app == null -> "not_initialized"
        keyRejected -> "rejected"
        config == null -> "defaults"
        config?.enabled == true -> "enabled"
        else -> "disabled"
    }

    fun traceSnapshot(): List<String> = synchronized(trace) { ArrayList(trace) }

    fun flushEvents() {
        events?.flush()
    }

    fun pendingEvents(): Int = events?.size() ?: 0
}
