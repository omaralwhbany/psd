# Buck non-finite input-voltage endpoint audit

Scope: Buck only. This note records the behavior of the original PSD5 implementation and the Flutter compatibility rule for non-finite input-voltage endpoints.

## Primary source and bytecode

- Source: `PSD5_java/com/ti/switchingpowersupplydesign/sheets/Buck.java`
- Executable: `PSD5.jar`
- `WorkingSheet.currentInputVoltage` initializes to `0.0` percent.
- `Buck.checkForCCMDCCM()` computes:

  ```java
  vin_calculation = currentInputVoltage / 100.0
      * (dVin_max - dVin_min) + dVin_min;
  ```

- `Buck.userCalculate()` invokes `checkForCCMDCCM()`, timing, `actualValues()`, `singleValues()`, and `general()` before `runChecks()`. Invalid Vin ranges therefore do not prevent the original numeric path from running.

Bytecode was inspected with `javap -p -c`. The `checkForCCMDCCM()` bytecode performs the divide, endpoint subtraction, multiplication, and minimum-voltage addition in that order, then classifies CCM with the source's `<=` comparison.

## Direct original-JAR runtime probe

The original `Buck` class was executed under OpenJDK 21.0.12.1 with Xvfb. The test point used 12 V output, 5 A rated output current, 200 kHz, 0.5 V diode drop, a 10 µH selected inductor, and the source's default 0% input-voltage slider position.

For each of these endpoint pairs, the original class returned `vin_calculation=NaN`, `ccm_buck=0`, NaN ON/OFF/zero times, NaN inductor/MOSFET/diode/capacitor RMS currents, `pout=60 W`, and `pin=NaN`:

| Vin minimum | Vin maximum |
|---:|---:|
| NaN | 36 V |
| 18 V | NaN |
| +Infinity | 36 V |
| -Infinity | 36 V |
| 18 V | +Infinity |
| 18 V | -Infinity |

The same classifications were observed on both the first and second `calculate()` calls. This is a direct execution of the original JAR, not a Dart-derived oracle.

## Flutter compatibility

The Flutter screen currently accepts an absolute operating Vin, while PSD5 stores a 0..100% slider position. With finite endpoints, the direct field remains validated against the ordered range. With a non-finite endpoint, there is no defensible finite operating point to derive from that absolute field; the engine now propagates NaN through the calculation result and retains the post-calculation range errors rather than reusing a stale finite Vin.

This matches the original source's default 0% slider behavior. It does not claim exact equivalence for every non-zero slider position with an infinite endpoint; representing the original percentage slider would be required to reproduce those cases exactly.

## Provenance hashes

- `PSD5.jar`: `a034c9fe92467342b2d24e2ceb1f734d8ab3227d6acda29ce59570a20a9a925f`
- `PSD5_java.zip`: `1aa7e32095315684f44746404a4ed06eed9c61b04ee1e82d47c27577e8adbacf`
- Extracted `Buck.java`: `00718dbe5b172870cb4e31605ef06588669c9cf47c3ff9b7a32751f6e169d47e`

## Selected-inductance microhenry conversion

Buck.getUserModifiedValues() parses the selected-inductance text field in
microhenries and divides the parsed double by 1000000.0. The matching
Buck.class bytecode performs ddiv with the 1000000.0 constant. This
operation is not interchangeable with multiplying by 1e-6 for every
binary64 input: the two expressions can produce adjacent representable
values.

A direct OpenJDK 21 execution of the original Buck class, after setting the
Swing text field and calling calculate() twice, observed:

| Text field (µH) | Original dLout (H) |
|---:|---:|
| 33 | 0.000033 |
| 10 | 0.00001 |
| 0.1 | 0.00000010000000000000001 |

The previous Flutter screen used the shared Units.microToBase() helper,
which multiplies by 1e-6. For 33 µH and 10 µH this yields the immediately
lower binary64 value than the original Java division.

This difference can change the conduction-mode classification at a boundary.
With Vin=18 V, Vout=12 V, Vf=0.5 V, fs=200 kHz, Iout=0.3071253071253071 A,
and a 33 µH text entry, the original Java class produces a design ripple of
0.6142506142506142 A, exactly 2 * Iout, and classifies the point as CCM.
The multiplication path produces a slightly larger ripple and classifies it
as DCM.

Flutter now uses the Buck-specific buckMicrohenriesToHenries() helper, which
divides by 1000000.0 in the original operation order. The shared Units
helper is unchanged, so no other topology's conversion behavior is affected.
The new regression includes both direct conversion values and a screen-level
CCM-boundary test. The Java values above are from the original JAR runtime;
the test expectations are not calculated by BuckEngine.
