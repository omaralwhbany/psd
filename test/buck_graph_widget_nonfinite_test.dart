import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psd/topologies/buck/buck_waveforms.dart';

void main() {
  testWidgets(
    'Buck device painters render non-finite x and y samples in Arabic RTL',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const metrics = BuckDeviceMetrics(
        minimumVoltage: 0,
        maximumVoltage: 2,
        minimumCurrent: 0,
        maximumCurrent: 2,
        rmsCurrent: 1.5,
        averageCurrent: 1,
        acCurrent: 1.118033988749895,
      );

      List<BuckWaveformPoint> makePoints({
        bool firstTimeNaN = false,
        bool laterTimeNaN = false,
        bool firstValueNaN = false,
        double? laterValue,
      }) {
        return List.generate(20, (index) {
          var time = index.toDouble();
          if (firstTimeNaN && index == 0) {
            time = double.nan;
          } else if (laterTimeNaN && index == 7) {
            time = double.nan;
          }

          var value = index.isEven ? 1.0 : 2.0;
          if (firstValueNaN && index == 0) {
            value = double.nan;
          } else if (laterValue != null && index == 9) {
            value = laterValue;
          }
          return BuckWaveformPoint(time, value);
        });
      }

      BuckDeviceWaveform makeDevice({
        required String id,
        required String title,
        bool firstTimeNaN = false,
        bool laterTimeNaN = false,
        bool firstValueNaN = false,
        double? laterValue,
      }) {
        final samples = makePoints(
          firstTimeNaN: firstTimeNaN,
          laterTimeNaN: laterTimeNaN,
          firstValueNaN: firstValueNaN,
          laterValue: laterValue,
        );
        return BuckDeviceWaveform(
          id: id,
          title: title,
          voltage: samples,
          current: samples,
          metrics: metrics,
        );
      }

      final waveforms = BuckWaveformSet([
        // Keep finite segments visible while also exercising later NaN X and
        // positive-infinity Y coordinates.
        makeDevice(
          id: 'inputCapacitor',
          title: 'Input capacitor Ci',
          laterTimeNaN: true,
          laterValue: double.infinity,
        ),
        makeDevice(
          id: 'mosfet',
          title: 'MOSFET Q1',
          firstTimeNaN: true,
        ),
        makeDevice(
          id: 'inductor',
          title: 'Inductor L1',
          firstValueNaN: true,
        ),
        makeDevice(
          id: 'diode',
          title: 'Freewheel diode D1',
          laterValue: double.negativeInfinity,
        ),
        makeDevice(
          id: 'outputCapacitor',
          title: 'Output capacitor Co',
          laterValue: double.nan,
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFFFF0000),
              tertiary: Color(0xFF0000FF),
            ),
          ),
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: SingleChildScrollView(
                child: BuckDeviceWaveformsView(
                  waveforms: waveforms,
                  voltageLabel: 'الجهد',
                  currentLabel: 'التيار',
                  periodLabel: 'ثلاث دورات',
                  timeAxisLabel: 'المقياس الزمني (µs)',
                  deviceTitles: const {
                    'inputCapacitor': 'مكثف الدخل',
                    'mosfet': 'MOSFET Q1',
                    'inductor': 'المحث L1',
                    'diode': 'دايود التدوير الحر',
                    'outputCapacitor': 'مكثف الخرج',
                  },
                  metricLabels: const {
                    'minimumVoltage': 'أدنى جهد',
                    'maximumVoltage': 'أعلى جهد',
                    'minimumCurrent': 'أدنى تيار',
                    'maximumCurrent': 'أعلى تيار',
                    'rmsCurrent': 'تيار RMS',
                    'averageCurrent': 'متوسط التيار',
                    'acCurrent': 'تيار AC',
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final chartFinder = find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint &&
            widget.painter?.runtimeType.toString() == '_BuckTracePainter',
      );
      final charts = tester.widgetList<CustomPaint>(chartFinder).toList();
      expect(charts, hasLength(10));
      expect(find.text('الجهد (V)'), findsNWidgets(5));
      expect(find.text('التيار (A)'), findsNWidgets(5));
      expect(find.text('المقياس الزمني (µs)'), findsNWidgets(10));
      expect(tester.takeException(), isNull);

      // Assert the trace vertices that the painters actually send to Path.
      // These expectations follow GraphPanel's zero-inclusive bounds, strict
      // NaN extrema scan, and JVM d2i fallback; no rasterization is required.
      final geometryByDevice = <String, BuckGraphTraceGeometry>{};
      for (final device in waveforms.devices) {
        for (final samples in [device.voltage, device.current]) {
          final geometry = buildBuckGraphTraceGeometry(
            points: samples,
            scale: 1,
            size: const Size(220, 75),
          );
          expect(geometry, isNotNull, reason: device.id);
          expect(
            geometry!.tracePoints,
            hasLength(20),
            reason: '${device.id} retained graph samples',
          );
          expect(
            geometry.tracePoints.every(
              (point) => point.dx.isFinite && point.dy.isFinite,
            ),
            isTrue,
            reason: '${device.id} finite Canvas vertices',
          );
          geometryByDevice.putIfAbsent(device.id, () => geometry);
        }
      }

      // Input capacitor: a later NaN time narrows to x=0, while the
      // positive-infinity sample narrows to y=0. Finite samples remain on
      // the zero baseline at the bottom of the plot.
      final inputCap = geometryByDevice['inputCapacitor']!;
      expect(inputCap.tracePoints.first, const Offset(31, 56));
      expect(inputCap.tracePoints[7].dx, 0);
      expect(inputCap.tracePoints[9].dy, 0);

      // MOSFET: a first NaN time pins both scanned x bounds, so every
      // plotted x coordinate narrows to zero; finite y values remain mapped.
      final mosfet = geometryByDevice['mosfet']!;
      expect(mosfet.tracePoints.first, const Offset(0, 31.5));
      expect(mosfet.tracePoints[1].dx, 0);

      // Inductor: a first NaN y value pins both y bounds, so all y
      // coordinates narrow to zero even though x coordinates remain finite.
      final inductor = geometryByDevice['inductor']!;
      expect(inductor.tracePoints.first, const Offset(31, 0));
      expect(inductor.tracePoints[1].dy, 0);

      // Diode: a later negative-infinity minimum makes the y mapping zero;
      // Java's NaN-to-int conversion keeps the plotted coordinates finite.
      final diode = geometryByDevice['diode']!;
      expect(diode.tracePoints.first.dy, 0);
      expect(diode.tracePoints[9].dy, 0);

      // Output capacitor: a later NaN sample is ignored by the extrema scan
      // but its own plotted y coordinate narrows to zero.
      final outputCap = geometryByDevice['outputCapacitor']!;
      expect(outputCap.tracePoints[8].dy, 31.5);
      expect(outputCap.tracePoints[9].dy, 0);
      expect(outputCap.tracePoints[10].dy, 31.5);

      for (final chart in charts) {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        chart.painter!.paint(canvas, const Size(220, 75));
        final picture = recorder.endRecording();
        expect(picture.approximateBytesUsed, greaterThan(0));
        picture.dispose();
      }
      expect(tester.takeException(), isNull);
    },
  );
}
