package com.ting.app

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * Thin Android NotificationListenerService (PRD Section 4.1).
 * Responsibilities ONLY:
 *  1. Check user package whitelist (or Ting's dedicated test capture channel).
 *  2. Drop OTP / non-financial alerts in memory before any DB write.
 *  3. Persist accepted notification payload to `ting_native_queue.db`.
 *  4. Ping Flutter engine if alive so the queue drains immediately.
 */
class TingNotificationListenerService : NotificationListenerService() {

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return

        val notification = sbn.notification ?: return
        // Ignore ongoing notifications (e.g., foreground service indicators) and group summary wrappers.
        val flags = notification.flags
        if ((flags and Notification.FLAG_ONGOING_EVENT) != 0) return
        if ((flags and Notification.FLAG_GROUP_SUMMARY) != 0) return

        val extras = notification.extras ?: return
        val isTingTestCapture =
            sbn.packageName == applicationContext.packageName &&
                (extras.getBoolean(EXTRA_TEST_CAPTURE, false) ||
                    notification.channelId == TEST_CAPTURE_CHANNEL_ID)

        val effectivePackage = if (isTingTestCapture) {
            extras.getString(EXTRA_SIMULATED_PACKAGE)?.takeIf { it.isNotBlank() }
                ?: "com.bca.mybca.omni.android"
        } else {
            if (sbn.packageName == applicationContext.packageName) {
                // Never capture Ting's own subscription bill reminders as bank transactions.
                return
            }
            if (!TingWhitelistStore.isPackageAllowed(applicationContext, sbn.packageName)) {
                return
            }
            sbn.packageName
        }

        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim().orEmpty()
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        val subText = extras.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString()?.trim().orEmpty()
        val body = when {
            bigText.isNotEmpty() -> bigText
            text.isNotEmpty() -> text
            else -> subText
        }

        if (!TingNotificationFilter.shouldCapture(title, body)) {
            return
        }

        val postedAt = if (sbn.postTime > 0L) sbn.postTime else System.currentTimeMillis()
        val notifKey = sbn.key ?: "${effectivePackage}|${sbn.id}|$postedAt"

        TingNativeQueueDb.getInstance(applicationContext).enqueue(
            packageName = effectivePackage,
            title = title,
            body = body,
            postedAt = postedAt,
            notifKey = notifKey,
        )
        TingNotificationEventBus.notifyQueued()
    }

    companion object {
        const val TEST_CAPTURE_CHANNEL_ID = "ting_test_capture"
        const val EXTRA_TEST_CAPTURE = "ting_test_capture"
        const val EXTRA_SIMULATED_PACKAGE = "ting_simulated_package"
    }
}
