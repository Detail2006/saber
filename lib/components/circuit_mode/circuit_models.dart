import 'dart:math';

import 'package:collection/collection.dart';
import 'package:saber/components/circuit_mode/circuit_router.dart';
import 'package:saber/components/circuit_mode/circuit_solver.dart';

/// A place on the grid, counted in grid squares.
typedef GridPoint = ({int x, int y});

/// One terminal of a component.
///
/// [index] counts from the component's `from` terminal,
/// see [CircuitComponentType.terminals].
typedef CircuitTerminal = ({String component, int index});

GridPoint addGridPoints(GridPoint a, GridPoint b) =>
    (x: a.x + b.x, y: a.y + b.y);

enum CircuitComponentType({
  /// The type in the netlist and in the saved file.
  required final String code,

  /// What the designators start with, e.g. the R in R1.
  required final String prefix,
  required final String label,

  /// The first terminal is `from`, the second is `to`, and the third is the
  /// inverting input. For transistors, they're the collector, the base and the
  /// emitter, or the drain, the gate and the source.
  ///
  /// These are for a component that isn't rotated.
  required final List<GridPoint> terminals,

  /// The grid points that wires should go around.
  required final List<GridPoint> body,
  final List<String> units = const [],
  final double? defaultValue,
  final String defaultUnit = '',

  /// Whether the value has to be above zero.
  final bool isPositive = true,

  /// Whether it's a straight part with two ends, which can be drawn between
  /// any two places.
  final bool isStraight = false,

  /// Whether the designator is written next to it.
  final bool showsId = true,
}) {
  resistor(
    code: 'R',
    prefix: 'R',
    label: 'Resistor',
    terminals: _horizontal,
    body: _horizontalBody,
    units: ['Ω', 'kΩ', 'MΩ'],
    defaultValue: 1,
    defaultUnit: 'kΩ',
    isStraight: true,
  ),
  capacitor(
    code: 'C',
    prefix: 'C',
    label: 'Capacitor',
    terminals: _horizontal,
    body: _horizontalBody,
    units: ['pF', 'nF', 'μF'],
    defaultValue: 1,
    defaultUnit: 'μF',
    isStraight: true,
  ),
  inductor(
    code: 'L',
    prefix: 'L',
    label: 'Inductor',
    terminals: _horizontal,
    body: _horizontalBody,
    units: ['μH', 'mH', 'H'],
    defaultValue: 1,
    defaultUnit: 'mH',
    isStraight: true,
  ),
  dcSource(
    code: 'VDC',
    prefix: 'V',
    label: 'DC source',
    terminals: _vertical,
    body: _sourceBody,
    units: ['mV', 'V'],
    defaultValue: 5,
    defaultUnit: 'V',
    isPositive: false,
    isStraight: true,
  ),
  acSource(
    code: 'VAC',
    prefix: 'V',
    label: 'AC source',
    terminals: _vertical,
    body: _sourceBody,
    units: ['mV', 'V'],
    defaultValue: 1,
    defaultUnit: 'V',
    isStraight: true,
  ),

  /// The arrow points from `from` to `to`.
  currentSource(
    code: 'IDC',
    prefix: 'I',
    label: 'Current source',
    terminals: _vertical,
    body: _sourceBody,
    units: ['μA', 'mA', 'A'],
    defaultValue: 1,
    defaultUnit: 'mA',
    isPositive: false,
    isStraight: true,
  ),
  dependentVoltage(
    code: 'VDEP',
    prefix: 'E',
    label: 'Dependent voltage source',
    terminals: _vertical,
    body: _sourceBody,
    isStraight: true,
  ),
  dependentCurrent(
    code: 'IDEP',
    prefix: 'G',
    label: 'Dependent current source',
    terminals: _vertical,
    body: _sourceBody,
    isStraight: true,
  ),
  diode(
    code: 'D',
    prefix: 'D',
    label: 'Diode',
    terminals: _horizontal,
    body: _horizontalBody,
    isStraight: true,
  ),
  zener(
    code: 'DZ',
    prefix: 'D',
    label: 'Zener diode',
    terminals: _horizontal,
    body: _horizontalBody,
    isStraight: true,
  ),
  led(
    code: 'LED',
    prefix: 'D',
    label: 'LED',
    terminals: _horizontal,
    body: _horizontalBody,
    isStraight: true,
  ),
  npn(
    code: 'NPN',
    prefix: 'Q',
    label: 'NPN transistor',
    terminals: _transistor,
    body: _transistorBody,
  ),
  pnp(
    code: 'PNP',
    prefix: 'Q',
    label: 'PNP transistor',
    terminals: _upsideDownTransistor,
    body: _transistorBody,
  ),
  nmos(
    code: 'NMOS',
    prefix: 'M',
    label: 'NMOS transistor',
    terminals: _transistor,
    body: _transistorBody,
  ),
  pmos(
    code: 'PMOS',
    prefix: 'M',
    label: 'PMOS transistor',
    terminals: _upsideDownTransistor,
    body: _transistorBody,
  ),
  opAmp(
    code: 'OPAMP',
    prefix: 'U',
    label: 'Op-amp',
    terminals: [(x: -3, y: 1), (x: 3, y: 0), (x: -3, y: -1)],
    body: [
      (x: -2, y: -2),
      (x: -2, y: -1),
      (x: -2, y: 0),
      (x: -2, y: 1),
      (x: -2, y: 2),
      (x: -1, y: -1),
      (x: -1, y: 0),
      (x: -1, y: 1),
      (x: 0, y: -1),
      (x: 0, y: 0),
      (x: 0, y: 1),
      (x: 1, y: 0),
      (x: 2, y: 0),
    ],
  ),
  ground(
    code: 'GND',
    prefix: 'GND',
    label: 'Ground',
    terminals: [(x: 0, y: -1)],
    body: [(x: 0, y: 0), (x: 0, y: 1)],
    showsId: false,
  ),

  /// All of these are the same node, like grounds.
  positiveSupply(
    code: 'VCC',
    prefix: 'VCC',
    label: 'Positive supply',
    terminals: [(x: 0, y: 1)],
    body: [(x: 0, y: 0)],
    units: ['mV', 'V'],
    defaultValue: 15,
    defaultUnit: 'V',
    isPositive: false,
    showsId: false,
  ),
  negativeSupply(
    code: 'VEE',
    prefix: 'VEE',
    label: 'Negative supply',
    terminals: [(x: 0, y: -1)],
    body: [(x: 0, y: 0)],
    units: ['mV', 'V'],
    defaultValue: -15,
    defaultUnit: 'V',
    isPositive: false,
    showsId: false,
  ),

  /// An input or an output. Its text names the node.
  port(
    code: 'PORT',
    prefix: 'T',
    label: 'Input or output',
    terminals: [(x: 1, y: 0)],
    body: [(x: 0, y: 0)],
    showsId: false,
  ),
  probe(
    code: 'PROBE',
    prefix: 'P',
    label: 'Probe',
    terminals: [(x: 0, y: 1)],
    body: [(x: 0, y: 0), (x: 0, y: -1)],
  );

  static const _horizontal = [(x: -2, y: 0), (x: 2, y: 0)];
  static const _horizontalBody = [(x: -1, y: 0), (x: 0, y: 0), (x: 1, y: 0)];
  static const _vertical = [(x: 0, y: -2), (x: 0, y: 2)];
  static const _sourceBody = [
    (x: 0, y: -1),
    (x: -1, y: 0),
    (x: 0, y: 0),
    (x: 1, y: 0),
    (x: 0, y: 1),
  ];
  static const _transistor = [(x: 1, y: -2), (x: -2, y: 0), (x: 1, y: 2)];
  static const _upsideDownTransistor = [
    (x: 1, y: 2),
    (x: -2, y: 0),
    (x: 1, y: -2),
  ];
  static const _transistorBody = [
    (x: -1, y: 0),
    (x: 0, y: -1),
    (x: 0, y: 0),
    (x: 0, y: 1),
    (x: 1, y: -1),
    (x: 1, y: 0),
    (x: 1, y: 1),
  ];

  static const frequencyUnits = ['Hz', 'kHz', 'MHz'];

  bool get isSupply => this == positiveSupply || this == negativeSupply;

  static CircuitComponentType fromCode(String code) => values.firstWhere(
    (type) => type.code == code,
    orElse: () => throw FormatException('Unknown component type', code),
  );
}

/// Writes a value without a needless `.0`.
String formatCircuitNumber(double value) =>
    value == value.roundToDouble() && value.abs() < 1e15
    ? value.toStringAsFixed(0)
    : value.toString();

/// Reads what was typed as a value, or returns null if it can't be used.
double? parseCircuitNumber(String text, {bool isPositive = true}) {
  final value = double.tryParse(text.trim().replaceAll(',', '.'));
  if (value == null || !value.isFinite) return null;
  if (isPositive && value <= 0) return null;
  return value;
}

/// Turns [point] clockwise around the origin by [quarterTurns].
GridPoint rotateGridPoint(GridPoint point, int quarterTurns) =>
    switch (quarterTurns % 4) {
      1 => (x: -point.y, y: point.x),
      2 => (x: -point.x, y: -point.y),
      3 => (x: point.y, y: -point.x),
      _ => point,
    };

/// Turns [point] clockwise around the origin by an eighth of a turn.
///
/// It stays on the grid, so its distance to the origin changes.
GridPoint tiltGridPoint(GridPoint point) {
  final size = max(point.x.abs(), point.y.abs());
  var (:x, :y) = point;
  for (var i = 0; i < size; ++i) {
    // Walk along the square around the origin
    if (y == -size && x < size) {
      ++x;
    } else if (x == size && y < size) {
      ++y;
    } else if (y == size && x > -size) {
      --x;
    } else {
      --y;
    }
  }
  return (x: x, y: y);
}

class const CircuitComponent({
  /// The designator, e.g. R1. This is unique in a circuit.
  required final String id,
  required final CircuitComponentType type,
  required final GridPoint position,

  /// How many times it's been turned clockwise by 90 degrees, from 0 to 3.
  /// This isn't used if it has [ends].
  final int quarterTurns = 0,

  /// Whether it's flipped from left to right, before it's turned.
  /// A straight part looks the same, so only its label changes sides.
  final bool isMirrored = false,

  /// Where the ends of a straight part are, relative to its [position].
  final (GridPoint, GridPoint)? ends,
  final double? value,
  final String unit = '',

  /// Only for AC sources.
  final double? frequency,
  final String? frequencyUnit,

  /// Written instead of the value, e.g. `gm·vπ` or `3X`.
  final String note = '',
  final bool isLabelHidden = false,
}) {
  factory fromJson(Map<String, dynamic> json) {
    final type = CircuitComponentType.fromCode(json['type'] as String);
    final value = (json['value'] as num?)?.toDouble();
    final unit = json['unit'] as String;
    if (type.units.isNotEmpty && (value == null || !type.units.contains(unit)))
      throw FormatException('Bad value', '$value $unit');

    final isAc = type == .acSource;
    final frequencyUnit = json['frequencyUnit'] as String?;
    if (isAc && !CircuitComponentType.frequencyUnits.contains(frequencyUnit))
      throw FormatException('Bad frequency unit', frequencyUnit);

    return CircuitComponent(
      id: json['id'] as String,
      type: type,
      position: (x: json['x'] as int, y: json['y'] as int),
      quarterTurns: (json['quarterTurns'] as int) % 4,
      isMirrored: json['mirrored'] as bool? ?? false,
      ends: switch (json['ends']) {
        [final int ax, final int ay, final int bx, final int by]
            when type.isStraight && (ax != bx || ay != by) =>
          ((x: ax, y: ay), (x: bx, y: by)),
        null => null,
        final ends => throw FormatException('Bad ends', ends),
      },
      value: value,
      unit: unit,
      frequency: isAc ? (json['frequency'] as num).toDouble() : null,
      frequencyUnit: isAc ? frequencyUnit : null,
      note: json['note'] as String? ?? '',
      isLabelHidden: json['labelHidden'] as bool? ?? false,
    );
  }

  /// A straight part between two places.
  factory between(CircuitComponent part, GridPoint from, GridPoint to) {
    final middle = (
      x: ((from.x + to.x) / 2).floor(),
      y: ((from.y + to.y) / 2).floor(),
    );
    final origin = (x: -middle.x, y: -middle.y);
    return part.copyWith(
      position: middle,
      ends: (addGridPoints(from, origin), addGridPoints(to, origin)),
    );
  }

  /// How far apart the ends of a straight part have to be, for its symbol to
  /// fit between them.
  static const minLength = 2.5;

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.code,
    'x': position.x,
    'y': position.y,
    'quarterTurns': quarterTurns,
    if (isMirrored) 'mirrored': true,
    if (ends case (final a, final b)?) 'ends': [a.x, a.y, b.x, b.y],
    'value': value,
    'unit': unit,
    if (type == .acSource) ...{
      'frequency': frequency,
      'frequencyUnit': frequencyUnit,
    },
    if (note.isNotEmpty) 'note': note,
    if (isLabelHidden) 'labelHidden': true,
  };

  CircuitComponent copyWith({
    String? id,
    GridPoint? position,
    int? quarterTurns,
    bool? isMirrored,
    (GridPoint, GridPoint)? ends,
    double? value,
    String? unit,
    double? frequency,
    String? frequencyUnit,
    String? note,
    bool? isLabelHidden,
  }) => CircuitComponent(
    id: id ?? this.id,
    type: type,
    position: position ?? this.position,
    quarterTurns: (quarterTurns ?? this.quarterTurns) % 4,
    isMirrored: isMirrored ?? this.isMirrored,
    ends: ends ?? this.ends,
    value: value ?? this.value,
    unit: unit ?? this.unit,
    frequency: frequency ?? this.frequency,
    frequencyUnit: frequencyUnit ?? this.frequencyUnit,
    note: note ?? this.note,
    isLabelHidden: isLabelHidden ?? this.isLabelHidden,
  );

  CircuitComponent movedBy(GridPoint offset) =>
      copyWith(position: addGridPoints(position, offset));

  /// Turned clockwise by 90 degrees.
  CircuitComponent rotated() => switch (ends) {
    (final a, final b)? => copyWith(
      ends: (rotateGridPoint(a, 1), rotateGridPoint(b, 1)),
    ),
    null => copyWith(quarterTurns: quarterTurns + 1),
  };

  /// Turned clockwise by 45 degrees, if it's a straight part.
  CircuitComponent tilted() {
    if (!type.isStraight) return this;
    final [a, b] = [for (final point in terminalPoints) _toLocal(point)];
    return copyWith(ends: (tiltGridPoint(a), tiltGridPoint(b)));
  }

  GridPoint _toLocal(GridPoint point) =>
      (x: point.x - position.x, y: point.y - position.y);

  /// Converts a point relative to this component to a point on the grid.
  GridPoint toGrid(GridPoint local) => addGridPoints(
    position,
    rotateGridPoint(
      isMirrored && !type.isStraight ? (x: -local.x, y: local.y) : local,
      quarterTurns,
    ),
  );

  /// Where its terminals are on the grid.
  List<GridPoint> get terminalPoints => switch (ends) {
    (final a, final b)? => [
      addGridPoints(position, a),
      addGridPoints(position, b),
    ],
    null => [for (final point in type.terminals) toGrid(point)],
  };

  /// The grid points that wires should go around.
  Iterable<GridPoint> get bodyPoints sync* {
    if (ends == null) {
      yield* type.body.map(toGrid);
      return;
    }
    final [a, b] = terminalPoints;
    final steps = max((b.x - a.x).abs(), (b.y - a.y).abs());
    for (var i = 1; i < steps; ++i)
      yield (
        x: a.x + ((b.x - a.x) * i / steps).round(),
        y: a.y + ((b.y - a.y) * i / steps).round(),
      );
  }

  Iterable<CircuitTerminal> get terminals sync* {
    for (var i = 0; i < type.terminals.length; ++i)
      yield (component: id, index: i);
  }

  static double _toBaseUnit(double value, String unit) =>
      value *
      switch (unit.length > 1 ? unit[0] : '') {
        'p' => 1e-12,
        'n' => 1e-9,
        'μ' => 1e-6,
        'm' => 1e-3,
        'k' => 1e3,
        'M' => 1e6,
        _ => 1,
      };

  /// The value in ohms, farads, henries, volts or amps.
  double? get valueInBaseUnit => switch (value) {
    final value? => _toBaseUnit(value, unit),
    null => null,
  };

  double? get frequencyInHertz => switch ((frequency, frequencyUnit)) {
    (final frequency?, final unit?) => _toBaseUnit(frequency, unit),
    _ => null,
  };

  /// The value as it's written next to the symbol, or an empty string.
  String get valueText {
    final value = this.value, frequency = this.frequency;
    if (note.isNotEmpty) return note;
    if (value == null) return '';
    final text = '${formatCircuitNumber(value)} $unit';
    if (frequency == null) return text;
    return '$text, ${formatCircuitNumber(frequency)} $frequencyUnit';
  }

  /// What's written next to the symbol, or an empty string.
  String get labelText =>
      isLabelHidden ? '' : [if (type.showsId) id, valueText].join('  ').trim();
}

/// A line of any shape. Its ends connect to whatever they touch, but it only
/// crosses what's in between.
class const CircuitWire({
  /// Unique in a circuit. This isn't saved or shown.
  required final String id,
  required final List<GridPoint> points,
}) {
  GridPoint get first => points.first;
  GridPoint get last => points.last;

  bool isEnd(GridPoint point) => point == first || point == last;

  /// Whether [point] is on this wire, at its ends or in between.
  bool contains(GridPoint point) {
    for (var i = 1; i < points.length; ++i)
      if (isBetween(point, points[i - 1], points[i])) return true;
    return false;
  }

  CircuitWire withPoints(List<GridPoint> points) =>
      CircuitWire(id: id, points: points);

  /// Whether [point] is on the straight line from [a] to [b].
  static bool isBetween(GridPoint point, GridPoint a, GridPoint b) =>
      (b.x - a.x) * (point.y - a.y) == (b.y - a.y) * (point.x - a.x) &&
      point.x >= min(a.x, b.x) &&
      point.x <= max(a.x, b.x) &&
      point.y >= min(a.y, b.y) &&
      point.y <= max(a.y, b.y);

  /// The grid points on the straight line from [a] to [b], with its ends.
  static Iterable<GridPoint> pointsBetween(GridPoint a, GridPoint b) sync* {
    final steps = (b.x - a.x).gcd(b.y - a.y);
    if (steps == 0) {
      yield a;
      return;
    }
    final dx = (b.x - a.x) ~/ steps, dy = (b.y - a.y) ~/ steps;
    for (var i = 0; i <= steps; ++i) yield (x: a.x + dx * i, y: a.y + dy * i);
  }

  /// Leaves out the points where a line goes straight on.
  static List<GridPoint> simplify(Iterable<GridPoint> path) {
    final corners = <GridPoint>[];
    for (final point in path) {
      if (corners.isNotEmpty && corners.last == point) continue;
      if (corners.length >= 2) {
        final a = corners[corners.length - 2], b = corners.last;
        if ((b.x - a.x) * (point.y - b.y) == (b.y - a.y) * (point.x - b.x))
          corners.removeLast();
        if (corners.last == point) continue;
      }
      corners.add(point);
    }
    return corners;
  }

  static GridPoint _corner(
    GridPoint from,
    GridPoint to, {
    required bool isHorizontalFirst,
  }) {
    if (isHorizontalFirst) return (x: to.x, y: from.y);
    return (x: from.x, y: to.y);
  }

  /// A line from [from] to [to] with at most one corner, which is square.
  static List<GridPoint> squareLine(
    GridPoint from,
    GridPoint to, {
    required bool isHorizontalFirst,
  }) => simplify([
    from,
    _corner(from, to, isHorizontalFirst: isHorizontalFirst),
    to,
  ]);

  /// Moves the last of [points] to [to], and keeps square lines square.
  ///
  /// If [isBranched], something else is connected near the end, so the line
  /// only gets longer.
  static List<GridPoint> _moveEnd(
    List<GridPoint> points,
    GridPoint to, {
    required bool isBranched,
  }) {
    final last = points.last, before = points[points.length - 2];
    final isHorizontal = before.y == last.y;
    final isDiagonal = !isHorizontal && before.x != last.x;
    final start = points.sublist(0, points.length - 1);
    if (isDiagonal)
      return simplify(isBranched ? [...points, to] : [...start, to]);
    if (isBranched)
      return simplify([
        ...points,
        _corner(last, to, isHorizontalFirst: isHorizontal),
        to,
      ]);

    if (points.length >= 3) {
      // Slide the last corner along the line before it
      final other = points[points.length - 3];
      if (isHorizontal ? other.x == before.x : other.y == before.y)
        return simplify([
          ...start.take(start.length - 1),
          _corner(before, to, isHorizontalFirst: !isHorizontal),
          to,
        ]);
    }
    return simplify([
      ...start,
      _corner(before, to, isHorizontalFirst: isHorizontal),
      to,
    ]);
  }
}

/// Text on the page. If it's on a wire or a terminal, it's the node's name.
class const CircuitLabel({
  /// Unique in a circuit. This isn't saved or shown.
  required final String id,
  required final String text,
  required final GridPoint position,
});

/// A node of the circuit, i.e. a set of terminals that are connected.
class const CircuitNode({
  /// GND, N1, N2, ... or what it's been named.
  required final String name,
  required final Set<CircuitTerminal> terminals,

  /// The ids of its wires.
  final Set<String> wires = const {},
});

/// A circuit. It can't be changed; the methods return a changed copy.
class CircuitDocument({
  final List<CircuitComponent> components = const [],
  final List<CircuitWire> wires = const [],
  final List<CircuitLabel> labels = const [],

  /// How big it's drawn, compared to the normal size.
  final double scale = 1,

  /// Whether the voltages of the nodes are written next to them.
  final bool showsVoltages = false,

  /// Whether only the names of the parts and nodes are drawn, for when an AI
  /// gets the netlist. This isn't saved.
  final bool isOutline = false,
}) {
  /// Throws if [json] isn't a circuit that this version can read.
  factory fromJson(Map<String, dynamic> json) {
    final version = json['version'];
    if (version != 1 && version != CircuitDocument.version)
      throw FormatException('Unknown version', version);

    final components = [
      for (final component in json['components'] as List)
        CircuitComponent.fromJson(component as Map<String, dynamic>),
    ];
    final byId = {for (final component in components) component.id: component};
    if (byId.length != components.length)
      throw const FormatException('Two components have the same id');

    if (version == 1) {
      // Wires used to be only the terminals that they connect
      CircuitTerminal readTerminal(Object? json) {
        final [component as String, index as int] = json as List;
        final type = byId[component]?.type;
        if (type == null || index < 0 || index >= type.terminals.length)
          throw FormatException('Unknown terminal', '$component $index');
        return (component: component, index: index);
      }

      var document = CircuitDocument(components: components);
      for (final wire in json['wires'] as List)
        document = document.connect(
          readTerminal((wire as Map)['a']),
          readTerminal(wire['b']),
        );
      return document;
    }

    final scale = (json['scale'] as num? ?? 1).toDouble();
    if (!(scale >= 0.1 && scale <= 10))
      throw FormatException('Bad scale', scale);
    return CircuitDocument(
      components: components,
      wires: [
        for (final (i, wire) in (json['wires'] as List).indexed)
          CircuitWire(id: '#w$i', points: _readPoints(wire as List)),
      ],
      labels: [
        for (final (i, label) in (json['labels'] as List).indexed)
          CircuitLabel(
            id: '#l$i',
            text: (label as Map)['text'] as String,
            position: (x: label['x'] as int, y: label['y'] as int),
          ),
      ],
      scale: scale,
      showsVoltages: json['showsVoltages'] as bool? ?? false,
    );
  }

  static List<GridPoint> _readPoints(List<dynamic> json) {
    if (json.length < 4 || json.length.isOdd)
      throw FormatException('Bad wire', json);
    return [
      for (var i = 0; i < json.length; i += 2)
        (x: json[i] as int, y: json[i + 1] as int),
    ];
  }

  static const version = 2;

  static const groundName = 'GND';

  Map<String, dynamic> toJson() => {
    'version': version,
    if (scale != 1) 'scale': scale,
    if (showsVoltages) 'showsVoltages': true,
    'components': [for (final component in components) component.toJson()],
    'wires': [
      for (final wire in wires)
        [
          for (final (:x, :y) in wire.points) ...[x, y],
        ],
    ],
    'labels': [
      for (final CircuitLabel(:text, :position) in labels)
        {'text': text, 'x': position.x, 'y': position.y},
    ],
  };

  CircuitDocument copyWith({
    List<CircuitComponent>? components,
    List<CircuitWire>? wires,
    List<CircuitLabel>? labels,
    double? scale,
    bool? showsVoltages,
    bool? isOutline,
  }) => CircuitDocument(
    components: components ?? this.components,
    wires: wires ?? this.wires,
    labels: labels ?? this.labels,
    scale: scale ?? this.scale,
    showsVoltages: showsVoltages ?? this.showsVoltages,
    isOutline: isOutline ?? this.isOutline,
  );

  bool get isEmpty => components.isEmpty && wires.isEmpty && labels.isEmpty;

  CircuitComponent? componentById(String? id) =>
      components.firstWhereOrNull((component) => component.id == id);
  CircuitWire? wireById(String? id) =>
      wires.firstWhereOrNull((wire) => wire.id == id);
  CircuitLabel? labelById(String? id) =>
      labels.firstWhereOrNull((label) => label.id == id);

  /// The ids of everything in this circuit.
  late final Set<String> ids = {
    for (final component in components) component.id,
    for (final wire in wires) wire.id,
    for (final label in labels) label.id,
  };

  /// Where every terminal is on the grid.
  late final Map<CircuitTerminal, GridPoint> terminalPoints = {
    for (final component in components)
      for (final (i, point) in component.terminalPoints.indexed)
        (component: component.id, index: i): point,
  };

  late final Set<GridPoint> _terminalPlaces = terminalPoints.values.toSet();

  /// The nodes that have a terminal, starting with [groundName] if there is a
  /// ground.
  ///
  /// Things are connected if the end of a wire or a terminal is on the other.
  /// Nodes with the same name are the same node, e.g. all grounds.
  late final List<CircuitNode> nodes = _findNodes();

  late final Map<CircuitTerminal, String> nodeNames = {
    for (final node in nodes)
      for (final terminal in node.terminals) terminal: node.name,
  };

  CircuitNode? nodeOfWire(String? id) =>
      nodes.firstWhereOrNull((node) => node.wires.contains(id));

  static String _nameKey(String name) {
    final key = name.trim().toLowerCase();
    return key == '0' ? groundName.toLowerCase() : key;
  }

  List<CircuitNode> _findNodes() {
    // Terminals are CircuitTerminals here, and wires are their ids
    final parents = <Object, Object>{};
    Object find(Object item) {
      var root = item;
      while (parents[root] != null) root = parents[root]!;
      return root;
    }

    void join(Object a, Object b) {
      final rootA = find(a), rootB = find(b);
      if (rootA != rootB) parents[rootB] = rootA;
    }

    final firstAt = <GridPoint, CircuitTerminal>{};
    for (final MapEntry(key: terminal, value: point)
        in terminalPoints.entries) {
      join(firstAt.putIfAbsent(point, () => terminal), terminal);
      for (final wire in wires)
        if (wire.contains(point)) join(terminal, wire.id);
    }
    for (final wire in wires)
      for (final other in wires)
        if (wire != other &&
            (other.contains(wire.first) || other.contains(wire.last)))
          join(other.id, wire.id);

    final names = <({String name, Object item})>[
      for (final type in const <CircuitComponentType>[
        .ground,
        .positiveSupply,
        .negativeSupply,
        .port,
      ])
        for (final component in components)
          if (component.type == type)
            if (type == .port ? component.note.trim() : type.prefix
                case final name when name.isNotEmpty)
              (name: name, item: component.terminals.first),
      for (final label in labels)
        if (label.text.trim().isNotEmpty)
          if (firstAt[label.position] ??
                  wires
                      .firstWhereOrNull((wire) => wire.contains(label.position))
                      ?.id
              case final item?)
            (name: label.text.trim(), item: item),
    ];
    final firstNamed = <String, Object>{};
    for (final (:name, :item) in names)
      join(firstNamed.putIfAbsent(_nameKey(name), () => item), item);

    final nameOf = <Object, String>{};
    for (final (:name, :item) in names)
      nameOf.putIfAbsent(find(item), () => name);
    final ground = firstNamed[_nameKey(groundName)];
    if (ground != null) nameOf[find(ground)] = groundName;

    final groups = <Object, Set<CircuitTerminal>>{};
    for (final terminal in terminalPoints.keys)
      groups.putIfAbsent(find(terminal), () => {}).add(terminal);
    final wiresOf = <Object, Set<String>>{};
    for (final wire in wires)
      wiresOf.putIfAbsent(find(wire.id), () => {}).add(wire.id);

    final taken = {for (final (:name, item: _) in names) _nameKey(name)};
    var number = 0;
    String nextName() {
      do {
        ++number;
      } while (taken.contains('n$number'));
      return 'N$number';
    }

    final nodes = [
      for (final MapEntry(key: root, value: terminals) in groups.entries)
        CircuitNode(
          name: nameOf[root] ?? nextName(),
          terminals: terminals,
          wires: wiresOf[root] ?? const {},
        ),
    ];
    return [
      ...nodes.where((node) => node.name == groundName),
      ...nodes.where((node) => node.name != groundName),
    ];
  }

  /// The voltages of the nodes, or why they can't be found.
  late final ({CircuitSolution? solution, String? problem}) solved =
      solveCircuit(this);

  /// Terminals that don't touch a wire or another terminal.
  late final Set<CircuitTerminal> openTerminals = () {
    final counts = <GridPoint, int>{};
    for (final point in terminalPoints.values)
      counts.update(point, (count) => count + 1, ifAbsent: () => 1);
    return {
      for (final MapEntry(key: terminal, value: point)
          in terminalPoints.entries)
        if (counts[point] == 1 && !wires.any((wire) => wire.contains(point)))
          terminal,
    };
  }();

  /// The ends of wires that don't touch anything.
  late final Set<GridPoint> looseEnds = {
    for (final wire in wires)
      for (final end in [wire.first, wire.last])
        if (!_terminalPlaces.contains(end) &&
            !wires.any((other) => other != wire && other.contains(end)))
          end,
  };

  /// Where three or more parts of the same node meet.
  late final Set<GridPoint> junctions = () {
    // Wires that aren't connected to a terminal have no node
    final nodeOf = {
      for (final node in nodes)
        for (final wire in node.wires) wire: node.name,
    };
    final corners = {
      for (final wire in wires) ...wire.points,
      ..._terminalPlaces,
    };
    return {
      for (final corner in corners)
        if (() {
          final here = wires.where((wire) => wire.contains(corner)).toList();
          final isConnected =
              _terminalPlaces.contains(corner) ||
              here.any((wire) => wire.isEnd(corner));
          final hereNodes = {for (final wire in here) nodeOf[wire.id]};
          if (!isConnected || hereNodes.length > 1) return false;
          final directions = {
            for (final wire in here)
              for (var i = 1; i < wire.points.length; ++i)
                if (CircuitWire.isBetween(
                  corner,
                  wire.points[i - 1],
                  wire.points[i],
                ))
                  for (final end in [wire.points[i - 1], wire.points[i]])
                    if (end != corner) _direction(corner, end),
          };
          final leads = terminalPoints.values
              .where((point) => point == corner)
              .length;
          return directions.length + leads >= 3;
        }())
          corner,
    };
  }();

  static GridPoint _direction(GridPoint from, GridPoint to) {
    final dx = to.x - from.x, dy = to.y - from.y;
    final divisor = dx.gcd(dy);
    return (x: dx ~/ divisor, y: dy ~/ divisor);
  }

  /// Whether voltages are relative to something.
  bool get hasGround => nodes.any(
    (node) =>
        node.name == groundName ||
        node.terminals.any(
          (terminal) => componentById(terminal.component)!.type.isSupply,
        ),
  );

  /// The lowest designator that isn't taken, e.g. R3.
  String nextId(CircuitComponentType type) => _unused(type.prefix, start: 1);

  String _unused(String prefix, {int start = 0, Set<String> also = const {}}) {
    var number = start;
    while (ids.contains('$prefix$number') || also.contains('$prefix$number'))
      ++number;
    return '$prefix$number';
  }

  CircuitDocument add(CircuitComponentType type, GridPoint position) {
    // The supplies are one node, so they have one voltage
    final other = type.isSupply
        ? components.firstWhereOrNull((component) => component.type == type)
        : null;
    return copyWith(
      components: [
        ...components,
        CircuitComponent(
          id: nextId(type),
          type: type,
          position: position,
          value: other?.value ?? type.defaultValue,
          unit: other?.unit ?? type.defaultUnit,
          frequency: type == .acSource ? 1 : null,
          frequencyUnit: type == .acSource ? 'kHz' : null,
        ),
      ],
    );
  }

  /// Adds a straight part between two places.
  CircuitDocument addBetween(
    CircuitComponentType type,
    GridPoint from,
    GridPoint to,
  ) {
    final added = add(type, from);
    return added.copyWith(
      components: [
        ...components,
        CircuitComponent.between(added.components.last, from, to),
      ],
    );
  }

  /// Adds a label with the lowest number that isn't taken, since nodes are
  /// often numbered.
  CircuitDocument addLabel(GridPoint position) {
    final taken = {for (final label in labels) label.text.trim()};
    var number = 1;
    while (taken.contains('$number')) ++number;
    return copyWith(
      labels: [
        ...labels,
        CircuitLabel(id: _unused('#l'), text: '$number', position: position),
      ],
    );
  }

  CircuitDocument setLabel(String id, String text) => copyWith(
    labels: [
      for (final label in labels)
        if (label.id == id)
          CircuitLabel(id: id, text: text, position: label.position)
        else
          label,
    ],
  );

  /// Returns null if [newId] can't be used.
  CircuitDocument? rename(String id, String newId) {
    if (!RegExp(r'^[\p{L}\p{N}_.\-]+$', unicode: true).hasMatch(newId))
      return null;
    if (id == newId) return this;
    // SPICE doesn't see a difference between upper and lower case
    if (components.any(
      (component) =>
          component.id != id &&
          component.id.toLowerCase() == newId.toLowerCase(),
    ))
      return null;
    return copyWith(
      components: [
        for (final component in components)
          if (component.id == id) component.copyWith(id: newId) else component,
      ],
    );
  }

  /// Replaces the component that has the same id as [changed].
  /// The wires that are connected to it follow its terminals.
  CircuitDocument update(CircuitComponent changed) => _change({
    changed.id: changed,
    if (changed.type.isSupply)
      for (final other in components)
        if (other.type == changed.type && other.id != changed.id)
          other.id: other.copyWith(value: changed.value, unit: changed.unit),
  });

  /// Moves some of the circuit by a number of grid squares. What it's
  /// connected to stays connected.
  CircuitDocument move(Set<String> ids, GridPoint offset) => _change(
    {
      for (final component in components)
        if (ids.contains(component.id)) component.id: component.movedBy(offset),
    },
    ids: ids,
    offset: offset,
  );

  CircuitDocument _change(
    Map<String, CircuitComponent> changed, {
    Set<String> ids = const {},
    GridPoint offset = (x: 0, y: 0),
  }) {
    // Where the terminals go, and which ones stay
    final targets = <GridPoint, GridPoint>{}, fixed = <GridPoint>{};
    for (final component in components) {
      final before = component.terminalPoints;
      final after = changed[component.id]?.terminalPoints ?? before;
      for (final (i, point) in before.indexed)
        if (after[i] == point) {
          fixed.add(point);
        } else {
          targets.putIfAbsent(point, () => after[i]);
        }
    }

    final moving = wires.where((wire) => ids.contains(wire.id)).toList();
    final staying = wires.where((wire) => !ids.contains(wire.id)).toList();
    bool isAlongFixedWire(GridPoint point) =>
        staying.any((wire) => wire.contains(point) && !wire.isEnd(point));
    GridPoint? targetOf(GridPoint point) =>
        targets[point] ??
        (moving.any((wire) => wire.contains(point))
            ? addGridPoints(point, offset)
            : null);

    CircuitWire changeWire(CircuitWire wire) {
      var points = wire.points;
      if (ids.contains(wire.id)) {
        points = [for (final point in points) addGridPoints(point, offset)];
        for (var side = 0; side < 2; ++side) {
          points = points.reversed.toList();
          final end = side == 0 ? wire.first : wire.last;
          if (points.length < 2 || targets.containsKey(end)) continue;
          if (fixed.contains(end) || isAlongFixedWire(end))
            points = CircuitWire._moveEnd(points, end, isBranched: false);
        }
      } else {
        for (var side = 0; side < 2; ++side) {
          points = points.reversed.toList();
          final end = side == 0 ? wire.first : wire.last;
          final target = targetOf(end);
          if (points.length < 2 || target == null || target == end) continue;
          // It's also connected to something that stays
          if (fixed.contains(end)) continue;
          points = CircuitWire._moveEnd(
            points,
            target,
            isBranched: _isBranched(wire, points),
          );
        }
      }
      return wire.withPoints(points);
    }

    final wiresAfter = [
      if (targets.isEmpty && moving.isEmpty)
        ...wires
      else
        for (final wire in wires.map(changeWire))
          if (wire.points.length >= 2) wire,
    ];
    // Terminals on a wire that stays need a new wire to it
    for (final MapEntry(key: from, value: to) in targets.entries)
      if (isAlongFixedWire(from) ||
          fixed.contains(from) && staying.any((wire) => wire.contains(from)))
        wiresAfter.add(
          CircuitWire(
            id: _unused('#w', also: {for (final wire in wiresAfter) wire.id}),
            points: CircuitWire.squareLine(from, to, isHorizontalFirst: false),
          ),
        );

    return copyWith(
      components: [
        for (final component in components) changed[component.id] ?? component,
      ],
      wires: wiresAfter,
      labels: [
        for (final label in labels)
          CircuitLabel(
            id: label.id,
            text: label.text,
            position: ids.contains(label.id)
                ? addGridPoints(label.position, offset)
                : targetOf(label.position) ?? label.position,
          ),
      ],
    );
  }

  /// Whether something is connected to the last two lines of [points], except
  /// for at the ends of [wire].
  bool _isBranched(CircuitWire wire, List<GridPoint> points) {
    final tail = CircuitWire(
      id: '',
      points: points.sublist(max(0, points.length - 3)),
    );
    bool isBranch(GridPoint point) =>
        !wire.isEnd(point) && tail.contains(point);
    return _terminalPlaces.any(isBranch) ||
        wires.any(
          (other) =>
              other.id != wire.id &&
              (isBranch(other.first) || isBranch(other.last)),
        );
  }

  /// Removes parts, wires and labels.
  CircuitDocument remove(Set<String> ids) => copyWith(
    components: [
      for (final component in components)
        if (!ids.contains(component.id)) component,
    ],
    wires: [
      for (final wire in wires)
        if (!ids.contains(wire.id)) wire,
    ],
    labels: [
      for (final label in labels)
        if (!ids.contains(label.id)) label,
    ],
  );

  /// Adds a copy of some of the circuit, and returns the ids of the copies.
  (CircuitDocument, Set<String>) duplicate(Set<String> ids, GridPoint offset) {
    var document = this;
    final copies = <String>{};
    for (final component in components) {
      if (!ids.contains(component.id)) continue;
      final id = document.nextId(component.type);
      copies.add(id);
      document = document.copyWith(
        components: [
          ...document.components,
          component.movedBy(offset).copyWith(id: id),
        ],
      );
    }
    for (final wire in wires) {
      if (!ids.contains(wire.id)) continue;
      final id = document._unused('#w');
      copies.add(id);
      document = document.copyWith(
        wires: [
          ...document.wires,
          CircuitWire(
            id: id,
            points: [
              for (final point in wire.points) addGridPoints(point, offset),
            ],
          ),
        ],
      );
    }
    for (final label in labels) {
      if (!ids.contains(label.id)) continue;
      final id = document._unused('#l');
      copies.add(id);
      document = document.copyWith(
        labels: [
          ...document.labels,
          CircuitLabel(
            id: id,
            text: label.text,
            position: addGridPoints(label.position, offset),
          ),
        ],
      );
    }
    return (document, copies);
  }

  /// Adds a wire that finds its own way between two terminals.
  CircuitDocument connect(CircuitTerminal a, CircuitTerminal b) {
    final from = terminalPoints[a]!, to = terminalPoints[b]!;
    if (from == to || wires.any((wire) => wire.isEnd(from) && wire.isEnd(to)))
      return this;
    return addWire(CircuitRouter.route(this, from, to));
  }

  /// Adds a wire, or makes a wire longer if [points] go on from its end.
  CircuitDocument addWire(List<GridPoint> points) {
    var path = CircuitWire.simplify(points);
    if (path.length < 2) return this;

    final merged = <CircuitWire>{};
    for (var side = 0; side < 2; ++side) {
      final end = path.last;
      final here = wires.where((wire) => wire.contains(end)).toList();
      if (here case [final wire]
          when wire.isEnd(end) &&
              !merged.contains(wire) &&
              !_terminalPlaces.contains(end)) {
        merged.add(wire);
        path = [
          ...path,
          ...(wire.first == end ? wire.points : wire.points.reversed).skip(1),
        ];
      }
      path = path.reversed.toList();
    }
    path = CircuitWire.simplify(path);
    return copyWith(
      wires: [
        for (final wire in wires)
          if (!merged.contains(wire)) wire,
        if (path.length >= 2) CircuitWire(id: _unused('#w'), points: path),
      ],
    );
  }

  /// Moves one corner or one end of a wire.
  CircuitDocument moveCorner(String id, int index, GridPoint to) => copyWith(
    wires: [
      for (final wire in wires)
        if (wire.id != id)
          wire
        else if ([...wire.points]..[index] = to case final points
            when CircuitWire.simplify(points).length >= 2)
          wire.withPoints(CircuitWire.simplify(points)),
    ],
  );

  /// Moves the straight line of a wire that starts at the point [index].
  /// The ends of the wire stay, and so do things that are connected to them.
  CircuitDocument moveLine(String id, int index, GridPoint offset) {
    final wire = wireById(id)!;
    final a = wire.points[index], b = wire.points[index + 1];
    if (a.y == b.y) {
      offset = (x: 0, y: offset.y);
    } else if (a.x == b.x) {
      offset = (x: offset.x, y: 0);
    }

    final points = CircuitWire.simplify([
      ...wire.points.take(index),
      if (index == 0) a,
      addGridPoints(a, offset),
      addGridPoints(b, offset),
      if (index == wire.points.length - 2) b,
      ...wire.points.skip(index + 2),
    ]);
    bool isMoved(GridPoint point) =>
        !wire.isEnd(point) && CircuitWire.isBetween(point, a, b);
    return copyWith(
      wires: [
        for (final other in wires)
          if (other.id == id)
            other.withPoints(points)
          else
            other.withPoints(
              [false, true].fold(other.points, (points, _) {
                final reversed = points.reversed.toList();
                if (reversed.length < 2 || !isMoved(reversed.last))
                  return reversed;
                return CircuitWire._moveEnd(
                  reversed,
                  addGridPoints(reversed.last, offset),
                  isBranched: _isBranched(other, reversed),
                );
              }),
            ),
      ].where((wire) => wire.points.length >= 2).toList(),
      labels: [
        for (final label in labels)
          if (isMoved(label.position))
            CircuitLabel(
              id: label.id,
              text: label.text,
              position: addGridPoints(label.position, offset),
            )
          else
            label,
      ],
    );
  }

  /// Moves the whole circuit by a number of grid squares.
  CircuitDocument shift(GridPoint offset) => move(ids, offset);

  /// The netlist, in the format that docs/circuit_mode_contract.md describes.
  Map<String, dynamic> toNetlistJson() {
    String nodeOf(CircuitComponent component, int index) =>
        nodeNames[(component: component.id, index: index)]!;

    return {
      'nodes': [for (final node in nodes) node.name],
      'components': [
        for (final component in components)
          if (component.type != .ground && component.type != .port)
            {
              'id': component.id,
              'type': component.type.code,
              'value': component.value,
              'unit': component.unit,
              'from': nodeOf(component, 0),
              'to': component.type.terminals.length == 1
                  ? groundName
                  : nodeOf(component, 1),
              if (component.type.prefix == 'Q' || component.type.prefix == 'M')
                'terminals': [for (var i = 0; i < 3; ++i) nodeOf(component, i)],
              if (component.note.isNotEmpty) 'note': component.note,
              if (component.type == .opAmp) 'inverting': nodeOf(component, 2),
              if (component.type == .acSource) ...{
                'frequency': component.frequency,
                'frequencyUnit': component.frequencyUnit,
              },
            },
      ],
    };
  }

  /// SPICE ignores case, so M is milli and mega is Meg.
  static const _spiceSuffixes = {
    'Ω': '',
    'kΩ': 'k',
    'MΩ': 'Meg',
    'pF': 'p',
    'nF': 'n',
    'μF': 'u',
    'μH': 'u',
    'mH': 'm',
    'H': '',
    'mV': 'm',
    'V': '',
    'μA': 'u',
    'mA': 'm',
    'A': '',
    'Hz': '',
    'kHz': 'k',
    'MHz': 'Meg',
  };

  static String _spiceValue(double? value, String? unit) =>
      '${formatCircuitNumber(value!)}${_spiceSuffixes[unit]!}';

  /// Only letters, digits and underscores.
  static String _spiceName(String name) => name
      .replaceAll('+', 'p')
      .replaceAll('-', 'n')
      .replaceAll(RegExp('[^A-Za-z0-9_]'), '_');

  /// A netlist for LTspice and ngspice, with ground as node 0.
  ///
  /// Op-amps, dependent sources and probes are only comments, since there's no
  /// line that means the same without choosing a model or an analysis.
  ///
  /// If it's for an AI, it also has the texts on the page and the voltages.
  String toSpiceNetlist({bool isForAi = false}) {
    final spiceNames = <String, String>{}, taken = <String>{'0'};
    for (final node in nodes) {
      if (node.name == groundName) {
        spiceNames[node.name] = '0';
        continue;
      }
      final base = _spiceName(node.name);
      var name = base;
      for (var i = 2; !taken.add(name.toLowerCase()); ++i) name = '${base}_$i';
      spiceNames[node.name] = name;
    }
    String nodeOf(CircuitComponent component, int index) =>
        spiceNames[nodeNames[(component: component.id, index: index)]!]!;

    final lines = [
      '* Circuit from my notes',
      if (!hasGround) '* There is no ground, so nothing is connected to node 0',
    ];
    final models = <String>{}, supplies = <CircuitComponentType>{};
    for (final component in components) {
      final type = component.type;
      // The first letter is the type of the part
      final letter = switch (type) {
        .positiveSupply || .negativeSupply => 'V',
        _ => type.prefix,
      };
      var id = _spiceName(component.id);
      if (!id.toUpperCase().startsWith(letter)) id = '${letter}_$id';
      final value = component.value == null
          ? ''
          : _spiceValue(component.value, component.unit);
      final nodes = [
        for (var i = 0; i < type.terminals.length; ++i) nodeOf(component, i),
      ].join(' ');
      final note = isForAi
          ? component.note
          : component.note.replaceAll(RegExp('[^ -~]'), '?');
      if (note.isNotEmpty && value.isNotEmpty)
        lines.add(
          '* $id is labelled "$note" instead of its value, so its value may '
          'not be meant',
        );
      else if (isForAi && note.isNotEmpty && type.terminals.length > 2)
        lines.add('* $id is labelled "$note"');
      switch (type) {
        case .resistor || .capacitor || .inductor:
          lines.add('$id $nodes $value');
        case .dcSource || .currentSource:
          lines.add('$id $nodes DC $value');
        case .acSource:
          final frequency = _spiceValue(
            component.frequency,
            component.frequencyUnit,
          );
          lines.add('$id $nodes DC 0 AC $value SIN(0 $value $frequency)');
        case .dependentVoltage || .dependentCurrent:
          lines.add(
            '* $id is a dependent ${type == .dependentVoltage ? 'voltage' : 'current'} '
            'source from ${nodeOf(component, 0)} to ${nodeOf(component, 1)}'
            '${note.isEmpty ? '' : ': $note'}',
          );
        case .diode || .zener || .led:
          final model = type == .diode ? 'DIODE' : type.name.toUpperCase();
          models.add('.model $model D${type == .zener ? '(BV=5.1)' : ''}');
          lines.add('$id $nodes $model');
        case .npn || .pnp:
          models.add('.model Q${type.code} ${type.code}');
          // A note like 3X is how much bigger the transistor is
          final area = RegExp(r'^(\d*\.?\d+)\s*[xX×]$')
              .firstMatch(component.note.trim())
              ?.group(1);
          lines.add(['$id $nodes Q${type.code}', ?area].join(' '));
        case .nmos || .pmos:
          models.add('.model M${type.code} ${type.code}');
          // The body is connected to the source
          lines.add('$id $nodes ${nodeOf(component, 2)} M${type.code}');
        case .opAmp:
          final plus = nodeOf(component, 0), out = nodeOf(component, 1);
          final minus = nodeOf(component, 2);
          lines.addAll([
            '* $id is an op-amp: in+ $plus, in- $minus, out $out. '
                'Add a model, or use this ideal one:',
            '* E$id $out 0 $plus $minus 1e6',
          ]);
        case .positiveSupply || .negativeSupply:
          final node = nodeOf(component, 0);
          // It's shorted if it's connected to ground
          if (supplies.add(type) && node != '0')
            lines.add('${type.prefix} $node 0 DC $value');
        case .ground || .port:
          break;
        case .probe:
          lines.add('* $id is a probe at node ${nodeOf(component, 0)}');
      }
    }
    lines.addAll(models);
    if (isForAi) {
      for (final label in labels)
        if (!nodes.any((node) => node.name == label.text.trim()))
          lines.add('* Text on the page: "${label.text}"');
      if (solved.solution case final solution?) {
        lines.add(
          '* Voltages from a solver'
          '${solution.ac == null ? '' : ', where AC is the peak and phase'}'
          '${solution.dc == null ? '' : ', where DC is after everything settled'}',
        );
        for (final node in nodes)
          if (node.name != groundName)
            lines.add(
              '* V(${spiceNames[node.name]}) = ${solution.voltageOf(node.name)}',
            );
      }
    }
    lines.add('.end');
    return '${lines.join('\n')}\n';
  }
}
