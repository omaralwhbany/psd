import 'dart:math' as math;

import '../../core/calculation_result.dart';
import 'buck_inputs.dart';

/// Ideal non-synchronous Buck model aligned with TI PSD's Java Buck model.
/// Diode forward drop is included; parasitic losses and switching transients
/// are intentionally excluded.
class BuckEngine {
  static const String automaticInductanceZeroError =
      'Automatic inductance is zero at the 100% duty boundary; choose a positive custom inductance.';
  static const String automaticInductanceNonFiniteError =
      'Automatic inductance is not finite for the requested ripple target; choose a finite custom inductance.';
  static const String automaticInductanceNegativeError =
      'Automatic inductance is negative for the selected input range; choose a positive custom inductance.';
  static const String outputAboveMinimumInputWarning =
      'PSD5 flags output voltage and minimum input voltage when output voltage exceeds minimum input voltage.';
  static const String psdOffTimeWarning =
      'PSD5 flags OFF time and selected inductance when OFF time is negative.';
  static const String psdOnTimeWarning =
      'PSD5 flags ON time and switching period when switching frequency is below ON time.';

  const BuckEngine();

  CalculationResult calculate(BuckInputs input) {
    final errors = <String>[];
    final warnings = <String>[];
    // PSD5 applies these range checks after completing the numeric calculation.
    // Preserve results for reversed Vin bounds, out-of-range diode drops, and
    // selected inductances outside the source's (0, 2200 µH] range.
    final postCalculationErrors = <String>[];
    // Buck.java calculates first, then marks these core ranges in runChecks().
    // Literal comparisons intentionally make NaN fail the same checks as Java.
    if (!(input.inputVoltageMin > 0)) {
      postCalculationErrors.add(
        'Input voltage minimum must be a finite value greater than zero.',
      );
    }
    if (!(input.inputVoltageMax > 0)) {
      postCalculationErrors.add(
        'Input voltage maximum must be a finite value greater than zero.',
      );
    }
    if (!(input.outputVoltage > 0)) {
      postCalculationErrors.add(
        'Output voltage must be a finite value greater than zero.',
      );
    }
    if (!(input.outputCurrent > 0)) {
      postCalculationErrors.add(
        'Output current must be a finite value greater than zero.',
      );
    }
    if (!(input.switchingFrequency > 0)) {
      postCalculationErrors.add(
        'Switching frequency must be a finite value greater than zero.',
      );
    }
    // PSD5 runs checkCurrentRipple() after userCalculate() has completed the
    // numeric calculation. Keep the 0% and >100% field errors separate from
    // blocking input errors so a positive custom inductor still yields the
    // same numeric results and device waveforms as the original Java sheet.
    final rippleErrors = <String>[];
    if (input.rippleFraction == 0) {
      rippleErrors.add(
        'Ripple fraction must be a finite value greater than zero.',
      );
    } else if (input.rippleFraction.isNaN || input.rippleFraction < 0) {
      const rippleError =
          'Ripple fraction must be a finite value greater than zero.';
      final hasCustomInductance = input.selectedInductance != null;
      if (hasCustomInductance) {
        // PSD5 checks ripple and selected-L ranges after calculation. Any
        // explicit custom value, including zero, negative, NaN, or infinity,
        // follows the original arithmetic before its field error is shown.
        // Automatic inductance is Flutter-specific; keep that path blocking
        // for invalid ripple targets because the original sheet has no
        // automatic/custom mode switch.
        rippleErrors.add(rippleError);
      } else {
        errors.add(rippleError);
      }
    }
    if (input.rippleFraction > 1) {
      rippleErrors.add('Ripple fraction must not exceed 1 (100%).');
    }
    // Buck.java checkOutputVolt() flags both fields after calculating; it does
    // not abort when the selected operating input voltage is still sufficient.
    if (input.outputVoltage > input.inputVoltageMin) {
      warnings.add(outputAboveMinimumInputWarning);
    }
    if (input.inputVoltageMin > input.inputVoltageMax) {
      postCalculationErrors.add('Input voltage minimum cannot exceed maximum.');
    }
    // Match the input limits enforced by the original PSD5 Buck.java checks.
    if (input.inputVoltageMin > 10000 || input.inputVoltageMax > 10000) {
      postCalculationErrors.add('Input voltage must not exceed 10000 V.');
    }
    if (input.outputVoltage > 10000) {
      postCalculationErrors.add('Output voltage must not exceed 10000 V.');
    }
    if (input.outputCurrent > 1000) {
      postCalculationErrors.add('Output current must not exceed 1000 A.');
    }
    if (input.switchingFrequency > 1e7) {
      postCalculationErrors.add('Switching frequency must not exceed 10 MHz.');
    }
    if (!input.operatingLoadPercent.isFinite ||
        input.operatingLoadPercent < 0 ||
        input.operatingLoadPercent > 100) {
      errors.add('Operating load percentage must be between 0 and 100.');
    }
    // Match Buck.checkForwardVoltageDrop() literally: +Infinity and
    // -Infinity fail the comparisons, while NaN does not. The source check
    // runs after calculation and therefore must not suppress the result map.
    if (input.diodeForwardVoltage > 5 || input.diodeForwardVoltage < 0) {
      postCalculationErrors.add(
        'Diode forward voltage must be between 0 and 5 V.',
      );
    }
    // Buck.java interpolates Vin from a 0..100% slider. The Flutter UI
    // currently exposes an absolute operating-voltage field instead. At the
    // source's default 0% slider position, any non-finite endpoint makes
    // `0 * (VinMax - VinMin) + VinMin` NaN (including 0 * Infinity). Do not
    // reuse the absolute field to manufacture a finite result for an invalid
    // range; preserve PSD5's calculate-then-check NaN results.
    final hasFiniteInputVoltageRange =
        input.inputVoltageMin.isFinite && input.inputVoltageMax.isFinite;
    final vin = hasFiniteInputVoltageRange
        ? input.operatingInputVoltage ?? input.inputVoltageMin
        : double.nan;
    if (hasFiniteInputVoltageRange) {
      // For finite ranges, validate the direct absolute input field against
      // the ordered endpoints. Non-finite endpoints are handled by the
      // post-calculation range errors above, not a blocking input error.
      final operatingVoltageMin = math.min(
        input.inputVoltageMin,
        input.inputVoltageMax,
      );
      final operatingVoltageMax = math.max(
        input.inputVoltageMin,
        input.inputVoltageMax,
      );
      if (!vin.isFinite ||
          vin < operatingVoltageMin ||
          vin > operatingVoltageMax) {
        errors.add(
          'Operating input voltage must be within the input voltage range.',
        );
      }
    }
    final selected = input.selectedInductance;
    // Buck.checkInductance() executes after actualValues()/general(). Its
    // !(L > 0) and !(L <= 0.0022) checks flag zero, negative, NaN, and
    // out-of-range values without aborting the calculation.
    if (selected != null && !(selected > 0)) {
      postCalculationErrors.add(
        'Selected inductance must be greater than zero.',
      );
    } else if (selected != null && !(selected <= 0.0022)) {
      postCalculationErrors.add('Selected inductance must not exceed 2200 µH.');
    }
    if (errors.isNotEmpty) {
      return CalculationResult(
        values: const {},
        errors: [...errors, ...postCalculationErrors, ...rippleErrors],
        warnings: warnings,
      );
    }

    final vo = input.outputVoltage;
    final vf = input.diodeForwardVoltage;
    final fs = input.switchingFrequency;
    // Buck.java maps its 0..100% load slider onto ioutmin=1%..ioutmax=100%
    // of rated dIout. The rated current still defines Lmin and the ripple target.
    final ratedOutputCurrent = input.outputCurrent;
    final minimumLoadCurrent = 0.01 * ratedOutputCurrent;
    final iout = input.operatingLoadPercent /
            100.0 *
            (ratedOutputCurrent - minimumLoadCurrent) +
        minimumLoadCurrent;
    final period = 1 / fs;
    final rippleTarget = ratedOutputCurrent * input.rippleFraction;
    final vinDesign = input.inputVoltageMax;

    // Matches PSD Buck.calcMinInductance(): design at maximum input voltage.
    final minimumInductance = (1 / fs) *
        (vinDesign - vo) *
        ((vo + vf) / (vinDesign + vf)) *
        (1 / rippleTarget);
    final dutyCcm = (vo + vf) / (vin + vf);
    // PSD5 calculates custom-inductor over-duty points and only then flags
    // negative OFF time and duty > 100%. The automatic-L mode is a Flutter
    // adaptation with no direct PSD5 equivalent, so retain its safety guard.
    if (dutyCcm > 1 && selected == null) {
      final unsupportedOnTime = dutyCcm * period;
      warnings.add(psdOffTimeWarning);
      if (fs < unsupportedOnTime) warnings.add(psdOnTimeWarning);
      return CalculationResult(
        values: const {},
        errors: [
          ...postCalculationErrors,
          ...rippleErrors,
          'Buck duty cycle must not exceed 100% at the selected operating point.',
        ],
        warnings: warnings,
      );
    }
    // In automatic mode, Vin(max) == Vo makes the source Lmin expression
    // exactly zero. Reversed/invalid Vin bounds can instead make Lmin negative
    // while the selected operating Vin still gives duty <= 100%. PSD5 keeps
    // selected L separate; Flutter must not reuse that negative design label
    // as the actual inductor value in its automatic-L extension.
    if (selected == null && !minimumInductance.isFinite) {
      return CalculationResult(
        values: const {},
        errors: [
          ...postCalculationErrors,
          ...rippleErrors,
          automaticInductanceNonFiniteError,
        ],
        warnings: warnings,
      );
    }
    if (selected == null && minimumInductance == 0) {
      return CalculationResult(
        values: const {},
        errors: [
          ...postCalculationErrors,
          ...rippleErrors,
          automaticInductanceZeroError,
        ],
        warnings: warnings,
      );
    }
    if (selected == null && minimumInductance < 0) {
      return CalculationResult(
        values: const {},
        errors: [
          ...postCalculationErrors,
          ...rippleErrors,
          automaticInductanceNegativeError,
        ],
        warnings: warnings,
      );
    }
    final inductance = selected ?? minimumInductance;
    final rippleCcm =
        (1 / fs) * (vin - vo) * ((vo + vf) / (vin + vf)) * (1 / inductance);
    final isCcm = rippleCcm <= 2 * iout;

    late double ton;
    late double toff;
    late double tidle;
    late double peak;
    late double minimum;
    if (isCcm) {
      ton = dutyCcm * period;
      toff = period - ton;
      // TI PSD Buck.onofftimes() uses a 1 ns numerical zero-current interval in CCM.
      tidle = 1e-9;
      peak = iout + rippleCcm / 2;
      minimum = iout - rippleCcm / 2;
    } else {
      // Exact closed-form DCM timing used by PSD Buck.onofftimes().
      ton = math.sqrt(
        2 * iout * inductance * ((vo + vf) / (fs * (vin - vo) * (vin + vf))),
      );
      toff = ton * ((vin + vf) / (vo + vf)) - ton;
      tidle = period - ton - toff;
      // Buck.java does not reject non-finite DCM times here. It continues
      // through actualValues(), general(), runChecks(), and graph repainting;
      // preserve its NaN/Infinity result values for invalid parsed inputs.
      peak = (1 / inductance) * (vin - vo) * ton;
      minimum = 0;
    }

    // Java general() derives the displayed excursion after singleValues():
    // iripple = iind_max - iind_min. This can differ by an ulp from the
    // earlier CCM design-ripple estimate because the source performs the
    // two current additions/subtractions before taking their difference.
    final ripple = peak - minimum;

    // Java actualValues() normalizes device RMS integrals by t1+t2+t3.
    // Preserve the raw DCM t3 = period - ton - toff, including tiny negative
    // binary64 roundoff at the CCM/DCM boundary; Buck.java does not clamp it.
    final integrationPeriod = ton + toff + tidle;
    // Time fractions use the switching period, as used by TI's timing and
    // average-current equations. RMS integrals use t1+t2+t3, which differs
    // by the 1 ns CCM epsilon in the original Java implementation.
    final onFraction = ton / period;
    final offFraction = toff / period;
    final idleFraction = tidle / period;
    final onIntegralFraction = ton / integrationPeriod;
    final offIntegralFraction = toff / integrationPeriod;
    final activeIntegralFraction = (ton + toff) / integrationPeriod;
    final deviceCurrentIntegral = peak * minimum +
        0.3333333333333333 * ((peak - minimum) * (peak - minimum));
    final inductorCurrentIntegral =
        peak * minimum + (peak - minimum) * (peak - minimum) / 3.0;

    // Preserve Buck.java actualValues() operation order for average/RMS values.
    final fetAverage =
        isCcm ? (minimum + peak) / 2.0 * ton * fs : peak / 2.0 * ton * fs;
    final fetRms = isCcm
        ? math.sqrt(onIntegralFraction * deviceCurrentIntegral)
        : peak * math.sqrt(onIntegralFraction * 0.3333333333333333);
    final diodeAverage =
        isCcm ? (minimum + peak) / 2.0 * toff * fs : peak / 2.0 * toff * fs;
    final diodeRms = isCcm
        ? math.sqrt(offIntegralFraction * deviceCurrentIntegral)
        : peak * math.sqrt(offIntegralFraction * 0.3333333333333333);

    final inductorAverage =
        isCcm ? (minimum + peak) / 2.0 : peak / 2.0 * (ton + toff) * fs;
    final inductorRms = isCcm
        ? math.sqrt(activeIntegralFraction * inductorCurrentIntegral)
        : peak * math.sqrt((ton + toff) / (3.0 / fs));

    // PSD Buck.java sets the input-capacitor off-interval current to
    // the MOSFET average current (iincap_off_buck = ifet_avg_buck).
    // Keep that source-specific definition in both CCM and DCM integrals.
    final outputPower = vo * iout;
    final diodeLoss = vf * diodeAverage;
    final inputPower = outputPower + diodeLoss;
    final inputAverage = inputPower / vin;
    final inputCapOffCurrent = fetAverage;
    // Match the exact current offsets and subtraction order in
    // Buck.actualValues() for the input-capacitor RMS integral.
    final inputCapMaxOn = isCcm ? -minimum + inputAverage : inputAverage;
    final inputCapMinOn = -peak + inputAverage;
    final inputCapOnDelta = inputCapMaxOn - inputCapMinOn;
    final inputCapOnIntegral =
        inputCapMaxOn * inputCapMinOn + inputCapOnDelta * inputCapOnDelta / 3.0;
    final capInRmsSquared = isCcm
        ? onIntegralFraction * inputCapOnIntegral +
            offIntegralFraction * inputCapOffCurrent * inputCapOffCurrent
        : onIntegralFraction * inputCapOnIntegral +
            ((toff + tidle) / integrationPeriod) *
                inputCapOffCurrent *
                inputCapOffCurrent;
    final inputCapRms = math.sqrt(capInRmsSquared);

    // Match Buck.actualValues()'s separate ON/OFF linear current integrals
    // for the output capacitor, including its DCM zero-current interval.
    final outputCapMaxOn = peak - iout;
    final outputCapMinOn = isCcm ? minimum - iout : -iout;
    final outputCapMaxOff = peak - iout;
    final outputCapMinOff = isCcm ? minimum - iout : -iout;
    final outputCapOnDelta = outputCapMaxOn - outputCapMinOn;
    final outputCapOffDelta = outputCapMaxOff - outputCapMinOff;
    final outputCapOnIntegral = outputCapMaxOn * outputCapMinOn +
        outputCapOnDelta * outputCapOnDelta / 3.0;
    final outputCapOffIntegral = outputCapMaxOff * outputCapMinOff +
        outputCapOffDelta * outputCapOffDelta / 3.0;
    final capOutRmsSquared = isCcm
        ? (ton + toff) * fs * outputCapOnIntegral
        : ton * fs * outputCapOnIntegral +
            toff * fs * outputCapOffIntegral +
            tidle * fs * outputCapMinOff * outputCapMinOff;
    final outputCapRms = math.sqrt(capOutRmsSquared);

    final duty = ton * fs;
    // Buck.checkDutyCycle() uses !(duty_cycle <= 1.0), so NaN is also flagged.
    if (!(duty <= 1.0)) {
      postCalculationErrors.add(
        'Buck duty cycle must not exceed 100% at the selected operating point.',
      );
    }
    // Buck.java checkCurrentRipple() flags the ripple input when
    // !(iripple * 0.99 < Iout * rippleFraction). The original still
    // calculates and displays results, so preserve it as a warning.
    // Preserve Buck.java checktontoff() exactly. Its second condition compares
    // switching frequency in Hz directly with ON time in seconds; this is a
    // dimensionally inconsistent source quirk, but it marks ON time and period.
    if (toff < 0) warnings.add(psdOffTimeWarning);
    if (fs < ton) warnings.add(psdOnTimeWarning);
    if (!(ripple * 0.99 < rippleTarget)) {
      warnings.add(
        'Actual inductor ripple exceeds the requested ripple target.',
      );
    }
    return CalculationResult(
      values: {
        'operatingInputVoltage': vin,
        'operatingLoadPercent': input.operatingLoadPercent,
        'operatingOutputCurrent': iout,
        'inputAverageCurrent': inputAverage,
        'inputPower': inputPower,
        'outputPower': outputPower,
        'diodeLosses': diodeLoss,
        'dutyCycle': duty,
        'minimumInductance': minimumInductance,
        'inductanceUsed': inductance,
        // TI PSD's iripple_buck is the CCM design-ripple estimate even in DCM.
        'designRippleCurrent': rippleCcm,
        // Physical excursion: peak-to-valley in CCM, zero-to-peak in DCM.
        'rippleCurrent': ripple,
        'ripplePercent': ripple / iout * 100.0,
        'peakCurrent': peak,
        'minimumCurrent': minimum,
        'isCcm': isCcm ? 1 : 0,
        'onFraction': onFraction,
        'offFraction': offFraction,
        'idleFraction': idleFraction,
        'onTime': ton,
        'offTime': toff,
        'idleTime': tidle,
        'inductorAverageCurrent': inductorAverage,
        'inductorRmsCurrent': inductorRms,
        'inductorPeakCurrent': peak,
        'mosfetAverageCurrent': fetAverage,
        'mosfetRmsCurrent': fetRms,
        'mosfetPeakCurrent': peak,
        'mosfetVoltageMin': 0.0,
        'mosfetVoltageMax': vin + vf,
        'mosfetVoltageAtZeroCurrent': vin - vo,
        'diodeAverageCurrent': diodeAverage,
        'diodeRmsCurrent': diodeRms,
        'diodePeakCurrent': peak,
        'diodeVoltageMin': -vin,
        'diodeVoltageMax': vf,
        'diodeVoltageAtZeroCurrent': -vo,
        'inputCapacitorVoltageMin': vin,
        'inputCapacitorVoltageMax': vin,
        'outputCapacitorVoltageMin': vo,
        'outputCapacitorVoltageMax': vo,
        'inputCapacitorAverageCurrent': 0.0,
        'inputCapacitorRmsCurrent': inputCapRms,
        'outputCapacitorAverageCurrent': 0.0,
        'outputCapacitorRmsCurrent': outputCapRms,
        'inductorVoltageMin': -vo - vf,
        'inductorVoltageMax': vin - vo,
      },
      warnings: warnings,
      errors: [...postCalculationErrors, ...rippleErrors],
    );
  }
}
