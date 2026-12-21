package com.familyfinance360.app

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Rect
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
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.exifinterface.media.ExifInterface
import androidx.swiperefreshlayout.widget.SwipeRefreshLayout
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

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

        WindowCompat.setDecorFitsSystemWindows(window, true)
        buildLayout()
        setContentView(rootLayout)

        window.statusBarColor = Color.parseColor("#10251D")

        // Ensure Android status bar, punch-hole cutout, bottom nav bar, and IME keyboard never overlap layouts
        ViewCompat.setOnApplyWindowInsetsListener(rootLayout) { v, windowInsets ->
            val insets = windowInsets.getInsets(
                WindowInsetsCompat.Type.systemBars() or
                    WindowInsetsCompat.Type.displayCutout() or
                    WindowInsetsCompat.Type.ime()
            )
            v.setPadding(insets.left, insets.top, insets.right, insets.bottom)
            WindowInsetsCompat.CONSUMED
        }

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
            textZoom = 100
            setSupportZoom(false)
            builtInZoomControls = false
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
        rootLayout = FrameLayout(this).apply {
            setBackgroundColor(Color.parseColor("#10251D"))
        }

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
            splashSubtitle.text = "Applying latest update pushed by developer ($newBuildId)"
            splashOverlay.visibility = View.VISIBLE
        }
        webView.clearCache(true)
        webView.loadUrl("$DEFAULT_APP_URL/?v=${Uri.encode(newBuildId)}")
    }

    private fun isTrustedOrigin(): Boolean {
        val current = webView.url ?: return false
        return current.startsWith(DEFAULT_APP_URL)
    }

    private fun loadOrientedBitmap(uri: Uri): Bitmap? {
        val raw = contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it) } ?: return null
        val orientation = contentResolver.openInputStream(uri)?.use {
            ExifInterface(it).getAttributeInt(
                ExifInterface.TAG_ORIENTATION,
                ExifInterface.ORIENTATION_NORMAL
            )
        } ?: ExifInterface.ORIENTATION_NORMAL

        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
            else -> return raw
        }
        return Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, matrix, true)
    }

    /**
     * Google ML Kit often misreads the Indian Rupee glyph '₹' as digit '7' (turning "₹40" into "740"
     * and "+ ₹15,000" into "+ 715,000").
     * Inspects the symbol's horizontal bar profile in the bitmap: '₹' has TWO strong horizontal bars
     * across 0..52% height, whereas a real '7' has only ONE top bar (0..22%) and narrow diagonal middle ink.
     */
    private fun looksLikeRupeeSymbol(bitmap: Bitmap, box: Rect): Boolean {
        val left = max(0, box.left - 1)
        val top = max(0, box.top - 1)
        val right = min(bitmap.width - 1, box.right + 1)
        val bottom = min(bitmap.height - 1, box.bottom + 1)
        val w = right - left + 1
        val h = bottom - top + 1
        if (w < 5 || h < 8) return false

        fun lum(px: Int): Int {
            return (0.299 * Color.red(px) + 0.587 * Color.green(px) + 0.114 * Color.blue(px)).toInt()
        }

        // Estimate background luminance from box corners
        val bgLum = (
            lum(bitmap.getPixel(left, top)) +
                lum(bitmap.getPixel(right, top)) +
                lum(bitmap.getPixel(left, bottom)) +
                lum(bitmap.getPixel(right, bottom))
            ) / 4

        val rowDensities = FloatArray(h)
        for (ry in 0 until h) {
            var ink = 0
            val py = top + ry
            for (rx in 0 until w) {
                if (abs(lum(bitmap.getPixel(left + rx, py)) - bgLum) > 36) {
                    ink++
                }
            }
            rowDensities[ry] = ink.toFloat() / w.toFloat()
        }

        val topEnd = max(1, (h * 0.24f).toInt())
        val midStart = max(topEnd, (h * 0.24f).toInt())
        val midEnd = min(h - 1, (h * 0.52f).toInt())

        var maxTop = 0f
        for (i in 0 until topEnd) maxTop = max(maxTop, rowDensities[i])

        var maxMid = 0f
        for (i in midStart..midEnd) maxMid = max(maxMid, rowDensities[i])

        // Digit '7' has strong bar only near top (maxMid < 0.38); '₹' has TWO bars spanning >46% width.
        return maxTop >= 0.45f && maxMid >= 0.45f
    }

    private fun extractCorrectedLineText(bitmap: Bitmap, line: Text.Line): String {
        val box = line.boundingBox ?: return line.text
        if (box.left < bitmap.width * 0.42f) {
            return line.text
        }
        val rebuilt = StringBuilder()
        val elements = line.elements
        for (elIdx in elements.indices) {
            val element = elements[elIdx]
            if (elIdx > 0) rebuilt.append(' ')
            val prevText = if (elIdx > 0) elements[elIdx - 1].text.trim() else ""
            val symSb = StringBuilder()
            val syms = element.symbols
            for (i in syms.indices) {
                val sym = syms[i]
                val sTxt = sym.text
                val nextChar = if (i + 1 < syms.size) {
                    syms[i + 1].text.firstOrNull()
                } else if (elIdx + 1 < elements.size) {
                    elements[elIdx + 1].text.trim().firstOrNull()
                } else {
                    null
                }
                val atAmountStart = symSb.isEmpty() && (elIdx == 0 || prevText == "+" || prevText == "-")
                val afterSignInSameElement = symSb.toString() == "+" || symSb.toString() == "-"
                val isSuspectFirst =
                    (sTxt == "7" || sTxt == "F" || sTxt == "f" || sTxt == "?" || sTxt == "t" || sTxt == "T" || sTxt == "r") &&
                        (atAmountStart || afterSignInSameElement) &&
                        (nextChar?.isDigit() == true)

                if (isSuspectFirst && sym.boundingBox != null && looksLikeRupeeSymbol(bitmap, sym.boundingBox!!)) {
                    symSb.append('₹')
                } else {
                    symSb.append(sTxt)
                }
            }
            rebuilt.append(symSb.toString())
        }
        return rebuilt.toString().ifBlank { line.text }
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
            return "live-shell-1.1.0 ($synced)"
        }
    }

    private fun emitOcrJson(jsonObj: JSONObject) {
        val jsPayload = jsonObj.toString()
        webView.post {
            webView.evaluateJavascript(
                "window.__onAndroidOcrResult && window.__onAndroidOcrResult($jsPayload);",
                null
            )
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
            val uri = data.data!!
            ioExecutor.execute {
                try {
                    val bitmap = loadOrientedBitmap(uri)
                    if (bitmap == null) {
                        runOnUiThread {
                            emitOcrJson(JSONObject().put("error", "Could not decode selected screenshot."))
                        }
                        return@execute
                    }
                    val image = InputImage.fromBitmap(bitmap, 0)
                    val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                    recognizer.process(image)
                        .addOnSuccessListener { visionText ->
                            val linesArr = JSONArray()
                            val correctedFull = StringBuilder()
                            for (block in visionText.textBlocks) {
                                for (line in block.lines) {
                                    val box = line.boundingBox ?: continue
                                    val correctedText = extractCorrectedLineText(bitmap, line)
                                    correctedFull.append(correctedText).append('\n')
                                    linesArr.put(
                                        JSONObject()
                                            .put("text", correctedText)
                                            .put("left", box.left)
                                            .put("top", box.top)
                                            .put("right", box.right)
                                            .put("bottom", box.bottom)
                                    )
                                }
                            }
                            val payload = JSONObject()
                                .put("imageWidth", bitmap.width)
                                .put("imageHeight", bitmap.height)
                                .put("fullText", correctedFull.toString())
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
                    runOnUiThread {
                        emitOcrJson(JSONObject().put("error", e.message ?: "OCR initialization failed"))
                    }
                }
            }
        }
    }

    override fun onDestroy() {
        ioExecutor.shutdownNow()
        super.onDestroy()
    }
}
