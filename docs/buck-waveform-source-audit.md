# Buck waveform source audit

Scope: the non-synchronous Buck device graphs only. Source of truth is
`PSD5_java/com/ti/switchingpowersupplydesign/sheets/Buck.java` and the
matching class in `PSD5.jar`. This note separates source-derived reconstruction details from direct runtime
checks. The checked-in graph fixture is from actual invocations of the
original Java graph methods under OpenJDK 21.

## Original graph entry points

`Buck.getGraphsGraphics()` dispatches five graph windows:

| Device | Graph factory | Voltage/current point methods |
|---|---|---|
| Input capacitor Ci | `paintINCAP` | `incapCalcCCMVoltage/Current`, `incapCalcDCCMVoltage/Current` |
| MOSFET Q1 | `paintFET` | `fetCalcCCMVoltage/Current`, `fetCalcDCCMVoltage/Current` |
| Inductor L1 | `paintInductor` | `inductorCalcCCMVoltage/Current`, `inductorCalcDCCMVoltage/Current` |
| Diode D1 | `paintDiode` | `diodeCalcCCMVoltage/Current`, `diodeCalcDCCMVoltage/Current` |
| Output capacitor Co | `paintOUTCAP` | `outcapCalcCCMVoltage/Current`, `outcapCalcDCCMVoltage/Current` |

## Timing and sample count

`fillTimeScaleArrays()` builds 21 time samples using the exact `t1 + t2 + t3` cycle sum from
`fillTimeScaleArrays()`. It inserts a 1 ns offset on either side of switching
transitions and converts seconds to microseconds. In CCM, `t3` is itself the
1 ns numerical epsilon, so each plotted cycle is 1 ns longer than `1/fs`; in
DCM, `t1 + t2 + t3` sums to the switching period. `Graph` then copies arrays with length minus one in
both its constructor and `setPoints()`; therefore the original Swing graph
plots the first 20 points, not all 21. Flutter now preserves the source
21-point time base but renders the same first 20 samples.

## Source-defined device levels

- **Input capacitor:** voltage is `vin_calculation` in both modes; the DCM
  zero-current voltage field is also assigned the same input voltage. During
  ON, current runs from `iin - imin` to `iin - imax`; during OFF/idle the
  source uses `ifet_avg_buck`.
- **MOSFET:** voltage is 0 V during ON, `Vin + Vf` during diode conduction,
  and in DCM `Vin - Vo` after inductor current reaches zero. Current follows
  inductor current during ON and is zero while OFF.
- **Inductor:** voltage is `Vin - Vo` during ON, `-Vo - Vf` during diode
  conduction, and 0 V during the DCM zero-current interval. Current is the
  source's triangular CCM/DCM trace.
- **Diode:** voltage is `-Vin` while blocked, `Vf` while conducting, and
  `-Vo` during DCM zero-current time. Current is zero during ON, follows the
  inductor during diode conduction, and returns to zero in DCM idle time.
- **Output capacitor:** source graph voltage is constant `Vo` in both modes.
  Current is `iL - Iout`; in DCM it remains `-Iout` during zero-current time.

The source's constant capacitor-voltage traces and input-capacitor OFF-current
definition are retained even where a more detailed physical model might differ.

## Flutter coverage added

`buck_waveforms.dart` now builds the five paired voltage/current traces from
the Buck calculation output, using the source's CCM/DCM point patterns and
21-point time base. The UI shows all five device graphs and localizes device
names and voltage/current labels. Voltage/current axes use mV/mA only when
every corresponding side-label value remains below 1 after the original
`DecimalFormat("#0.00####")` rounding in `Buck.java`. `Graph.java` parses those
formatted labels and switches to V/A when any absolute value is at least 1;
for example, 0.9999996 formats as 1.00. A NaN label also does not trigger
the switch because Java's `>= 1.0` comparison is false for NaN. Flutter now
preserves both cases instead of checking unrounded doubles.

Regression tests use fixed numerical CCM/DCM oracle values captured from
actual executions of the original `PSD5.jar` calculation class. The point-
pattern mapping itself is transcribed from `Buck.java` and is independently
checked against actual invocations of the private Java graph methods in the
runtime verification section below.

## Remaining graph parity work

The Swing `Graph` window includes sliders for input voltage and load current,
plus side labels for min/max, RMS, average and AC current. Flutter now exposes
a shared operating-input-voltage field and a shared 0..100% load slider in the
main Buck panel; these update all five device traces together rather than
creating five separate Swing graph windows. Numeric device metrics remain
shown beneath each trace instead of in the original side-label columns.
Device-graph data patterns and plotted sample count are covered, but visual
parity with the complete Swing graph window is not declared complete.


## Direct original-JAR graph-method runtime verification

The original PSD5.jar was loaded with OpenJDK 21 in headless mode. A
Buck instance was configured with the same fixed CCM and DCM test inputs,
then the private Java point methods for all five devices were invoked through
reflection. All 20 point-method executions (10 per operating mode: five voltage and five current) returned 21 points each. Their
sample values and time coordinates were compared against the independent
source transcription; every CCM and DCM trace matched. The original
Graph constructor and setPoints() were also checked: both copy only
points.length - 1, so the desktop UI plots 20 of the 21 source points.
This is an actual Java runtime execution of the private graph methods, not
merely a source-derived oracle.

The stable runtime comparison called calculate() twice after setting the
test inputs. This matters: userCalculate() calls actualValues() before
general(), while general() updates the iin field. Consequently the first
calculation after changing inputs can build the input-capacitor current
and RMS values with the previous calculation's iin; a second pass uses
the current value. Flutter currently uses the current pass's calculated input
average current. This transient, order-dependent first-pass behavior is
recorded as a known Java quirk rather than silently described as runtime
parity. The stable CCM/DCM graph arrays are now asserted point-by-point in
the Flutter regression suite.


## Buck current-ripple input validation

The Java source and JAR bytecode for `checkCurrentRipple()` were compared.
The original test is the strict condition
`iripple * 0.99 < dIout * dcurrent_ripple`; `iripple` is the actual
inductor current excursion (peak-to-valley in CCM, zero-to-peak in DCM).
A violation highlights the ripple input but does not abort the calculation.
Flutter now preserves the calculated values and reports this as a warning,
rather than marking the whole result invalid. CCM and DCM regression tests
cover the warning behavior, and the screen surfaces it in Arabic and English.


## GraphPanel axis and plotting geometry

The original GraphPanel source was checked for the plotted coordinate range.
It includes zero in one-sided Y ranges, places the horizontal axis at zero,
labels the top/middle/bottom Y values, and marks X positions at point indexes
0, 6, 12 and 18 plus the final plotted time. The Buck Flutter painter now
uses the same zero-inclusive range and tick positions, and labels the time
axis in microseconds. This is a source comparison of the original panel
geometry; no claim is made that the Flutter and Swing rasterization are pixel
identical.


## Checked-in original Java runtime graph fixture

A compact fixture at test/fixtures/buck_graph_java_oracle.json records the
first 20 plotted time/value samples from the original PSD5.jar runtime for
both fixed operating points and all five devices. It was captured by
reflectively invoking the original private Java graph methods after two
calculation passes with each input set, under OpenJDK 21 headless mode.
Flutter tests now read these fixed Java values directly; expected graph
samples and time coordinates are not derived from BuckEngine output.


The runtime fixture's boundary case uses the first representable
inductance on the CCM side of the nominal mathematical threshold:
`2.0270270270270273e-6 H`. The original Java runtime computes exactly
`10.0 A` for `iripple_buck`, equal to `2 * Iout`, so the source's
`<=` classifier selects CCM. The immediately smaller nominal-boundary
literal `2.027027027027027e-6 H` computes
`10.000000000000002 A` and selects DCM; the next smaller value
`2.0270270270270264e-6 H` computes `10.000000000000004 A` and also
selects DCM. These adjacent binary64 values were verified by invoking the
original PSD5.jar private calculation methods under OpenJDK 21 headless mode,
preserving the Java operation order. The checked-in boundary graph arrays
therefore intentionally contain CCM traces with zero valley current.


The runtime oracle fixture now also records the original Buck Java graph
label methods' minimum/maximum voltage and current, RMS, average, and AC
values for each device. The regression suite compares every displayed
metric to those original Java values. A CCM-only output-capacitor minimum
current label mismatch was corrected: Java uses `imin_ccm - Iout` in CCM
and `-Iout` in DCM.


The CCM/DCM classifier and minimum-inductance expression preserve the
original Java multiplication order (`1/fs * deltaV * duty * 1/L`), rather
than an algebraically equivalent rearrangement. At the nominal decimal
boundary, binary64 rounding places ripple at `10.000000000000002 A`, just
above the `10 A` threshold; the adjacent larger inductance used by the graph
fixture yields exactly `10 A` and remains CCM under the source's `<=`
condition. Regression tests cover both sides without changing the Java
inequality. The CCM output-capacitor minimum-current metric is checked against
Java's `imin_ccm - Iout` branch; `-Iout` applies only to DCM.


## Operating-load slider parity and Java runtime fixture

The original WorkingSheet source initializes `currentInputVoltage=0` and `currentLoadCurrent=100`. Its `setLoadCurrent()` method stores the slider percentage and calls `calculate()` twice. In `Buck.getUserValues()`, the rated output current `dIout` defines `ioutmin=0.01*dIout` and `ioutmax=dIout`. `Buck.checkForCCMDCCM()` then evaluates `currentLoadCurrent/100 * (ioutmax-ioutmin) + ioutmin`. Therefore slider positions 0%, 50%, and 100% mean 1%, 50.5%, and 100% of rated current, not 0%, 50%, and 100%.

This path was checked in both the extracted Java source and the original JAR bytecode (`WorkingSheet.setLoadCurrent`, `Buck.checkForCCMDCCM`, and `Graph.jSliderLoadCurrentStateChanged`). A headless OpenJDK 21 harness invoked the actual `Buck` class from `PSD5.jar`, set the same design inputs and slider positions, and called `calculate()` twice after each change. Fixed runtime values for the 18 V operating point, 12 V output, 5 A rated output, 200 kHz, 0.5 V diode drop, and 33 µH selected inductor were:

| Load slider | Actual load current | Mode | On time | Off time | Output power | Input power |
|---:|---:|---|---:|---:|---:|---:|
| 0% | 0.05 A | DCM | 1.3631243920156768 µs | 0.6542997081675247 µs | 0.60 W | 0.6081081081081082 W |
| 50% | 2.525 A | CCM | 3.3783783783783788 µs | 1.6216216216216216 µs | 30.30 W | 30.709459459459456 W |
| 100% | 5.00 A | CCM | 3.3783783783783788 µs | 1.6216216216216216 µs | 60.00 W | 60.810810810810814 W |

Flutter now carries `operatingLoadPercent` separately from rated `outputCurrent`. The minimum-inductance design and requested ripple limit continue to use the rated current, while CCM/DCM classification, power, device RMS/average values, and all five device waveforms use the interpolated operating load current. The new fixed-value regression test uses the values above from the actual Java runtime; the graph-shape regression is explicitly source-derived and is not described as an additional Java graph-method runtime comparison.


## ON/OFF time display units

The original `Buck.updateImportantOutput()` uses a strict `time < 1.0E-7` seconds test independently for ON and OFF time. Values below 100 ns are formatted as nanoseconds; values at or above 100 ns are formatted as microseconds. Both paths use two decimal places. Switching period and zero-current time always use microseconds with two decimals. This behavior was checked in the extracted `Buck.java` source (around line 865) and the `javap -p -c` bytecode for `updateImportantOutput()`. Flutter now follows the same threshold and precision; a widget regression covers 8.11 ns, 91.89 ns, and the exact 100 ns boundary.


## Main-panel actual ripple percentage

In `Buck.general()` (extracted source around line 714), PSD5 computes `iripple = iind_max - iind_min` and `iripplepercent = iripple / iout_calculation * 100.0`. The denominator is the interpolated operating load current, not the rated output-current input. The same expression is present in the original JAR bytecode for `general()`. A headless OpenJDK 21 probe of the original `Buck` class produced 495.68159709660966% at the 0% load-slider position (0.05 A, DCM) and 24.326757000024323% at 50% slider (2.525 A, CCM) for the fixed 18 V / 12 V, 5 A, 200 kHz, 0.5 V, 33 µH case. For the app's automatic-inductance screen default, using the Java-calculated Lmin of 27.397260273972603 µH as the selected inductor, the same original Java runtime probe returns 544.0091414176289% at 0% load. Flutter now exposes this source field and shows it in the Buck results; regression expectations use those actual Java runtime values rather than values generated by BuckEngine.


## 2026-11-11: floating-point parity and Buck diode orientation

The original inputs used for this check were restored from the user's Library
and verified before editing: `PSD5.jar` SHA-256
`a034c9fe92467342b2d24e2ceb1f734d8ab3227d6acda29ce59570a20a9a925f`;
`PSD5_java.zip` SHA-256
`1aa7e32095315684f44746404a4ed06eed9c61b04ee1e82d47c27577e8adbacf`.
The extracted `Buck.java`, the JAR class, and `javap -p -c` bytecode were
checked together.

Two source-order differences were found in the Flutter engine:

1. `Buck.general()` publishes `iripple = iind_max - iind_min`, after
   `singleValues()` has formed the two current endpoints. It does not reuse
   the earlier `iripple_buck` value. A two-pass OpenJDK 21 execution of the
   original JAR with a CCM point
   (`Vin=809.4736305932962 V`, `Vo=330.114238451388 V`,
   `Iout=92.48939803523659 A`, `fs=831605.2019290418 Hz`,
   `Vf=1.7138706798677177 V`, `L=297.41331803770024 µH`)
   returned `iripple_buck=0.7928217453261514 A`, but the displayed
   `iripple=0.7928217453261652 A` and
   `iripplepercent=0.8572028385611463%`. Flutter now derives the displayed
   excursion from `peak - minimum`, leaving the design-ripple value separate.

2. `Buck.onofftimes()` stores the raw DCM result
   `tzero_dccm_buck = 1/fs - ton_dccm_buck - toff_dccm_buck`. The bytecode
   contains no clamp of this value. `checktontoff()` checks `toff < 0` and the literal source condition `dFSwitch < ton`; it does not clamp or reject the zero-current interval. A two-pass execution of the original `Buck.calculate()` with
   `Vin=318.08966531879963 V`, `Vo=98.24616678566447 V`,
   `Iout=651.0248847976459 A`, `fs=2524.911090771719 Hz`,
   `Vf=1.7531008550235228 V`, and
   `L=20.90741011014667 µH` was classified DCM and returned
   `tzero=-1.0842021724855044e-19 s`. Flutter previously clamped that
   representable negative roundoff to zero. It now preserves the raw result.
   This fixture was selected only after executing the original class and
   confirming that Java itself classifies it DCM.

The input- and output-capacitor RMS calculations were also rewritten to retain
the original `actualValues()` current offsets, subtraction order, separate
ON/OFF integrals, and direct square-root operation. The earlier simplified
algebraic forms and non-source `max(0, squaredRms)` clamps have been removed.
Fixed CCM/DCM Java runtime values remain covered by the existing oracle tests;
the new negative-idle fixture additionally checks both capacitor RMS results.

The original JAR image
`PSD5_java/resources/images/fullView/nonsyncbuck_colored.png` was inspected
for the power-stage diode orientation. Its cathode bar is connected to the
switch node and its anode returns to ground. The Flutter schematic had these
ends reversed; the symbol is now oriented with its cathode bar above the
triangle and its anode below. A geometry regression test protects that
orientation. This is a visual comparison against the original embedded
schematic resource, not an inference from the calculation equations.

The new fixed numerical values above are from actual execution of the
original `Buck` class in `PSD5.jar` under OpenJDK 21 headless mode, with
two `calculate()` calls after setting the inputs. They are not generated by
the Flutter engine. The diode orientation is from the original image resource.


## 2026-11-11: Buck schematic topology and responsive fit

The original image resource
`PSD5_java/resources/images/fullView/nonsyncbuck_colored.png` (586 × 284)
was inspected directly from the recovered `PSD5_java.zip`. It shows input
capacitor Ci across the input rails before Q1, D1 returning from the Q1/L1
switch node to the return rail with its cathode at the switch node, L1 in
series after that node, and Co across the output rails. The positive and
return terminals at each end are separate terminals; the image does not join
the two rails with vertical end wires.

The previous Flutter drawing omitted Ci, placed the D1 branch below Q1 rather
than at the switch node, and drew vertical wires between the input and return
rails at both outer ends. These visual topology errors are corrected. The
drawing now includes Ci, connects D1 at the Q1/L1 node, and leaves the four
rail terminals electrically separate. Its fixed drawing canvas is fitted with
`BoxFit.contain` so wide layouts do not enlarge a 190 px-high drawing until
its lower half is clipped, while narrow layouts scale it down proportionally.

The schematic regression now checks the component order, diode polarity and
switch-node connection, plus narrow/wide fit behavior. This is a visual
comparison against the original embedded schematic resource, not a
calculation change or a claim of pixel-identical rendering.


## 2026-11-11: original checktontoff low-frequency warning

The extracted `Buck.java` and `javap -p -c` bytecode both confirm that
`checktontoff()` first flags a negative OFF time, then compares
`dFSwitch < ton` directly. `dFSwitch` is stored in hertz while `ton` is
stored in seconds; this is a dimensionally inconsistent check in the original
program, but it is observable UI behavior and is preserved as a warning rather
than used to reject the calculation.

This was verified by executing the original `Buck` class from
`PSD5.jar` under OpenJDK 21 headless mode. With
`Vin=18 V`, `Vo=12 V`, `Iout=5 A`, `fs=0.001 Hz`,
`Vf=0.5 V`, and `L=33 µH`, Java returned
`ton=0.19277490023901492 s`,
`toff=0.09253195211472717 s`, and
`duty=0.00019277490023901492`. The original Swing labels for ON time and
switching period were red; OFF time was not. Flutter now emits the same
source-condition warning, keeps the computed results visible, localizes the
warning in Arabic and English, and highlights the affected result values.
The regression values are fixed from this original-JAR runtime probe, not
from BuckEngine output.


## 2026-11-12: zero automatic Lmin at the 100% duty boundary

The original `Buck.calcMinInductance()` expression returns exactly zero when
`Vin(max) == Vo`. This is distinct from the selected inductor: the TI sheet
keeps `dLout` as a separate positive user input. An actual OpenJDK 21 run of
the original `Buck` class from `PSD5.jar`, with
`Vin(min)=Vin(max)=Vo=12 V`, `Iout=5 A`, `fs=200 kHz`, `Vf=0.5 V`,
and selected `L=33 µH`, returned:

- `Lmin=0 H`, selected `L=33 µH`, and CCM classification
- `duty=1`, `ton=5 µs`, `toff=0`, `tzero=1 ns`
- `Pout=60 W`, `Pin=60 W`, `Iin=5 A`
- MOSFET average/RMS current `5 A` / `4.999500074987503 A`
- diode average/RMS current `0 A` / `0 A`
- inductor average/RMS current `5 A` / `4.999500074987503 A`
- input- and output-capacitor RMS current `0 A`

Flutter's automatic-inductor mode previously substituted this zero `Lmin` as
the actual selected inductance. The subsequent `0 * Infinity` intermediate
made the CCM ripple non-finite and led to a misleading DCM-cycle error. The
engine now rejects only this automatic-zero case with a clear localized
message; supplying a positive custom inductance preserves the original Java
100%-duty CCM result. The numerical regression values above are fixed from
the original JAR runtime, not from Flutter output.

## 100% duty boundary graph runtime case

A fourth fixed graph fixture covers the exact 100% duty boundary using the
original `PSD5.jar` Buck class under OpenJDK 21. The input is
Vin(min)=Vin(max)=Vo=12 V, Iout=5 A, fs=200 kHz, Vf=0.5 V, and selected
L=33 µH. The original class returns CCM, ton=5 µs, toff=0, and its 1 ns
CCM zero-current epsilon. The five private device voltage/current point
methods were invoked reflectively after two calculation passes; their seven
per-cycle samples, twenty plotted time coordinates, and label metrics are
stored in the fixture.

At this exact boundary the source FET AC-current label evaluates
`sqrt(4.999500074987503² - 5²)`, which is NaN because the RMS value is slightly
below the average due to the 1 ns CCM normalization. The original Graph label
comparison does not switch units for NaN. The regression now preserves and
asserts that behavior. Also, because the fixed 1 ns graph transition offsets
are larger than the zero OFF interval, the original time array is
non-monotonic around each cycle boundary; the fixture records the exact order
rather than sorting it. This is an original-JAR runtime observation, not a
physical waveform recommendation.

The diode's displayed minimum-current metric is intentionally not the global
minimum of its plotted trace: `singleValues()` assigns `idiode_min` from the
inductor's CCM valley current, while `diodeCalcCCMCurrent()` still plots zero
current during the MOSFET ON interval. Therefore the 100% duty boundary has a
5 A diode minimum side label even though its trace contains zero-valued ON
samples. The fixture stores the original label-method result separately from
the waveform samples.


## 2026-11-13: output above minimum input range warning

The extracted `Buck.java` `checkOutputVolt()` (around lines 509-517) does
not abort calculation when `dVout > dVin_min`. It decrements both the
`outputvoltage` and `minimumInputVoltage` error-state counters. The
`userCalculate()` order (lines 464-475) runs `actualValues()`,
`singleValues()`, `general()`, output updates and graph time generation
before `runChecks()` marks the fields. The JAR bytecode for
`checkOutputVolt()` and `userCalculate()` confirms the same ordering.

An actual OpenJDK 21 headless execution of the original `Buck` class from
`PSD5.jar` was performed after setting Vin(min)=9 V, Vin(max)=18 V,
Vout=12 V, Iout=5 A, fs=200 kHz, ripple=30%, Vf=0.5 V, operating Vin=18 V,
and selected L=33 µH, followed by two `calculate()` calls. Java highlighted
both the output-voltage and minimum-input text fields while retaining the
calculated CCM result: duty=0.6756756756756758, ton=3.3783783783783788 µs,
toff=1.6216216216216216 µs, Pout=60 W, Pin=60.810810810810814 W,
MOSFET RMS=4.112147191587798 A, diode RMS=2.8489791456126947 A,
input-capacitor RMS=2.344908588716427 A, and output-capacitor RMS=
0.17731887874374277 A.

Flutter previously returned an empty result immediately for
`Vout > Vin(min)`, even when the selected operating input voltage was
sufficient. The engine now preserves the calculation and reports a
source-derived warning; the screen highlights both corresponding fields and
keeps the valid operating-point results visible in English and Arabic. Fixed
expected values in the regression test are from the actual Java runtime
probe above, not from BuckEngine. When the selected operating input itself
cannot support the requested output (duty above 100%), Flutter continues to
reject that operating point rather than displaying the NaN/negative-time
results that the original Swing sheet can expose while flagging its fields.


## 2026-11-13: negative calculated Lmin is not the zero-Lmin boundary

The extracted `Buck.java` `calcMinInductance()` (source lines 848-855)
computes

`Lmin = (1/fs) * (Vin(max)-Vo) * ((Vo+Vf)/(Vin(max)+Vf)) * (1/(Iout*ripple))`.

This is exactly zero when `Vin(max) == Vo`, but it is negative when
`Vin(max) < Vo`. The source's `checkDutyCycle()` flags duty above 1, and
`checktontoff()` flags negative OFF time and the selected-inductance field.
The same branches are present in `PSD5.jar` bytecode. Source and JAR inputs
were rechecked for this audit (SHA-256: `PSD5_java.zip`
`1aa7e32095315684f44746404a4ed06eed9c61b04ee1e82d47c27577e8adbacf`;
`PSD5.jar`
`a034c9fe92467342b2d24e2ceb1f734d8ab3227d6acda29ce59570a20a9a925f`).

An actual OpenJDK 21 headless execution of the original `Buck` class from
`PSD5.jar` used Vin(min)=9 V, Vin(max)=18 V, Vo=19 V, Iout=5 A,
fs=200 kHz, ripple=30%, Vf=0.5 V, operating Vin=18 V, and selected
L=33 µH, then called `calculate()` twice. Java returned:

- `Lmin = -3.5135135135135134 µH`
- `duty = 1.0540540540540542`
- `ton = 5.2702702702702705 µs`
- `toff = -0.27027027027027013 µs`
- `CCM = 1`

The original Swing UI highlighted Vin(min), Vout, selected inductance,
duty-cycle output, and OFF-time output. This was confirmed by reading the
actual component backgrounds after the runtime calculation.

Flutter previously treated every `Lmin <= 0` as the exact zero-Lmin
100%-duty boundary and returned the zero-Lmin message before checking the
selected operating-point duty. For a negative Lmin, that message was false:
the source equations imply `Vin(op) <= Vin(max) < Vo`, hence duty exceeds
100%. The engine now checks selected-point duty before the automatic-Lmin
special case, so negative Lmin reaches the over-duty guard. Exact zero Lmin
at exactly 100% duty still receives the dedicated automatic-inductance
message. The early over-duty path also carries the source's negative-OFF-time
warning so Flutter highlights the selected-inductance control and OFF-time
result as the Java UI does. The regression covers both negative Lmin and
zero Lmin with an under-voltage selected operating point. Flutter intentionally
does not display the original Java negative-OFF-time/invalid waveform numbers;
the duty error is a safety guard, not a literal TI error message.


## 2026-11-13: non-finite automatic minimum inductance

The original `getUserValues()` parses ripple as a percentage and divides it
by 100. `calcMinInductance()` then multiplies that fraction by rated output
current and takes its reciprocal in the Lmin expression. With an extremely
small but still positive ripple input, the intermediate remains nonzero while
its reciprocal overflows to positive infinity. This is distinct from the
exact zero Lmin at `Vin(max) == Vo`.

An actual OpenJDK 21 headless execution of the original `Buck` class from
`PSD5.jar` used Vin(min)=18 V, Vin(max)=36 V, Vo=12 V, Iout=5 A,
fs=200 kHz, ripple input=1e-320 percent, Vf=0.5 V, operating Vin=18 V,
and selected L=33 µH, followed by two `calculate()` calls. Java returned
`dcurrent_ripple=9.9E-323`, `iripple_buck_preset=4.94E-322`,
`Lmin=Infinity`, while still calculating a valid selected-inductor
operating point: duty=0.6756756756756758, ton=3.3783783783783788 µs,
toff=1.6216216216216216 µs, Pout=60 W, and Pin=60.810810810810814 W.
The source and `javap -p -c` bytecode both confirm this operation order.

Flutter's automatic mode previously grouped non-finite Lmin with exact zero
and returned the zero-boundary message. It now reports a separate localized
non-finite automatic-inductance error rather than mislabeling the condition.
A finite custom 33 µH selection still calculates the same source operating
point; its reported Lmin remains positive infinity and the source ripple-limit
warning is preserved. The non-finite error is a Flutter safety message, not
a literal TI error string.


## 2026-11-13: GraphPanel x-axis extrema

The original `GraphPanel.getMinimumX()` and `getMaximumX()` scan every point in the array passed to the panel. The original `Graph` constructor and `setPoints()` first copy only the first `length - 1` samples, so Buck displays the first 20 of its 21 generated time samples. The Flutter painter previously used only `points.first` and `points.last` as the x-axis bounds.

An actual OpenJDK 21 runtime probe of the original `PSD5.jar` was run headlessly with Vin(min)=Vin(max)=10000 V, Vo=0.001 V, Iout=5 A, fs=10 MHz, Vf=0.5 V, ripple target=30%, and selected L=2200 µH. The original `Buck` class returned ton=5.009749512524374e-12 s, toff=9.999499025048747e-8 s, and t3=1 ns. Its 1 ns graph transition offset therefore creates a plotted sample at -0.0009949902504874757 µs, even though the first plotted sample is 0 µs. Instantiating the original `GraphPanel` with the first 20 runtime samples returned minX=-0.0009949902504874757 µs and maxX=0.30400000000000005 µs. The former Flutter first/last range started at 0 µs and clipped that negative transition.

The painter now obtains both x-axis bounds by scanning all retained points, matching the original GraphPanel algorithm. A regression test covers this sub-nanosecond ON-time case using the actual-JAR runtime extrema. No Buck calculation equation or generated waveform sample was changed.


## 2026-11-14: exact GraphPanel x-coordinate transform

A follow-up comparison of `GraphPanel.paintComponent()` found that matching
only `getMinimumX()` and `getMaximumX()` is insufficient. The original
Java computes `mappingX = X / abs(maxX - minX)`, then maps each point as
`65 + point.x * mappingX`. It does **not** subtract `minX` from each point
before mapping. Its tick text is computed as
`maxX * (point.x * mappingX / X)`. The Flutter painter now preserves this
same zero-origin transform while using the all-points range for the scale;
it does not shift the negative sample to the left plot boundary.

This was checked against an actual OpenJDK 21 execution of the original
`PSD5.jar` and its `GraphPanel` class. With the sub-nanosecond ON-time
fixture above and a 600 px panel (`X = width - 130 = 470`), Java returned
`mappingX=1541.0089182579572 px/µs`, a screen offset of
`-1.53328884958092 px` for the negative sample, and
`468.4667111504191 px` for the final retained sample. Its tick-label
numeric inputs at indexes 6 and 18 were
`0.09967376832987639` and `0.3010147803562267`, respectively.
The regression test asserts these Java runtime values independently of
BuckEngine. No waveform sample or calculation equation changed.


## 2026-11-13: non-finite minimum-inductance label formatting

The original `Buck.updateValues()` uses `new DecimalFormat("#0.00").format(lmin_buck * 1e6)`. The extracted source and `javap -p -c` bytecode confirm the formatter and conversion order. A direct OpenJDK 21 headless run of the original `Buck` class from `PSD5.jar` with Vin(min)=18 V, Vin(max)=36 V, Vo=12 V, Iout=5 A, fs=200 kHz, ripple input=1e-320 percent, Vf=0.5 V, and selected L=33 µH returned Lmin=+Infinity; the actual Swing label contained Unicode U+221E (∞). Flutter previously used `double.toStringAsFixed(2)`, which renders the word `Infinity` rather than the original symbol. The Buck screen now formats positive and negative infinite inductance labels with the TI infinity symbol while retaining the two-decimal format for finite values. A second original-JAR runtime probe at Vin(min)=Vin(max)=Vo=12 V with the same tiny ripple returned Lmin=NaN and the source label `NaN`; Flutter's normal NaN formatting remains unchanged. No calculation equation was changed.


## 2026-11-15: input-capacitor RMS and first-pass iin ordering

The original `Buck.userCalculate()` order is
`getUserModifiedValues()`, `checkForCCMDCCM()`, `onofftimes()`,
`actualValues()`, `singleValues()`, then `general()`. In
`actualValues()`, the input-capacitor ON-current endpoints are calculated
from the instance field `iin` (`-imin_ccm_buck + iin` and
`-imax_ccm_buck + iin`, or the DCM equivalents). Only later, in
`general()`, does the source update `iin = pin / vin_calculation`.
The original source and `javap -p -c` bytecode both confirm this order.
This makes the first calculation after an input edit use the previous
calculation's input current for the input-capacitor RMS integral, while
`ifet_avg_buck` and the other interval values already belong to the new
operating point.

A headless OpenJDK 21 harness instantiated the original `Buck` class from
`PSD5.jar`, changed the corresponding Swing text field through reflection,
and called the original `calculate()` method twice. The baseline was first
settled with two calls. The probes below therefore distinguish the actual
first-pass value from the next-pass settled value; they are runtime results
from the original class, not calculations from BuckEngine.

| Mode and edit | Previous iin used by first pass | New iin after general() | First-pass input-cap RMS | Second-pass input-cap RMS |
|---|---:|---:|---:|---:|
| CCM: Vo 12 V → 10 V, Vin 18 V, Iout 5 A, fs 200 kHz, L 33 µH, Vf 0.5 V | 3.3783783783783785 A | 2.8378378378378377 A | 2.2352655791705716 A | 2.4813342227348256 A |
| DCM: Vo 5 V → 4.5 V, Vin 16 V, Iout 2 A, fs 100 kHz, L 3 µH, Vf 0.7 V | 0.6826347305389221 A | 0.6227544910179641 A | 1.555763454932851 A | 1.5750845623591112 A |

The source's interaction methods explain why the transient does not persist
as the final desktop result: `WorkingSheet.setInputVoltage()` and
`setLoadCurrent()` each call `calculate()` twice; Buck text-field
key-release handlers call their focus-lost validation method (which calls
`calculate()`), and the actual focus-loss handler also calls
`calculate()`. Thus the final calculation after the edit uses the updated
`iin`. This audit executed the original `Buck.calculate()` method twice;
it did not synthesize a full Swing event queue or claim a pixel-level UI
runtime comparison.

Flutter's `BuckEngine.calculate()` is stateless and derives the current
`inputAverageCurrent` before the capacitor RMS integral. Its result matches
the original Java second-pass settled values in both CCM and DCM. It does
not reproduce the transient first-pass stale value while a key is being
edited. No equation was changed and no stale state was introduced into the
engine; the immediate stable result is retained as a deliberate live-UI
difference. Two independent regression tests now pin the settled CCM and DCM
values from the actual original-JAR runtime.

## 2026-11-16: exact cumulative time-scale addition order

A bytecode review of the original `Buck.fillTimeScaleArrays()` found that
later cycle coordinates are evaluated as repeated left-associative additions
of `t1`, `t2`, and `t3`. The bytecode contains a `dadd` for each term;
it does not multiply a previously calculated cycle duration by two or three.
The Flutter graph builder had used `2 * cycleDuration` and
`3 * cycleDuration` for the later cycles. Those expressions are
mathematically equivalent but differ from Java by a few binary64 ULPs.

The original private `fillTimeScaleArrays()` method was invoked reflectively
from `PSD5.jar` under OpenJDK 21. To isolate the method from Swing window
construction, a Buck instance was allocated without invoking its constructor,
then its time arrays and timing fields were initialized. For the CCM runtime
point `t1=3.3783783783783788e-6 s`,
`t2=1.6216216216216216e-6 s`, and `t3=1e-9 s`, Java returned
`time_scale[12]=10.001000000000001 µs`,
`time_scale[16]=15.001000000000003 µs`, and
`time_scale[18]=15.002000000000002 µs`. The former Flutter multiplication
expressions produced `10.000999999999999 µs`,
`15.000999999999999 µs`, and `15.001999999999999 µs` respectively.

Flutter now builds the second and third cycle starts by repeating the same
`+t1+t2+t3` sequence as the Java source and bytecode. The graph-oracle test
now compares every retained time coordinate exactly against the fixed
original-JAR fixture instead of using a tolerance large enough to hide these
differences. This is a waveform time-coordinate parity fix only; no Buck
electrical calculation or device sample value changed.

## 2026-11-16: original TI defaults versus Flutter startup defaults

The original `Buck.initComponents()` source and the matching JAR bytecode
were checked for the text-field defaults. The original PSD5 Buck sheet starts
with Vin(min)=7 V, Vin(max)=30 V, Vout=3.3 V, Iout=2 A, switching frequency
1600 kHz, inductor ripple=50%, selected inductance=2.2 µH, and diode drop=0.7 V.
`getUserValues()` converts the displayed frequency from kHz to Hz and ripple
from percent to a fraction; `getUserModifiedValues()` converts the selected
inductance from µH to henries.

The current Flutter screen starts with Vin(min)=18 V, Vin(max)=36 V,
Vout=12 V, Iout=5 A, switching frequency=200 kHz, ripple=30%, and diode drop
0.5 V. Its custom-inductance switch is initially off, so the engine uses
calculated Lmin as the operating inductance; the hidden custom field is
pre-filled with 33 µH. These are materially different startup calculation
conditions, not merely formatting differences.

No default was changed in this audit pass. Changing these values would alter
the initial operating point, selected-inductance behavior, CCM/DCM mode,
device stresses, and graph traces. Whether the Flutter app should reproduce
the original TI defaults (including the original 2.2 µH selected inductor) or
retain its current curated automatic-inductance preset is a functional
product decision. Exact startup-default parity remains open and must not be
silently treated as complete. This does not invalidate the fixed-point
Java-oracle regressions, which supply explicit inputs.


## 2026-11-18: extremely small positive selected-inductance runtime case

The extracted `Buck.java` and matching `PSD5.jar` bytecode were checked
before adding this regression. `getUserModifiedValues()` parses the selected
inductance in microhenries and divides by `1e6`. `checkInductance()` accepts
any value satisfying `dLout > 0 && dLout <= 0.0022`; it does not impose a
positive engineering minimum or compare the selected value with calculated
`Lmin`. The bytecode for `checkForCCMDCCM()`, `onofftimes()`, and
`actualValues()` confirms that the selected inductance is used directly in
the CCM/DCM test and DCM peak-current equation, with no clamp.

The original `Buck` class in `PSD5.jar` was executed under OpenJDK 21 with
`xvfb-run`. The Swing inductance field was set to `1e-90 µH`, which the
original parser converts to `1e-96 H`; the other inputs were
Vin(min)=18 V, Vin(max)=36 V, Vo=12 V, Iout=5 A, fs=200 kHz, ripple=30%,
Vf=0.5 V, with the default 0% input-voltage slider and 100% load slider.
After two actual `calculate()` calls, the original class returned:

| Java field/result | Original-JAR runtime value |
|---|---:|
| Selected inductance | `1e-96 H` |
| Calculated Lmin | `27.397260273972603 µH` |
| `iripple_buck` design estimate | `2.0270270270270274e91 A` |
| Mode | DCM |
| DCM peak / displayed current excursion | `1.4237369936287484e46 A` |
| ON time | `2.3728949893812472e-51 s` |
| OFF time | `1.1389895949029985e-51 s` |
| Zero-current time | `5e-6 s` |
| Inductor average / RMS | `4.999999999999999 A` / `2.1784834125516066e23 A` |
| MOSFET average / RMS | `3.3783783783783776 A` / `1.790702334425015e23 A` |
| Diode average / RMS | `1.621621621621621 A` / `1.2406349697825283e23 A` |
| Input-capacitor RMS | `1.790702334425015e23 A` |
| Output-capacitor RMS | `2.1784834125516066e23 A` |
| Output / diode loss / input power | `60 W` / `0.8108108108108105 W` / `60.81081081081081 W` |

The original Swing component backgrounds were also inspected after the
calculation: the ripple input was red because `checkCurrentRipple()` flags
the enormous actual excursion, while the selected-inductance field remained
white because the positive value is inside the source's numeric range. The
source continues calculating and displaying the device values. This is an
intentionally extreme numeric stress case, not a physically usable design.

A new isolated regression file,
`test/buck_tiny_inductor_runtime_test.dart`, pins these Java-runtime values
for the Flutter engine and asserts that the ripple-limit violation remains a
warning while the selected-inductance input itself is accepted. The file was
added to the CI Dart-format gate. No Buck equation or validation limit was
changed.

The same Java run invoked the original private
`inductorGetLabelsValuesCurrent()` method. For the peak-current label,
`DecimalFormat("#0.00####")` returned
`14237369936287484000000000000000000000000000000.00`. The exact-binary
BigInt formatter currently proposed on PR #13 would instead expand the
binary64 integer to
`14237369936287484250555471765466363743556337664.00`. That second string
is derived from the proposed formatter's exact-rational algorithm, not from
a Dart runtime execution. The discrepancy is a display-conversion mismatch,
not a Buck calculation mismatch; PR #13 remains unaccepted until its
formatter is corrected and tested against the original Java output for this
large-value case.


## 2026-11-18: smallest positive subnormal selected inductance

A second original-JAR runtime probe used a Swing inductance value of
5e-318 µH. getUserModifiedValues() divides this by 1e6, leaving the smallest
positive binary64 value, 4.9e-324 H. The original checkInductance() still
accepts it because it is strictly positive and below 0.0022 H.

Running the original Buck class under OpenJDK 21 produced:

| Java field/result | Original-JAR runtime value |
|---|---:|
| Selected inductance | 4.9e-324 H |
| Design ripple estimate | Infinity |
| CCM/DCM | DCM |
| ON / OFF / zero-current time | 0 / 0 / 5e-6 s |
| DCM peak current | NaN |
| Inductor average / RMS | NaN / NaN |
| MOSFET average / RMS | NaN / NaN |
| Diode average / RMS | NaN / NaN |
| Input/output capacitor RMS | NaN / NaN |
| Output power | 60 W |
| Diode loss / input power / input current | NaN / NaN / NaN |

This is the source's unguarded IEEE-754 underflow path: DCM timing underflows
to zero, then the peak-current expression evaluates Infinity * 0 and returns
NaN. The source continues to display these values and flags the requested
ripple input red; it does not reject the positive subnormal inductance. This
is a numeric stress case, not a physically usable design.

The new runtime regression pins the finite/Infinity/NaN classifications and
the source warning without substituting a mathematically idealized result.


## 2026-11-18: invalid ripple-target field highlighting

The original Buck.java checkCurrentRipple() flags the ripple input when the
requested fraction is not in (0, 1], and showErrors() paints the input red.
This is separate from the actual-ripple-over-target condition. Direct runs
of the original Buck class under OpenJDK 21 with ripple targets 0% and 101%
both left the ripple field red, while the selected 33 µH inductor field
remained white.

Flutter already returned the matching validation errors, but BuckScreen
did not use those errors to highlight the ripple input. The screen now maps
both source conditions to the same warning fill: actual ripple above target,
or a ripple-fraction validation error. A widget regression covers 0% and
101% without changing any calculation or validation rule.


## 2026-11-18: rendering the smallest-positive-inductor NaN waveforms

The new narrow-screen widget regression entered a selected inductance of
5e-318 µH, which the original Buck parser converts to the smallest positive
binary64 value. The engine correctly preserves the original Java underflow
results, including NaN current metrics. The first UI test exposed a separate
Flutter rendering defect: the Buck trace painter passed a NaN y-coordinate
to Canvas.drawLine, which throws `Offset argument contained a NaN value`.

The original GraphPanel.getMinimumY() and getMaximumY() initialize their
bounds from the first sample and update them only through strict comparisons.
For a first NaN sample, both bounds remain NaN. A direct OpenJDK 21 runtime
probe instantiated the original GraphPanel from PSD5.jar with all-NaN
current samples and painted it into a BufferedImage; painting completed.
The Java renderer casts non-finite double coordinates to integer zero
rather than rejecting them.

The Buck trace painter now uses the same strict-comparison extrema order and
a finite zero-coordinate fallback so Flutter Canvas never receives NaN
Offsets. The additional synchronized Flutter chart is not a PSD5 source
graph; when its required current values are non-finite, the screen replaces
it with a localized Arabic/English explanation instead of passing NaN into
its painter. The calculation result map is unchanged: Infinity and NaN
remain visible in numeric result labels, and no Buck equation or validation
limit was altered.

The narrow Arabic screen regression scrolls through the result, five-device
waveform section and synchronized-waveform fallback, then asserts that no
rendering exception occurs. This is a display-safety adaptation, not a claim
that the original Java graph uses the same fallback drawing.


## 2026-11-20: actual-ripple result highlight follows the separate PSD5 error state

The extracted `Buck.java` source and the matching `PSD5.jar` bytecode were
rechecked before this screen change. `checkCurrentRipple()` maintains two
separate error states:

- `currentripple` is set when the requested ripple fraction is outside
  `(0, 1]`.
- `currentRippleInput` is set when
  `!(iripple * 0.99 < dIout * dcurrent_ripple)`, meaning the actual
  inductor-current excursion exceeds the requested target under the
  source's 0.99 comparison.

In `showErrors()`, `jLabelCurrentRipplePercent` is highlighted only when
`currentRippleInput` is set. The ripple input field is highlighted when
either `currentripple` or `currentRippleInput` is set. The distinction is
present in the JAR bytecode as well as the extracted source.

A direct OpenJDK 21 runtime probe instantiated the original `Buck` class,
set Vin(min/max)=18/36 V, Vo=12 V, Iout=5 A, fs=200 kHz, Vf=0.5 V,
selected L=10 µH, Vin slider=0%, and load slider=100%, then called
`calculate()` twice. The actual-ripple label displayed `40.54` in all
three cases below:

| Requested ripple | Actual-ripple label | Ripple input field |
|---:|---|---|
| 30% | red | red |
| 101% | normal/white | red |
| 0% | red | red |

The Flutter screen previously highlighted the ripple input for both
conditions but never applied the actual-over-target state to the displayed
actual-ripple percentage. It now keeps the two flags separate and applies
the result warning style only to the actual-over-target condition. A widget
regression pins the Java-runtime `40.54 %` value and checks both the result
style and input warning.

This is a display-only correction; no Buck calculation or validation rule
was changed. A separate parity gap remains: Flutter currently rejects
ripple fractions outside `(0, 1]` before producing numeric results, while
PSD5 calculates first and marks the relevant fields in `runChecks()`.
That engine-validation behavior remains open for a separately scoped audit;
this patch does not claim to resolve it.


## 2026-11-20: invalid ripple targets retain PSD5 calculated results

The original `Buck.userCalculate()` calls `getUserModifiedValues()`,
`checkForCCMDCCM()`, `onofftimes()`, `actualValues()`,
`singleValues()`, `general()`, `updateImportantOutput()`, and only then
`runChecks()`, `showErrors()`, and `repaintGraphs()`. The extracted
`Buck.java` source and the `PSD5.jar` bytecode both confirm this order.
In `checkCurrentRipple()`, the source records two independent states:
the requested fraction is invalid unless it is in `(0, 1]`, while the
actual-ripple label is flagged only when
`!(iripple * 0.99 < dIout * dcurrent_ripple)`. `showErrors()` always
highlights the ripple input for either state, but highlights the displayed
actual-ripple percentage only for the second state.

A direct OpenJDK 21 runtime probe instantiated the original `Buck` class
from `PSD5.jar` under Xvfb. Inputs were Vin(min/max)=18/36 V, Vo=12 V,
Iout=5 A, fs=200 kHz, Vf=0.5 V, selected L=10 µH, Vin slider=0%, and load
slider=100%. After two original `calculate()` calls, Java returned the
following for requested ripple targets 0% and 101%:

| Original-JAR result | 0% target | 101% target |
|---|---:|---:|
| Actual ripple label | 40.54% (red) | 40.54% (normal) |
| Ripple input field | red | red |
| Calculated Lmin | Infinity | 8.137800081378001 µH |
| Mode | CCM | CCM |
| Actual current excursion | 2.0270270270270263 A | 2.0270270270270263 A |
| Actual ripple percentage | 40.540540540540526% | 40.540540540540526% |
| Inductor RMS | 5.033620540612438 A | 5.033620540612438 A |
| MOSFET RMS | 4.13761059678065 A | 4.13761059678065 A |
| Diode RMS | 2.866620710223788 A | 2.866620710223788 A |
| Input capacitor RMS | 2.389280899087459 A | 2.389280899087459 A |
| Output capacitor RMS | 0.5851522998543502 A | 0.5851522998543502 A |
| Output / diode loss / input power | 60 / 0.8108108108108105 / 60.81081081081081 W | same |

Flutter previously treated both ripple cases as blocking errors, returned an
empty value map, and hid the results and graphs. The engine now keeps the
0% and above-100% ripple errors separate from unrelated blocking errors;
with a positive selected custom inductor it returns the Java-runtime numeric
results together with the validation error. The screen displays those errors
alongside the available results and waveform sections. The actual-ripple
percentage is highlighted only for 0%, matching the source's separate
`currentRippleInput` state.

The automatic-inductance mode remains a Flutter-specific behavior: at 0%
target its calculated Lmin is Infinity, so its existing finite-L guard still
reports that no finite automatic inductance is available. The parity fixture
uses a positive custom 10 µH inductor, as the original TI sheet does. At the
time of this initial 0%/101% fixture, negative and non-finite ripple text
inputs still followed the blocking validation path; the following section
records the later original-JAR runtime extension for those values with a
positive custom inductor. No Buck equation, device stress equation, or
waveform sample was changed.


## 2026-11-20: negative and non-finite ripple targets with a positive custom inductor

The original Buck.getUserValues() parses the ripple text with Double.parseDouble() and divides it by 100. calcMinInductance() stores the corresponding result in lmin_buck, but userCalculate() continues through checkForCCMDCCM(), onofftimes(), actualValues(), singleValues(), and general() before runChecks() calls checkCurrentRipple(). The source and matching JAR bytecode therefore do not make a negative or non-finite ripple target a calculation abort when a positive custom inductance is selected.

This was verified by directly executing the original Buck class from PSD5.jar under OpenJDK 21/Xvfb. Inputs remained Vin(min/max)=18/36 V, Vo=12 V, Iout=5 A, fs=200 kHz, Vf=0.5 V, selected L=10 µH, Vin slider=0%, and load slider=100%; only the ripple text changed. After two calculate() calls, Java returned:

| Ripple text | Calculated Lmin | Mode | Actual ripple | Actual ripple label | Ripple input |
|---|---:|---|---:|---|---|
| -10 | -82.19178082191781 µH | CCM | 40.540540540540526% | red | red |
| NaN | NaN | CCM | 40.540540540540526% | red | red |
| Infinity | 0 µH | CCM | 40.540540540540526% | normal | red |
| -Infinity | -0 µH | CCM | 40.540540540540526% | red | red |

All four cases retained the same Java runtime operating values: 2.0270270270270263 A actual current excursion, 5.033620540612438 A inductor RMS, 4.13761059678065 A MOSFET RMS, 2.866620710223788 A diode RMS, 2.389280899087459 A input-capacitor RMS, 0.5851522998543502 A output-capacitor RMS, 60 W output power, and 60.810810810810814 W input power.

Flutter now keeps the invalid ripple message non-blocking only when a valid positive custom inductance is selected, so the same source-calculated values remain visible. The automatic-inductance path retains its existing blocking guard for negative/non-finite design inductance. Regression fixtures pin the fixed Java runtime values and the separate input/result warning states. No Buck equation, RMS integral, or waveform sample was changed.

## 2026-11-20: finite out-of-range diode drop and selected-inductor checks occur after calculation

The original `Buck.userCalculate()` completes `checkForCCMDCCM()`,
`onofftimes()`, `actualValues()`, `singleValues()`, and `general()`
before `runChecks()` calls `checkForwardVoltageDrop()` and
`checkInductance()`. The extracted `Buck.java` source and the matching
`PSD5.jar` bytecode were both inspected before this validation-parity
change. The bytecode confirms that these two checks only decrement error
state; neither returns from the calculation path.

Direct OpenJDK 21/Xvfb execution of the original `Buck` class was used to
pin three finite out-of-range cases. Each probe set Vin(min/max)=18/36 V,
Vout=12 V, Iout=5 A, fs=200 kHz, ripple=30%, Vin slider=0%, and load slider
=100%, then called `calculate()` twice:

| Original-JAR input | Result evidence |
|---|---|
| Vf=5.1 V, L=10 µH | CCM; design ripple 2.220779220779221 A; inductor RMS 5.040427281575531 A; MOSFET RMS 4.336700387478913 A; diode RMS 2.568839607700555 A; input/output capacitor RMS 2.2605524875712657 / 0.6410837404638052 A; input power 66.62337662337663 W |
| Vf=-0.5 V, L=10 µH | CCM; design ripple 1.9714285714285715 A; inductor RMS 5.031780379573691 A; MOSFET RMS 4.078979974489573 A; diode RMS 2.9463089036921777 A; input/output capacitor RMS 2.417502433682974 / 0.5691024082012026 A; input power 59.142857142857146 W |
| Vf=0.5 V, L=2200.1 µH | CCM; selected L is used despite the range error; actual excursion 0.00921334042555877 A; inductor RMS 4.999500782297074 A; MOSFET RMS 4.109564328209903 A; diode RMS 2.8471896853728844 A; input/output capacitor RMS 2.3403761945140253 / 0.0026596622874160082 A; input power 60.810810810810814 W |

In all three cases the original Swing field was red while the numeric
calculation remained available. The engine now reports finite diode-drop
range violations and positive selected inductances above 2200 µH as
post-calculation errors, retaining the source-derived values. The screen
also highlights the diode-drop and selected-inductance fields and the
calculated Lmin result (PSD5 decrements both chooseinduc and calcinduc)
while keeping results and device waveforms visible.

This is deliberately limited. Non-finite diode drops, zero/negative
selected inductance, non-positive or over-limit input bounds, and over-duty behavior still have
separate blocking or adaptation paths; this patch does not claim complete
validation parity. No Buck equation, RMS integral, CCM/DCM decision, or
waveform sample was changed.


## 2026-11-21: negative ripple combined with an over-limit positive custom inductor

The original `Buck.userCalculate()` runs `checkForCCMDCCM()`,
`onofftimes()`, `actualValues()`, `singleValues()`, and `general()`
before `runChecks()`. The original `checkCurrentRipple()` and
`checkInductance()` methods only decrement their respective error states;
neither aborts the completed numeric calculation. The matching
`PSD5.jar` bytecode was inspected for this run and confirms the same
call order and post-calculation checks.

A direct OpenJDK 21/Xvfb probe instantiated the original `Buck` class,
set Vin(min/max)=18/36 V, Vout=12 V, Iout=5 A, fs=200 kHz, Vf=0.5 V,
ripple=-10%, selected L=2200.1 µH, input slider=0%, and load slider=100%,
then called `calculate()` twice. The original class marked both the
ripple input and selected-inductance input red while retaining:

| Original-JAR result | Value |
|---|---:|
| Calculated Lmin | -82.19178082191781 µH |
| Mode | CCM |
| Design ripple | 0.009213340425558053 A |
| Actual current excursion | 0.00921334042555877 A |
| Actual ripple percentage | 0.18426680851117538% |
| ON / OFF / idle time | 3.3783783783783788 / 1.6216216216216216 µs / 1 ns |
| Inductor RMS | 4.999500782297074 A |
| MOSFET RMS | 4.109564328209903 A |
| Diode RMS | 2.8471896853728844 A |
| Input / output capacitor RMS | 2.3403761945140253 / 0.0026596622874160082 A |
| Output / diode loss / input power | 60 / 0.8108108108108109 / 60.810810810810814 W |

The post-calculation range-error change already retained values for a
positive selected inductor above 2200 µH, but its negative/NaN-ripple
exception still required the selected inductor to be at or below 2200 µH.
That condition incorrectly hid the results when both errors occurred
together. The exception now requires only a finite positive custom
inductance; the separate 2200 µH range error remains visible. This does
not alter any Buck equation, CCM/DCM classification, RMS integral, or
waveform sample.

A regression test pins the combined case to the original-JAR runtime
values and independently checks the CCM timing and stress equations from
`Buck.java`. A screen test verifies both fields remain highlighted while
the calculated results stay visible.


## 2026-11-22: reversed input-voltage bounds retain PSD5 operating results

Buck.userCalculate() calculates the operating point before calling
runChecks(). checkForCCMDCCM() interpolates the operating input voltage
from the two endpoints, while checkMinMaxVolt() later flags both endpoint
fields when the minimum exceeds the maximum. The original bytecode confirms
that this validation does not abort the completed calculation.

A direct OpenJDK 21/Xvfb probe executed the original Buck class twice for
Vin(min/max)=36/18 V, Vout=12 V, Iout=5 A, fs=200 kHz, Vf=0.5 V,
ripple=30%, and selected L=10 µH. At the 0% input-slider endpoint, Java
uses Vin=36 V; at 100%, it uses Vin=18 V. Both endpoints retain finite CCM
results and mark both input-voltage fields red.

The Flutter engine now reports the reversed range as a post-calculation
error and accepts an operating Vin between the two endpoints, regardless
of their order. The screen highlights both endpoint fields, while preserving
the calculated results. This does not change the Buck equations or waveform
timing; it restores the original range-check order and slider interpolation.

Regression tests pin both endpoint cases to the original-JAR runtime values
and independently verify the CCM timing, ripple, RMS currents, and power.
A widget test confirms both range fields are highlighted and the numeric
results remain visible.

## 2026-11-22: zero/negative/non-finite selected inductance and non-finite diode drop

Re-inspected the extracted PSD5_java/.../sheets/Buck.java and the
corresponding Buck bytecode in PSD5.jar before changing validation
behavior. The source and bytecode agree on this order:

1. userCalculate() parses the selected inductance, classifies CCM/DCM,
   calculates ON/OFF/zero times, evaluates actualValues(), copies
   singleValues(), computes general(), and updates the labels.
2. Only afterward does runChecks() call checkCurrentRipple(),
   checkInductance(), and checkForwardVoltageDrop().
3. checkInductance() decrements both chooseinduc and calcinduc when
   !(dLout > 0.0) || !(dLout <= 0.0022). It does not abort or return.
4. checkForwardVoltageDrop() tests only dVforward > 5.0 ||
   dVforward < 0.0. Consequently positive/negative infinity are flagged,
   but NaN passes both comparisons. getUserModifiedValues() and
   getUserValues() use Double.parseDouble(), so Java accepts the literal
   strings NaN and Infinity.

These paths were verified by executing the original Buck class from
PSD5.jar under OpenJDK 21 in headless mode. The harness set the original
Swing text fields and called calculate() twice. These are actual original-JAR
runtime observations, not values calculated by the Flutter engine.

For Vin(min/max)=18/36 V, Vout=12 V, Iout=5 A, fs=200 kHz, Vf=0.5 V,
ripple=30%, and operating Vin=18 V:

| Selected L text | Java CCM/DCM | ON / OFF / zero time | Inductor RMS | MOSFET RMS | Diode RMS | Input / output capacitor RMS | Input power |
|---|---|---|---:|---:|---:|---:|---:|
| 0 µH | DCM | 0 / 0 / 5 µs | NaN | NaN | NaN | NaN / NaN | NaN |
| -10 µH | CCM | 3.378378378 / 1.621621622 / 0.001 µs | 5.033620540612438 A | 4.13761059678065 A | 2.866620710223788 A | 2.389280899087459 / 0.5851522998543502 A | 60.810810810810814 W |
| Infinity µH | CCM | 3.378378378 / 1.621621622 / 0.001 µs | 4.999500074987503 A | 4.109563746805016 A | 2.8471892825637637 A | 2.340375173600748 / 0 A | 60.810810810810814 W |
| NaN µH | DCM | NaN / NaN / NaN | NaN | NaN | NaN | NaN / NaN | NaN |

The zero-inductance case still reports 60 W output power and a finite
27.397260273972603 µH calculated Lmin, while its peak/current/RMS and input
power values become NaN through the source's Infinity * 0 arithmetic.
For -10 µH, the original CCM classifier accepts the negative design ripple;
the displayed minimum current (6.013513513513513 A) is greater than the
displayed peak current (3.986486486486487 A), and the actual ripple is
-2.0270270270270263 A. This odd result is the original program's behavior,
not a physically meaningful operating point. Positive infinity is also
flagged by the source but produces a zero-ripple CCM result.

For the same operating point with a positive custom 10 µH inductor, setting
Vf to NaN, +Infinity, or -Infinity makes the original Java DCM times and
device/capacitor RMS values NaN while retaining 60 W output power and NaN
input power. The NaN diode field is not highlighted by the original
checkForwardVoltageDrop() comparison; +Infinity and -Infinity are
highlighted. In all three cases the actual-ripple check flags the ripple
input because its comparison receives NaN.

The Flutter engine now mirrors those post-calculation checks: selected
inductance values outside (0, 2200] µH and infinite diode drops are
reported alongside retained values; NaN diode drop follows the source's
comparison behavior; and non-finite DCM times are retained rather than
being discarded by a Flutter-only finite-time guard. A widget regression
checks that the zero-inductance error and source-calculated NaN labels remain
visible without a Flutter canvas exception.

This is an exact-behavior compatibility test, not a recommendation to use
zero, negative, NaN, or infinite component values in a real converter. It
does not close the separate validation gaps for non-positive/over-limit
core input values or the Flutter over-duty safety guard. No Buck equation,
CCM/DCM comparison, RMS integral, or waveform sample formula was changed.



## 2026-11-22: core range and over-duty checks are post-calculation in PSD5

Re-inspected the extracted `Buck.java` and `PSD5.jar` bytecode before
changing the Flutter validation path. In `userCalculate()`, the source
runs `checkForCCMDCCM()`, `onofftimes()`, `actualValues()`,
`singleValues()`, `general()`, output/time labels, and graph updates
before `runChecks()`. The bytecode confirms the same call order.

The source checks are literal comparisons: minimum and maximum input
voltage, output voltage/current, switching frequency, selected inductance,
diode drop, and duty/timing conditions update error states after the numeric
results have already been calculated. They do not return early from
`userCalculate()`. Flutter now keeps these core range errors alongside
the computed result map. The automatic-inductance mode remains an explicit
Flutter-only guard where PSD5 has no matching automatic/custom switch.

Direct execution of the original `Buck` class from `PSD5.jar` under
OpenJDK 21/Xvfb, after setting the original Swing text fields and calling
`calculate()` twice, produced these fixed runtime observations:

| Original-JAR input | Original-JAR result |
|---|---|
| Vin(min/max)=0/36 V, Vo=12 V, Iout=5 A, fs=200 kHz, Vf=0.5 V, ripple=30%, L=10 µH, Vin slider=0% | CCM; ON/OFF=125/-120 µs; actual ripple=-150 A; inductor RMS=43.584631190189086 A; output power=60 W; input power=-7.105427357601002e-15 W |
| Vin=18 V, Vo=20 V, Iout=5 A, fs=200 kHz, Vf=0.5 V, ripple=30%, L=10 µH | CCM; duty=110.8108108108108%; ON/OFF=5.540540540540541/-0.5405405405405403 µs; diode RMS=NaN; output/input power=100/99.72972972972973 W |
| Vin=18 V, Vo=12 V, Iout=5 A, fs=0, Vf=0.5 V, ripple=30%, L=10 µH | DCM; ON=Infinity; OFF/idle=NaN; output power=60 W; input power=NaN |
| Vin=18 V, Vo=12 V, Iout=0 A, fs=200 kHz, Vf=0.5 V, ripple=30%, L=10 µH | DCM; ON/OFF=0; idle=5 µs; inductor RMS=0 A; output/input power=0 W |
| Vin(min/max)=18/10001 V, Vo=12 V, Iout=5 A, fs=200 kHz, Vf=0.5 V, ripple=30%, L=10 µH, Vin=18 V | Numeric operating point remains the ordinary 18 V case; calculated Lmin=41.614591144661635 µH, despite the max-input range error |
| Vin=18 V, Vo=12 V, Iout=1001 A, fs=200 kHz, Vf=0.5 V, ripple=30%, L=10 µH | Output power=12012 W; input power=12174.324324324325 W, despite the output-current range error |
| Vin=18 V, Vo=12 V, Iout=5 A, fs=10.001 MHz, Vf=0.5 V, ripple=30%, L=10 µH | ON/OFF=67.56081148641892/32.42918951348109 ns; inductor RMS=4.975197113495087 A, despite the switching-frequency range error |

These are direct original-JAR runtime values, not values generated by the
Flutter engine. Regression tests pin the representative CCM, over-duty,
zero-frequency, zero-current, and upper-bound cases. No electrical equation,
RMS integral, or waveform sample formula was changed. For custom inductance,
the Flutter over-duty early return was removed so the source's negative
OFF-time and device results remain observable; the synchronized idealized
chart is withheld for invalid timing while the five source-derived device
graphs remain visible.


### Source-matched input field highlighting

The Buck screen now derives the two Vin field warning states from the same
predicates as the original checks:

- `checkMinMaxVolt()`: `!(Vin_min > 0 && Vin_min <= 10000 && Vin_min <= Vin_max)`
  marks both minimum and maximum fields.
- `checkMaxVoltage()`: `!(Vin_max > 0 && Vin_max <= 10000)`
  marks the maximum field independently.

Consequently, a bad minimum or reversed/NaN range marks both fields, while a
valid minimum paired only with an over-limit maximum marks the maximum field.
The output, current, frequency, and duty fields are highlighted from their
corresponding post-calculation errors. The synchronized idealized chart is
withheld when timing is negative or outside one cycle; the five PSD5-derived
device plots remain rendered.

## 2026-11-25: non-finite GraphPanel y bounds

Re-inspected the original `GraphPanel.java` source and the matching
`GraphPanel.paintComponent()` bytecode in `PSD5.jar`. The original computes
`mappingY = Y / abs(maxY - minY)`, chooses the zero-axis baseline from the
clamped extrema, and narrows each plotted y coordinate with JVM `d2i`.
That narrowing maps NaN to integer zero and saturates infinities to the
signed 32-bit limits.

A direct OpenJDK 21 runtime probe instantiated the original `GraphPanel`
from `PSD5.jar` with y samples `[1, 2, +Infinity, 3]`, painted it into a
`BufferedImage`, and inspected the rendered red trace. The finite samples
remained at the zero baseline (the bottom of the plot); the positive-infinity
sample was mapped to y=0 because its multiplication by the zero mapping
factor produced NaN and the Java cast returned zero.

The Flutter painter previously returned y=0 for every sample whenever either
bound or the range span was non-finite. That flattened the entire trace to the
top for a positive-infinity maximum, unlike the original Java renderer. It
now uses a narrow fallback that reproduces the source baseline selection and
JVM double-to-int conversion only when the mapping is non-finite or overflows.
The normal finite-range Flutter path is unchanged.

A regression test covers positive infinity, negative infinity, NaN, finite
range-subtraction overflow, and confirms ordinary finite ranges still use the
normal painter path. No Buck calculation, RMS equation, waveform sample
value, or time coordinate changed. This is a renderer parity correction
verified against an actual `PSD5.jar` GraphPanel runtime, not a Flutter
runtime comparison.


## 2026-11-26: non-finite and degenerate GraphPanel x ranges

Re-read the original `GraphPanel.java` and its `paintComponent()` bytecode
from `PSD5.jar`. The source selects `mappingX = 100.0` when
`maxX == minX` (including the all-zero case); otherwise it divides the
plot width by `abs(maxX - minX)`. It does not abort painting when the x
range is zero, NaN, or infinite. Each plotted coordinate is
`(int)(65.0 + point.x * mappingX)`, which uses JVM `d2i` conversion.

A direct OpenJDK 21 runtime probe instantiated the original GraphPanel from
`PSD5.jar`, painted it at 200x150, and inspected the red trace:
- Equal x samples `[1, 1, 1, 1]` rendered a vertical trace at x=164..165;
  this confirms the source's special mapping factor of 100.
- A first NaN sample `[NaN, 0, 1, 2]` pinned the scanned extrema and
  narrowed all plotted x coordinates to zero.
- A later NaN sample was ignored during extrema scanning, but its own
  coordinate still narrowed to zero.
- Positive or negative infinity in the range left finite samples at x=65
  and mapped the infinite sample to x=0 because `Infinity * 0` is NaN.
- Finite extrema `[-1e308, 0, 1e308]` overflowed their subtraction; the
  zero mapping factor kept finite samples at x=65.
- A subnormal span overflowed the mapping factor and placed the trace beyond
  the image after JVM signed-32-bit saturation.

The Flutter painter previously returned before drawing whenever the x span
was non-finite or non-positive. That blanked traces for cases where the
original Java GraphPanel still paints them. The fix preserves the normal
finite-range Flutter mapping, applies the source's 100.0 equal-bound rule,
and uses JVM `d2i` fallback coordinates for non-finite/overflow mappings.
Exceptional axis labels now use Java's `NaN` and infinity-symbol spellings.
No Buck calculation, RMS equation, waveform sample, or time coordinate was
changed. The runtime evidence is from the original `PSD5.jar` GraphPanel,
not from a Flutter runtime comparison.

## 2026-11-27: inductor AC-current label exceptional-value parity

Re-inspected the original `Buck.java` label methods and the matching
`Buck.class` bytecode in `PSD5.jar`. The five device methods do not use
one common AC-current rule:

- Input capacitor, MOSFET, diode, and output capacitor always evaluate
  `sqrt(rms * rms - average * average)`.
- The inductor initializes its AC-current value to `0.0` and evaluates the
  square root only when `iind_rms >= iind_avg_buck`.

That exact comparison matters for IEEE-754 exceptional values. If either
inductor operand is NaN, Java's `>=` comparison is false and the displayed
inductor AC current remains `0.00`. The other four device methods evaluate
the square root directly and produce NaN when either operand is NaN or when
RMS is below average.

This behavior was checked at three distinct evidence levels:

1. **Source inspection:** the conditional initialization and comparison are
   present only in `Buck.inductorGetLabelsValuesCurrent()`; the other four
   methods contain an unconditional square root.
2. **Bytecode inspection:** `javap -p -c` shows `dcmpl`, the conditional
   branch around `Math.sqrt`, and the initial `dconst_0` for the inductor
   method. The other four bytecode methods call `Math.sqrt` unconditionally.
3. **Original Java runtime:** under OpenJDK 21, a reflective probe invoked all
   five private label methods from the original `PSD5.jar`. With
   `RMS=NaN, average=2`, `RMS=2, average=NaN`, and `RMS=1, average=2`,
   the inductor returned `0.00` while the other four returned `NaN`.
   With `RMS=3, average=2`, all five returned `2.236068`.

Flutter previously used `rms < average` as its inductor-only guard. That
matches the finite below-average case but does not match Java for NaN,
because `NaN < average` is false and the square root is still evaluated.
The correction changes the guard to the logical negation of the original
`rms >= average` condition. The new regression test injects NaN RMS, NaN
average, below-average, and finite above-average values for all five devices.
Only the inductor path clamps the first three cases to zero; the other four
retain Java's NaN behavior.

This is a graph-label parity correction only. It does not change any Buck
calculation, RMS/average value, stress equation, or waveform sample. The
runtime evidence above is from the original Java methods in `PSD5.jar`, not
from executing Flutter.

## 2026-11-29: original TI startup point versus the Flutter preset

The original `Buck` constructor was executed from `PSD5.jar` under OpenJDK 21.
Its startup fields were read after construction:

| Input | Original PSD5 startup value |
|---|---:|
| Vin minimum | 7 V |
| Vin maximum | 30 V |
| Vout | 3.3 V |
| Iout | 2 A |
| Switching frequency | 1600 kHz |
| Inductor ripple target | 50% |
| Diode forward drop | 0.7 V |
| Selected inductance | 2.2 µH |

The current Flutter `BuckInputs.defaults()` preset remains different: 18–36 V,
12 V, 5 A, 200 kHz, 30%, and 0.5 V. The screen starts in automatic-inductance
mode; its inactive custom-inductance text controller contains 33 µH, but that
value is not passed as a selected inductance while automatic mode is active.

These are two distinct startup operating points, not interchangeable test
fixtures. The original-JAR startup oracle uses the explicit PSD5 values; it
does not assert that the Flutter screen must start at that point. The curated
Flutter preset is intentionally retained pending an explicit product decision.
Changing it would alter initial power, Lmin, CCM/DCM classification, component
stresses, and waveforms. No calculation or default was changed in this audit.
