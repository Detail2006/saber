import 'dart:math';

import 'package:saber/components/circuit_mode/circuit_models.dart';

/// A complex number. At DC, the imaginary part is zero.
class const Phasor(final double re, [final double im = 0]) {
  static const zero = Phasor(0);

  Phasor operator +(Phasor other) => Phasor(re + other.re, im + other.im);
  Phasor operator -(Phasor other) => Phasor(re - other.re, im - other.im);
  Phasor operator -() => Phasor(-re, -im);
  Phasor operator *(Phasor other) =>
      Phasor(re * other.re - im * other.im, re * other.im + im * other.re);
  Phasor operator /(Phasor other) {
    final divisor = other.re * other.re + other.im * other.im;
    return Phasor(
      (re * other.re + im * other.im) / divisor,
      (im * other.re - re * other.im) / divisor,
    );
  }

  double get magnitude => sqrt(re * re + im * im);
  double get degrees => atan2(im, re) * 180 / pi;
}

/// The voltages of a circuit, by the names of its nodes.
///
/// A voltage is null if nothing decides it, e.g. if the node is only connected
/// to the rest of the circuit through a capacitor.
class const CircuitSolution({
  /// The voltages after everything has settled, or null if there are only AC
  /// sources.
  required final Map<String, Phasor?>? dc,

  /// The peak voltages from the AC sources, or null if there are none.
  required final Map<String, Phasor?>? ac,

  /// The values that aren't what's written on the page, e.g. `R1 = 1 kΩ`.
  final List<String> assumptions = const [],
}) {
  /// The voltage of a node as it's written on the page.
  String voltageOf(String node) {
    if (node == CircuitDocument.groundName) return '0 V';
    final dc = this.dc?[node], ac = this.ac?[node];
    if (this.dc != null && dc == null || this.ac != null && ac == null)
      return '?';
    return [
      if (dc != null) formatVolts(dc.re),
      if (ac != null) _formatPhasor(ac),
    ].join(' + ');
  }

  static String _formatPhasor(Phasor value) {
    final magnitude = formatVolts(value.magnitude);
    if (magnitude == '0 V') return magnitude;
    final degrees = double.parse(value.degrees.toStringAsFixed(1));
    return '$magnitude∠${formatCircuitNumber(degrees == 0 ? 0 : degrees)}°';
  }

  static String formatVolts(double volts) {
    final size = volts.abs();
    if (size < 1e-10) return '0 V';
    final (scale, unit) = switch (size) {
      >= 1e3 => (1e3, 'kV'),
      >= 1 => (1.0, 'V'),
      >= 1e-3 => (1e-3, 'mV'),
      _ => (1e-6, 'μV'),
    };
    final rounded = double.parse((volts / scale).toStringAsPrecision(4));
    return '${formatCircuitNumber(rounded)} $unit';
  }
}

/// Why a circuit can't be solved.
class const _Problem(final String message) implements Exception;

/// Finds the voltage of every node, or why that can't be done.
({CircuitSolution? solution, String? problem}) solveCircuit(
  CircuitDocument document,
) {
  try {
    return (solution: _solve(document), problem: null);
  } on _Problem catch (e) {
    return (solution: null, problem: e.message);
  }
}

CircuitSolution _solve(CircuitDocument document) {
  final components = document.components;
  if (components.isEmpty) throw const _Problem('Draw a circuit first');
  if (!document.hasGround)
    throw const _Problem('Add a ground to measure the voltages from');

  final unsupported = [
    for (final component in components)
      if (const <CircuitComponentType>{
        .diode, .zener, .led, .npn, .pnp, .nmos, .pmos, //
      }.contains(component.type))
        component.id,
  ];
  if (unsupported.isNotEmpty)
    throw _Problem(
      "Can't solve diodes or transistors yet: "
      '${unsupported.take(4).join(', ')}${unsupported.length > 4 ? '…' : ''}',
    );

  final acSources = components.where((part) => part.type == .acSource);
  final frequencies = {
    for (final source in acSources) source.frequencyInHertz!,
  };
  if (frequencies.length > 1)
    throw const _Problem('The AC sources need to have the same frequency');
  final hasDcSource = components.any(
    (part) => switch (part.type) {
      .dcSource || .currentSource => true,
      final type => type.isSupply,
    },
  );
  if (!hasDcSource && acSources.isEmpty)
    throw const _Problem('Add a source first');

  return CircuitSolution(
    dc: hasDcSource ? _Analysis(document, null).solve() : null,
    ac: frequencies.isEmpty
        ? null
        : _Analysis(document, 2 * pi * frequencies.single).solve(),
    assumptions: [
      for (final part in components)
        if (part.value != null && part.note.isNotEmpty)
          '${part.id} = ${part.copyWith(note: '').valueText}',
    ],
  );
}

/// Nodal analysis with one more unknown for the current of each part that
/// decides a voltage.
///
/// Voltages are in volts and currents are in milliamps, so that the numbers are
/// of a similar size.
class _Analysis(
  final CircuitDocument document,

  /// Radians per second, or null for DC.
  final double? omega,
) {
  late final _names = [
    for (final node in document.nodes)
      if (node.name != CircuitDocument.groundName) node.name,
  ];

  /// The column of each node. Ground isn't in here.
  late final _columns = {
    for (final (i, name) in _names.indexed) name: i,
  };

  Map<String, Phasor?> solve() {
    for (final part in document.components)
      if (part.type == .opAmp) _checkFeedback(part);
    final voltages = _solve();
    if (voltages == null)
      throw const _Problem(
        'Two sources disagree, or a source is shorted',
      );
    return voltages;
  }

  /// The inputs of an ideal op-amp are only equal if its output pulls them
  /// together. Otherwise, the equations have an answer that isn't real.
  void _checkFeedback(CircuitComponent opAmp) {
    final voltages = _solve(driven: opAmp);
    if (voltages == null) return;
    Phasor? at(int terminal) {
      final node = _nodeOf(opAmp, terminal);
      return node == CircuitDocument.groundName ? Phasor.zero : voltages[node];
    }

    final plus = at(0), minus = at(2);
    final difference = plus == null || minus == null ? null : plus - minus;
    final isNegative =
        difference != null &&
        difference.magnitude > 1e-9 &&
        (difference.re < 0 || difference.im.abs() > 1e-9);
    if (isNegative) return;
    throw _Problem(
      omega == null
          ? '${opAmp.id} has no negative feedback at DC, so its output goes '
                'to a limit'
          : '${opAmp.id} has no negative feedback',
    );
  }

  String _nodeOf(CircuitComponent part, int terminal) =>
      document.nodeNames[(component: part.id, index: terminal)]!;

  /// Returns null if the equations contradict each other.
  ///
  /// If an op-amp is [driven], its output is 1 V and all sources are off.
  Map<String, Phasor?>? _solve({CircuitComponent? driven}) {
    // Each row is an equation, as its factors by column
    final rows = [for (final _ in _names) <int, Phasor>{}];
    final results = [for (final _ in _names) Phasor.zero];
    var columnCount = _names.length;

    void add(Map<int, Phasor> row, int? column, Phasor factor) {
      if (column == null) return;
      row[column] = (row[column] ?? Phasor.zero) + factor;
    }

    void addAdmittance(int? a, int? b, Phasor siemens) {
      final factor = siemens * const Phasor(1000);
      for (final (here, there) in [(a, b), (b, a)]) {
        if (here == null) continue;
        add(rows[here], here, factor);
        add(rows[here], there, -factor);
      }
    }

    /// Adds an unknown current from [a] to [b] through a part. Returns the
    /// column of the current, and the row that decides the voltage.
    (int, Map<int, Phasor>) addBranch(int? a, int? b, [Phasor? volts]) {
      final column = columnCount++;
      if (a != null) add(rows[a], column, const Phasor(1));
      if (b != null) add(rows[b], column, const Phasor(-1));
      final row = <int, Phasor>{};
      add(row, a, const Phasor(1));
      add(row, b, const Phasor(-1));
      rows.add(row);
      results.add(volts ?? Phasor.zero);
      return (column, row);
    }

    final isOn = driven == null;
    final supplies = <CircuitComponentType>{};
    for (final part in document.components) {
      int? columnOf(int terminal) => _columns[_nodeOf(part, terminal)];
      final a = columnOf(0);
      final b = part.type.terminals.length > 1 ? columnOf(1) : null;
      final value = part.valueInBaseUnit ?? 0;
      switch (part.type) {
        case .resistor:
          addAdmittance(a, b, Phasor(1 / value));
        case .capacitor:
          if (omega case final omega?) addAdmittance(a, b, Phasor(0, omega * value));
        case .inductor:
          final (current, row) = addBranch(a, b);
          if (omega case final omega?)
            add(row, current, Phasor(0, -omega * value / 1000));
        case .dcSource:
          addBranch(a, b, Phasor(isOn && omega == null ? value : 0));
        case .acSource:
          addBranch(a, b, Phasor(isOn && omega != null ? value : 0));
        case .positiveSupply || .negativeSupply:
          if (supplies.add(part.type))
            addBranch(a, null, Phasor(isOn && omega == null ? value : 0));
        case .currentSource:
          if (!isOn || omega != null) continue;
          if (a != null) results[a] -= Phasor(value * 1000);
          if (b != null) results[b] += Phasor(value * 1000);
        case .dependentVoltage:
          final (_, row) = addBranch(a, b);
          _readControl(part).forEach((node, factor) {
            add(row, _columns[node], Phasor(-factor));
          });
        case .dependentCurrent:
          _readControl(part).forEach((node, factor) {
            final milliamps = Phasor(factor * 1000);
            if (a != null) add(rows[a], _columns[node], milliamps);
            if (b != null) add(rows[b], _columns[node], -milliamps);
          });
        case .opAmp:
          final (_, row) = addBranch(
            b,
            null,
            part == driven ? const Phasor(1) : null,
          );
          if (part == driven) continue;
          row.clear();
          add(row, a, const Phasor(1));
          add(row, columnOf(2), const Phasor(-1));
        case .ground || .port || .probe:
          break;
        case .diode ||
            .zener ||
            .led ||
            .npn ||
            .pnp ||
            .nmos ||
            .pmos:
          throw StateError('${part.id} should have been refused');
      }
    }

    final values = _eliminate([
      for (final (i, row) in rows.indexed)
        [
          for (var column = 0; column < columnCount; ++column)
            row[column] ?? Phasor.zero,
          results[i],
        ],
    ]);
    if (values == null) return null;
    return {for (final (i, name) in _names.indexed) name: values[i]};
  }

  static final _control = RegExp(
    r'^([-+]?\d*\.?\d+(?:e[-+]?\d+)?)?\s*([kKMmuμµ]?)\s*[*·×]?\s*'
    r'([VI])\(([^,()]+)(?:,([^,()]+))?\)$',
  );

  /// Reads what a dependent source depends on, e.g. `2*V(1)`, `3*V(in, out)`
  /// or `100*I(R1)`. Returns the factors of the nodes' voltages.
  Map<String, double> _readControl(CircuitComponent part) {
    final match = _control.firstMatch(part.note.trim());
    final problem = _Problem(
      'Set the text of ${part.id} to what it depends on, e.g. 2*V(1) or '
      '5*I(R1)',
    );
    if (match == null) throw problem;
    final gain =
        double.parse(match[1] ?? '1') *
        switch (match[2]) {
          'k' || 'K' => 1e3,
          'M' => 1e6,
          'm' => 1e-3,
          'u' || 'μ' || 'µ' => 1e-6,
          _ => 1,
        };

    if (match[3] == 'I') {
      final id = match[4]!.trim().toLowerCase();
      for (final other in document.components)
        if (other.type == .resistor && other.id.toLowerCase() == id) {
          final siemens = 1 / other.valueInBaseUnit!;
          final from = _nodeOf(other, 0), to = _nodeOf(other, 1);
          if (from == to) return const {};
          return {from: gain * siemens, to: -gain * siemens};
        }
      throw problem;
    }

    String findNode(String name) {
      name = name.trim().toLowerCase();
      if (name == '0') return CircuitDocument.groundName;
      for (final node in document.nodes)
        if (node.name.toLowerCase() == name) return node.name;
      throw problem;
    }

    final from = findNode(match[4]!);
    final to = match[5] == null
        ? CircuitDocument.groundName
        : findNode(match[5]!);
    if (from == to) return const {};
    return {from: gain, to: -gain};
  }

  /// Gauss-Jordan elimination. The last column has the results.
  ///
  /// Returns null if the equations contradict each other. Values that they
  /// don't decide are null.
  static List<Phasor?>? _eliminate(List<List<Phasor>> rows) {
    final size = rows.length;
    for (final row in rows) {
      final largest = row.take(size).map((x) => x.magnitude).fold(0.0, max);
      if (largest == 0) continue;
      for (var i = 0; i <= size; ++i) row[i] = row[i] / Phasor(largest);
    }
    final largestResult = rows
        .map((row) => row[size].magnitude)
        .fold(1e-6, max);

    final pivots = <int>[];
    while (pivots.length < size) {
      final start = pivots.length;
      var best = 1e-11, bestRow = -1, bestColumn = -1;
      for (var i = start; i < size; ++i)
        for (var j = 0; j < size; ++j) {
          final magnitude = rows[i][j].magnitude;
          if (magnitude <= best) continue;
          best = magnitude;
          bestRow = i;
          bestColumn = j;
        }
      if (bestRow < 0) break;

      final pivotRow = rows[bestRow];
      rows[bestRow] = rows[start];
      rows[start] = pivotRow;
      pivots.add(bestColumn);
      final pivot = pivotRow[bestColumn];
      for (var j = 0; j <= size; ++j) pivotRow[j] = pivotRow[j] / pivot;
      for (final row in rows) {
        if (row == pivotRow) continue;
        final factor = row[bestColumn];
        if (factor.magnitude == 0) continue;
        for (var j = 0; j <= size; ++j) row[j] -= factor * pivotRow[j];
        // Rounding would leave something here
        row[bestColumn] = Phasor.zero;
      }
    }

    for (final row in rows.skip(pivots.length))
      if (row[size].magnitude > largestResult * 1e-8) return null;

    final values = List<Phasor?>.filled(size, null);
    for (final (i, column) in pivots.indexed) {
      final row = rows[i];
      final isDecided = Iterable<int>.generate(size)
          .every((j) => j == column || row[j].magnitude < 1e-9);
      if (isDecided) values[column] = row[size];
    }
    return values;
  }
}
