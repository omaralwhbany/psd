# Buck screen DecimalFormat compatibility audit

Scope: Buck only. This change corrects finite result-label rounding; it does not change converter equations or calculated values.

## Original source and bytecode

- Source: `PSD5_java/com/ti/switchingpowersupplydesign/sheets/Buck.java`
- Executable: `PSD5.jar`
- `Buck.updateImportantOutput()` formats output power (`pout`), operating Vin, operating load current, duty, period, ON/OFF/zero times, input power, diode loss, input current, and ripple labels with `new DecimalFormat("#0.00")`.
- `Buck.updateValues()` uses the same `#0.00` pattern for calculated minimum inductance.
- The `javap -p -c` output for `updateImportantOutput()` confirms the `#0.00` constant is passed to `DecimalFormat` immediately before formatting `pout`; the extracted source and JAR bytecode agree.

## Direct original-JAR runtime probe

The original `Buck` class was instantiated and executed under OpenJDK 21.0.12.1 with Xvfb. The test changed the output-voltage and output-current Swing fields to 0.75 V and 1.5 A, and the selected-inductor field to 33 µH. The original source's `initComponents()` defaults, confirmed in `Buck.class` bytecode and by reading the constructed Swing fields at runtime, are Vin(min/max)=7/30 V, Vout=3.3 V, Iout=2 A, fs=1600 kHz, ripple=50%, selected L=2.2 µH, and Vf=0.7 V; the `WorkingSheet` sliders initialize to Vin=0% and load=100%. The 200 kHz, 30%, and 0.5 V values belong to the current Flutter `BuckInputs.defaults()`, not the original PSD5 constructor. This initial-point mismatch remains documented and is not changed by this formatting fix.

After two calls to `calculate()`:

- `pout` was exactly 1.125 W.
- `jLabelOutputPowerOutputLabel` contained `1.12`.
- OpenJDK `DecimalFormat("#0.00")` independently returned `1.12` for 1.125.

This is actual execution of the original PSD5 JAR, not a Flutter-derived expected value.

## Flutter correction

The Buck screen previously handled NaN and infinity specially, but formatted finite values with Dart `toStringAsFixed()`. Dart's tie rounding differs from Java DecimalFormat's default HALF_EVEN rule: the exact 1.125 W case therefore exposed a label-parity gap.

The screen now routes finite and non-finite result values through the existing `formatBuckJavaDecimal()` implementation. Its OpenJDK 21 compatibility tests already pin 1.125 → 1.12 and 1.375 → 1.38, including negative ties. A widget regression now drives the Buck screen to the original-JAR 1.125 W case and asserts the visible label is `1.12 W`.

## Provenance

- `PSD5.jar` SHA-256: `a034c9fe92467342b2d24e2ceb1f734d8ab3227d6acda29ce59570a20a9a925f`
- `PSD5_java.zip` SHA-256: `1aa7e32095315684f44746404a4ed06eed9c61b04ee1e82d47c27577e8adbacf`
- Extracted `Buck.java` SHA-256: `00718dbe5b172870cb4e31605ef06588669c9cf47c3ff9b7a32751f6e169d47e`
- No Buck calculation formula, waveform sample, validation rule, or topology outside Buck was changed.
