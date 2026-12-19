package com.ting.app

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper

data class PendingNotificationRow(
    val id: Long,
    val packageName: String,
    val title: String,
    val body: String,
    val postedAt: Long,
    val notifKey: String,
) {
    fun toChannelMap(): Map<String, Any> = mapOf(
        "id" to id,
        "packageName" to packageName,
        "title" to title,
        "body" to body,
        "postedAt" to postedAt,
        "notifKey" to notifKey,
    )
}

/**
 * Crash-safe and reboot-safe native SQLite queue (`ting_native_queue.db`).
 * Guarantees zero lost notifications when Flutter is terminated or the device restarts.
 * Rows are deleted strictly after Flutter confirms transaction commit into Drift.
 */
class TingNativeQueueDb private constructor(context: Context) :
    SQLiteOpenHelper(context.applicationContext, DB_NAME, null, DB_VERSION) {

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS $TABLE_PENDING (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                package_name TEXT NOT NULL,
                title TEXT NOT NULL,
                body TEXT NOT NULL,
                posted_at INTEGER NOT NULL,
                notif_key TEXT NOT NULL
            )
            """.trimIndent(),
        )
        db.execSQL(
            "CREATE INDEX IF NOT EXISTS idx_pending_key_time ON $TABLE_PENDING(notif_key, posted_at)",
        )
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        // v1 baseline schema.
    }

    @Synchronized
    fun enqueue(
        packageName: String,
        title: String,
        body: String,
        postedAt: Long,
        notifKey: String,
    ): Long {
        val db = writableDatabase
        // Avoid duplicate queue entries when Android re-delivers an identical notification update.
        db.rawQuery(
            "SELECT id FROM $TABLE_PENDING WHERE notif_key = ? AND posted_at = ? AND body = ? LIMIT 1",
            arrayOf(notifKey, postedAt.toString(), body),
        ).use { cursor ->
            if (cursor.moveToFirst()) {
                return cursor.getLong(0)
            }
        }

        val values = ContentValues().apply {
            put("package_name", packageName)
            put("title", title)
            put("body", body)
            put("posted_at", postedAt)
            put("notif_key", notifKey)
        }
        return db.insert(TABLE_PENDING, null, values)
    }

    @Synchronized
    fun getPendingBatch(limit: Int = 200): List<PendingNotificationRow> {
        val rows = mutableListOf<PendingNotificationRow>()
        val db = readableDatabase
        db.query(
            TABLE_PENDING,
            arrayOf("id", "package_name", "title", "body", "posted_at", "notif_key"),
            null,
            null,
            null,
            null,
            "id ASC",
            limit.toString(),
        ).use { cursor ->
            while (cursor.moveToNext()) {
                rows.add(
                    PendingNotificationRow(
                        id = cursor.getLong(0),
                        packageName = cursor.getString(1),
                        title = cursor.getString(2),
                        body = cursor.getString(3),
                        postedAt = cursor.getLong(4),
                        notifKey = cursor.getString(5),
                    ),
                )
            }
        }
        return rows
    }

    @Synchronized
    fun deleteByIds(ids: List<Long>): Int {
        if (ids.isEmpty()) return 0
        val db = writableDatabase
        val placeholders = ids.joinToString(",") { "?" }
        val args = ids.map { it.toString() }.toTypedArray()
        return db.delete(TABLE_PENDING, "id IN ($placeholders)", args)
    }

    @Synchronized
    fun countPending(): Int {
        val db = readableDatabase
        db.rawQuery("SELECT COUNT(*) FROM $TABLE_PENDING", null).use { cursor ->
            return if (cursor.moveToFirst()) cursor.getInt(0) else 0
        }
    }

    companion object {
        const val DB_NAME = "ting_native_queue.db"
        const val DB_VERSION = 1
        const val TABLE_PENDING = "pending_notifications"

        @Volatile
        private var instance: TingNativeQueueDb? = null

        fun getInstance(context: Context): TingNativeQueueDb {
            return instance ?: synchronized(this) {
                instance ?: TingNativeQueueDb(context.applicationContext).also {
                    instance = it
                }
            }
        }
    }
}
