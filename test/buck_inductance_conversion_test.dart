import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psd/topologies/buck/buck_inputs.dart';
import 'package:psd/topologies/buck/buck_screen.dart';

void main() {
  test('Buck microhenry conversion matches PSD5 division results', () {
    // Values observed by setting the original PSD5.jar Swing text field and
    // executing Buck.calculate(): getUserModifiedValues() divides by 1e6.
    expect(buckMicrohenriesToHenries(33), 3.3e-5);
    expect(buckMicrohenriesToHenries(10), 1e-5);
    expect(buckMicrohenriesToHenries(0.1), 1.0000000000000001e-7);
  });

  testWidgets(
    'Buck custom-inductor input preserves the PSD5 CCM boundary after unit conversion',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: BuckScreen())),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(9));
      // For this operating point, Java's 33 / 1e6 conversion yields
      // ripple == 2 * Iout and CCM. Multiplying by 1e-6 yields the adjacent
      // lower inductance and changes the classification to DCM.
      await tester.enterText(fields.at(4), '0.3071253071253071');
      await tester.enterText(fields.last, '33');
      await tester.pumpAndSettle();

      expect(find.text('Continuous Conduction (CCM)'), findsOneWidget);
      expect(find.text('Discontinuous Conduction (DCM)'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
