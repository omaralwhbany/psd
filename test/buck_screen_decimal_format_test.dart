import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psd/topologies/buck/buck_screen.dart';

void main() {
  testWidgets(
    'Buck result labels use PSD5 DecimalFormat HALF_EVEN rounding',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: BuckScreen())),
      );
      await tester.pumpAndSettle();

      // 0.75 V × 1.5 A is exactly 1.125 W. The original PSD5 Buck
      // updateImportantOutput() formats pout with DecimalFormat("#0.00"),
      // whose HALF_EVEN result is "1.12", not Dart's "1.13" tie result.
      final fields = find.byType(TextField);
      await tester.ensureVisible(fields.at(3));
      await tester.enterText(fields.at(3), '0.75');
      await tester.ensureVisible(fields.at(4));
      await tester.enterText(fields.at(4), '1.5');
      await tester.pumpAndSettle();

      expect(find.text('1.12 W'), findsOneWidget);
      expect(find.text('1.13 W'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
