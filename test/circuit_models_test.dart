import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:sbn/change.dart';

import 'utils/opamp_741.dart';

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

    test('deleting a component keeps its wires', () {
      final document = _rcCircuit().remove({'R1'});
      // Its wires stay, so that another part can go there
      expect(document.wires, hasLength(4));
      expect(document.looseEnds, hasLength(2));
      expect(document.nodes.map((node) => node.name), ['GND', 'N1', 'N2']);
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
        if (!type.isStraight) continue;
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
      expect(
        copy.wires.map((wire) => wire.points),
        document.wires.map((wire) => wire.points),
      );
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
      expectRefused((json) => json['version'] = 3);
      expectRefused((json) => json['components'][0]['type'] = 'Q');
      expectRefused((json) => json['components'][0]['id'] = 'R1');
      expectRefused((json) => json['components'][0]['unit'] = 'A');
      expectRefused((json) => json['wires'][0] = [1, 2, 3]);
      expectRefused((json) => json['scale'] = 0);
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

  test('reads circuits from when wires only had two terminals', () {
    Map<String, dynamic> component(String id, String type, int x, int y) => {
      'id': id,
      'type': type,
      'x': x,
      'y': y,
      'quarterTurns': 0,
      'value': type == 'GND' ? null : 1,
      'unit': switch (type) {
        'R' => 'kΩ',
        'VDC' => 'V',
        _ => '',
      },
    };
    final document = CircuitDocument.fromJson({
      'version': 1,
      'components': [
        component('V1', 'VDC', 5, 10),
        component('R1', 'R', 15, 5),
        component('GND1', 'GND', 10, 20),
      ],
      'wires': [
        {
          'a': ['V1', 0],
          'b': ['R1', 0],
        },
        {
          'a': ['R1', 1],
          'b': ['GND1', 0],
        },
        {
          'a': ['V1', 1],
          'b': ['GND1', 0],
        },
      ],
    });
    expect(document.toSpiceNetlist(), contains('V1 N1 0 DC 1\nR1 N1 0 1k\n'));
    expect(document.toJson()['version'], 2);
  });

  group('wires', () {
    /// R1 from (0, 0) to (4, 0), and R2 from (10, 6) to (14, 6)
    final resistors = CircuitDocument()
        .add(.resistor, (x: 2, y: 0))
        .add(.resistor, (x: 12, y: 6));
    bool isConnected(CircuitDocument document) =>
        document.nodeNames[_terminal('R1', 1)] ==
        document.nodeNames[_terminal('R2', 0)];

    test('can be diagonal', () {
      final document = resistors.addWire([(x: 4, y: 0), (x: 10, y: 6)]);
      expect(isConnected(document), isTrue);
      expect(document.wires.single.contains((x: 7, y: 3)), isTrue);
      expect(document.wires.single.contains((x: 7, y: 4)), isFalse);
    });

    test('only connect where one ends', () {
      final crossing = resistors
          .addWire([(x: 4, y: 0), (x: 9, y: 0)])
          .addWire([(x: 6, y: -3), (x: 6, y: 9), (x: 10, y: 6)]);
      expect(isConnected(crossing), isFalse);
      expect(crossing.junctions, isEmpty);

      final joined = resistors
          .addWire([(x: 4, y: 0), (x: 9, y: 0)])
          .addWire([(x: 6, y: 0), (x: 6, y: 6), (x: 10, y: 6)]);
      expect(isConnected(joined), isTrue);
      expect(joined.junctions, {(x: 6, y: 0)});
      expect(joined.looseEnds, {(x: 9, y: 0)});
    });

    test('go on from a loose end', () {
      final document = resistors
          .addWire([(x: 4, y: 0), (x: 7, y: 0)])
          .addWire([(x: 7, y: 6), (x: 7, y: 0)])
          .addWire([(x: 7, y: 6), (x: 10, y: 6)]);
      expect(document.wires, hasLength(1));
      expect(isConnected(document), isTrue);
    });

    test('go around components', () {
      final document = CircuitDocument()
          .add(.resistor, (x: 0, y: 0))
          .add(.opAmp, (x: 8, y: 0))
          .add(.resistor, (x: 16, y: 0))
          .connect(_terminal('R1', 1), _terminal('R2', 0));
      final wire = document.wires.single;
      expect(wire.first, (x: 2, y: 0));
      expect(wire.last, (x: 14, y: 0));
      for (final point in document.componentById('U1')!.bodyPoints)
        expect(wire.contains(point), isFalse);
      expect(document.nodes, hasLength(6));
    });

    test('go straight if they can', () {
      final document = CircuitDocument()
          .add(.resistor, (x: 0, y: 0))
          .add(.resistor, (x: 10, y: 0))
          .connect(_terminal('R1', 1), _terminal('R2', 0));
      expect(document.wires.single.points, [(x: 2, y: 0), (x: 8, y: 0)]);
    });

    test('follow what moves', () {
      for (final points in const [
        [(x: 4, y: 0), (x: 10, y: 6)],
        [(x: 4, y: 0), (x: 7, y: 0), (x: 7, y: 6), (x: 10, y: 6)],
        [(x: 4, y: 0), (x: 4, y: 6), (x: 10, y: 6)],
      ]) {
        final document = resistors.addWire(points);
        for (final offset in const [
          (x: 3, y: 0),
          (x: 0, y: -4),
          (x: 5, y: 9),
          (x: -6, y: -6),
        ]) {
          expect(isConnected(document.move({'R2'}, offset)), isTrue);
          expect(isConnected(document.move({'R1'}, offset)), isTrue);
          expect(
            isConnected(
              document.move({'R1', document.wires.single.id}, offset),
            ),
            isTrue,
          );
          final all = document.move(document.ids, offset);
          expect(all.wires.single.points, [
            for (final point in points) addGridPoints(point, offset),
          ]);
        }
        final rotated = document.update(
          document.componentById('R2')!.rotated(),
        );
        expect(isConnected(rotated), isTrue);
      }
    });

    test('stay square and keep their branches when a part moves', () {
      final document = resistors
          .add(.capacitor, (x: 9, y: -5))
          .addWire([(x: 4, y: 0), (x: 7, y: 0), (x: 7, y: 6), (x: 10, y: 6)])
          .addWire([(x: 7, y: 3), (x: 7, y: -5)]);
      final before = document.nodeNames[_terminal('C1', 0)];
      expect(before, document.nodeNames[_terminal('R1', 1)]);
      final moved = document.move({'R2'}, (x: 4, y: -6));
      expect(isConnected(moved), isTrue);
      expect(
        moved.nodeNames[_terminal('C1', 0)],
        moved.nodeNames[_terminal('R1', 1)],
      );
      for (final wire in moved.wires)
        for (var i = 1; i < wire.points.length; ++i) {
          final a = wire.points[i - 1], b = wire.points[i];
          expect(a.x == b.x || a.y == b.y, isTrue);
        }
    });

    test('can be reshaped without disconnecting them', () {
      final document = resistors.addWire([
        (x: 4, y: 0),
        (x: 7, y: 0),
        (x: 7, y: 6),
        (x: 10, y: 6),
      ]);
      final id = document.wires.single.id;
      final middle = document.moveLine(id, 1, (x: 2, y: 5));
      expect(middle.wires.single.points, [
        (x: 4, y: 0),
        (x: 9, y: 0),
        (x: 9, y: 6),
        (x: 10, y: 6),
      ]);
      final end = document.moveLine(id, 0, (x: 0, y: -3));
      expect(end.wires.single.points.first, (x: 4, y: 0));
      expect(isConnected(end), isTrue);
      final corner = document.moveCorner(id, 1, (x: 6, y: -2));
      expect(corner.wires.single.points[1], (x: 6, y: -2));
      expect(isConnected(corner), isTrue);
    });
  });

  group('parts', () {
    test('can be drawn at any angle', () {
      final document = CircuitDocument().addBetween(
        .resistor,
        (x: 1, y: 2),
        (x: 8, y: 6),
      );
      expect(document.components.single.terminalPoints, [
        (x: 1, y: 2),
        (x: 8, y: 6),
      ]);
      final copy = CircuitDocument.fromJson(
        jsonDecode(jsonEncode(document)) as Map<String, dynamic>,
      );
      expect(copy.terminalPoints, document.terminalPoints);
    });

    test('tilt by 45 degrees', () {
      var part = CircuitDocument()
          .add(.resistor, (x: 5, y: 5))
          .components
          .single;
      final before = part.terminalPoints;
      part = part.tilted();
      expect(part.terminalPoints, [(x: 3, y: 3), (x: 7, y: 7)]);
      part = part.tilted();
      expect(part.terminalPoints, [(x: 5, y: 3), (x: 5, y: 7)]);
      for (var i = 0; i < 3; ++i) part = part.rotated();
      expect(part.terminalPoints, before);
    });

    test('can be mirrored', () {
      final part = CircuitDocument()
          .add(.npn, (x: 5, y: 5))
          .components
          .single
          .copyWith(isMirrored: true);
      expect(part.terminalPoints, [
        (x: 4, y: 3),
        (x: 7, y: 5),
        (x: 4, y: 7),
      ]);
    });

    test('can be renamed, but not to a name that is taken', () {
      final document = _rcCircuit();
      expect(document.rename('R1', 'c1'), isNull);
      expect(document.rename('R1', ''), isNull);
      expect(document.rename('R1', '#w0'), isNull);
      final renamed = document.rename('R1', 'R13A')!;
      expect(renamed.toSpiceNetlist(), contains('R13A N1 N2 1k'));
    });

    test('can be duplicated with their wires', () {
      final document = _rcCircuit();
      final (copy, ids) = document.duplicate(document.ids, (x: 0, y: 40));
      expect(ids, hasLength(document.ids.length));
      expect(copy.ids, hasLength(document.ids.length * 2));
      expect(copy.nodes, hasLength(5));
    });

    test('supplies have one voltage', () {
      var document = CircuitDocument()
          .add(.positiveSupply, (x: 5, y: 5))
          .add(.positiveSupply, (x: 15, y: 5));
      expect(document.nodes.single.name, 'VCC');
      document = document.update(document.components.last.copyWith(value: 9));
      expect(document.components.map((part) => part.value), [9, 9]);
      expect(document.toSpiceNetlist(), contains('VCC VCC 0 DC 9'));
    });
  });

  test('labels name nodes and connect them', () {
    var document = _place([.resistor, .resistor])
        .addLabel((x: 2, y: 0))
        .addLabel((x: 8, y: 0));
    expect(document.labels.map((label) => label.text), ['1', '2']);
    expect(document.nodeNames[_terminal('R1', 1)], '1');
    document = document.setLabel(document.labels.last.id, '1');
    expect(document.nodes, hasLength(3));
    document = document.setLabel(document.labels.last.id, '0');
    expect(document.nodeNames[_terminal('R2', 0)], 'GND');
  });

  test('a whole 741 op-amp has the right nodes', () {
    final document = build741();
    expect(document.openTerminals, isEmpty);
    expect(document.looseEnds, isEmpty);
    final lines = document.toSpiceNetlist().split('\n');
    // Collector, base, emitter
    for (final line in const [
      'Q1 4 1 12 QNPN',
      'Q2 4 2 13 QNPN',
      'Q3 7 3 12 QPNP',
      'Q4 8 3 13 QPNP',
      'Q5 7 9 10 QNPN',
      'Q6 8 9 11 QNPN',
      'Q7 VCC 7 9 QNPN',
      'Q8 4 4 VCC QPNP',
      'Q9 3 4 VCC QPNP',
      'Q10 3 5 24 QNPN',
      'Q11 5 5 VEE QNPN',
      'Q12 6 6 VCC QPNP',
      'Q13B 16 6 VCC QPNP 0.75',
      'Q13A 17 6 VCC QPNP 0.25',
      'Q14 VCC 17 23 QNPN 3',
      'Q15 17 23 Vo QNPN',
      'Q16 VCC 8 14 QNPN',
      'Q17 16 14 15 QNPN',
      'Q18 17 18 19 QNPN',
      'Q19 17 17 18 QNPN',
      'Q20 VEE 19 21 QPNP 3',
      'Q21 20 21 Vo QPNP',
      'Q22 8 20 VEE QNPN',
      'Q23 VEE 16 19 QPNP',
      'Q24 20 20 VEE QNPN',
      'R1 10 VEE 1k',
      'R3 9 VEE 50k',
      'R5 6 5 39k',
      'R6 23 Vo 27',
      'R7 Vo 21 27',
      'R10 18 19 40k',
      'R11 20 VEE 50k',
      'Cc 8 16 30p',
      'VCC VCC 0 DC 15',
      'VEE VEE 0 DC -15',
    ])
      expect(lines, contains(line));
  });
}
