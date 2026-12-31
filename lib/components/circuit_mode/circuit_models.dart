import 'package:collection/collection.dart';

/// A place on the grid, counted in grid squares.
typedef GridPoint = ({int x, int y});

/// One terminal of a component.
///
/// [index] counts from the component's `from` terminal,
/// see [CircuitComponentType.terminals].
typedef CircuitTerminal = ({String component, int index});

/// A wire between two terminals.
///
/// Only its ends are stored. Its path is worked out when it's drawn, so that it
/// follows the components.
typedef CircuitWire = ({CircuitTerminal a, CircuitTerminal b});

enum CircuitComponentType({
  /// The type in the netlist and in the saved file.
  required final String code,

  /// What the designators start with, e.g. the R in R1.
  required final String prefix,
  required final String label,

  /// The first terminal is `from`, the second is `to`, and the third is the
  /// inverting input. These are for a component that isn't rotated.
  required final List<GridPoint> terminals,

  /// The grid points that wires should go around.
  required final List<GridPoint> body,
  final List<String> units = const [],
  final double? defaultValue,
  final String defaultUnit = '',

  /// Whether the value has to be above zero.
  final bool isPositive = true,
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

  static const frequencyUnits = ['Hz', 'kHz', 'MHz'];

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

class const CircuitComponent({
  /// The designator, e.g. R1. This is unique in a circuit.
  required final String id,
  required final CircuitComponentType type,
  required final GridPoint position,

  /// How many times it's been turned clockwise by 90 degrees, from 0 to 3.
  final int quarterTurns = 0,
  final double? value,
  final String unit = '',

  /// Only for AC sources.
  final double? frequency,
  final String? frequencyUnit,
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
      value: value,
      unit: unit,
      frequency: isAc ? (json['frequency'] as num).toDouble() : null,
      frequencyUnit: isAc ? frequencyUnit : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.code,
    'x': position.x,
    'y': position.y,
    'quarterTurns': quarterTurns,
    'value': value,
    'unit': unit,
    if (type == .acSource) ...{
      'frequency': frequency,
      'frequencyUnit': frequencyUnit,
    },
  };

  CircuitComponent copyWith({
    GridPoint? position,
    int? quarterTurns,
    double? value,
    String? unit,
    double? frequency,
    String? frequencyUnit,
  }) => CircuitComponent(
    id: id,
    type: type,
    position: position ?? this.position,
    quarterTurns: (quarterTurns ?? this.quarterTurns) % 4,
    value: value ?? this.value,
    unit: unit ?? this.unit,
    frequency: frequency ?? this.frequency,
    frequencyUnit: frequencyUnit ?? this.frequencyUnit,
  );

  /// Converts a point relative to this component to a point on the grid.
  GridPoint toGrid(GridPoint local) {
    final rotated = rotateGridPoint(local, quarterTurns);
    return (x: position.x + rotated.x, y: position.y + rotated.y);
  }

  Iterable<CircuitTerminal> get terminals sync* {
    for (var i = 0; i < type.terminals.length; ++i)
      yield (component: id, index: i);
  }

  /// The value as it's written next to the symbol, or an empty string.
  String get valueText {
    final value = this.value, frequency = this.frequency;
    if (value == null) return '';
    final text = '${formatCircuitNumber(value)} $unit';
    if (frequency == null) return text;
    return '$text, ${formatCircuitNumber(frequency)} $frequencyUnit';
  }
}

/// A node of the circuit, i.e. a set of terminals that are connected.
class const CircuitNode({
  /// GND, N1, N2, ...
  required final String name,
  required final Set<CircuitTerminal> terminals,
});

/// A circuit. It can't be changed; the methods return a changed copy.
class CircuitDocument({
  final List<CircuitComponent> components = const [],
  final List<CircuitWire> wires = const [],
}) {
  /// Throws if [json] isn't a circuit that this version can read.
  factory fromJson(Map<String, dynamic> json) {
    if (json['version'] != version)
      throw FormatException('Unknown version', json['version']);

    final components = [
      for (final component in json['components'] as List)
        CircuitComponent.fromJson(component as Map<String, dynamic>),
    ];
    final byId = {
      for (final component in components) component.id: component,
    };
    if (byId.length != components.length)
      throw const FormatException('Two components have the same id');

    CircuitTerminal readTerminal(Object? json) {
      final [component as String, index as int] = json as List;
      final type = byId[component]?.type;
      if (type == null || index < 0 || index >= type.terminals.length)
        throw FormatException('Unknown terminal', '$component $index');
      return (component: component, index: index);
    }

    return CircuitDocument(
      components: components,
      wires: [
        for (final wire in json['wires'] as List)
          (
            a: readTerminal((wire as Map)['a']),
            b: readTerminal(wire['b']),
          ),
      ],
    );
  }

  static const version = 1;

  static const groundName = 'GND';

  Map<String, dynamic> toJson() => {
    'version': version,
    'components': [for (final component in components) component.toJson()],
    'wires': [
      for (final (:a, :b) in wires)
        {
          'a': [a.component, a.index],
          'b': [b.component, b.index],
        },
    ],
  };

  bool get isEmpty => components.isEmpty;

  CircuitComponent? componentById(String? id) =>
      components.firstWhereOrNull((component) => component.id == id);

  /// Where every terminal is on the grid.
  late final Map<CircuitTerminal, GridPoint> terminalPoints = {
    for (final component in components)
      for (final (i, point) in component.type.terminals.indexed)
        (component: component.id, index: i): component.toGrid(point),
  };

  /// The nodes, starting with [groundName] if there is a ground.
  ///
  /// Terminals are connected if there's a wire between them, or if they're at
  /// the same place. All grounds are the same node.
  late final List<CircuitNode> nodes = _findNodes();

  late final Map<CircuitTerminal, String> nodeNames = {
    for (final node in nodes)
      for (final terminal in node.terminals) terminal: node.name,
  };

  List<CircuitNode> _findNodes() {
    final parents = <CircuitTerminal, CircuitTerminal>{};
    CircuitTerminal find(CircuitTerminal terminal) {
      var root = terminal;
      while (true) {
        final parent = parents[root];
        if (parent == null) return root;
        root = parent;
      }
    }

    void join(CircuitTerminal a, CircuitTerminal b) {
      final rootA = find(a), rootB = find(b);
      if (rootA != rootB) parents[rootB] = rootA;
    }

    for (final (:a, :b) in wires) join(a, b);

    final firstAt = <GridPoint, CircuitTerminal>{};
    for (final MapEntry(key: terminal, value: point) in terminalPoints.entries)
      join(firstAt.putIfAbsent(point, () => terminal), terminal);

    final grounds = [
      for (final component in components)
        if (component.type == .ground) ...component.terminals,
    ];
    for (final ground in grounds.skip(1)) join(grounds.first, ground);

    final groups = <CircuitTerminal, Set<CircuitTerminal>>{};
    for (final terminal in terminalPoints.keys)
      groups.putIfAbsent(find(terminal), () => {}).add(terminal);

    final groundGroup = grounds.isEmpty
        ? null
        : groups.remove(find(grounds.first));
    return [
      if (groundGroup != null)
        CircuitNode(name: groundName, terminals: groundGroup),
      for (final (i, group) in groups.values.indexed)
        CircuitNode(name: 'N${i + 1}', terminals: group),
    ];
  }

  /// Terminals that don't touch a wire or another terminal.
  late final Set<CircuitTerminal> openTerminals = () {
    final counts = <GridPoint, int>{};
    for (final point in terminalPoints.values)
      counts.update(point, (count) => count + 1, ifAbsent: () => 1);
    final wired = {
      for (final (:a, :b) in wires) ...[a, b],
    };
    return {
      for (final MapEntry(key: terminal, value: point)
          in terminalPoints.entries)
        if (counts[point] == 1 && !wired.contains(terminal)) terminal,
    };
  }();

  bool get hasGround =>
      components.any((component) => component.type == .ground);

  /// The lowest designator that isn't taken, e.g. R3.
  String nextId(CircuitComponentType type) {
    final taken = {for (final component in components) component.id};
    var number = 1;
    while (taken.contains('${type.prefix}$number')) ++number;
    return '${type.prefix}$number';
  }

  CircuitDocument add(CircuitComponentType type, GridPoint position) =>
      CircuitDocument(
        components: [
          ...components,
          CircuitComponent(
            id: nextId(type),
            type: type,
            position: position,
            value: type.defaultValue,
            unit: type.defaultUnit,
            frequency: type == .acSource ? 1 : null,
            frequencyUnit: type == .acSource ? 'kHz' : null,
          ),
        ],
        wires: wires,
      );

  /// Replaces the component that has the same id as [changed].
  CircuitDocument update(CircuitComponent changed) => CircuitDocument(
    components: [
      for (final component in components)
        if (component.id == changed.id) changed else component,
    ],
    wires: wires,
  );

  /// Removes a component and its wires.
  CircuitDocument remove(String id) => CircuitDocument(
    components: [
      for (final component in components)
        if (component.id != id) component,
    ],
    wires: [
      for (final wire in wires)
        if (wire.a.component != id && wire.b.component != id) wire,
    ],
  );

  /// Adds a wire, unless these terminals already have one or are at the same
  /// place.
  CircuitDocument connect(CircuitTerminal a, CircuitTerminal b) {
    if (a == b || terminalPoints[a] == terminalPoints[b]) return this;
    if (wires.contains((a: a, b: b)) || wires.contains((a: b, b: a)))
      return this;
    return CircuitDocument(
      components: components,
      wires: [...wires, (a: a, b: b)],
    );
  }

  CircuitDocument disconnect(CircuitWire wire) => CircuitDocument(
    components: components,
    wires: [
      for (final other in wires)
        if (other != wire) other,
    ],
  );

  /// The netlist, in the format that CONTRACT.md describes.
  Map<String, dynamic> toNetlistJson() {
    String nodeOf(CircuitComponent component, int index) =>
        nodeNames[(component: component.id, index: index)]!;

    return {
      'nodes': [for (final node in nodes) node.name],
      'components': [
        for (final component in components)
          if (component.type != .ground)
            {
              'id': component.id,
              'type': component.type.code,
              'value': component.value,
              'unit': component.unit,
              'from': nodeOf(component, 0),
              'to': component.type == .probe
                  ? groundName
                  : nodeOf(component, 1),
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
    'Hz': '',
    'kHz': 'k',
    'MHz': 'Meg',
  };

  static String _spiceValue(double? value, String? unit) =>
      '${formatCircuitNumber(value!)}${_spiceSuffixes[unit]!}';

  /// A netlist for LTspice and ngspice, with ground as node 0.
  ///
  /// Op-amps and probes are only comments, since there's no line that means the
  /// same without choosing a model or an analysis.
  String toSpiceNetlist() {
    String nodeOf(CircuitComponent component, int index) {
      final name = nodeNames[(component: component.id, index: index)]!;
      return name == groundName ? '0' : name;
    }

    final lines = [
      '* Circuit from my notes',
      if (!hasGround) '* There is no ground, so nothing is connected to node 0',
    ];
    for (final component in components) {
      final id = component.id;
      final value = component.value == null
          ? ''
          : _spiceValue(component.value, component.unit);
      switch (component.type) {
        case .resistor || .capacitor || .inductor:
          lines.add(
            '$id ${nodeOf(component, 0)} ${nodeOf(component, 1)} $value',
          );
        case .dcSource:
          lines.add(
            '$id ${nodeOf(component, 0)} ${nodeOf(component, 1)} DC $value',
          );
        case .acSource:
          final frequency = _spiceValue(
            component.frequency,
            component.frequencyUnit,
          );
          lines.add(
            '$id ${nodeOf(component, 0)} ${nodeOf(component, 1)} '
            'DC 0 AC $value SIN(0 $value $frequency)',
          );
        case .opAmp:
          final plus = nodeOf(component, 0), out = nodeOf(component, 1);
          final minus = nodeOf(component, 2);
          lines.addAll([
            '* $id is an op-amp: in+ $plus, in- $minus, out $out. '
                'Add a model, or use this ideal one:',
            '* E$id $out 0 $plus $minus 1e6',
          ]);
        case .ground:
          break;
        case .probe:
          lines.add('* $id is a probe at node ${nodeOf(component, 0)}');
      }
    }
    lines.add('.end');
    return '${lines.join('\n')}\n';
  }
}

/// The current circuit, with the ones before and after it.
class CircuitHistory {
  static const _maxLength = 100;

  var _current = CircuitDocument();
  final _undo = <CircuitDocument>[];
  final _redo = <CircuitDocument>[];

  /// Identifies the edit that made [current], if it can be continued.
  String? _mergeKey;

  CircuitDocument get current => _current;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// Starts again from [document].
  void reset(CircuitDocument document) {
    _current = document;
    _undo.clear();
    _redo.clear();
    _mergeKey = null;
  }

  /// Edits in a row with the same [mergeKey] are undone together,
  /// e.g. the digits of a value.
  void push(CircuitDocument document, {String? mergeKey}) {
    if (mergeKey == null || mergeKey != _mergeKey) {
      _undo.add(_current);
      if (_undo.length > _maxLength) _undo.removeAt(0);
    }
    _mergeKey = mergeKey;
    _redo.clear();
    _current = document;
  }

  /// Makes the next edit a separate one.
  void endMerge() => _mergeKey = null;

  void undo() {
    if (!canUndo) return;
    _redo.add(_current);
    _current = _undo.removeLast();
    _mergeKey = null;
  }

  void redo() {
    if (!canRedo) return;
    _undo.add(_current);
    _current = _redo.removeLast();
    _mergeKey = null;
  }
}
