package io.nextwavelab.nextofferwall

import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.ViewGroup
import android.webkit.RenderProcessGoneDetail
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import io.nextwavelab.nextofferwall.internal.Core
import io.nextwavelab.nextofferwall.internal.ExternalRule
import io.nextwavelab.nextofferwall.internal.Log
import io.nextwavelab.nextofferwall.internal.Nav
import io.nextwavelab.nextofferwall.internal.NavRules
import io.nextwavelab.nextofferwall.internal.WallConfig

/**
 * Full-screen screen that shows an offerwall's own web page, unchanged.
 * Opened by [NextOfferwall.show]; apps do not start it directly.
 */
class NextOfferwallActivity : Activity() {
    private var webView: WebView? = null
    private var wall: String = ""
    private var decisionId: String? = null
    private var isDefault = false
    private var externalRules: List<ExternalRule> = emptyList()
    private var blockSchemes: List<String> = emptyList()
    private var closeOnBack: List<String> = emptyList()
    private var firstLoadDone = false
    private var firstLoadFailed = false
    private var shownSent = false
    private var fileCallback: ValueCallback<Array<Uri>>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState != null) {
            // The system created this screen again (a device setting such as font size or language changed, or the screen
            // was restored). The page opens again; what was already reported for this screen is not reported a second time.
            shownSent = try { savedInstanceState.getBoolean(STATE_SHOWN_SENT, false) } catch (_: Throwable) { false }
            Log.d("the web page screen was created again by the system; the page opens again")
        }
        try {
            setUp()
        } catch (t: Throwable) {
            // For example: the system web view is missing or being updated.
            Log.e("the web page screen could not start", t)
            fail("webview_unavailable")
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun setUp() {
        val i = intent
        val url = i.getStringExtra(EXTRA_URL)
        wall = i.getStringExtra(EXTRA_WALL) ?: ""
        decisionId = i.getStringExtra(EXTRA_DECISION)
        isDefault = i.getBooleanExtra(EXTRA_DEFAULT, false)
        if (url.isNullOrEmpty()) {
            finish()
            return
        }
        val hosts = i.getStringArrayListExtra(EXTRA_RULE_HOSTS) ?: ArrayList()
        val paths = i.getStringArrayListExtra(EXTRA_RULE_PATHS) ?: ArrayList()
        val rules = ArrayList<ExternalRule>()
        for (n in hosts.indices) rules.add(ExternalRule(hosts[n], paths.getOrNull(n)?.takeIf { it.isNotEmpty() }))
        externalRules = rules
        blockSchemes = i.getStringArrayListExtra(EXTRA_BLOCK) ?: ArrayList()
        closeOnBack = i.getStringArrayListExtra(EXTRA_CLOSE_ON_BACK) ?: ArrayList()

        val root = FrameLayout(this)
        root.setBackgroundColor(Color.WHITE)
        root.fitsSystemWindows = true
        val view = WebView(this)
        root.addView(view, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        setContentView(root)
        webView = view

        val s = view.settings
        s.javaScriptEnabled = true
        s.domStorageEnabled = true
        s.cacheMode = WebSettings.LOAD_NO_CACHE
        s.setSupportMultipleWindows(false)
        view.webViewClient = Client()
        view.webChromeClient = Chrome()

        if (Build.VERSION.SDK_INT >= 33) Api33.registerBack(this) { handleBack() }
        view.loadUrl(url)
    }

    @Deprecated("Deprecated in Java")
    @Suppress("OVERRIDE_DEPRECATION")
    override fun onBackPressed() {
        handleBack()
    }

    /** Back goes back inside the web page. It closes the screen on the first page or on a page the server marked as "done". */
    private fun handleBack() {
        val view = webView
        val current = try { view?.url ?: "" } catch (_: Throwable) { "" }
        val done = closeOnBack.any { it.isNotEmpty() && current.contains(it) }
        if (view == null || done || !view.canGoBack()) finish() else view.goBack()
    }

    private fun fail(reason: String) {
        if (firstLoadDone || firstLoadFailed) return
        firstLoadFailed = true
        Core.onWebviewPageError(wall, decisionId, isDefault, reason)
        finish()
    }

    /** Returns true when the link was handled here (sent to the system or blocked) and must not load in the page. */
    private fun route(url: String?, mainFrame: Boolean): Boolean {
        if (url.isNullOrEmpty()) return false
        return try {
            val nav = NavRules.decide(url, externalRules, blockSchemes)
            when {
                nav == Nav.BLOCK -> true
                nav == Nav.IN_APP -> false
                // Web addresses inside a frame of the page stay there; only the page itself or app links leave.
                !mainFrame && (url.startsWith("http://", true) || url.startsWith("https://", true)) -> false
                else -> {
                    openOutside(url)
                    true
                }
            }
        } catch (t: Throwable) {
            Log.e("link handling failed", t)
            false
        }
    }

    private fun openOutside(url: String) {
        val scheme = NavRules.scheme(url)
        var opened = false
        try {
            if (scheme == "intent") {
                val parsed = Intent.parseUri(url, Intent.URI_INTENT_SCHEME)
                parsed.addCategory(Intent.CATEGORY_BROWSABLE)
                parsed.component = null
                parsed.selector = null
                try {
                    startActivity(parsed)
                    opened = true
                } catch (_: Throwable) {
                    val fallbackUrl = parsed.getStringExtra("browser_fallback_url")
                    val pkg = parsed.`package`
                    if (!fallbackUrl.isNullOrEmpty() && (fallbackUrl.startsWith("http://") || fallbackUrl.startsWith("https://"))) {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(fallbackUrl)))
                        opened = true
                    } else if (!pkg.isNullOrEmpty()) {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$pkg")))
                        opened = true
                    }
                }
            } else {
                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                opened = true
            }
        } catch (t: Throwable) {
            Log.w("no app on this device can open a \"$scheme\" link")
        }
        Core.onWebviewEvent(
            decisionId, "external_open", wall,
            mapOf("scheme" to scheme, "host" to NavRules.host(url).takeIf { it.isNotEmpty() }, "opened" to opened)
        )
    }

    private inner class Client : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean =
            route(request?.url?.toString(), request?.isForMainFrame ?: true)

        @Deprecated("Deprecated in Java")
        @Suppress("OVERRIDE_DEPRECATION")
        override fun shouldOverrideUrlLoading(view: WebView?, url: String?): Boolean = route(url, true)

        override fun onPageFinished(view: WebView?, url: String?) {
            if (firstLoadFailed || firstLoadDone) return
            firstLoadDone = true
            if (!shownSent) {
                shownSent = true
                Core.onWebviewEvent(decisionId, "screen_shown", wall, null)
            }
        }

        @TargetApi(23)
        override fun onReceivedError(view: WebView?, request: WebResourceRequest?, error: WebResourceError?) {
            if (request != null && request.isForMainFrame) fail("load_error")
        }

        @Deprecated("Deprecated in Java")
        @Suppress("OVERRIDE_DEPRECATION")
        override fun onReceivedError(view: WebView?, errorCode: Int, description: String?, failingUrl: String?) {
            if (Build.VERSION.SDK_INT < 23) fail("load_error")
        }

        override fun onReceivedHttpError(view: WebView?, request: WebResourceRequest?, errorResponse: WebResourceResponse?) {
            val status = errorResponse?.statusCode ?: 0
            if (request != null && request.isForMainFrame && status >= 400) fail("http_$status")
        }

        @TargetApi(26)
        override fun onRenderProcessGone(view: WebView?, detail: RenderProcessGoneDetail?): Boolean {
            // The page's process ended. Close this screen instead of letting the app be closed by the system.
            fail("renderer_gone")
            finish()
            return true
        }
    }

    private inner class Chrome : WebChromeClient() {
        override fun onShowFileChooser(webView: WebView?, filePathCallback: ValueCallback<Array<Uri>>?, fileChooserParams: FileChooserParams?): Boolean {
            fileCallback?.onReceiveValue(null)
            fileCallback = filePathCallback
            return try {
                startActivityForResult(fileChooserParams!!.createIntent(), REQUEST_FILE)
                true
            } catch (t: Throwable) {
                fileCallback = null
                filePathCallback?.onReceiveValue(null)
                true
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_FILE) {
            val cb = fileCallback
            fileCallback = null
            try {
                cb?.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(resultCode, data))
            } catch (_: Throwable) {
                cb?.onReceiveValue(null)
            }
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        try { outState.putBoolean(STATE_SHOWN_SENT, shownSent) } catch (_: Throwable) { }
    }

    override fun onDestroy() {
        try {
            if (!isFinishing) Log.d("the web page screen is being destroyed by the system and will be created again (changed device settings: 0x" + Integer.toHexString(changingConfigurations) + ")")
            if (shownSent && isFinishing) Core.onWebviewEvent(decisionId, "closed", wall, null)
            val view = webView
            webView = null
            if (view != null) {
                (view.parent as? ViewGroup)?.removeView(view)
                view.destroy()
            }
        } catch (t: Throwable) {
            Log.e("the web page screen did not close cleanly", t)
        }
        super.onDestroy()
    }

    @TargetApi(33)
    private object Api33 {
        fun registerBack(activity: Activity, onBack: () -> Unit) {
            activity.onBackInvokedDispatcher.registerOnBackInvokedCallback(
                android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT
            ) { onBack() }
        }
    }

    internal companion object {
        private const val EXTRA_URL = "io.nextwavelab.nextofferwall.URL"
        private const val EXTRA_WALL = "io.nextwavelab.nextofferwall.WALL"
        private const val EXTRA_DECISION = "io.nextwavelab.nextofferwall.DECISION"
        private const val EXTRA_DEFAULT = "io.nextwavelab.nextofferwall.DEFAULT"
        private const val EXTRA_RULE_HOSTS = "io.nextwavelab.nextofferwall.RULE_HOSTS"
        private const val EXTRA_RULE_PATHS = "io.nextwavelab.nextofferwall.RULE_PATHS"
        private const val EXTRA_BLOCK = "io.nextwavelab.nextofferwall.BLOCK"
        private const val EXTRA_CLOSE_ON_BACK = "io.nextwavelab.nextofferwall.CLOSE_ON_BACK"
        private const val REQUEST_FILE = 0x4e58
        private const val STATE_SHOWN_SENT = "io.nextwavelab.nextofferwall.SHOWN_SENT"

        internal fun intent(context: Context, url: String, wall: String, decisionId: String?, config: WallConfig?, isDefault: Boolean): Intent {
            val i = Intent(context, NextOfferwallActivity::class.java)
            i.putExtra(EXTRA_URL, url)
            i.putExtra(EXTRA_WALL, wall)
            if (decisionId != null) i.putExtra(EXTRA_DECISION, decisionId)
            i.putExtra(EXTRA_DEFAULT, isDefault)
            if (config != null) {
                i.putStringArrayListExtra(EXTRA_RULE_HOSTS, ArrayList(config.externalRules.map { it.host }))
                i.putStringArrayListExtra(EXTRA_RULE_PATHS, ArrayList(config.externalRules.map { it.pathContains ?: "" }))
                i.putStringArrayListExtra(EXTRA_BLOCK, ArrayList(config.blockSchemes))
                i.putStringArrayListExtra(EXTRA_CLOSE_ON_BACK, ArrayList(config.closeOnBackContains))
            }
            return i
        }
    }
}
