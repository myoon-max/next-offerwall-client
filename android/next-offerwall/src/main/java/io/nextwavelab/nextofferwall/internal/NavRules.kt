package io.nextwavelab.nextofferwall.internal

import java.util.Locale

internal class ExternalRule(val host: String, val pathContains: String?)

internal enum class Nav { IN_APP, EXTERNAL, BLOCK }

/** Decides where a link inside the offerwall page goes. Pure logic, no Android classes. */
internal object NavRules {
    private val STORE_HOSTS = setOf("play.google.com", "apps.apple.com", "itunes.apple.com")
    private val PAGE_SCHEMES = setOf("about", "data", "blob", "javascript")

    fun scheme(url: String): String {
        val i = url.indexOf(':')
        if (i <= 0) return ""
        val s = url.substring(0, i)
        for (c in s) if (!(c.isLetterOrDigit() || c == '+' || c == '-' || c == '.')) return ""
        return s.lowercase(Locale.ROOT)
    }

    /** Host of an http(s) address, lower-cased, without user info and port. Empty when not found. */
    fun host(url: String): String {
        val start = url.indexOf("://")
        if (start < 0) return ""
        var rest = url.substring(start + 3)
        val end = rest.indexOfFirst { it == '/' || it == '?' || it == '#' }
        if (end >= 0) rest = rest.substring(0, end)
        val at = rest.lastIndexOf('@')
        if (at >= 0) rest = rest.substring(at + 1)
        val colon = rest.lastIndexOf(':')
        if (colon >= 0 && !rest.endsWith("]")) rest = rest.substring(0, colon)
        return rest.lowercase(Locale.ROOT)
    }

    /** Everything after the host: path, query and fragment. */
    fun pathAndQuery(url: String): String {
        val start = url.indexOf("://")
        if (start < 0) return ""
        val rest = url.substring(start + 3)
        val end = rest.indexOfFirst { it == '/' || it == '?' || it == '#' }
        return if (end >= 0) rest.substring(end) else ""
    }

    fun decide(url: String, externalRules: List<ExternalRule>, blockSchemes: List<String>): Nav {
        val scheme = scheme(url)
        // 1. Blocked schemes are dropped silently.
        for (b in blockSchemes) {
            val name = b.trim().lowercase(Locale.ROOT).removeSuffix("://").removeSuffix(":")
            if (name.isNotEmpty() && name == scheme) return Nav.BLOCK
        }
        // 2. Anything that is not a web address (market:, intent:, itms-apps: ...) goes to the system.
        if (scheme != "http" && scheme != "https") {
            return if (scheme.isEmpty() || scheme in PAGE_SCHEMES) Nav.IN_APP else Nav.EXTERNAL
        }
        // 3. App store pages always leave the app.
        val host = host(url)
        if (host in STORE_HOSTS) return Nav.EXTERNAL
        // 4. Rules sent by the server.
        val tail = pathAndQuery(url)
        for (r in externalRules) {
            val h = r.host.trim().lowercase(Locale.ROOT)
            if (h.isEmpty()) continue
            if (host == h || host.endsWith(".$h")) {
                val p = r.pathContains
                if (p.isNullOrEmpty() || tail.contains(p)) return Nav.EXTERNAL
            }
        }
        // 5. Everything else stays inside.
        return Nav.IN_APP
    }
}
