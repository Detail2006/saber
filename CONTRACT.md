# Studio UI + Circuit Mode contract

Base branch: `studio-circuit` (cut from `night-1`, which holds the lecture,
transcription, flashcard, explanation and practice features).

## 1. Ownership

**Agent 1, branch `ui-overhaul`** may edit:
- `lib/components/theming/`, `lib/components/toolbar/`, `lib/pages/home/`
- the global `ThemeData` / `material_ui` setup
- `lib/pages/editor/editor.dart`, only for toolbar docking, the Circuit Mode
  toggle and the overlay slot
- existing files in `test/`, only where the restyle changes what they expect.
  Do not delete or weaken assertions about behaviour.

It must not create or edit anything in `lib/components/circuit_mode/`, and must
not change canvas, handwriting, PDF, recording or transcription logic.

**Agent 2, branch `circuit-mode`** may create or edit:
- `lib/components/circuit_mode/`
- new test files named `test/circuit_*_test.dart`

It must not edit anything else.

**Orchestrator only:** `CONTRACT.md`, `.github/workflows/`, and the wiring at
merge time (import swap, and `lib/data/file_manager/file_manager.dart` for the
`.circuit` sidecar suffix).

No new pub dependencies. No new translation keys (codegen can't run here), so
new labels are plain English strings.

## 2. Integration signature

```dart
class CircuitModeOverlay extends StatefulWidget {
  const CircuitModeOverlay({
    super.key,
    required bool isActive,
    required ValueChanged<Map<String, dynamic>> onNetlistChanged,
    String? notePath, // includes the note's extension, e.g. /a/Lecture.sbn2
  });
}
```

Behaviour both sides rely on:
- The editor keeps the overlay **mounted all the time**, filling the canvas area
  (not the toolbar or side panels), and keys it by note path.
- `isActive: false` means it paints nothing, takes no pointer, keyboard or
  semantics input, and keeps its state.
- `isActive: true` means it covers the canvas and takes all pointer input there,
  so nothing is inked underneath.
- With a `notePath`, the overlay saves its document to `<notePath>.circuit` and
  reloads it next time. With `null`, it only keeps it in memory.
- The overlay's own controls (parts dock, popover) live inside its bounds. The
  editor's toolbar must not be drawn over the bottom of the overlay; if it
  floats there, the editor reserves that space.

## 3. Netlist JSON

```json
{
  "nodes": ["GND", "N1", "N2"],
  "components": [
    {"id": "R1", "type": "R", "value": 4.7, "unit": "kΩ", "from": "N1", "to": "GND"}
  ]
}
```

- `type`: `R`, `C`, `L`, `VDC`, `VAC`, `OPAMP`, `PROBE`.
- `GND` symbols are not components. They name their net `"GND"`, which is listed
  first. Other nets are `N1`, `N2`, ... with no gaps.
- `from` / `to`: two-terminal parts use terminal 1 / terminal 2. For sources,
  `from` is the positive terminal.
- `VAC` also has `"frequency"` (number) and `"frequencyUnit"` (`Hz`, `kHz`, `MHz`).
- `OPAMP`: `from` = non-inverting input, `to` = output, plus
  `"inverting": "N3"`. `value` is `null` and `unit` is `""`.
- `PROBE`: `from` = probed node, `to` = `"GND"`, `value` `null`, `unit` `""`.
- Units: `Ω kΩ MΩ`, `pF nF μF`, `μH mH H`, `mV V`, `μA mA A`. Sources are
  voltage sources, so current units apply to none of them.
