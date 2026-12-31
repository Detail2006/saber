import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';
import 'package:saber/components/circuit_mode/circuit_router.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:sbn/change.dart';

CircuitTerminal _terminal(String component, int index) =>
    (component: component, index: index);

/// Adds the types at far away places, so that they only touch through wires.
CircuitDocument _place(List<CircuitComponentType> types) {
  var document = CircuitDocument();
  for (final (i, type) in types.indexed)
    document = document.add(type, (x: i * 10, y: 0));
  return document;
}

/// V1 (5 V) - R1 - C1 - ground
CircuitDocument _rcCircuit() =>
    _place([.dcSource, .resistor, .capacitor, .ground])
        .connect(_terminal('V1', 0), _terminal('R1', 0))
        .connect(_terminal('R1', 1), _terminal('C1', 0))
        .connect(_terminal('C1', 1), _terminal('GND1', 0))
        .connect(_terminal('V1', 1), _terminal('GND1', 0));

/// Every grid point of a route, including the ones between its corners.
List<GridPoint> _pointsOf(List<GridPoint> route) {
  final points = [route.first];
  for (final corner in route.skip(1)) {
    while (points.last != corner) {
      final last = points.last;
      points.add((
        x: last.x + (corner.x - last.x).sign,
        y: last.y + (corner.y - last.y).sign,
      ));
    }
  }
  return points;
}

void main() {
  group('nodes', () {
    test('joins wires in a row and puts ground first', () {
      final document = _rcCircuit();
      expect(document.nodes.map((node) => node.name), ['GND', 'N1', 'N2']);
      final names = document.nodeNames;
      expect(names[_terminal('V1', 0)], 'N1');
      expect(names[_terminal('R1', 0)], 'N1');
      expect(names[_terminal('R1', 1)], 'N2');
      expect(names[_terminal('C1', 0)], 'N2');
      expect(names[_terminal('C1', 1)], 'GND');
      expect(names[_terminal('V1', 1)], 'GND');
      expect(document.openTerminals, isEmpty);
    });

    test('all grounds are the same node', () {
      final document = _place([.ground, .resistor, .ground])
          .connect(_terminal('GND1', 0), _terminal('R1', 0))
          .connect(_terminal('GND2', 0), _terminal('R1', 1));
      expect(document.nodes.single.name, 'GND');
      expect(document.nodes.single.terminals, hasLength(4));
    });

    test('terminals at the same place are connected', () {
      final document = CircuitDocument().add(.resistor, (x: 0, y: 0)).add(
        .resistor,
        (x: 4, y: 0),
      );
      expect(document.nodes, hasLength(3));
      expect(
        document.nodeNames[_terminal('R1', 1)],
        document.nodeNames[_terminal('R2', 0)],
      );
      expect(document.openTerminals, {_terminal('R1', 0), _terminal('R2', 1)});
    });

    test('deleting a component deletes its wires', () {
      final document = _rcCircuit().remove('R1');
      expect(document.wires, hasLength(2));
      expect(document.nodes.map((node) => node.name), ['GND', 'N1', 'N2']);
      expect(document.openTerminals, {_terminal('V1', 0), _terminal('C1', 0)});
      expect(document.nextId(.resistor), 'R1');
    });
  });

  test('a wire is only added once', () {
    final document = _rcCircuit();
    expect(
      document.connect(_terminal('R1', 0), _terminal('V1', 0)),
      same(document),
    );
    expect(
      document.connect(_terminal('R1', 0), _terminal('R1', 0)),
      same(document),
    );
  });

  test('sources share their numbers', () {
    final document = _place([.dcSource, .acSource, .resistor, .opAmp, .probe]);
    expect(document.components.map((component) => component.id), [
      'V1',
      'V2',
      'R1',
      'U1',
      'P1',
    ]);
  });

  test('rotates terminals clockwise', () {
    final component = CircuitDocument()
        .add(.resistor, (x: 5, y: 5))
        .components
        .single
        .copyWith(quarterTurns: 1);
    expect(component.toGrid(component.type.terminals.first), (x: 5, y: 3));
    expect(component.copyWith(quarterTurns: 4).quarterTurns, 0);
  });

  group('netlist JSON', () {
    test('matches the contract', () {
      var document = _rcCircuit();
      document = document.update(
        document.componentById('R1')!.copyWith(value: 4.7, unit: 'kΩ'),
      );
      expect(document.toNetlistJson(), {
        'nodes': ['GND', 'N1', 'N2'],
        'components': [
          {
            'id': 'V1',
            'type': 'VDC',
            'value': 5.0,
            'unit': 'V',
            'from': 'N1',
            'to': 'GND',
          },
          {
            'id': 'R1',
            'type': 'R',
            'value': 4.7,
            'unit': 'kΩ',
            'from': 'N1',
            'to': 'N2',
          },
          {
            'id': 'C1',
            'type': 'C',
            'value': 1.0,
            'unit': 'μF',
            'from': 'N2',
            'to': 'GND',
          },
        ],
      });
    });

    test('has the extra fields of op-amps, AC sources and probes', () {
      // A follower
      final document = _place([.acSource, .opAmp, .probe])
          .connect(_terminal('V1', 0), _terminal('U1', 0))
          .connect(_terminal('U1', 1), _terminal('U1', 2))
          .connect(_terminal('U1', 1), _terminal('P1', 0));
      final [source, opAmp, probe] =
          document.toNetlistJson()['components'] as List;
      expect(source['frequency'], 1);
      expect(source['frequencyUnit'], 'kHz');
      expect(opAmp, {
        'id': 'U1',
        'type': 'OPAMP',
        'value': null,
        'unit': '',
        'from': source['from'],
        'to': probe['from'],
        'inverting': probe['from'],
      });
      expect(probe['to'], 'GND');
      expect(probe['value'], isNull);
      expect(probe['unit'], '');
    });

    test('is empty without components', () {
      expect(CircuitDocument().toNetlistJson(), {
        'nodes': <String>[],
        'components': <Object>[],
      });
    });
  });

  group('SPICE netlist', () {
    test('uses node 0 for ground', () {
      expect(
        _rcCircuit().toSpiceNetlist(),
        '* Circuit from my notes\n'
        'V1 N1 0 DC 5\n'
        'R1 N1 N2 1k\n'
        'C1 N2 0 1u\n'
        '.end\n',
      );
    });

    test('writes units that SPICE understands', () {
      String lineFor(CircuitComponentType type, double value, String unit) {
        final document = _place([type, .ground]);
        final component = document.components.first;
        return document
            .update(component.copyWith(value: value, unit: unit))
            .toSpiceNetlist()
            .split('\n')[1];
      }

      expect(lineFor(.resistor, 2.2, 'MΩ'), 'R1 N1 N2 2.2Meg');
      expect(lineFor(.resistor, 330, 'Ω'), 'R1 N1 N2 330');
      expect(lineFor(.capacitor, 10, 'pF'), 'C1 N1 N2 10p');
      expect(lineFor(.capacitor, 10, 'nF'), 'C1 N1 N2 10n');
      expect(lineFor(.inductor, 10, 'μH'), 'L1 N1 N2 10u');
      expect(lineFor(.inductor, 10, 'mH'), 'L1 N1 N2 10m');
      expect(lineFor(.inductor, 1, 'H'), 'L1 N1 N2 1');
      expect(lineFor(.dcSource, -5, 'mV'), 'V1 N1 N2 DC -5m');
    });

    test('every unit has a suffix', () {
      for (final type in CircuitComponentType.values) {
        for (final unit in type.units) {
          final document = _place([type]);
          final component = document.components.single;
          final spice = document
              .update(component.copyWith(unit: unit))
              .toSpiceNetlist();
          expect(spice, contains('${component.id} N1 N2'));
          expect(spice.codeUnits, everyElement(lessThan(128)));
        }
      }
    });

    test('writes AC sources for AC and transient analysis', () {
      var document = _place([.acSource, .ground]);
      document = document.update(
        document.components.first.copyWith(value: 2, frequencyUnit: 'MHz'),
      );
      expect(
        document.toSpiceNetlist(),
        contains('\nV1 N1 N2 DC 0 AC 2 SIN(0 2 1Meg)\n'),
      );
    });

    test('only comments on op-amps, probes and a missing ground', () {
      final lines = _place([.opAmp, .probe])
          .toSpiceNetlist()
          .trim()
          .split('\n');
      expect(lines.last, '.end');
      expect(lines.take(lines.length - 1), everyElement(startsWith('* ')));
      expect(lines.join(), contains('no ground'));
    });
  });

  test('numbers', () {
    expect(formatCircuitNumber(10), '10');
    expect(formatCircuitNumber(4.7), '4.7');
    expect(parseCircuitNumber('4,7'), 4.7);
    expect(parseCircuitNumber('0'), isNull);
    expect(parseCircuitNumber('-5'), isNull);
    expect(parseCircuitNumber('-5', isPositive: false), -5);
    expect(parseCircuitNumber('1e999'), isNull);
    expect(parseCircuitNumber(''), isNull);
  });

  group('saved document', () {
    test('survives a round trip', () {
      var document = _place(CircuitComponentType.values)
          .connect(_terminal('R1', 1), _terminal('U1', 2))
          .connect(_terminal('GND1', 0), _terminal('V2', 1));
      document = document.update(
        document
            .componentById('V2')!
            .copyWith(quarterTurns: 3, value: 0.5, frequency: 60),
      );
      final json = jsonEncode(document);
      final copy = CircuitDocument.fromJson(
        jsonDecode(json) as Map<String, dynamic>,
      );
      expect(jsonEncode(copy), json);
      expect(copy.wires, document.wires);
      expect(copy.toNetlistJson(), document.toNetlistJson());
      expect(copy.componentById('V2')!.quarterTurns, 3);
    });

    test('is refused if it makes no sense', () {
      Map<String, dynamic> json() =>
          jsonDecode(jsonEncode(_rcCircuit())) as Map<String, dynamic>;
      void expectRefused(void Function(Map<String, dynamic> json) change) {
        final changed = json();
        change(changed);
        expect(() => CircuitDocument.fromJson(changed), throwsA(anything));
      }

      expect(CircuitDocument.fromJson(json()).wires, hasLength(4));
      expectRefused((json) => json['version'] = 2);
      expectRefused((json) => (json['components'] as List).removeLast());
      expectRefused((json) => json['components'][0]['type'] = 'Q');
      expectRefused((json) => json['components'][0]['id'] = 'R1');
      expectRefused((json) => json['components'][0]['unit'] = 'A');
      expectRefused((json) => json['wires'][0]['a'] = ['R1', 2]);
    });
  });

  test('history merges the digits of a value', () {
    final history = EditorHistory();
    final first = CircuitDocument().add(.resistor, (x: 0, y: 0));
    CircuitDocument withValue(double value) =>
        first.update(first.components.single.copyWith(value: value));
    void record(CircuitDocument from, CircuitDocument to, String? mergeKey) =>
        history.recordCircuitChange(
          HistoricCircuitChange(
            pageIndex: 0,
            change: Change(previous: from, current: to),
            mergeKey: mergeKey,
          ),
        );

    final four = withValue(4), fortySeven = withValue(47);
    record(CircuitDocument(), first, null);
    record(first, four, 'value of R1');
    record(four, fortySeven, 'value of R1');
    final undone = history.undo() as HistoricCircuitChange;
    expect(undone.change.previous, same(first));
    expect(undone.change.current, same(fortySeven));
    history.undo();
    expect(history.canUndo, isFalse);
  });

  group('layout', () {
    void expectClean(CircuitDocument document) {
      final layout = CircuitLayout.route(document);
      final bodies = {
        for (final component in document.components)
          for (final point in component.type.body) component.toGrid(point),
      };
      // The steps that each wire takes, which can't be shared between nodes
      final steps = <String, String>{};
      expect(layout.routes.keys, document.wires);
      for (final MapEntry(key: wire, value: route) in layout.routes.entries) {
        expect(route.first, document.terminalPoints[wire.a]);
        expect(route.last, document.terminalPoints[wire.b]);
        final points = _pointsOf(route);
        final node = document.nodeNames[wire.a]!;
        for (final (i, point) in points.indexed) {
          expect(bodies, isNot(contains(point)));
          for (final MapEntry(key: terminal, value: place)
              in document.terminalPoints.entries)
            if (place == point) expect(document.nodeNames[terminal], node);
          if (i == 0) continue;
          final last = points[i - 1];
          expect((point.x - last.x).abs() + (point.y - last.y).abs(), 1);
          final step = ([point.toString(), last.toString()]..sort()).join();
          expect(steps.putIfAbsent(step, () => node), node);
        }
      }
    }

    test('goes straight if it can', () {
      final document = CircuitDocument()
          .add(.resistor, (x: 0, y: 0))
          .add(.resistor, (x: 10, y: 0))
          .connect(_terminal('R1', 1), _terminal('R2', 0));
      expect(CircuitLayout.route(document).routes.values.single, [
        (x: 2, y: 0),
        (x: 8, y: 0),
      ]);
    });

    test('goes around components and other wires', () {
      expectClean(_rcCircuit());
      expectClean(
        CircuitDocument()
            .add(.resistor, (x: 0, y: 0))
            .add(.opAmp, (x: 8, y: 0))
            .add(.resistor, (x: 16, y: 0))
            .add(.ground, (x: 8, y: 6))
            .connect(_terminal('R1', 1), _terminal('R2', 0))
            .connect(_terminal('U1', 1), _terminal('U1', 2))
            .connect(_terminal('R1', 0), _terminal('R2', 1))
            .connect(_terminal('U1', 0), _terminal('GND1', 0)),
      );
    });

    test('marks where three ends of a node meet', () {
      final document = _place([.resistor, .resistor, .resistor])
          .connect(_terminal('R1', 1), _terminal('R2', 0))
          .connect(_terminal('R1', 1), _terminal('R3', 0));
      expect(CircuitLayout.route(document).junctions, isNotEmpty);
      final single = document.disconnect(document.wires.last);
      expect(CircuitLayout.route(single).junctions, isEmpty);
    });

    test('keeps the paths it is told to', () {
      final document = _rcCircuit();
      final wire = document.wires.first;
      final route = [(x: 0, y: -2), (x: 0, y: -9), (x: 8, y: -9), (x: 8, y: 0)];
      final layout = CircuitLayout.route(document, keep: {wire: route});
      expect(layout.routes[wire], same(route));
    });
  });
}
