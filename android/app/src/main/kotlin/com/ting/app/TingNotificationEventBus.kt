package com.ting.app

import android.os.Handler
import android.os.Looper

/**
 * Lightweight main-thread ping bus notifying an active Flutter engine that a new row
 * was committed to `ting_native_queue.db`. Never carries payload data directly;
 * Flutter always drains from SQLite so background/killed captures lose zero events.
 */
object TingNotificationEventBus {
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var listener: (() -> Unit)? = null

    fun setListener(callback: (() -> Unit)?) {
        listener = callback
    }

    fun notifyQueued() {
        val current = listener ?: return
        mainHandler.post { current.invoke() }
    }
}
