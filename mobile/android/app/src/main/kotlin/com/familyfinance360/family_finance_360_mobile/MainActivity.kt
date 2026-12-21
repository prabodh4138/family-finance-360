package com.familyfinance360.family_finance_360_mobile

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.content.FileProvider
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "com.familyfinance360.app/platform"
    private val pickJsonRequestCode = 9402
    private val pickImageRequestCode = 9403
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingImageScanResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getVersionInfo" -> {
                        try {
                            val pInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                packageManager.getPackageInfo(
                                    packageName,
                                    PackageManager.PackageInfoFlags.of(0)
                                )
                            } else {
                                @Suppress("DEPRECATION")
                                packageManager.getPackageInfo(packageName, 0)
                            }
                            val vCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                pInfo.longVersionCode.toInt()
                            } else {
                                @Suppress("DEPRECATION")
                                pInfo.versionCode
                            }
                            result.success(
                                mapOf(
                                    "versionCode" to vCode,
                                    "versionName" to (pInfo.versionName ?: "1.0.0"),
                                    "packageName" to packageName,
                                    "filesDir" to filesDir.absolutePath
                                )
                            )
                        } catch (e: Exception) {
                            result.error("VERSION_ERROR", e.message, null)
                        }
                    }

                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.error("INVALID_URL", "URL is required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_URL_ERROR", e.message, null)
                        }
                    }

                    "saveAndShareFile" -> {
                        val filename = call.argument<String>("filename") ?: "export.txt"
                        val content = call.argument<String>("content") ?: ""
                        val mimeType = call.argument<String>("mimeType") ?: "text/plain"
                        try {
                            val dir = File(filesDir, "exports").apply { mkdirs() }
                            val file = File(dir, filename)
                            file.writeText(content)
                            val uri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                file
                            )
                            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                                type = mimeType
                                putExtra(Intent.EXTRA_STREAM, uri)
                                putExtra(Intent.EXTRA_SUBJECT, filename)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(Intent.createChooser(shareIntent, "Share $filename"))
                            result.success(file.absolutePath)
                        } catch (e: Exception) {
                            result.error("SHARE_ERROR", e.message, null)
                        }
                    }

                    "pickJsonFile" -> {
                        if (pendingPickResult != null) {
                            result.error("BUSY", "File picker already open", null)
                            return@setMethodCallHandler
                        }
                        pendingPickResult = result
                        try {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf("application/json", "text/json", "text/plain")
                                )
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, pickJsonRequestCode)
                        } catch (e: Exception) {
                            pendingPickResult = null
                            result.error("PICKER_ERROR", e.message, null)
                        }
                    }

                    "pickAndScanScreenshot" -> {
                        if (pendingImageScanResult != null) {
                            result.error("BUSY", "Screenshot picker already open", null)
                            return@setMethodCallHandler
                        }
                        pendingImageScanResult = result
                        try {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "image/*"
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, pickImageRequestCode)
                        } catch (e: Exception) {
                            pendingImageScanResult = null
                            result.error("IMAGE_PICK_ERROR", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == pickJsonRequestCode && pendingPickResult != null) {
            val callback = pendingPickResult
            pendingPickResult = null
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                callback?.success(null)
                return
            }
            try {
                val uri = data.data!!
                val text = contentResolver.openInputStream(uri)?.bufferedReader()?.use { it.readText() }
                callback?.success(text)
            } catch (e: Exception) {
                callback?.error("READ_ERROR", e.message, null)
            }
            return
        }

        if (requestCode == pickImageRequestCode && pendingImageScanResult != null) {
            val callback = pendingImageScanResult
            pendingImageScanResult = null
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                callback?.success(null)
                return
            }
            try {
                val uri = data.data!!
                val image = InputImage.fromFilePath(this, uri)
                val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                recognizer.process(image)
                    .addOnSuccessListener { visionText ->
                        val lineList = mutableListOf<Map<String, Any>>()
                        for (block in visionText.textBlocks) {
                            for (line in block.lines) {
                                val box = line.boundingBox
                                if (box != null) {
                                    lineList.add(
                                        mapOf(
                                            "text" to line.text,
                                            "left" to box.left,
                                            "top" to box.top,
                                            "right" to box.right,
                                            "bottom" to box.bottom
                                        )
                                    )
                                }
                            }
                        }
                        callback?.success(
                            mapOf(
                                "imageWidth" to image.width,
                                "imageHeight" to image.height,
                                "fullText" to visionText.text,
                                "lines" to lineList
                            )
                        )
                    }
                    .addOnFailureListener { exc ->
                        callback?.error(
                            "OCR_ERROR",
                            exc.message ?: "Failed to read text from screenshot. Ensure Google Play Services OCR is ready and retry.",
                            null
                        )
                    }
            } catch (e: Exception) {
                callback?.error("OCR_INIT_ERROR", e.message, null)
            }
        }
    }
}
