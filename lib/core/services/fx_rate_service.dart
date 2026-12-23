import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/database_provider.dart';
import '../database/default_seeds.dart';
import '../database/ting_database.dart';
import '../models/currency.dart';

/// Result returned after attempting an on-demand or scheduled FX market rate refresh.
class FxRefreshResult {
  const FxRefreshResult({
    required this.success,
    required this.updatedCount,
    this.syncedAtMs,
    this.errorMessage,
  });

  final bool success;
  final int updatedCount;
  final int? syncedAtMs;
  final String? errorMessage;
}

/// Download-only public FX rate fetcher & local persistence manager.
///
/// Privacy contract (docs/PRD.md Section 8):
/// - Zero user or financial data is ever transmitted.
/// - Auto-refresh is opt-in (disabled by default); works 100% offline with bundled rates.
/// - Manual user overrides in `fx_manual_overrides_json` are never overwritten by refreshes.
class FxRateService {
  FxRateService({
    required TingDatabase database,
    Future<Map<String, double>> Function()? remoteFetcher,
  })  : _db = database,
        _remoteFetcher = remoteFetcher ?? _defaultFetchRatesPerUsd;

  static const Duration autoRefreshInterval = Duration(hours: 24);

  final TingDatabase _db;
  final Future<Map<String, double>> Function() _remoteFetcher;

  /// Loads the current [FxRateTable] directly from Drift `app_configs`.
  Future<FxRateTable> loadRateTable() async {
    final marketRaw = await _db.getConfig(AppConfigKeys.fxRatesJson);
    final manualRaw = await _db.getConfig(AppConfigKeys.fxManualOverridesJson);
    final lastSyncRaw = await _db.getConfig(AppConfigKeys.fxLastSyncAt);
    return FxRateTable(
      marketRatesPerUsd: FxRateTable.decodeRateMap(marketRaw),
      manualOverridesPerUsd: FxRateTable.decodeRateMap(manualRaw),
      lastSyncedAtMs: int.tryParse(lastSyncRaw ?? ''),
    );
  }

  /// Sets the active Base Currency in `app_configs`.
  Future<void> setBaseCurrency(String code) async {
    final normalized = CurrencyRegistry.normalizeCode(code);
    await _db.setConfig(AppConfigKeys.baseCurrency, normalized);
  }

  /// Sets the monthly budget target paired with its currency.
  Future<void> setMonthlyBudget({
    required int amountMinor,
    required String currency,
  }) async {
    final normalized = CurrencyRegistry.normalizeCode(currency);
    final safeAmount = amountMinor < 0 ? 0 : amountMinor;
    await _db.setConfig(AppConfigKeys.monthlyBudgetAmount, '$safeAmount');
    await _db.setConfig(AppConfigKeys.monthlyBudgetCurrency, normalized);
    if (normalized == 'IDR') {
      await _db.setConfig(AppConfigKeys.monthlyBudgetIdr, '$safeAmount');
    }
  }

  /// Saves a protected manual override where `1 [currency] = [rateInBase] [baseCurrency]`.
  Future<void> setManualRateOverride({
    required String currency,
    required String baseCurrency,
    required double rateInBase,
  }) async {
    final table = await loadRateTable();
    final updated = table.withManualRateInBase(
      currency: currency,
      baseCurrency: baseCurrency,
      rateInBase: rateInBase,
    );
    await _db.setConfig(
      AppConfigKeys.fxManualOverridesJson,
      FxRateTable.encodeRateMap(updated),
    );
  }

  /// Removes a manual override so [currency] reverts to cached/bundled market rates.
  Future<void> clearManualRateOverride({
    required String currency,
    required String baseCurrency,
  }) async {
    final table = await loadRateTable();
    final updated = table.withoutManualOverride(
      currency: currency,
      baseCurrency: baseCurrency,
    );
    await _db.setConfig(
      AppConfigKeys.fxManualOverridesJson,
      FxRateTable.encodeRateMap(updated),
    );
  }

  /// Clears all user manual FX overrides.
  Future<void> clearAllManualOverrides() async {
    await _db.setConfig(AppConfigKeys.fxManualOverridesJson, '{}');
  }

  /// Toggles opt-in daily auto-refresh (disabled by default).
  Future<void> setAutoRefreshEnabled(bool enabled) async {
    await _db.setConfig(
      AppConfigKeys.fxAutoRefreshEnabled,
      enabled ? 'true' : 'false',
    );
  }

  /// Refreshes market rates from a keyless public JSON endpoint and caches them locally.
  /// Never touches `fx_manual_overrides_json`.
  Future<FxRefreshResult> refreshMarketRates() async {
    try {
      final fetched = await _remoteFetcher();
      if (fetched.isEmpty) {
        return const FxRefreshResult(
          success: false,
          updatedCount: 0,
          errorMessage: 'Empty exchange rate response',
        );
      }
      final filtered = <String, double>{'USD': 1.0};
      for (final spec in CurrencyRegistry.supported) {
        final rate = fetched[spec.code];
        if (rate != null && rate > 0 && rate.isFinite) {
          filtered[spec.code] = rate;
        }
      }
      if (filtered.length < 5) {
        return const FxRefreshResult(
          success: false,
          updatedCount: 0,
          errorMessage: 'Incomplete exchange rate payload',
        );
      }

      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      await _db.setConfig(
        AppConfigKeys.fxRatesJson,
        FxRateTable.encodeRateMap(filtered),
      );
      await _db.setConfig(AppConfigKeys.fxLastSyncAt, '$nowMs');
      return FxRefreshResult(
        success: true,
        updatedCount: filtered.length,
        syncedAtMs: nowMs,
      );
    } catch (e) {
      return FxRefreshResult(
        success: false,
        updatedCount: 0,
        errorMessage: 'Unable to reach FX rate server: $e',
      );
    }
  }

  /// Silently refreshes rates at most once every 24h ONLY if the user opted in.
  Future<FxRefreshResult?> maybeAutoRefreshIfEnabled({DateTime? now}) async {
    final enabledRaw = await _db.getConfig(AppConfigKeys.fxAutoRefreshEnabled);
    if (enabledRaw?.trim() != 'true') return null;

    final lastSyncRaw = await _db.getConfig(AppConfigKeys.fxLastSyncAt);
    final lastSyncMs = int.tryParse(lastSyncRaw ?? '');
    final currentMs = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    if (lastSyncMs != null &&
        currentMs - lastSyncMs < autoRefreshInterval.inMilliseconds) {
      return null;
    }
    return refreshMarketRates();
  }

  static Future<Map<String, double>> _defaultFetchRatesPerUsd() async {
    // Primary keyless public endpoint (covers all 24 curated currencies).
    try {
      final body = await _httpGetJson(
        Uri.parse('https://open.er-api.com/v6/latest/USD'),
      );
      final ratesObj = body['rates'];
      if (ratesObj is Map) {
        return _extractNumericRates(ratesObj);
      }
    } catch (_) {
      // Fall through to CDN backup endpoint.
    }

    // Secondary keyless CDN mirror.
    final fallbackBody = await _httpGetJson(
      Uri.parse(
        'https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/usd.json',
      ),
    );
    final usdMap = fallbackBody['usd'];
    if (usdMap is Map) {
      return _extractNumericRates(usdMap);
    }
    throw const FormatException('Unrecognized FX response format');
  }

  static Map<String, double> _extractNumericRates(Map raw) {
    final result = <String, double>{};
    for (final entry in raw.entries) {
      final code = entry.key.toString().trim().toUpperCase();
      final val = entry.value;
      if (val is num && val > 0 && val.isFinite) {
        result[code] = val.toDouble();
      }
    }
    return result;
  }

  static Future<Map<String, dynamic>> _httpGetJson(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('HTTP ${response.statusCode}', uri: uri);
      }
      final text = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected JSON object');
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }
}

final fxRateServiceProvider = Provider<FxRateService>((ref) {
  return FxRateService(database: ref.watch(databaseProvider));
});
