import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/utils/idr_formatter.dart';
import 'package:ting/main.dart';

void main() {
  test('IdrFormatter formats whole-integer IDR without decimals', () {
    expect(IdrFormatter.format(0), 'Rp 0');
    expect(IdrFormatter.format(50000), 'Rp 50.000');
    expect(IdrFormatter.format(4285000), 'Rp 4.285.000');
    expect(IdrFormatter.formatSigned(38000, isExpense: true), '-Rp 38.000');
    expect(
      IdrFormatter.formatSigned(8500000, isExpense: false),
      '+Rp 8.500.000',
    );
    expect(IdrFormatter.formatCompactAxis(500000), '500 rb');
    expect(IdrFormatter.formatCompactAxis(1000000), '1 jt');
    expect(IdrFormatter.formatCompactAxis(1200000), '1,2 jt');
  });

  testWidgets('Ting bootstrap renders cleanly', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: TingBootstrapApp()));
    expect(find.text('Ting'), findsOneWidget);
  });
}
