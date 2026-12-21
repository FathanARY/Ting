import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/models/domain_enums.dart';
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
    const CategoryRuleSpec(
      id: 'r6',
      categoryId: 'transport',
      pattern: 'kai',
      isRegex: false,
      priority: 70,
    ),
    const CategoryRuleSpec(
      id: 'r7',
      categoryId: 'transport',
      pattern: 'tol',
      isRegex: false,
      priority: 70,
    ),
    const CategoryRuleSpec(
      id: 'r8',
      categoryId: 'bills_utilities',
      pattern: 'xl',
      isRegex: false,
      priority: 90,
    ),
    const CategoryRuleSpec(
      id: 'r9',
      categoryId: 'shopping',
      pattern: 'tokopedia',
      isRegex: false,
      priority: 60,
    ),
    const CategoryRuleSpec(
      id: 'r10',
      categoryId: 'subscriptions',
      pattern: 'youtube',
      isRegex: false,
      priority: 100,
    ),
    const CategoryRuleSpec(
      id: 'r11',
      categoryId: 'income',
      pattern: 'salary',
      isRegex: false,
      priority: 50,
    ),
    const CategoryRuleSpec(
      id: 'r12',
      categoryId: 'income',
      pattern: 'refund',
      isRegex: false,
      priority: 50,
    ),
  ];

  const categoryTypes = {
    'food_drink': 'expense',
    'subscriptions': 'expense',
    'shopping': 'expense',
    'bills_utilities': 'expense',
    'transport': 'expense',
    'income': 'income',
  };

  test('matches highest-priority word-bounded keyword rule first', () {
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

  test('prevents substring false positives like pakai->kai, terkait->kai, ditolak->tol, before->fore, xxl->xl', () {
    // Regression test for Bank Jago email footer: "Enaknya pakai Jago"
    final jagoEmailHit = categorizer.match(
      merchant: 'toko yuda putra',
      rawText:
          'Kamu telah membayar ke toko yuda putra, JTNNGR. Enaknya pakai Jago, Atur Uang #SesuaiMaumu. Informasi terkait transaksi.',
      rules: rules,
      transactionType: TransactionType.expense,
      categoryTypesById: categoryTypes,
    );
    expect(jagoEmailHit, isNull);

    expect(
      categorizer.match(
        merchant: 'Warung Botol Minum',
        rawText: 'Tolong hubungi CS jika transaksi ditolak.',
        rules: rules,
      ),
      isNull,
    );

    expect(
      categorizer.match(
        merchant: 'Before Midnight Store XXL',
        rules: rules,
      ),
      isNull,
    );

    // Genuine standalone tokens still match cleanly.
    expect(
      categorizer.match(merchant: 'PT KAI Commuter', rules: rules)?.categoryId,
      'transport',
    );
    expect(
      categorizer.match(merchant: 'E-Tol Jasa Marga', rules: rules)?.categoryId,
      'transport',
    );
    expect(
      categorizer.match(merchant: 'XL Axiata Prepaid', rules: rules)?.categoryId,
      'bills_utilities',
    );
  });

  test('prioritizes merchant matches before scanning rawText fallback', () {
    // Merchant is Tokopedia (priority 60), email footer mentions YouTube (priority 100).
    final result = categorizer.match(
      merchant: 'Tokopedia',
      rawText:
          'Pembayaran Tokopedia berhasil. Ikuti channel YouTube resmi kami!',
      rules: rules,
      transactionType: TransactionType.expense,
      categoryTypesById: categoryTypes,
    );
    expect(result, isNotNull);
    expect(result!.categoryId, 'shopping');
    expect(result.matchedPattern, 'tokopedia');

    // Falls back to rawText when merchant itself has no keyword hit.
    final salary = categorizer.match(
      merchant: 'PT Teknologi Nusantara',
      rawText: 'Transfer masuk Rp 8.500.000 dari PT TEKNOLOGI NUSANTARA (Monthly Salary)',
      rules: rules,
      transactionType: TransactionType.income,
      categoryTypesById: categoryTypes,
    );
    expect(salary, isNotNull);
    expect(salary!.categoryId, 'income');
    expect(salary.matchedPattern, 'salary');
  });

  test('filters rules by transactionType so expense keywords never hijack income transactions', () {
    final incomeFromCoffeeMerchant = categorizer.match(
      merchant: 'Fore Coffee Refund',
      rawText: 'Refund Rp 38.000 dari Fore Coffee berhasil',
      rules: rules,
      transactionType: TransactionType.income,
      categoryTypesById: categoryTypes,
    );
    expect(incomeFromCoffeeMerchant, isNotNull);
    expect(incomeFromCoffeeMerchant!.categoryId, 'income');
    expect(incomeFromCoffeeMerchant.matchedPattern, 'refund');

    final incomeNoRule = categorizer.match(
      merchant: 'Tokopedia',
      rawText: 'Dana masuk dari Tokopedia',
      rules: rules,
      transactionType: TransactionType.income,
      categoryTypesById: categoryTypes,
    );
    expect(incomeNoRule, isNull);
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
