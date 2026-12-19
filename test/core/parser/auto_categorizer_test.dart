import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/models/raw_input.dart';
import 'package:ting/core/parser/auto_categorizer.dart';

void main() {
  const categorizer = AutoCategorizer();

  final rules = [
    const CategoryRuleSpec(
      id: 'r1',
      categoryId: 'food_drink',
      pattern: 'fore',
      isRegex: false,
      priority: 80,
    ),
    const CategoryRuleSpec(
      id: 'r2',
      categoryId: 'subscriptions',
      pattern: 'spotify',
      isRegex: false,
      priority: 100,
    ),
    const CategoryRuleSpec(
      id: 'r3',
      categoryId: 'shopping',
      pattern: 'coffee',
      isRegex: false,
      priority: 10,
    ),
    const CategoryRuleSpec(
      id: 'r4',
      categoryId: 'bills_utilities',
      pattern: r'pln\s*(prepaid|token|listrik)',
      isRegex: true,
      priority: 90,
    ),
    const CategoryRuleSpec(
      id: 'r5',
      categoryId: 'transport',
      pattern: '[invalid-regex(',
      isRegex: true,
      priority: 200,
    ),
  ];

  test('matches highest-priority substring rule first', () {
    final result = categorizer.match(
      merchant: 'FORE COFFEE SUDIRMAN',
      rules: rules,
    );
    expect(result, isNotNull);
    expect(result!.categoryId, 'food_drink');
    expect(result.matchedPattern, 'fore');
  });

  test('matches regex rule and safely skips invalid regex rules', () {
    final result = categorizer.match(
      merchant: 'PLN Prepaid',
      rules: rules,
    );
    expect(result, isNotNull);
    expect(result!.categoryId, 'bills_utilities');
  });

  test('returns null when no rule matches', () {
    final result = categorizer.match(
      merchant: 'Random Unknown Store',
      rawText: 'Pembayaran Rp 10.000 berhasil',
      rules: rules,
    );
    expect(result, isNull);
  });
}
