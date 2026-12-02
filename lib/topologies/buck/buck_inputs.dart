class BuckInputs {
  const BuckInputs({
    required this.inputVoltageMin,
    required this.inputVoltageMax,
    required this.outputVoltage,
    required this.outputCurrent,
    required this.switchingFrequency,
    required this.rippleFraction,
    required this.diodeForwardVoltage,
    this.operatingInputVoltage,
    this.operatingLoadPercent = 100,
    this.selectedInductance,
  });

  final double inputVoltageMin;
  final double inputVoltageMax;
  final double outputVoltage;
  final double outputCurrent;
  final double switchingFrequency;
  final double rippleFraction;
  final double diodeForwardVoltage;
  final double? operatingInputVoltage;
  final double operatingLoadPercent;
  final double? selectedInductance;

  factory BuckInputs.defaults() => const BuckInputs(
        inputVoltageMin: 18,
        inputVoltageMax: 36,
        outputVoltage: 12,
        outputCurrent: 5,
        switchingFrequency: 200e3,
        rippleFraction: 0.30,
        diodeForwardVoltage: 0.5,
      );
}

/// Converts the Buck screen's microhenry text input using PSD5's exact
/// `value / 1000000.0` operation order.
double buckMicrohenriesToHenries(double microhenries) =>
    microhenries / 1000000.0;
