package io.nextwavelab.nextofferwall.internal

import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL

/** status < 0 means no HTTP answer at all (no network, time-out, connection closed). */
internal class HttpResult(val status: Int, val body: String?, val error: Throwable? = null)

internal interface Transport {
    fun get(url: String, timeoutMs: Int): HttpResult
    fun postJson(url: String, json: String, timeoutMs: Int): HttpResult
}

internal class UrlConnectionTransport(private val userAgent: String) : Transport {
    override fun get(url: String, timeoutMs: Int): HttpResult = request("GET", url, null, timeoutMs)

    override fun postJson(url: String, json: String, timeoutMs: Int): HttpResult = request("POST", url, json, timeoutMs)

    private fun request(method: String, url: String, body: String?, timeoutMs: Int): HttpResult {
        var conn: HttpURLConnection? = null
        return try {
            conn = URL(url).openConnection() as HttpURLConnection
            conn.requestMethod = method
            conn.connectTimeout = timeoutMs
            conn.readTimeout = timeoutMs
            conn.useCaches = false
            conn.instanceFollowRedirects = false
            conn.setRequestProperty("User-Agent", userAgent)
            conn.setRequestProperty("Accept", "application/json")
            if (body != null) {
                val bytes = body.toByteArray(Charsets.UTF_8)
                conn.doOutput = true
                conn.setRequestProperty("Content-Type", "application/json; charset=utf-8")
                conn.setFixedLengthStreamingMode(bytes.size)
                conn.outputStream.use { it.write(bytes) }
            }
            val status = conn.responseCode
            val stream: InputStream? = if (status in 200..399) conn.inputStream else conn.errorStream
            HttpResult(status, if (stream != null) read(stream) else "")
        } catch (t: Throwable) {
            HttpResult(-1, null, t)
        } finally {
            try { conn?.disconnect() } catch (_: Throwable) { }
        }
    }

    private fun read(stream: InputStream): String {
        stream.use { input ->
            val out = ByteArrayOutputStream()
            val buf = ByteArray(8192)
            var total = 0
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                total += n
                if (total > MAX_BODY) break
                out.write(buf, 0, n)
            }
            return String(out.toByteArray(), Charsets.UTF_8)
        }
    }

    private companion object {
        const val MAX_BODY = 1024 * 1024
    }
}
