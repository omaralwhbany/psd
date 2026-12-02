import 'package:flutter/material.dart';

import '../../core/units.dart';
import '../../core/waveform_chart.dart';
import 'buck_waveforms.dart';
import '../../localization/app_strings.dart';
import 'buck_engine.dart';
import 'buck_inputs.dart';
import 'buck_java_decimal_format.dart';
import 'buck_schematic.dart';

class BuckScreen extends StatefulWidget {
  const BuckScreen({super.key});
  @override
  State<BuckScreen> createState() => _BuckScreenState();
}

class _BuckScreenState extends State<BuckScreen> {
  final _controllers = <String, TextEditingController>{};
  final _engine = const BuckEngine();
  bool _customInductance = false;
  double _operatingLoadPercent = 100;

  @override
  void initState() {
    super.initState();
    final d = BuckInputs.defaults();
    _controllers.addAll({
      'vinMin': TextEditingController(text: d.inputVoltageMin.toString()),
      'vinMax': TextEditingController(text: d.inputVoltageMax.toString()),
      'vinOperating': TextEditingController(text: d.inputVoltageMin.toString()),
      'vout': TextEditingController(text: d.outputVoltage.toString()),
      'iout': TextEditingController(text: d.outputCurrent.toString()),
      'fsw': TextEditingController(
        text: Units.baseToKilo(d.switchingFrequency).toStringAsFixed(0),
      ),
      'ripple': TextEditingController(
        text: (d.rippleFraction * 100).toStringAsFixed(0),
      ),
      'vf': TextEditingController(text: d.diodeForwardVoltage.toString()),
      'inductance': TextEditingController(text: '33'),
    });
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  double _v(String key) =>
      double.tryParse(_controllers[key]!.text.trim()) ?? double.nan;

  // PSD5 DecimalFormat renders non-finite values as "NaN" and "∞".
  // Finite-value precision/rounding remains controlled by each caller.
  String _formatBuckResult(double value, int fractionDigits) =>
      formatBuckJavaDecimal(
        value,
        minFractionDigits: fractionDigits,
        maxFractionDigits: fractionDigits,
      );

  // Buck.java displays ON/OFF times in ns below 100 ns, otherwise in µs.
  String _formatTiTime(double seconds) => seconds < 1e-7
      ? '${_formatBuckResult(seconds * 1e9, 2)} ns'
      : '${_formatBuckResult(Units.baseToMicro(seconds), 2)} µs';

  String _formatTiInductance(double henries) =>
      '${_formatBuckResult(Units.baseToMicro(henries), 2)} µH';

  BuckInputs get _input => BuckInputs(
        inputVoltageMin: _v('vinMin'),
        inputVoltageMax: _v('vinMax'),
        outputVoltage: _v('vout'),
        outputCurrent: _v('iout'),
        switchingFrequency: Units.kiloToBase(_v('fsw')),
        rippleFraction: _v('ripple') / 100,
        diodeForwardVoltage: _v('vf'),
        operatingInputVoltage: _v('vinOperating'),
        operatingLoadPercent: _operatingLoadPercent,
        selectedInductance: _customInductance
            ? buckMicrohenriesToHenries(_v('inductance'))
            : null,
      );

  @override
  Widget build(BuildContext context) {
    final s = AppStrings(Localizations.localeOf(context));
    final input = _input;
    final result = _engine.calculate(input);
    final hasResults = result.values.isNotEmpty;
    final onTimeWarning = result.warnings.contains(BuckEngine.psdOnTimeWarning);
    final offTimeWarning = result.warnings.contains(
      BuckEngine.psdOffTimeWarning,
    );
    final selectedInductanceWarning = result.errors.any(
      (error) => error.startsWith('Selected inductance'),
    );
    final diodeDropWarning = result.errors.any(
      (error) => error.startsWith('Diode forward voltage'),
    );
    final inductanceWarning =
        onTimeWarning || offTimeWarning || selectedInductanceWarning;
    final actualRippleExceedsTarget = result.warnings.contains(
      'Actual inductor ripple exceeds the requested ripple target.',
    );
    final rippleWarning = actualRippleExceedsTarget ||
        result.errors.any((error) => error.startsWith('Ripple fraction'));
    final outputAboveMinimumInputWarning =
        input.outputVoltage > input.inputVoltageMin;
    // These two predicates reproduce checkMinMaxVolt() and checkMaxVoltage()
    // separately: an invalid minimum also marks the maximum field, while an
    // over-limit maximum alone marks only the maximum field.
    final inputMinimumRangeError = !(input.inputVoltageMin > 0 &&
        input.inputVoltageMin <= 10000 &&
        input.inputVoltageMin <= input.inputVoltageMax);
    final inputMaximumRangeError =
        !(input.inputVoltageMax > 0 && input.inputVoltageMax <= 10000);
    final inputVoltageMinWarning =
        inputMinimumRangeError || outputAboveMinimumInputWarning;
    final inputVoltageMaxWarning =
        inputMinimumRangeError || inputMaximumRangeError;
    final operatingInputVoltageWarning = result.errors.any(
      (error) => error.startsWith('Operating input voltage'),
    );
    final outputVoltageWarning = outputAboveMinimumInputWarning ||
        result.errors.any((error) => error.startsWith('Output voltage'));
    final outputCurrentWarning = result.errors.any(
      (error) => error.startsWith('Output current'),
    );
    final switchingFrequencyWarning = result.errors.any(
      (error) => error.startsWith('Switching frequency'),
    );
    final dutyCycleWarning = result.errors.contains(
      'Buck duty cycle must not exceed 100% at the selected operating point.',
    );
    final synchronizedWaveformValuesFinite = hasResults &&
        [
          'operatingOutputCurrent',
          'rippleCurrent',
          'dutyCycle',
          'onFraction',
          'offFraction',
          'idleFraction',
          'operatingInputVoltage',
        ].every((key) => result.values[key]?.isFinite ?? false);
    final canRenderSynchronizedWaveforms = synchronizedWaveformValuesFinite &&
        result.values['dutyCycle']! >= 0 &&
        result.values['dutyCycle']! <= 1 &&
        result.values['onFraction']! >= 0 &&
        result.values['offFraction']! >= 0 &&
        result.values['idleFraction']! >= 0;
    final synchronizedWaveformUnavailableMessage =
        synchronizedWaveformValuesFinite
            ? s.waveformUnavailableForInvalidTiming
            : s.waveformUnavailableForNonFiniteResults;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        Text(
          s.buckConverter,
          style: Theme.of(context)
              .textTheme
              .headlineSmall
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          s.buckDescription,
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: Colors.black54),
        ),
        const SizedBox(height: 16),
        _panel(s.schematic, const BuckSchematic()),
        const SizedBox(height: 14),
        _panel(
          s.inputs,
          Column(
            children: [
              _field(
                s.inputVoltageMin,
                'vinMin',
                'V',
                warning: inputVoltageMinWarning,
              ),
              _field(
                s.inputVoltageMax,
                'vinMax',
                'V',
                warning: inputVoltageMaxWarning,
              ),
              _field(
                s.operatingInputVoltage,
                'vinOperating',
                'V',
                warning: operatingInputVoltageWarning,
              ),
              _field(
                s.outputVoltage,
                'vout',
                'V',
                warning: outputVoltageWarning,
              ),
              _field(
                s.outputCurrent,
                'iout',
                'A',
                warning: outputCurrentWarning,
              ),
              _field(
                s.switchingFrequency,
                'fsw',
                'kHz',
                warning: switchingFrequencyWarning,
              ),
              _field(s.ripplePercent, 'ripple', '%', warning: rippleWarning),
              _field(s.diodeDrop, 'vf', 'V', warning: diodeDropWarning),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(s.loadLevel)),
                      Text('${_operatingLoadPercent.toStringAsFixed(0)} %'),
                    ],
                  ),
                  Slider(
                    value: _operatingLoadPercent,
                    min: 0,
                    max: 100,
                    divisions: 100,
                    label: '${_operatingLoadPercent.toStringAsFixed(0)} %',
                    onChanged: (value) =>
                        setState(() => _operatingLoadPercent = value),
                  ),
                  Text(
                    s.loadControlNote,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.customInductor),
                subtitle: Text(s.automaticInductor),
                value: _customInductance,
                onChanged: (v) => setState(() => _customInductance = v),
              ),
              if (_customInductance)
                _field(
                  s.inductance,
                  'inductance',
                  'µH',
                  warning: inductanceWarning,
                ),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => setState(() {}),
                  icon: const Icon(Icons.calculate),
                  label: Text(s.results),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _panel(
          s.results,
          hasResults
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (result.errors.isNotEmpty)
                      _errors(result.errors, const [], s),
                    for (final warning in result.warnings)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color:
                              Theme.of(context).colorScheme.tertiaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onTertiaryContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                s.localizeBuckWarning(warning),
                                style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onTertiaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    _sectionTitle(s.operatingPoint),
                    _result(
                      s.operatingMode,
                      result.values['isCcm'] == 1 ? s.ccm : s.dcm,
                      emphasize: true,
                    ),
                    _result(
                      s.operatingOutputCurrent,
                      '${_formatBuckResult(result.values['operatingOutputCurrent']!, 3)} A',
                    ),
                    _result(
                      s.dutyCycle,
                      '${_formatBuckResult(result.values['dutyCycle']! * 100, 2)} %',
                      warning: dutyCycleWarning,
                    ),
                    _result(
                      s.switchingPeriod,
                      '${_formatBuckResult(Units.baseToMicro(1 / input.switchingFrequency), 2)} µs',
                      warning: onTimeWarning,
                    ),
                    _result(
                      s.onTime,
                      _formatTiTime(result.values['onTime']!),
                      warning: onTimeWarning,
                    ),
                    _result(
                      s.offTime,
                      _formatTiTime(result.values['offTime']!),
                      warning: offTimeWarning,
                    ),
                    _result(
                      s.zeroCurrentTime,
                      '${_formatBuckResult(Units.baseToMicro(result.values['idleTime']!), 2)} µs',
                    ),
                    const Divider(height: 22),
                    _sectionTitle(s.inductor),
                    _result(
                      s.minimumInductance,
                      _formatTiInductance(result.values['minimumInductance']!),
                      warning: selectedInductanceWarning,
                    ),
                    _result(
                      s.inductanceUsed,
                      '${_formatBuckResult(Units.baseToMicro(result.values['inductanceUsed']!), 2)} µH',
                      warning: inductanceWarning,
                    ),
                    if (result.values['isCcm'] == 0)
                      _result(
                        s.designRippleCurrent,
                        '${_formatBuckResult(result.values['designRippleCurrent']!, 3)} A',
                      ),
                    _result(
                      result.values['isCcm'] == 0
                          ? s.actualCurrentExcursion
                          : s.rippleCurrent,
                      '${_formatBuckResult(result.values['rippleCurrent']!, 3)} A',
                    ),
                    _result(
                      s.actualRipplePercent,
                      '${_formatBuckResult(result.values['ripplePercent']!, 2)} %',
                      warning: actualRippleExceedsTarget,
                    ),
                    _result(
                      s.graphAverageCurrent,
                      '${_formatBuckResult(result.values['inductorAverageCurrent']!, 3)} A',
                    ),
                    _result(
                      s.graphRmsCurrent,
                      '${_formatBuckResult(result.values['inductorRmsCurrent']!, 3)} A',
                    ),
                    _result(
                      s.peakCurrent,
                      '${_formatBuckResult(result.values['inductorPeakCurrent']!, 3)} A',
                    ),
                    _result(
                      s.graphMinimumCurrent,
                      '${_formatBuckResult(result.values['minimumCurrent']!, 3)} A',
                    ),
                    _result(
                      s.voltageMinMax,
                      '${_formatBuckResult(result.values['inductorVoltageMin']!, 2)} / ${_formatBuckResult(result.values['inductorVoltageMax']!, 2)} V',
                    ),
                    const Divider(height: 22),
                    _sectionTitle(s.mosfet),
                    _result(
                      s.graphAverageCurrent,
                      '${_formatBuckResult(result.values['mosfetAverageCurrent']!, 3)} A',
                    ),
                    _result(
                      s.graphRmsCurrent,
                      '${_formatBuckResult(result.values['mosfetRmsCurrent']!, 3)} A',
                    ),
                    _result(
                      s.peakCurrentGeneric,
                      '${_formatBuckResult(result.values['mosfetPeakCurrent']!, 3)} A',
                    ),
                    _result(
                      s.voltageMinMax,
                      '${_formatBuckResult(result.values['mosfetVoltageMin']!, 2)} / ${_formatBuckResult(result.values['mosfetVoltageMax']!, 2)} V',
                    ),
                    _result(
                      s.voltageAtZeroCurrent,
                      '${_formatBuckResult(result.values['mosfetVoltageAtZeroCurrent']!, 2)} V',
                    ),
                    const Divider(height: 22),
                    _sectionTitle(s.freewheelDiode),
                    _result(
                      s.graphAverageCurrent,
                      '${_formatBuckResult(result.values['diodeAverageCurrent']!, 3)} A',
                    ),
                    _result(
                      s.graphRmsCurrent,
                      '${_formatBuckResult(result.values['diodeRmsCurrent']!, 3)} A',
                    ),
                    _result(
                      s.peakCurrentGeneric,
                      '${_formatBuckResult(result.values['diodePeakCurrent']!, 3)} A',
                    ),
                    _result(
                      s.voltageMinMax,
                      '${_formatBuckResult(result.values['diodeVoltageMin']!, 2)} / ${_formatBuckResult(result.values['diodeVoltageMax']!, 2)} V',
                    ),
                    _result(
                      s.voltageAtZeroCurrent,
                      '${_formatBuckResult(result.values['diodeVoltageAtZeroCurrent']!, 2)} V',
                    ),
                    const Divider(height: 22),
                    _sectionTitle(s.capacitors),
                    _result(
                      s.inputCapacitorRmsCurrent,
                      '${_formatBuckResult(result.values['inputCapacitorRmsCurrent']!, 3)} A',
                    ),
                    _result(
                      s.inputCapacitorVoltage,
                      '${_formatBuckResult(result.values['inputCapacitorVoltageMin']!, 2)} V',
                    ),
                    _result(
                      s.outputCapacitorRmsCurrent,
                      '${_formatBuckResult(result.values['outputCapacitorRmsCurrent']!, 3)} A',
                    ),
                    _result(
                      s.outputCapacitorVoltage,
                      '${_formatBuckResult(result.values['outputCapacitorVoltageMin']!, 2)} V',
                    ),
                    const Divider(height: 22),
                    _sectionTitle(s.power),
                    _result(
                      s.outputPower,
                      '${_formatBuckResult(result.values['outputPower']!, 2)} W',
                    ),
                    _result(
                      s.diodeLoss,
                      '${_formatBuckResult(result.values['diodeLosses']!, 2)} W',
                    ),
                    _result(
                      s.inputPower,
                      '${_formatBuckResult(result.values['inputPower']!, 2)} W',
                    ),
                    _result(
                      s.inputCurrent,
                      '${_formatBuckResult(result.values['inputAverageCurrent']!, 3)} A',
                    ),
                  ],
                )
              : _errors(result.errors, result.warnings, s),
        ),
        if (hasResults) ...[
          const SizedBox(height: 14),
          _panel(
            s.deviceWaveforms,
            BuckDeviceWaveformsView(
              waveforms: BuckWaveformSet.fromCalculation(
                input: input,
                values: result.values,
              ),
              voltageLabel: s.voltage,
              currentLabel: s.current,
              periodLabel: s.threeSwitchingPeriods,
              timeAxisLabel: s.timeScale,
              deviceTitles: {
                'inputCapacitor': s.inputCapacitor,
                'mosfet': s.mosfet,
                'inductor': s.inductor,
                'diode': s.freewheelDiode,
                'outputCapacitor': s.outputCapacitor,
              },
              metricLabels: {
                'minimumVoltage': s.graphMinimumVoltage,
                'maximumVoltage': s.graphMaximumVoltage,
                'minimumCurrent': s.graphMinimumCurrent,
                'maximumCurrent': s.graphMaximumCurrent,
                'rmsCurrent': s.graphRmsCurrent,
                'averageCurrent': s.graphAverageCurrent,
                'acCurrent': s.graphAcCurrent,
              },
            ),
          ),
          const SizedBox(height: 14),
          if (canRenderSynchronizedWaveforms)
            _panel(
              s.synchronizedWaveforms,
              PowerWaveformChart(
                averageCurrent: result.values['operatingOutputCurrent']!,
                rippleCurrent: result.values['rippleCurrent']!,
                dutyCycle: result.values['dutyCycle']!,
                currentLabel: result.values['isCcm'] == 0
                    ? s.buckDcmCurrent
                    : s.buckCcmCurrent,
                switchHighDuringOn: true,
                discontinuous: result.values['isCcm'] == 0,
                onFraction: result.values['onFraction']!,
                offFraction: result.values['offFraction']!,
                idleFraction: result.values['idleFraction']!,
                topology: 'buck',
                inputVoltage: result.values['operatingInputVoltage']!,
                outputVoltage: input.outputVoltage,
                diodeDrop: input.diodeForwardVoltage,
                periodCaption: s.oneSwitchingPeriod,
                idealizedNote: s.idealizedWaveformNote,
              ),
            )
          else
            _panel(
              s.synchronizedWaveforms,
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(synchronizedWaveformUnavailableMessage),
              ),
            ),
        ],
      ],
    );
  }

  Widget _errors(
    List<String> errors,
    List<String> warnings,
    AppStrings strings,
  ) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final warning in warnings)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                strings.localizeBuckWarning(warning),
                style: TextStyle(color: Theme.of(context).colorScheme.tertiary),
              ),
            ),
          for (final error in errors)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                strings.localizeBuckError(error),
                style: const TextStyle(color: Colors.red),
              ),
            ),
        ],
      );

  Widget _field(
    String label,
    String key,
    String unit, {
    bool warning = false,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final theme = Theme.of(context);
            final input = TextField(
              controller: _controllers[key],
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.end,
              style:
                  warning ? TextStyle(color: theme.colorScheme.onError) : null,
              decoration: InputDecoration(
                suffixText: unit,
                isDense: true,
                filled: warning,
                fillColor: warning ? theme.colorScheme.error : null,
                suffixStyle: warning
                    ? TextStyle(color: theme.colorScheme.onError)
                    : null,
              ),
              onChanged: (_) => setState(() {}),
            );
            if (constraints.maxWidth < 380) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [Text(label), const SizedBox(height: 5), input],
              );
            }
            return Row(
              children: [
                Expanded(flex: 5, child: Text(label)),
                const SizedBox(width: 12),
                Expanded(flex: 4, child: input),
              ],
            );
          },
        ),
      );

  Widget _panel(String title, Widget child) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 12),
              child,
            ],
          ),
        ),
      );

  Widget _sectionTitle(String title) => Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 6),
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primary,
              ),
        ),
      );

  Widget _result(
    String label,
    String value, {
    bool emphasize = false,
    bool warning = false,
  }) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final colors = Theme.of(context).colorScheme;
            final valueText = Text(
              value,
              textAlign: TextAlign.end,
              softWrap: true,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: warning
                    ? colors.error
                    : emphasize
                        ? colors.primary
                        : null,
              ),
            );
            if (constraints.maxWidth < 340) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(label),
                  const SizedBox(height: 3),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: valueText,
                  ),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: Text(label, softWrap: true)),
                const SizedBox(width: 10),
                Expanded(flex: 4, child: valueText),
              ],
            );
          },
        ),
      );
}
