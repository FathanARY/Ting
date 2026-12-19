import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../database/database_provider.dart';
import '../database/default_seeds.dart';
import '../database/ting_database.dart';
import '../parser/custom_parser_rule.dart';

/// Persists user-defined [CustomParserRule] entries inside `app_configs`
/// (`custom_parser_rules`) so they require zero breaking SQLite schema
/// migrations and automatically travel with Full Local Backup & Restore.
class CustomParserService {
  CustomParserService({
    required TingDatabase database,
    Uuid? uuid,
  })  : _db = database,
        _uuid = uuid ?? const Uuid();

  final TingDatabase _db;
  final Uuid _uuid;

  Future<List<CustomParserRule>> loadRules() async {
    final raw = await _db.getConfig(AppConfigKeys.customParserRules);
    return CustomParserRule.decodeList(raw);
  }

  Stream<List<CustomParserRule>> watchRules() {
    return _db
        .watchConfig(AppConfigKeys.customParserRules)
        .map(CustomParserRule.decodeList);
  }

  Future<CustomParserRule> saveRule(CustomParserRule rule) async {
    final current = await loadRules();
    final withId = rule.id.trim().isEmpty
        ? rule.copyWith(id: 'cp_${_uuid.v4().substring(0, 8)}')
        : rule;
    final idx = current.indexWhere((r) => r.id == withId.id);
    final updated = List<CustomParserRule>.from(current);
    if (idx >= 0) {
      updated[idx] = withId;
    } else {
      updated.add(withId);
    }
    updated.sort((a, b) => b.priority.compareTo(a.priority));
    await _db.setConfig(
      AppConfigKeys.customParserRules,
      CustomParserRule.encodeList(updated),
    );
    return withId;
  }

  Future<void> toggleRule(String id, {required bool enabled}) async {
    final current = await loadRules();
    final updated = current
        .map((r) => r.id == id ? r.copyWith(enabled: enabled) : r)
        .toList();
    await _db.setConfig(
      AppConfigKeys.customParserRules,
      CustomParserRule.encodeList(updated),
    );
  }

  Future<void> deleteRule(String id) async {
    final current = await loadRules();
    final updated = current.where((r) => r.id != id).toList();
    await _db.setConfig(
      AppConfigKeys.customParserRules,
      CustomParserRule.encodeList(updated),
    );
  }
}

final customParserServiceProvider = Provider<CustomParserService>((ref) {
  return CustomParserService(database: ref.watch(databaseProvider));
});

final customParserRulesStreamProvider =
    StreamProvider<List<CustomParserRule>>((ref) {
  return ref.watch(customParserServiceProvider).watchRules();
});
