import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';
import 'package:saber/components/circuit_mode/circuit_painter.dart';

/// Adds a part, and a label with the node's name on each terminal.
/// Labels with the same name are connected.
CircuitDocument _part(
  CircuitDocument document,
  CircuitComponentType type,
  List<String> nodes, {
  double? value,
  String? unit,
  String note = '',
}) {
  final y = 5 + document.components.length * 8;
  document = document.add(type, (x: 10, y: y));
  final part = document.components.last.copyWith(
    value: value,
    unit: unit,
    note: note,
  );
  document = document.update(part);
  for (final (i, point) in part.terminalPoints.indexed) {
    document = document.addLabel(point);
    document = document.setLabel(document.labels.last.id, nodes[i]);
  }
  return document;
}

CircuitDocument _circuit(
  List<
    (
      CircuitComponentType type,
      List<String> nodes,
      double? value,
      String? unit,
    )
  >
  parts,
) => parts.fold(
  CircuitDocument(),
  (document, part) =>
      _part(document, part.$1, part.$2, value: part.$3, unit: part.$4),
);

String? _voltage(CircuitDocument document, String node) {
  expect(document.solved.problem, isNull);
  return document.solved.solution!.voltageOf(node);
}

void main() {
  test('a divider with two resistors in parallel', () {
    final circuit = _circuit([
      (.dcSource, ['in', '0'], 12, 'V'),
      (.resistor, ['in', 'A'], 2, 'kΩ'),
      (.resistor, ['A', '0'], 4, 'kΩ'),
      (.resistor, ['A', '0'], 4, 'kΩ'),
    ]);
    expect(_voltage(circuit, 'in'), '12 V');
    expect(_voltage(circuit, 'A'), '6 V');
    expect(_voltage(circuit, 'GND'), '0 V');
  });

  test('a current source goes the way of its arrow', () {
    final circuit = _circuit([
      (.dcSource, ['in', '0'], 10, 'V'),
      (.resistor, ['in', 'B'], 1, 'kΩ'),
      (.currentSource, ['0', 'B'], 2, 'mA'),
      (.resistor, ['B', '0'], 2, 'kΩ'),
    ]);
    expect(_voltage(circuit, 'B'), '8 V');
  });

  test('two supplies, and a big range of resistors', () {
    final circuit = _circuit([
      (.positiveSupply, ['VCC'], null, null),
      (.negativeSupply, ['VEE'], null, null),
      (.resistor, ['VCC', 'a'], 10, 'MΩ'),
      (.resistor, ['a', 'VEE'], 5, 'MΩ'),
      (.resistor, ['VCC', 'b'], 1, 'Ω'),
      (.resistor, ['b', 'VEE'], 2, 'Ω'),
    ]);
    expect(_voltage(circuit, 'a'), '-5 V');
    expect(_voltage(circuit, 'b'), '5 V');
  });

  test('capacitors are open and inductors are shorts at DC', () {
    final circuit = _circuit([
      (.dcSource, ['in', '0'], 5, 'V'),
      (.resistor, ['in', 'a'], 1, 'kΩ'),
      (.capacitor, ['a', 'b'], 1, 'μF'),
      (.inductor, ['b', '0'], 1, 'mH'),
      (.capacitor, ['b', 'floating'], 1, 'μF'),
    ]);
    expect(_voltage(circuit, 'a'), '5 V');
    expect(_voltage(circuit, 'b'), '0 V');
    expect(_voltage(circuit, 'floating'), '?');
  });

  test('a filter at its corner frequency', () {
    var circuit = _circuit([
      (.acSource, ['in', '0'], 1, 'V'),
      (.resistor, ['in', 'out'], 1, 'kΩ'),
      (.capacitor, ['out', '0'], 1, 'μF'),
    ]);
    circuit = circuit.update(
      circuit.components.first.copyWith(
        frequency: 159.1549431,
        frequencyUnit: 'Hz',
      ),
    );
    expect(_voltage(circuit, 'out'), '707.1 mV∠-45°');
    circuit = _part(circuit, .dcSource, ['dc', '0'], value: 3, unit: 'V');
    expect(_voltage(circuit, 'dc'), '3 V + 0 V');
  });

  test('an inductor at AC', () {
    var circuit = _circuit([
      (.acSource, ['in', '0'], 1, 'V'),
      (.resistor, ['in', 'out'], 1, 'kΩ'),
      (.inductor, ['out', '0'], 1, 'H'),
    ]);
    circuit = circuit.update(
      circuit.components.first.copyWith(
        frequency: 159.1549431,
        frequencyUnit: 'Hz',
      ),
    );
    expect(_voltage(circuit, 'out'), '707.1 mV∠45°');
  });

  group('op-amps', () {
    CircuitDocument amplifier(List<String> opAmp) => _circuit([
      (.dcSource, ['in', '0'], 200, 'mV'),
      (.resistor, ['in', 'x'], 1, 'kΩ'),
      (.resistor, ['x', 'out'], 10, 'kΩ'),
      (.opAmp, opAmp, null, null),
    ]);

    test('with negative feedback', () {
      final circuit = amplifier(['0', 'out', 'x']);
      expect(_voltage(circuit, 'out'), '-2 V');
      expect(_voltage(circuit, 'x'), '0 V');
    });

    test('with its inputs swapped', () {
      final circuit = amplifier(['x', 'out', '0']);
      expect(circuit.solved.problem, contains('U1 has no negative feedback'));
    });

    test('two in a row', () {
      var circuit = amplifier(['0', 'out', 'x']);
      circuit = _part(circuit, .opAmp, ['out', 'buffer', 'buffer']);
      expect(_voltage(circuit, 'buffer'), '-2 V');
    });

    test('an integrator only works at AC', () {
      final dc = _circuit([
        (.dcSource, ['in', '0'], 1, 'V'),
        (.resistor, ['in', 'x'], 1, 'kΩ'),
        (.capacitor, ['x', 'out'], 1, 'μF'),
        (.opAmp, ['0', 'out', 'x'], null, null),
      ]);
      expect(dc.solved.problem, contains('at DC'));
      final ac = _circuit([
        (.acSource, ['in', '0'], 1, 'V'),
        (.resistor, ['in', 'x'], 1, 'kΩ'),
        (.capacitor, ['x', 'out'], 1, 'μF'),
        (.opAmp, ['0', 'out', 'x'], null, null),
      ]);
      // 1 / (2π · 1 kHz · 1 ms)
      expect(_voltage(ac, 'out'), '159.2 mV∠90°');
    });
  });

  test('dependent sources', () {
    final parts = _circuit([
      (.dcSource, ['in', '0'], 1, 'V'),
      (.resistor, ['in', '0'], 2, 'kΩ'),
      (.resistor, ['out', '0'], 1, 'kΩ'),
      (.resistor, ['gm', '0'], 1, 'kΩ'),
      (.resistor, ['beta', '0'], 1, 'kΩ'),
    ]);
    var circuit = _part(parts, .dependentVoltage, ['out', '0'], note: '3*V(in)');
    // These pull current out of the node
    circuit = _part(
      circuit,
      .dependentCurrent,
      ['gm', '0'],
      note: '2m V(in, out)',
    );
    circuit = _part(
      circuit,
      .dependentCurrent,
      ['beta', '0'],
      note: '10*I(R1)',
    );
    expect(_voltage(circuit, 'out'), '3 V');
    expect(_voltage(circuit, 'gm'), '4 V');
    expect(_voltage(circuit, 'beta'), '-5 V');

    final unclear = _part(parts, .dependentVoltage, ['out', '0'], note: 'μ·x');
    expect(unclear.solved.problem, contains('Set the text of E1'));
  });

  test('says why it cannot solve a circuit', () {
    String? problemOf(CircuitDocument circuit) => circuit.solved.problem;
    expect(problemOf(CircuitDocument()), isNotNull);
    expect(
      problemOf(
        _circuit([
          (.dcSource, ['a', 'b'], 1, 'V'),
          (.resistor, ['a', 'b'], 1, 'kΩ'),
        ]),
      ),
      contains('ground'),
    );
    expect(
      problemOf(
        _circuit([
          (.dcSource, ['a', '0'], 1, 'V'),
          (.dcSource, ['a', '0'], 2, 'V'),
        ]),
      ),
      contains('disagree'),
    );
    expect(
      problemOf(
        _circuit([
          (.dcSource, ['a', '0'], 1, 'V'),
          (.npn, ['a', 'a', '0'], null, null),
        ]),
      ),
      contains('Q1'),
    );
  });

  test('a bridge that is not balanced', () {
    final circuit = _circuit([
      (.dcSource, ['in', '0'], 10, 'V'),
      (.resistor, ['in', 'a'], 1, 'kΩ'),
      (.resistor, ['in', 'b'], 2, 'kΩ'),
      (.resistor, ['a', '0'], 3, 'kΩ'),
      (.resistor, ['b', '0'], 4, 'kΩ'),
      (.resistor, ['a', 'b'], 5, 'kΩ'),
    ]);
    final a = circuit.solved.solution!.dc!['a']!.re;
    final b = circuit.solved.solution!.dc!['b']!.re;
    expect((a - 10) / 1 + a / 3 + (a - b) / 5, closeTo(0, 1e-9));
    expect((b - 10) / 2 + b / 4 + (b - a) / 5, closeTo(0, 1e-9));
  });

  test('voltages are saved and do not cover each other', () {
    final circuit = _circuit([
      (.dcSource, ['in', '0'], 10, 'V'),
      (.resistor, ['in', 'a'], 1, 'kΩ'),
      (.resistor, ['a', '0'], 1, 'kΩ'),
    ]).copyWith(showsVoltages: true);
    expect(CircuitDocument.fromJson(circuit.toJson()).showsVoltages, isTrue);
    final voltages = CircuitGeometry.voltagesOf(circuit);
    expect(voltages.map((voltage) => voltage.text), ['10 V', '5 V']);
    expect(voltages.first.rect.overlaps(voltages.last.rect), isFalse);
  });

  test('the netlist for an AI has what the symbols say', () {
    var circuit = _circuit([
      (.dcSource, ['in', '0'], 10, 'V'),
      (.resistor, ['in', 'out'], 1, 'kΩ'),
    ]);
    circuit = _part(circuit, .resistor, ['out', '0'], note: 'R_L');
    final netlist = circuit.toSpiceNetlist(isForAi: true);
    expect(netlist, contains('R2 out 0 1k'));
    expect(netlist, contains('* R2 is labelled "R_L" instead of its value'));
    expect(netlist, contains('* V(out) = 5 V'));
    expect(circuit.toSpiceNetlist(), isNot(contains('V(out)')));
  });
}
