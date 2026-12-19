package com.ting.app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var notifChannel: MethodChannel? = null
    private var platformChannel: MethodChannel? = null
    private var pendingTestPayload: Pair<String, String>? = null
    private var pendingTestResult: MethodChannel.Result? = null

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

            else -> result.notImplemented()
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
            description = "Local test alerts used to verify Ting notification capture"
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
            .setSmallIcon(R.mipmap.ic_launcher)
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
    }
}
