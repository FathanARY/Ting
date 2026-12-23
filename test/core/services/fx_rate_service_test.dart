import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/database/default_seeds.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/core/services/fx_rate_service.dart';

void main() {
  late TingDatabase db;

  setUp(() async {
    db = TingDatabase(NativeDatabase.memory());
    await db.seedDefaults();
  });

  tearDown(() async {
    await db.close();
  });

  test('auto-refresh is disabled by default and never calls remote fetcher', () async {
    var fetchCount = 0;
    final service = FxRateService(
      database: db,
      remoteFetcher: () async {
        fetchCount++;
        return const {'USD': 1.0, 'IDR': 16500.0, 'SGD': 1.33, 'EUR': 0.91, 'JPY': 152.0};
      },
    );

    final result = await service.maybeAutoRefreshIfEnabled();
    expect(result, isNull);
    expect(fetchCount, 0);
  });

  test('manual refresh caches market rates without overwriting manual overrides', () async {
    final service = FxRateService(
      database: db,
      remoteFetcher: () async => const {
        'USD': 1.0,
        'IDR': 16500.0,
        'SGD': 1.33,
        'EUR': 0.91,
        'JPY': 152.0,
        'MYR': 4.40,
      },
    );

    // Pin custom SGD rate while Base is USD: 1 SGD = 0.80 USD -> 1 USD = 1.25 SGD
    await service.setManualRateOverride(
      currency: 'SGD',
      baseCurrency: 'USD',
      rateInBase: 0.80,
    );

    final res = await service.refreshMarketRates();
    expect(res.success, isTrue);
    expect(res.updatedCount, greaterThanOrEqualTo(5));

    final table = await service.loadRateTable();
    expect(table.ratePerUsd('IDR'), 16500.0);
    expect(table.marketRatePerUsd('SGD'), 1.33);
    expect(table.ratePerUsd('SGD'), closeTo(1.25, 0.0001));
    expect(table.isManualOverride('SGD'), isTrue);

    // Clearing manual override reverts cleanly to cached market rate
    await service.clearManualRateOverride(currency: 'SGD', baseCurrency: 'USD');
    final resetTable = await service.loadRateTable();
    expect(resetTable.ratePerUsd('SGD'), 1.33);
    expect(resetTable.isManualOverride('SGD'), isFalse);
  });

  test('opt-in auto-refresh respects 24-hour throttle window', () async {
    var fetchCount = 0;
    final service = FxRateService(
      database: db,
      remoteFetcher: () async {
        fetchCount++;
        return const {
          'USD': 1.0,
          'IDR': 16400.0,
          'SGD': 1.34,
          'EUR': 0.92,
          'JPY': 154.0,
        };
      },
    );

    await service.setAutoRefreshEnabled(true);
    final t0 = DateTime.utc(2026, 12, 23, 10, 0);
    final first = await service.maybeAutoRefreshIfEnabled(now: t0);
    expect(first?.success, isTrue);
    expect(fetchCount, 1);

    // Simulate last sync recorded at t0
    await db.setConfig(
      AppConfigKeys.fxLastSyncAt,
      '${t0.millisecondsSinceEpoch}',
    );
    final tooSoon = await service.maybeAutoRefreshIfEnabled(
      now: t0.add(const Duration(hours: 6)),
    );
    expect(tooSoon, isNull);
    expect(fetchCount, 1);

    final afterDay = await service.maybeAutoRefreshIfEnabled(
      now: t0.add(const Duration(hours: 25)),
    );
    expect(afterDay?.success, isTrue);
    expect(fetchCount, 2);
  });
}
