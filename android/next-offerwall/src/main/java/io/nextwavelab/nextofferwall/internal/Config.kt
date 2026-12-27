package io.nextwavelab.nextofferwall.internal

import org.json.JSONArray
import org.json.JSONObject

internal class WallConfig(
    val wall: String,
    val type: String,
    val openMode: String,
    val urlTemplate: String?,
    val externalRules: List<ExternalRule>,
    val blockSchemes: List<String>,
    val closeOnBackContains: List<String>,
    val screenClass: String?,
    /** Names of the address parameters that only make sense with an advertising ID. Sent by the server; removed when there is no ID. */
    val adIdParams: List<String> = emptyList()
) {
    /** Saved as text so the one web offerwall the server gave last can be opened later without the server. */
    fun toJson(): String {
        val rules = JSONArray()
        for (r in externalRules) rules.put(JSONObject().put("host", r.host).put("path_contains", r.pathContains ?: JSONObject.NULL))
        return JSONObject()
            .put("wall", wall).put("type", type).put("open_mode", openMode).put("url_template", urlTemplate ?: JSONObject.NULL)
            .put("external_rules", rules).put("block_schemes", JSONArray(blockSchemes))
            .put("close_on_back_contains", JSONArray(closeOnBackContains)).put("screen_class", screenClass ?: JSONObject.NULL)
            .put("ad_id_params", JSONArray(adIdParams))
            .toString()
    }

    val isOpenableWebPage: Boolean get() = type == RemoteConfig.TYPE_WEBVIEW && !urlTemplate.isNullOrEmpty()

    companion object {
        /** One offerwall entry as the server sends it. null when the name or the type is missing or unknown. */
        fun parse(w: JSONObject?): WallConfig? {
            if (w == null) return null
            val name = Json.string(w, "wall") ?: return null
            val type = Json.string(w, "type") ?: return null
            if (type != RemoteConfig.TYPE_SDK && type != RemoteConfig.TYPE_WEBVIEW) return null
            return WallConfig(
                name, type,
                if (Json.string(w, "open_mode") == RemoteConfig.MODE_EXTERNAL) RemoteConfig.MODE_EXTERNAL else RemoteConfig.MODE_IN_APP,
                Json.string(w, "url_template"),
                Json.rules(w.optJSONArray("external_rules")),
                Json.strings(w.optJSONArray("block_schemes")),
                Json.strings(w.optJSONArray("close_on_back_contains")),
                Json.string(w, "screen_class"),
                Json.strings(w.optJSONArray("ad_id_params"))
            )
        }

        fun parse(text: String?): WallConfig? = try { if (text.isNullOrEmpty()) null else parse(JSONObject(text)) } catch (_: Throwable) { null }
    }
}

/** Remote settings (GET /api/v1/config). Unknown fields are ignored; wrong values fall back to defaults. */
internal class RemoteConfig(
    val enabled: Boolean,
    val disabledReason: String?,
    val decideTimeoutMs: Long,
    val defaultWall: String?,
    val walls: List<WallConfig>,
    val eventsBatch: Int,
    val eventsFlushSec: Long,
    val configTtlSec: Long,
    val openAckTimeoutMs: Long,
    /**
     * The one web offerwall to open when there is no mediation and the app registered no default of its own.
     * It is the server's "fallback_wall" and nothing else: the server alone picks it (it sends one whenever the app has a
     * web offerwall, in "on" and "off" answers alike). null when the answer has none; the device never picks one from the list.
     */
    val fallbackWall: WallConfig? = null,
    /** The request body of the events call stays at or under this many bytes ("events.max_bytes" of the settings). */
    val eventsMaxBytes: Long = EVENTS_DEFAULT_MAX_BYTES
) {
    fun wall(name: String?): WallConfig? {
        if (name == null) return null
        for (w in walls) if (w.wall == name) return w
        return null
    }

    companion object {
        const val TYPE_SDK = "sdk"
        const val TYPE_WEBVIEW = "webview"
        const val MODE_EXTERNAL = "external"
        const val MODE_IN_APP = "in_app"

        /** Used until the first answer from the server arrives and nothing was saved before. */
        val BUILT_IN = RemoteConfig(true, null, 1500L, null, emptyList(), 20, 30L, 3600L, 3000L)

        /** Throws when the text is not a JSON object. */
        fun parse(text: String): RemoteConfig {
            val o = JSONObject(text)
            val enabled = o.optBoolean("enabled", false)
            val walls = ArrayList<WallConfig>()
            val arr = o.optJSONArray("walls")
            if (arr != null) {
                for (i in 0 until arr.length()) walls.add(WallConfig.parse(arr.optJSONObject(i)) ?: continue)
            }
            val defaultWall = Json.string(o, "default_wall")
            val fallback = WallConfig.parse(o.optJSONObject("fallback_wall"))?.takeIf { it.isOpenableWebPage }
            val ev = o.optJSONObject("events")
            return RemoteConfig(
                enabled,
                Json.string(o, "reason"),
                clamp(o.optLong("decide_timeout_ms", 1500L), 200L, 5000L),
                defaultWall,
                walls,
                clamp(ev?.optLong("batch", 20L) ?: 20L, 1L, 100L).toInt(),
                clamp(ev?.optLong("flush_sec", 30L) ?: 30L, 5L, 3600L),
                clamp(o.optLong("config_ttl_sec", 3600L), 60L, 86400L),
                clamp(o.optLong("open_ack_timeout_ms", 3000L), 500L, 15000L),
                fallback,
                maxBytes(ev)
            )
        }

        /** "events.max_bytes" when it is a whole number of 1 or more; otherwise the built-in limit. */
        private fun maxBytes(ev: JSONObject?): Long {
            val n = when (val v = ev?.opt("max_bytes")) {
                is Int -> v.toLong()
                is Long -> v
                is Double -> if (v >= 1.0 && v <= 9.0e15 && v == Math.floor(v)) v.toLong() else 0L
                else -> 0L
            }
            return if (n >= 1L) n else EVENTS_DEFAULT_MAX_BYTES
        }

        private fun clamp(v: Long, lo: Long, hi: Long): Long = if (v < lo) lo else if (v > hi) hi else v
    }
}

internal object Json {
    /** A non-empty string value, or null when the key is absent, JSON null, empty or not a string. */
    fun string(o: JSONObject, key: String): String? {
        if (!o.has(key) || o.isNull(key)) return null
        val v = o.opt(key)
        return if (v is String && v.isNotEmpty()) v else null
    }

    fun rules(a: JSONArray?): List<ExternalRule> {
        if (a == null) return emptyList()
        val out = ArrayList<ExternalRule>()
        for (i in 0 until a.length()) {
            val r = a.optJSONObject(i) ?: continue
            val host = string(r, "host") ?: continue
            out.add(ExternalRule(host, string(r, "path_contains")))
        }
        return out
    }

    fun strings(a: JSONArray?): List<String> {
        if (a == null) return emptyList()
        val out = ArrayList<String>()
        for (i in 0 until a.length()) {
            val v = a.opt(i)
            if (v is String && v.isNotEmpty()) out.add(v)
        }
        return out
    }
}

/**
 * One answer of GET /api/v1/decide.
 * decisionId == null means "no decision: open the default offerwall". Such an answer may still name the server's default
 * offerwall and, when that is a web one, carry its address, outside-browser rules and advertising ID parameter names.
 */
internal class Decision(
    val decisionId: String?,
    val wall: String?,
    val type: String?,
    val urlTemplate: String?,
    val reason: String?,
    val keyRejected: Boolean,
    val externalRules: List<ExternalRule> = emptyList(),
    val hasExternalRules: Boolean = false,
    val adIdParams: List<String> = emptyList(),
    val hasAdIdParams: Boolean = false
) {
    /** The web offerwall named by an answer without a decision, or null. */
    fun webDefault(): WallConfig? {
        val name = wall ?: return null
        if (decisionId != null || type != RemoteConfig.TYPE_WEBVIEW || urlTemplate.isNullOrEmpty()) return null
        return WallConfig(name, RemoteConfig.TYPE_WEBVIEW, RemoteConfig.MODE_IN_APP, urlTemplate, externalRules, emptyList(), emptyList(), null, adIdParams)
    }

    companion object {
        fun from(result: HttpResult): Decision {
            // Only the server's own "unknown app or key" answer. Any other 404 is a server that cannot be reached ("http_404").
            if (ServerAnswer.keyRejected(result)) return Decision(null, null, null, null, "unknown_app_or_key", true)
            if (result.status != 200 || result.body == null) {
                return Decision(null, null, null, null, if (result.status < 0) "network" else "http_" + result.status, false)
            }
            val o = try { JSONObject(result.body) } catch (_: Throwable) {
                return Decision(null, null, null, null, "bad_json", false)
            }
            val id = Json.string(o, "decision_id")
            val wall = Json.string(o, "wall")
            val type = Json.string(o, "type")
            val reason = Json.string(o, "reason")
            val rulesArray = o.optJSONArray("external_rules")
            val rules = Json.rules(rulesArray)
            val url = Json.string(o, "url_template")
            val adArray = o.optJSONArray("ad_id_params")
            val adParams = Json.strings(adArray)
            if (id == null || wall == null) return Decision(null, wall, type, url, reason ?: "no_decision", false, rules, rulesArray != null, adParams, adArray != null)
            return Decision(id, wall, type, url, reason, false, rules, rulesArray != null, adParams, adArray != null)
        }
    }
}
