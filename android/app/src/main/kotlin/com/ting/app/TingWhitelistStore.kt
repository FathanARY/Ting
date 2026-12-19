package com.ting.app

import android.content.Context

/**
 * Persists the user-managed Android notification package whitelist in SharedPreferences.
 * Defaults to the curated Indonesian bank and e-wallet catalog (PRD Section 4.1) so
 * capture works immediately once Notification Access is granted.
 */
object TingWhitelistStore {
    private const val PREFS_NAME = "ting_notif_prefs"
    private const val KEY_ALLOWED_PACKAGES = "allowed_packages"
    private const val KEY_HAS_SYNCED = "has_synced_whitelist"

    val DEFAULT_ALLOWED_PACKAGES: Set<String> = setOf(
        // BCA / myBCA & blu by BCA Digital
        "com.bca",
        "com.bca.mybca.omni.android",
        "com.bcadigital.blu",
        // State banks
        "id.bmri.livin",
        "id.co.bri.brimo",
        "id.bni.wondr",
        "src.com.bni",
        // Digital banks
        "com.jago.digitalBanking",
        "com.btpn.dc",
        "id.co.bankbkemobile.digitalbank",
        // E-wallets
        "com.gojek.app",
        "com.gojek.gopay",
        "ovo.id",
        "id.dana",
        "com.shopee.id",
        "com.shopeepay.id",
    )

    fun getAllowedPackages(context: Context): Set<String> {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_HAS_SYNCED, false)) {
            return DEFAULT_ALLOWED_PACKAGES
        }
        return prefs.getStringSet(KEY_ALLOWED_PACKAGES, emptySet())?.toSet() ?: emptySet()
    }

    fun setAllowedPackages(context: Context, packages: Collection<String>) {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putStringSet(KEY_ALLOWED_PACKAGES, packages.map { it.trim() }.filter { it.isNotEmpty() }.toSet())
            .putBoolean(KEY_HAS_SYNCED, true)
            .apply()
    }

    fun isPackageAllowed(context: Context, packageName: String): Boolean {
        return getAllowedPackages(context).contains(packageName)
    }
}
