package com.ting.app

/**
 * Memory-only pre-filter executed BEFORE persisting any notification to `ting_native_queue.db`.
 * Strictly enforces PRD Section 4.1 & AGENTS.md Section 3:
 *  - Drops OTP, verification, and security codes in memory (zero DB writes, zero logs).
 *  - Drops non-financial notifications lacking Indonesian/English financial signal tokens.
 * Does NOT perform regex transaction parsing, deduplication, or categorization.
 */
object TingNotificationFilter {
    private val OTP_MARKERS = listOf(
        "otp",
        "kode verifikasi",
        "verification code",
        "kode rahasia",
        "rahasia",
        "jangan berikan",
        "jangan bagikan",
        "do not share",
        "one-time password",
        "one time password",
        "pin sementara",
        "kode keamanan",
        "security code",
        "passcode",
        "mpin",
        "token aktivasi",
        "kode masuk",
        "login code",
    )

    private val FINANCIAL_SIGNALS = listOf(
        "rp",
        "idr",
        "$",
        "usd",
        "sgd",
        "s$",
        "myr",
        "rm",
        "eur",
        "€",
        "gbp",
        "£",
        "jpy",
        "¥",
        "aud",
        "thb",
        "฿",
        "krw",
        "₩",
        "php",
        "₱",
        "vnd",
        "₫",
        "chf",
        "inr",
        "₹",
        "aed",
        "sar",
        "berhasil",
        "pembayaran",
        "transfer",
        "debit",
        "debited",
        "kredit",
        "credited",
        "terima",
        "diterima",
        "received",
        "bayar",
        "qris",
        "sukses",
        "transaksi",
        "top up",
        "topup",
        "tagihan",
        "masuk",
        "keluar",
        "pembelian",
        "payment",
        "paid",
        "spent",
        "charged",
        "billed",
        "purchase",
        "purchased",
        "receipt",
        "tarik tunai",
        "mutasi",
    )

    fun shouldCapture(title: String, body: String): Boolean {
        val combined = "$title $body".trim()
        if (combined.isEmpty()) return false

        val lower = combined.lowercase()
        if (OTP_MARKERS.any { lower.contains(it) }) {
            return false
        }
        return FINANCIAL_SIGNALS.any { lower.contains(it) }
    }
}
