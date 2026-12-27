package io.nextwavelab.nextofferwall.internal

import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.ScheduledThreadPoolExecutor
import java.util.concurrent.ThreadFactory
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/** status < 0 means no HTTP answer at all (no network, time-out, connection closed). */
internal class HttpResult(val status: Int, val body: String?, val error: Throwable? = null)

internal interface Transport {
    fun get(url: String, timeoutMs: Int): HttpResult
    fun postJson(url: String, json: String, timeoutMs: Int): HttpResult
}

/**
 * [timeoutMs] is the limit for connecting and for each wait for more bytes. A server that keeps sending a few bytes
 * now and then never reaches that limit, so the whole request has a second one: timeoutMs * 2 + [totalExtraMs].
 * After it the connection is closed and the result is "no answer" (status -1), as after any other time-out.
 */
internal class UrlConnectionTransport(private val userAgent: String, private val totalExtraMs: Long = TOTAL_EXTRA_MS) : Transport {
    override fun get(url: String, timeoutMs: Int): HttpResult = request("GET", url, null, timeoutMs)

    override fun postJson(url: String, json: String, timeoutMs: Int): HttpResult = request("POST", url, json, timeoutMs)

    private fun request(method: String, url: String, body: String?, timeoutMs: Int): HttpResult {
        val limitMs = timeoutMs * 2L + totalExtraMs
        val deadline = System.nanoTime() + limitMs * 1_000_000L
        val late = AtomicBoolean(false)
        var conn: HttpURLConnection? = null
        var watch: ScheduledFuture<*>? = null
        return try {
            val c = URL(url).openConnection() as HttpURLConnection
            conn = c
            // Closes the connection from another thread: a read that waits for the next byte ends at once.
            watch = try {
                WATCH.schedule(Runnable { late.set(true); try { c.disconnect() } catch (_: Throwable) { } }, limitMs, TimeUnit.MILLISECONDS)
            } catch (_: Throwable) { null }
            c.requestMethod = method
            c.connectTimeout = timeoutMs
            c.readTimeout = timeoutMs
            c.useCaches = false
            c.instanceFollowRedirects = false
            c.setRequestProperty("User-Agent", userAgent)
            c.setRequestProperty("Accept", "application/json")
            if (body != null) {
                val bytes = body.toByteArray(Charsets.UTF_8)
                c.doOutput = true
                c.setRequestProperty("Content-Type", "application/json; charset=utf-8")
                c.setFixedLengthStreamingMode(bytes.size)
                c.outputStream.use { it.write(bytes) }
            }
            val status = c.responseCode
            val stream: InputStream? = if (status in 200..399) c.inputStream else c.errorStream
            val text = if (stream != null) read(stream, deadline) else ""
            if (late.get()) tooLate(limitMs) else HttpResult(status, text)
        } catch (t: Throwable) {
            if (late.get() || System.nanoTime() >= deadline) tooLate(limitMs) else HttpResult(-1, null, t)
        } finally {
            try { watch?.cancel(false) } catch (_: Throwable) { }
            try { conn?.disconnect() } catch (_: Throwable) { }
        }
    }

    private fun tooLate(limitMs: Long) = HttpResult(-1, null, SocketTimeoutException("no complete answer within $limitMs ms"))

    private fun read(stream: InputStream, deadline: Long): String {
        stream.use { input ->
            val out = ByteArrayOutputStream()
            val buf = ByteArray(8192)
            var total = 0
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                if (System.nanoTime() >= deadline) throw SocketTimeoutException("the answer took too long")
                total += n
                if (total > MAX_BODY) break
                out.write(buf, 0, n)
            }
            return String(out.toByteArray(), Charsets.UTF_8)
        }
    }

    private companion object {
        const val MAX_BODY = 1024 * 1024
        const val TOTAL_EXTRA_MS = 5000L

        /** One thread for all requests; it only closes connections whose time is over. It ends when it has nothing to do. */
        val WATCH: ScheduledThreadPoolExecutor by lazy {
            ScheduledThreadPoolExecutor(1, ThreadFactory { r -> Thread(r, "NextOfferwall-http-limit").apply { isDaemon = true } }).apply {
                removeOnCancelPolicy = true
                setKeepAliveTime(30, TimeUnit.SECONDS)
                allowCoreThreadTimeOut(true)
            }
        }
    }
}
