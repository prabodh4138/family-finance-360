package com.familyfinance360.app

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.net.Uri
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import androidx.activity.OnBackPressedCallback
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.FileProvider
import androidx.swiperefreshlayout.widget.SwipeRefreshLayout
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

class MainActivity : AppCompatActivity() {

    companion object {
        private const val DEFAULT_APP_URL = "https://family-finance-360-frontend.onrender.com"
        private const val PREFS_NAME = "ff360_live_shell"
        private const val KEY_SYNCED_BUILD_ID = "synced_build_id"
        private const val PICK_OCR_IMAGE_REQ = 7101
        private const val PICK_FILE_CHOOSER_REQ = 7102
    }

    private lateinit var rootLayout: FrameLayout
    private lateinit var swipeRefresh: SwipeRefreshLayout
    private lateinit var webView: WebView
    private lateinit var splashOverlay: LinearLayout
    private lateinit var splashTitle: TextView
    private lateinit var splashSubtitle: TextView
    private lateinit var errorOverlay: LinearLayout
    private lateinit var errorSubtitle: TextView

    private var fileChooserCallback: ValueCallback<Array<Uri>>? = null
    private var initialPageLoaded = false
    private val ioExecutor = Executors.newSingleThreadExecutor()

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        buildLayout()
        setContentView(rootLayout)

        window.statusBarColor = Color.parseColor("#10251D")

        CookieManager.getInstance().apply {
            setAcceptCookie(true)
            setAcceptThirdPartyCookies(webView, true)
        }

        webView.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            databaseEnabled = true
            cacheMode = WebSettings.LOAD_DEFAULT
            useWideViewPort = true
            loadWithOverviewMode = true
            allowFileAccess = false
            allowContentAccess = true
            mediaPlaybackRequiresUserGesture = false
        }

        webView.addJavascriptInterface(AndroidBridge(), "AndroidApp")

        webView.setOnScrollChangeListener { _, _, scrollY, _, _ ->
            swipeRefresh.isEnabled = scrollY == 0
        }

        swipeRefresh.setOnRefreshListener {
            checkRemoteGitHubUpdate(forceReload = true)
        }

        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                val url = request?.url?.toString() ?: return false
                if (url.startsWith(DEFAULT_APP_URL)) {
                    return false
                }
                // External links (e.g. GitHub APK / help) open safely in system browser
                return try {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                    true
                } catch (_: Exception) {
                    false
                }
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                super.onPageFinished(view, url)
                initialPageLoaded = true
                swipeRefresh.isRefreshing = false
                splashOverlay.visibility = View.GONE
                errorOverlay.visibility = View.GONE
                CookieManager.getInstance().flush()
            }

            override fun onReceivedError(
                view: WebView?,
                request: WebResourceRequest?,
                error: WebResourceError?
            ) {
                if (request?.isForMainFrame == true) {
                    swipeRefresh.isRefreshing = false
                    splashOverlay.visibility = View.GONE
                    errorSubtitle.text =
                        "Could not connect to Family Finance 360 cloud.\nCheck mobile data / Wi-Fi (Render servers take ~30s to wake if idle)."
                    errorOverlay.visibility = View.VISIBLE
                }
            }
        }

        webView.webChromeClient = object : WebChromeClient() {
            override fun onShowFileChooser(
                webView: WebView?,
                filePathCallback: ValueCallback<Array<Uri>>?,
                fileChooserParams: FileChooserParams?
            ): Boolean {
                fileChooserCallback?.onReceiveValue(null)
                fileChooserCallback = filePathCallback
                return try {
                    val intent = fileChooserParams?.createIntent() ?: Intent(Intent.ACTION_GET_CONTENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, PICK_FILE_CHOOSER_REQ)
                    true
                } catch (_: Exception) {
                    fileChooserCallback = null
                    false
                }
            }
        }

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                if (webView.canGoBack()) {
                    webView.goBack()
                } else {
                    finish()
                }
            }
        })

        // Initial launch + immediate remote GitHub-push version check
        loadLiveApp()
        checkRemoteGitHubUpdate(forceReload = false)
    }

    override fun onResume() {
        super.onResume()
        if (initialPageLoaded) {
            checkRemoteGitHubUpdate(forceReload = false)
        }
    }

    override fun onPause() {
        super.onPause()
        CookieManager.getInstance().flush()
    }

    private fun buildLayout() {
        rootLayout = FrameLayout(this)

        swipeRefresh = SwipeRefreshLayout(this).apply {
            setColorSchemeColors(Color.parseColor("#236B49"))
        }
        webView = WebView(this).apply {
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        }
        swipeRefresh.addView(webView)
        rootLayout.addView(swipeRefresh)

        // Emerald Splash / Live Update Overlay
        splashOverlay = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(Color.parseColor("#10251D"))
            setPadding(48, 48, 48, 48)
        }
        val spinner = ProgressBar(this)
        splashTitle = TextView(this).apply {
            text = "Family Finance 360"
            setTextColor(Color.WHITE)
            textSize = 22f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            setPadding(0, 28, 0, 10)
        }
        splashSubtitle = TextView(this).apply {
            text = "Syncing latest family ledger..."
            setTextColor(Color.parseColor("#A9CBB8"))
            textSize = 13f
            gravity = Gravity.CENTER
        }
        splashOverlay.addView(spinner)
        splashOverlay.addView(splashTitle)
        splashOverlay.addView(splashSubtitle)
        rootLayout.addView(splashOverlay)

        // Retry Overlay for Offline / Waking Server
        errorOverlay = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(Color.parseColor("#F5F7F5"))
            setPadding(64, 64, 64, 64)
            visibility = View.GONE
        }
        val errTitle = TextView(this).apply {
            text = "Connection Interrupted"
            setTextColor(Color.parseColor("#183326"))
            textSize = 20f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, 16)
        }
        errorSubtitle = TextView(this).apply {
            text = "Unable to load Family Finance 360."
            setTextColor(Color.parseColor("#5B6B60"))
            textSize = 14f
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, 32)
        }
        val retryBtn = Button(this).apply {
            text = "Retry Connection"
            setBackgroundColor(Color.parseColor("#236B49"))
            setTextColor(Color.WHITE)
            setPadding(48, 24, 48, 24)
            setOnClickListener {
                errorOverlay.visibility = View.GONE
                splashTitle.text = "Family Finance 360"
                splashSubtitle.text = "Reconnecting to cloud server..."
                splashOverlay.visibility = View.VISIBLE
                loadLiveApp(cacheBust = true)
            }
        }
        errorOverlay.addView(errTitle)
        errorOverlay.addView(errorSubtitle)
        errorOverlay.addView(retryBtn)
        rootLayout.addView(errorOverlay)
    }

    private fun loadLiveApp(cacheBust: Boolean = false) {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val buildId = prefs.getString(KEY_SYNCED_BUILD_ID, null)
        val url = if (cacheBust || buildId != null) {
            "$DEFAULT_APP_URL/?v=${Uri.encode(buildId ?: System.currentTimeMillis().toString())}"
        } else {
            DEFAULT_APP_URL
        }
        webView.loadUrl(url)
    }

    private fun checkRemoteGitHubUpdate(forceReload: Boolean) {
        ioExecutor.execute {
            try {
                val url = URL("$DEFAULT_APP_URL/live-version.json?t=${System.currentTimeMillis()}")
                val conn = (url.openConnection() as HttpURLConnection).apply {
                    connectTimeout = 8000
                    readTimeout = 8000
                    useCaches = false
                    setRequestProperty("Cache-Control", "no-cache, no-store, must-revalidate")
                }
                if (conn.responseCode in 200..299) {
                    val body = conn.inputStream.bufferedReader().use { it.readText() }
                    val remoteId = JSONObject(body).optString("buildId", "").trim()
                    if (remoteId.isNotEmpty()) {
                        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        val savedId = prefs.getString(KEY_SYNCED_BUILD_ID, null)
                        if (savedId != remoteId || forceReload) {
                            val hadPriorBuild = savedId != null && savedId != remoteId
                            prefs.edit().putString(KEY_SYNCED_BUILD_ID, remoteId).apply()
                            if (hadPriorBuild || forceReload) {
                                runOnUiThread {
                                    applyFreshUpdate(remoteId, isNewPush = hadPriorBuild)
                                }
                                return@execute
                            }
                        }
                    }
                }
            } catch (_: Exception) {
                // Silent if offline; swipeRefresh stops smoothly if forced
            }
            if (forceReload) {
                runOnUiThread {
                    swipeRefresh.isRefreshing = false
                    loadLiveApp(cacheBust = true)
                }
            }
        }
    }

    private fun applyFreshUpdate(newBuildId: String, isNewPush: Boolean) {
        if (isNewPush) {
            splashTitle.text = "Updating App..."
            splashSubtitle.text = "Installing latest update pushed by developer ($newBuildId)"
            splashOverlay.visibility = View.VISIBLE
        }
        webView.clearCache(true)
        webView.loadUrl("$DEFAULT_APP_URL/?v=${Uri.encode(newBuildId)}")
    }

    private fun isTrustedOrigin(): Boolean {
        val current = webView.url ?: return false
        return current.startsWith(DEFAULT_APP_URL)
    }

    inner class AndroidBridge {
        @JavascriptInterface
        fun pickAndScanScreenshot() {
            runOnUiThread {
                if (!isTrustedOrigin()) return@runOnUiThread
                try {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "image/*"
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, PICK_OCR_IMAGE_REQ)
                } catch (e: Exception) {
                    emitOcrJson(JSONObject().put("error", e.message ?: "Unable to open gallery"))
                }
            }
        }

        @JavascriptInterface
        fun shareTextFile(filename: String, content: String, mimeType: String) {
            runOnUiThread {
                if (!isTrustedOrigin()) return@runOnUiThread
                try {
                    val safeName = File(filename).name.ifBlank { "export.txt" }
                    val dir = File(filesDir, "exports").apply { mkdirs() }
                    val outFile = File(dir, safeName)
                    outFile.writeText(content)
                    val uri = FileProvider.getUriForFile(
                        this@MainActivity,
                        "$packageName.fileprovider",
                        outFile
                    )
                    val shareIntent = Intent(Intent.ACTION_SEND).apply {
                        type = mimeType.ifBlank { "text/plain" }
                        putExtra(Intent.EXTRA_STREAM, uri)
                        putExtra(Intent.EXTRA_SUBJECT, safeName)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(Intent.createChooser(shareIntent, "Share $safeName"))
                } catch (_: Exception) {
                }
            }
        }

        @JavascriptInterface
        fun forceLiveRefresh(newBuildId: String) {
            runOnUiThread {
                if (!isTrustedOrigin()) return@runOnUiThread
                getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putString(KEY_SYNCED_BUILD_ID, newBuildId)
                    .apply()
                applyFreshUpdate(newBuildId, isNewPush = true)
            }
        }

        @JavascriptInterface
        fun getBuildInfo(): String {
            val synced = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .getString(KEY_SYNCED_BUILD_ID, "initial")
            return "live-shell-1.0.0 ($synced)"
        }
    }

    private fun emitOcrJson(jsonObj: JSONObject) {
        val jsPayload = jsonObj.toString()
        webView.post {
            webView.evaluateJavascript("window.__onAndroidOcrResult && window.__onAndroidOcrResult($jsPayload);", null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)

        if (requestCode == PICK_FILE_CHOOSER_REQ) {
            val uris = if (resultCode == Activity.RESULT_OK && data?.data != null) {
                arrayOf(data.data!!)
            } else {
                null
            }
            fileChooserCallback?.onReceiveValue(uris)
            fileChooserCallback = null
            return
        }

        if (requestCode == PICK_OCR_IMAGE_REQ) {
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                emitOcrJson(JSONObject().put("canceled", true))
                return
            }
            try {
                val uri = data.data!!
                val image = InputImage.fromFilePath(this, uri)
                val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                recognizer.process(image)
                    .addOnSuccessListener { visionText ->
                        val linesArr = JSONArray()
                        for (block in visionText.textBlocks) {
                            for (line in block.lines) {
                                val box = line.boundingBox
                                if (box != null) {
                                    linesArr.put(
                                        JSONObject()
                                            .put("text", line.text)
                                            .put("left", box.left)
                                            .put("top", box.top)
                                            .put("right", box.right)
                                            .put("bottom", box.bottom)
                                    )
                                }
                            }
                        }
                        val payload = JSONObject()
                            .put("imageWidth", image.width)
                            .put("imageHeight", image.height)
                            .put("fullText", visionText.text)
                            .put("lines", linesArr)
                        emitOcrJson(payload)
                    }
                    .addOnFailureListener { exc ->
                        emitOcrJson(
                            JSONObject().put(
                                "error",
                                exc.message ?: "Failed to scan screenshot. Try again in a moment."
                            )
                        )
                    }
            } catch (e: Exception) {
                emitOcrJson(JSONObject().put("error", e.message ?: "OCR initialization failed"))
            }
        }
    }

    override fun onDestroy() {
        ioExecutor.shutdownNow()
        super.onDestroy()
    }
}
