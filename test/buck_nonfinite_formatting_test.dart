import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psd/topologies/buck/buck_screen.dart';

void main() {
  testWidgets(
    'Buck uses the PSD5 infinity glyph for non-finite result labels',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: BuckScreen())),
      );
      await tester.pumpAndSettle();

      // Zero switching frequency makes the original PSD5 Buck class produce
      // +Infinity ON-time/period and NaN OFF/zero-current times. Its
      // DecimalFormat labels render +Infinity as U+221E (not "Infinity").
      await tester.enterText(find.byType(TextField).at(5), '0');
      await tester.pumpAndSettle();

      expect(find.text('∞ µs'), findsNWidgets(2));
      expect(find.text('NaN µs'), findsNWidgets(2));
      expect(find.text('∞ A'), findsWidgets);
      expect(find.text('∞ %'), findsOneWidget);
      expect(find.text('NaN W'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}
