package com.ting.app

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.content.FileProvider
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.encryption.InvalidPasswordException
import com.tom_roush.pdfbox.rendering.PDFRenderer
import com.tom_roush.pdfbox.text.PDFTextStripper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private var notifChannel: MethodChannel? = null
    private var platformChannel: MethodChannel? = null
    private var pendingTestPayload: Pair<String, String>? = null
    private var pendingTestResult: MethodChannel.Result? = null
    private var pendingImageResult: MethodChannel.Result? = null
    private var pendingCameraFile: File? = null
    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingSaveBytes: ByteArray? = null
    private var pendingOpenBackupResult: MethodChannel.Result? = null
    private var pendingOpenStatementResult: MethodChannel.Result? = null
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private var pdfBoxReady = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NOTIFICATIONS_CHANNEL,
        )
        notifChannel = channel
        channel.setMethodCallHandler(::handleNotificationMethodCall)

        val helperChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PLATFORM_CHANNEL,
        )
        platformChannel = helperChannel
        helperChannel.setMethodCallHandler(::handlePlatformMethodCall)

        TingNotificationEventBus.setListener {
            notifChannel?.invokeMethod("onNotificationQueued", null)
        }
    }

    override fun onDestroy() {
        TingNotificationEventBus.setListener(null)
        notifChannel?.setMethodCallHandler(null)
        notifChannel = null
        platformChannel?.setMethodCallHandler(null)
        platformChannel = null
        ioExecutor.shutdown()
        super.onDestroy()
    }

    private fun handlePlatformMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "openExternalUrl" -> {
                val url = call.argument<String>("url").orEmpty()
                if (url.isBlank()) {
                    result.success(false)
                    return
                }
                try {
                    val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                    result.success(true)
                } catch (_: Exception) {
                    result.success(false)
                }
            }

            "pickReceiptImage" -> {
                launchReceiptGalleryPicker(result)
            }

            "captureReceiptPhoto" -> {
                launchReceiptCamera(result)
            }

            "rasterizePdfFirstPage" -> {
                val pdfPath = call.argument<String>("path").orEmpty()
                result.success(rasterizePdfFirstPage(pdfPath))
            }

            "saveExportFile" -> {
                val bytes = call.argument<ByteArray>("bytes")
                val fileName = call.argument<String>("fileName") ?: "ting_export"
                val mimeType = call.argument<String>("mimeType") ?: "*/*"
                if (bytes == null) {
                    result.success(false)
                } else {
                    launchSaveExportDocument(bytes, fileName, mimeType, result)
                }
            }

            "shareExportFile" -> {
                val bytes = call.argument<ByteArray>("bytes")
                val fileName = call.argument<String>("fileName") ?: "ting_export"
                val mimeType = call.argument<String>("mimeType") ?: "*/*"
                if (bytes == null) {
                    result.success(false)
                } else {
                    result.success(shareExportFile(bytes, fileName, mimeType))
                }
            }

            "pickBackupFile" -> {
                launchOpenBackupDocument(result)
            }

            "pickStatementFile" -> {
                launchOpenStatementDocument(result)
            }

            "extractPdfText" -> {
                val pdfPath = call.argument<String>("path").orEmpty()
                val password = call.argument<String>("password")
                extractPdfTextAsync(pdfPath, password, result)
            }

            "rasterizePdfPage" -> {
                val pdfPath = call.argument<String>("path").orEmpty()
                val pageIndex = call.argument<Int>("pageIndex") ?: 0
                val password = call.argument<String>("password")
                rasterizePdfPageAsync(pdfPath, pageIndex, password, result)
            }

            else -> result.notImplemented()
        }
    }

    private fun exportsCacheDir(): File {
        return File(cacheDir, "exports").apply { mkdirs() }
    }

    private fun launchSaveExportDocument(
        bytes: ByteArray,
        fileName: String,
        mimeType: String,
        result: MethodChannel.Result,
    ) {
        if (pendingSaveResult != null) {
            result.success(false)
            return
        }
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mimeType
            putExtra(Intent.EXTRA_TITLE, fileName)
        }
        try {
            pendingSaveBytes = bytes
            pendingSaveResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_SAVE_EXPORT)
        } catch (_: Exception) {
            pendingSaveBytes = null
            pendingSaveResult = null
            result.success(false)
        }
    }

    private fun shareExportFile(
        bytes: ByteArray,
        fileName: String,
        mimeType: String,
    ): Boolean {
        return try {
            val safeName = fileName.replace(Regex("[^A-Za-z0-9._-]"), "_")
            val outFile = File(exportsCacheDir(), safeName)
            FileOutputStream(outFile).use { it.write(bytes) }
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                outFile,
            )
            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(shareIntent, "Share $safeName"))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun launchOpenBackupDocument(result: MethodChannel.Result) {
        if (pendingOpenBackupResult != null) {
            result.success(null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf("application/json", "text/plain", "application/octet-stream"),
            )
        }
        try {
            pendingOpenBackupResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_OPEN_BACKUP)
        } catch (_: Exception) {
            pendingOpenBackupResult = null
            result.success(null)
        }
    }

    private fun statementsCacheDir(): File {
        return File(cacheDir, "statements").apply { mkdirs() }
    }

    private fun launchOpenStatementDocument(result: MethodChannel.Result) {
        if (pendingOpenStatementResult != null) {
            result.success(null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf(
                    "application/pdf",
                    "text/csv",
                    "text/comma-separated-values",
                    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                    "application/vnd.ms-excel",
                    "text/plain",
                ),
            )
        }
        try {
            pendingOpenStatementResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_OPEN_STATEMENT)
        } catch (_: Exception) {
            pendingOpenStatementResult = null
            result.success(null)
        }
    }

    private fun queryDisplayName(uri: Uri): String {
        var name = ""
        try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) {
                        name = cursor.getString(idx).orEmpty()
                    }
                }
            }
        } catch (_: Exception) {
        }
        if (name.isBlank()) {
            name = uri.lastPathSegment?.substringAfterLast('/') ?: "statement"
        }
        return name
    }

    private fun copyStatementUriToCache(uri: Uri): Map<String, String>? {
        return try {
            val fileName = queryDisplayName(uri)
            val mime = contentResolver.getType(uri).orEmpty().lowercase()
            val rawExt = fileName.substringAfterLast('.', "").lowercase()
            val ext = when {
                rawExt in setOf("pdf", "csv", "xlsx") -> rawExt
                mime.contains("pdf") -> "pdf"
                mime.contains("spreadsheetml") || mime.contains("excel") -> "xlsx"
                mime.contains("csv") -> "csv"
                else -> rawExt.ifEmpty { "csv" }
            }
            val outFile = File(
                statementsCacheDir(),
                "stmt_${System.currentTimeMillis()}.$ext",
            )
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(outFile).use { output ->
                    input.copyTo(output)
                }
            } ?: return null
            mapOf(
                "path" to outFile.absolutePath,
                "fileName" to fileName,
                "extension" to ext,
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun ensurePdfBoxInitialized() {
        if (!pdfBoxReady) {
            PDFBoxResourceLoader.init(applicationContext)
            pdfBoxReady = true
        }
    }

    private fun extractPdfTextAsync(
        pdfPath: String,
        password: String?,
        result: MethodChannel.Result,
    ) {
        ioExecutor.execute {
            val payload = extractPdfTextSync(pdfPath, password)
            runOnUiThread { result.success(payload) }
        }
    }

    private fun extractPdfTextSync(
        pdfPath: String,
        password: String?,
    ): Map<String, Any> {
        if (pdfPath.isBlank()) {
            return mapOf("status" to "error", "pages" to emptyList<String>(), "pageCount" to 0)
        }
        val file = File(pdfPath)
        if (!file.exists()) {
            return mapOf("status" to "error", "pages" to emptyList<String>(), "pageCount" to 0)
        }
        ensurePdfBoxInitialized()
        var doc: PDDocument? = null
        return try {
            doc = if (password.isNullOrEmpty()) {
                PDDocument.load(file)
            } else {
                PDDocument.load(file, password)
            }
            val totalPages = doc.numberOfPages
            val limit = totalPages.coerceAtMost(50)
            val pages = ArrayList<String>(limit)
            val stripper = PDFTextStripper().apply {
                sortByPosition = true
            }
            var totalChars = 0
            for (p in 1..limit) {
                stripper.startPage = p
                stripper.endPage = p
                val text = stripper.getText(doc).orEmpty()
                pages.add(text)
                totalChars += text.trim().length
            }
            val status = if (totalChars < 30 && totalPages > 0) "empty_scanned" else "ok"
            mapOf(
                "status" to status,
                "pages" to pages,
                "pageCount" to totalPages,
            )
        } catch (_: InvalidPasswordException) {
            val status = if (password.isNullOrEmpty()) "password_required" else "wrong_password"
            mapOf("status" to status, "pages" to emptyList<String>(), "pageCount" to 0)
        } catch (_: Exception) {
            mapOf("status" to "error", "pages" to emptyList<String>(), "pageCount" to 0)
        } finally {
            try {
                doc?.close()
            } catch (_: Exception) {
            }
        }
    }

    private fun rasterizePdfPageAsync(
        pdfPath: String,
        pageIndex: Int,
        password: String?,
        result: MethodChannel.Result,
    ) {
        ioExecutor.execute {
            val outPath = rasterizePdfPageSync(pdfPath, pageIndex, password)
            runOnUiThread { result.success(outPath) }
        }
    }

    private fun rasterizePdfPageSync(
        pdfPath: String,
        pageIndex: Int,
        password: String?,
    ): String? {
        if (pdfPath.isBlank() || pageIndex < 0) return null
        val file = File(pdfPath)
        if (!file.exists()) return null
        ensurePdfBoxInitialized()
        var doc: PDDocument? = null
        return try {
            doc = if (password.isNullOrEmpty()) {
                PDDocument.load(file)
            } else {
                PDDocument.load(file, password)
            }
            if (pageIndex >= doc.numberOfPages) return null
            val renderer = PDFRenderer(doc)
            val bitmap = renderer.renderImageWithDPI(pageIndex, 160f)
            val outFile = File(
                receiptsCacheDir(),
                "pdf_p${pageIndex}_${System.currentTimeMillis()}.png",
            )
            FileOutputStream(outFile).use { out ->
                bitmap.compress(Bitmap.CompressFormat.PNG, 92, out)
            }
            bitmap.recycle()
            outFile.absolutePath
        } catch (_: Exception) {
            null
        } finally {
            try {
                doc?.close()
            } catch (_: Exception) {
            }
        }
    }

    private fun receiptsCacheDir(): File {
        return File(cacheDir, "receipts").apply { mkdirs() }
    }

    private fun launchReceiptGalleryPicker(result: MethodChannel.Result) {
        if (pendingImageResult != null) {
            result.success(null)
            return
        }
        val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
            type = "image/*"
            addCategory(Intent.CATEGORY_OPENABLE)
        }
        try {
            pendingImageResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_PICK_RECEIPT)
        } catch (_: Exception) {
            pendingImageResult = null
            result.success(null)
        }
    }

    private fun launchReceiptCamera(result: MethodChannel.Result) {
        if (pendingImageResult != null) {
            result.success(null)
            return
        }
        try {
            val outFile = File(receiptsCacheDir(), "cam_${System.currentTimeMillis()}.jpg")
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                outFile,
            )
            val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                putExtra(MediaStore.EXTRA_OUTPUT, uri)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            pendingCameraFile = outFile
            pendingImageResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_CAPTURE_RECEIPT)
        } catch (_: Exception) {
            pendingCameraFile = null
            pendingImageResult = null
            result.success(null)
        }
    }

    private fun copyUriToCacheFile(uri: Uri): String? {
        return try {
            val outFile = File(receiptsCacheDir(), "picked_${System.currentTimeMillis()}.jpg")
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(outFile).use { output ->
                    input.copyTo(output)
                }
            } ?: return null
            outFile.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    private fun rasterizePdfFirstPage(pdfPath: String): String? {
        if (pdfPath.isBlank()) return null
        val sourceFile = File(pdfPath)
        if (!sourceFile.exists()) return null

        var pfd: ParcelFileDescriptor? = null
        var renderer: PdfRenderer? = null
        return try {
            pfd = ParcelFileDescriptor.open(sourceFile, ParcelFileDescriptor.MODE_READ_ONLY)
            renderer = PdfRenderer(pfd)
            if (renderer.pageCount <= 0) return null

            renderer.openPage(0).use { page ->
                val scale = 2
                val width = (page.width * scale).coerceIn(600, 2200)
                val height = (page.height * scale).coerceIn(600, 3200)
                val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(bitmap)
                canvas.drawColor(Color.WHITE)
                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)

                val outFile = File(receiptsCacheDir(), "pdf_p0_${System.currentTimeMillis()}.png")
                FileOutputStream(outFile).use { out ->
                    bitmap.compress(Bitmap.CompressFormat.PNG, 95, out)
                }
                bitmap.recycle()
                outFile.absolutePath
            }
        } catch (_: Exception) {
            null
        } finally {
            try {
                renderer?.close()
            } catch (_: Exception) {
            }
            try {
                pfd?.close()
            } catch (_: Exception) {
            }
        }
    }

    @Deprecated("Uses FlutterActivity result hook for thin photo/camera intents")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            REQ_PICK_RECEIPT -> {
                val res = pendingImageResult
                pendingImageResult = null
                if (res != null) {
                    val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
                    res.success(uri?.let(::copyUriToCacheFile))
                }
            }

            REQ_CAPTURE_RECEIPT -> {
                val res = pendingImageResult
                val file = pendingCameraFile
                pendingImageResult = null
                pendingCameraFile = null
                if (res != null) {
                    if (resultCode == Activity.RESULT_OK && file != null && file.exists() && file.length() > 0L) {
                        res.success(file.absolutePath)
                    } else {
                        res.success(null)
                    }
                }
            }

            REQ_SAVE_EXPORT -> {
                val res = pendingSaveResult
                val bytes = pendingSaveBytes
                pendingSaveResult = null
                pendingSaveBytes = null
                if (res != null) {
                    val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
                    if (uri != null && bytes != null) {
                        val saved = try {
                            contentResolver.openOutputStream(uri)?.use { out ->
                                out.write(bytes)
                                out.flush()
                            } != null
                        } catch (_: Exception) {
                            false
                        }
                        res.success(saved)
                    } else {
                        res.success(false)
                    }
                }
            }

            REQ_OPEN_BACKUP -> {
                val res = pendingOpenBackupResult
                pendingOpenBackupResult = null
                if (res != null) {
                    val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
                    val content = if (uri != null) {
                        try {
                            contentResolver.openInputStream(uri)?.bufferedReader(Charsets.UTF_8)
                                ?.use { it.readText() }
                        } catch (_: Exception) {
                            null
                        }
                    } else {
                        null
                    }
                    res.success(content)
                }
            }

            REQ_OPEN_STATEMENT -> {
                val res = pendingOpenStatementResult
                pendingOpenStatementResult = null
                if (res != null) {
                    val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
                    res.success(uri?.let(::copyStatementUriToCache))
                }
            }
        }
    }

    private fun handleNotificationMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isNotificationAccessEnabled" -> {
                result.success(isNotificationListenerEnabled())
            }

            "openNotificationAccessSettings" -> {
                openNotificationAccessSettings()
                result.success(true)
            }

            "syncAllowedPackages" -> {
                @Suppress("UNCHECKED_CAST")
                val packages = (call.argument<List<String>>("packages") ?: emptyList())
                TingWhitelistStore.setAllowedPackages(applicationContext, packages)
                result.success(true)
            }

            "getAllowedPackages" -> {
                val packages = TingWhitelistStore.getAllowedPackages(applicationContext).sorted()
                result.success(packages)
            }

            "drainPendingNotifications" -> {
                val batch = TingNativeQueueDb.getInstance(applicationContext)
                    .getPendingBatch()
                    .map { it.toChannelMap() }
                result.success(batch)
            }

            "acknowledgeNotifications" -> {
                val rawIds = call.argument<List<Number>>("ids") ?: emptyList()
                val ids = rawIds.map { it.toLong() }
                val deleted = TingNativeQueueDb.getInstance(applicationContext).deleteByIds(ids)
                result.success(deleted)
            }

            "getInstalledApps" -> {
                result.success(queryLaunchableInstalledApps())
            }

            "postTestNotification" -> {
                val title = call.argument<String>("title") ?: "myBCA"
                val body = call.argument<String>("body")
                    ?: "Pembayaran QRIS sebesar Rp 35.000 di FORE COFFEE berhasil."
                postTestNotification(title, body, result)
            }

            else -> result.notImplemented()
        }
    }

    private fun isNotificationListenerEnabled(): Boolean {
        val enabled = Settings.Secure.getString(
            contentResolver,
            "enabled_notification_listeners",
        ) ?: return false
        val expected = ComponentName(
            this,
            TingNotificationListenerService::class.java,
        ).flattenToString()
        val expectedShort = ComponentName(
            this,
            TingNotificationListenerService::class.java,
        ).flattenToShortString()
        return enabled.split(":").any { token ->
            token == expected || token == expectedShort
        }
    }

    private fun openNotificationAccessSettings() {
        val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            startActivity(intent)
        } catch (_: Exception) {
            val fallback = Intent(Settings.ACTION_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(fallback)
        }
    }

    private fun queryLaunchableInstalledApps(): List<Map<String, String>> {
        val pm = packageManager
        val launcherIntent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        val activities = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(launcherIntent, PackageManager.ResolveInfoFlags.of(0L))
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(launcherIntent, 0)
        }

        val seen = linkedMapOf<String, String>()
        for (info in activities) {
            val pkg = info.activityInfo?.packageName ?: continue
            if (pkg == packageName) continue
            if (seen.containsKey(pkg)) continue
            val label = info.loadLabel(pm).toString().trim()
            if (label.isEmpty()) continue
            seen[pkg] = label
        }

        return seen.entries
            .sortedBy { it.value.lowercase() }
            .map { (pkg, label) ->
                mapOf(
                    "packageName" to pkg,
                    "appName" to label,
                )
            }
    }

    private fun postTestNotification(
        title: String,
        body: String,
        result: MethodChannel.Result,
    ) {
        if (!isNotificationListenerEnabled()) {
            result.success("listener_disabled")
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            pendingTestPayload = title to body
            pendingTestResult = result
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_POST_NOTIF)
            return
        }

        dispatchTestNotification(title, body)
        result.success("sent")
    }

    private fun dispatchTestNotification(title: String, body: String) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = NotificationChannel(
            TingNotificationListenerService.TEST_CAPTURE_CHANNEL_ID,
            "Capture Test",
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "Local test alerts used to verify Ting! notification capture"
        }
        manager.createNotificationChannel(channel)

        val extras = Bundle().apply {
            putBoolean(TingNotificationListenerService.EXTRA_TEST_CAPTURE, true)
            putString(
                TingNotificationListenerService.EXTRA_SIMULATED_PACKAGE,
                "com.bca.mybca.omni.android",
            )
        }
        val notification = Notification.Builder(
            this,
            TingNotificationListenerService.TEST_CAPTURE_CHANNEL_ID,
        )
            .setSmallIcon(R.drawable.ic_stat_ting)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .addExtras(extras)
            .build()

        val notifId = (System.currentTimeMillis() and 0x7FFFFFFF).toInt()
        manager.notify(notifId, notification)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_POST_NOTIF) {
            val payload = pendingTestPayload
            val result = pendingTestResult
            pendingTestPayload = null
            pendingTestResult = null
            if (result != null) {
                val granted = grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
                if (granted && payload != null) {
                    dispatchTestNotification(payload.first, payload.second)
                    result.success("sent")
                } else {
                    result.success("post_permission_denied")
                }
            }
        }
    }

    companion object {
        const val NOTIFICATIONS_CHANNEL = "com.ting.app/notifications"
        const val PLATFORM_CHANNEL = "com.ting.app/platform"
        private const val REQ_POST_NOTIF = 4102
        private const val REQ_PICK_RECEIPT = 4103
        private const val REQ_CAPTURE_RECEIPT = 4104
        private const val REQ_SAVE_EXPORT = 4105
        private const val REQ_OPEN_BACKUP = 4106
        private const val REQ_OPEN_STATEMENT = 4107
    }
}
