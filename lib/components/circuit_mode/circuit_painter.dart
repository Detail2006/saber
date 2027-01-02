import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';

/// Converts between the grid and the page that it's drawn on.
///
/// The grid starts at the top left corner of the page. Everything here is for a
/// circuit at its normal size, before [CircuitDocument.scale].
abstract class CircuitGeometry {
  static const gridSize = 20.0;

  static Offset toPage(GridPoint point) =>
      Offset(point.x * gridSize, point.y * gridSize);

  static GridPoint toGrid(Offset point) =>
      (x: (point.dx / gridSize).round(), y: (point.dy / gridSize).round());

  /// Keeps a point on the page.
  static GridPoint clamp(GridPoint point, Size pageSize) => (
    x: point.x.clamp(1, max(1, pageSize.width ~/ gridSize - 1)),
    y: point.y.clamp(1, max(1, pageSize.height ~/ gridSize - 1)),
  );

  /// The space that some or all of a circuit takes with its labels, or null if
  /// there's nothing.
  static Rect? boundsOfItems(CircuitDocument document, [Set<String>? ids]) {
    Rect? bounds;
    void include(Rect rect) => bounds = bounds?.expandToInclude(rect) ?? rect;

    for (final component in document.components) {
      if (ids != null && !ids.contains(component.id)) continue;
      include(boundsOf(component).inflate(4));
      if (labelRectOf(component) case final label?) include(label);
    }
    for (final wire in document.wires)
      if (ids == null || ids.contains(wire.id))
        for (final corner in wire.points)
          include(Rect.fromCircle(center: toPage(corner), radius: 4));
    for (final label in document.labels)
      if (ids == null || ids.contains(label.id)) include(textRectOf(label));
    if (ids == null)
      for (final (:rect, text: _) in voltagesOf(document)) include(rect);
    return bounds;
  }

  /// The space that a circuit takes on the page, after it's scaled.
  static Rect? boundsOfCircuit(CircuitDocument document) =>
      switch (boundsOfItems(document)) {
        final bounds? => scaleRect(bounds, document.scale),
        null => null,
      };

  static Rect scaleRect(Rect rect, double scale) => Rect.fromLTRB(
    rect.left * scale,
    rect.top * scale,
    rect.right * scale,
    rect.bottom * scale,
  );

  static Offset rotate(Offset offset, int quarterTurns) =>
      switch (quarterTurns % 4) {
        1 => Offset(-offset.dy, offset.dx),
        2 => -offset,
        3 => Offset(offset.dy, -offset.dx),
        _ => offset,
      };

  /// The symbol without its leads. Straight parts go from left to right here.
  static Rect _localBody(CircuitComponentType type) => switch (type) {
    .resistor ||
    .capacitor ||
    .inductor => const Rect.fromLTRB(-24, -12, 24, 12),
    .diode || .zener || .led => const Rect.fromLTRB(-12, -12, 12, 12),
    .dcSource ||
    .acSource ||
    .currentSource ||
    .dependentVoltage ||
    .dependentCurrent => const Rect.fromLTRB(-20, -20, 20, 20),
    .npn || .pnp || .nmos || .pmos => const Rect.fromLTRB(-16, -22, 22, 22),
    .opAmp => const Rect.fromLTRB(-40, -40, 40, 40),
    .ground => const Rect.fromLTRB(-12, 8, 12, 24),
    .positiveSupply => const Rect.fromLTRB(-7, -16, 7, 4),
    .negativeSupply => const Rect.fromLTRB(-7, -4, 7, 16),
    .port => const Rect.fromLTRB(-6, -6, 6, 6),
    .probe => const Rect.fromLTRB(-10, -26, 10, -6),
  };

  /// Where the middle of the symbol is, and how much it's turned.
  static ({Offset center, double angle}) placeOf(CircuitComponent component) {
    if (!component.type.isStraight)
      return (
        center: toPage(component.position),
        angle: component.quarterTurns * pi / 2,
      );
    final [from, to] = component.terminalPoints.map(toPage).toList();
    return (center: (from + to) / 2, angle: (to - from).direction);
  }

  /// Converts from the symbol to the page.
  static Offset Function(Offset) transformOf(CircuitComponent component) {
    final (:center, :angle) = placeOf(component);
    final cosine = cos(angle), sine = sin(angle);
    final flip = component.isMirrored && !component.type.isStraight ? -1 : 1;
    return (point) {
      final x = point.dx * flip, y = point.dy;
      return center + Offset(x * cosine - y * sine, x * sine + y * cosine);
    };
  }

  static Rect _around(Iterable<Offset> points) => points
      .map((point) => Rect.fromPoints(point, point))
      .reduce((a, b) => a.expandToInclude(b));

  /// The symbol without its leads, on the page.
  static Rect bodyOf(CircuitComponent component) {
    final body = _localBody(component.type);
    return _around(
      [
        body.topLeft,
        body.topRight,
        body.bottomRight,
        body.bottomLeft,
      ].map(transformOf(component)),
    );
  }

  /// The whole symbol with its leads, on the page.
  static Rect boundsOf(CircuitComponent component) =>
      bodyOf(component)
          .expandToInclude(_around(component.terminalPoints.map(toPage)));

  static const labelSize = 15.0;
  static const _lineHeight = labelSize * 1.15;

  /// About as much space as the text takes, without measuring it.
  static Size _sizeOfText(String text) =>
      Size(max(1, text.length) * labelSize * 0.56, _lineHeight);

  /// Where a component's label goes: a point beside the symbol, and which way
  /// the text goes from there.
  static ({Offset anchor, Offset direction}) labelPlaceOf(
    CircuitComponent component,
  ) {
    final body = bodyOf(component);
    final (:center, :angle) = placeOf(component);
    final type = component.type;
    if (type.isStraight) {
      var normal = Offset(sin(angle), -cos(angle));
      // Above it, or to the right if it's vertical
      if (normal.dy > 0.01 || normal.dy.abs() <= 0.01 && normal.dx < 0)
        normal = -normal;
      if (component.isMirrored) normal = -normal;
      final distance = _localBody(type).height / 2 + 4;
      return (anchor: center + normal * distance, direction: normal);
    }

    Offset direction;
    switch (type) {
      case .positiveSupply || .negativeSupply || .port || .ground || .probe:
        // Away from its only terminal
        final [terminal] = component.terminalPoints;
        final away = center - toPage(terminal);
        direction = away / away.distance;
        // Next to it, if it's above
        if (type == .probe && direction.dy != 0) direction = const Offset(1, 0);
      case .npn || .pnp || .nmos || .pmos:
        // Opposite to the base
        final base = toPage(component.terminalPoints[1]);
        final away = center - base;
        direction = away / away.distance;
        // A bit lower, since wires often go straight on from the base
        if (direction.dy.abs() < 0.3)
          return (
            anchor: Offset(
              body.center.dx + direction.dx * (body.width / 2 + 5),
              body.center.dy + 13,
            ),
            direction: direction,
          );
      default:
        direction = const Offset(0, -1);
    }
    return (
      anchor:
          body.center +
          Offset(
            direction.dx * (body.width / 2 + 5),
            direction.dy * (body.height / 2 + 4),
          ),
      direction: direction,
    );
  }

  /// Where text of this [size] starts, if it goes from [anchor] in this
  /// [direction].
  static Offset textOrigin(Offset anchor, Offset direction, Size size) {
    double shift(double direction) => direction > 0.3
        ? 0
        : direction < -0.3
        ? 1
        : 0.5;
    return anchor -
        Offset(
          size.width * shift(direction.dx),
          size.height * shift(direction.dy),
        );
  }

  /// About where a component's label is, or null if it has none.
  static Rect? labelRectOf(CircuitComponent component) {
    final text = component.labelText;
    if (text.isEmpty) return null;
    final (:anchor, :direction) = labelPlaceOf(component);
    final size = _sizeOfText(text);
    return textOrigin(anchor, direction, size) & size;
  }

  /// Where the text of a label starts.
  static Offset textOriginOf(CircuitLabel label) =>
      toPage(label.position) + const Offset(4, -_lineHeight - 2);

  /// About where the text of a label is.
  static Rect textRectOf(CircuitLabel label) =>
      textOriginOf(label) & _sizeOfText(label.text);

  /// The voltages that are written on the page, and where they are.
  static List<({String text, Rect rect})> voltagesOf(
    CircuitDocument document,
  ) => switch (document.showsVoltages ? document.solved.solution : null) {
    final solution? => placeNodeTexts(document, solution.voltageOf),
    null => const [],
  };

  /// Finds space next to every node for a text, except for ground.
  static List<({String text, Rect rect})> placeNodeTexts(
    CircuitDocument document,
    String Function(String node) textOf,
  ) {
    final lines = {
      for (final wire in document.wires)
        wire.id: [
          for (var i = 1; i < wire.points.length; ++i)
            (toPage(wire.points[i - 1]), toPage(wire.points[i])),
        ],
    };
    final taken = [
      for (final component in document.components) ...[
        boundsOf(component),
        ?labelRectOf(component),
      ],
      for (final label in document.labels) textRectOf(label),
      for (final wire in lines.values)
        for (final (a, b) in wire)
          // The box around a diagonal line is mostly empty
          if (a.dx == b.dx || a.dy == b.dy) Rect.fromPoints(a, b).inflate(1),
    ];

    final texts = <({String text, Rect rect})>[];
    for (final node in document.nodes) {
      if (node.name == CircuitDocument.groundName) continue;
      final text = textOf(node.name);
      final size = _sizeOfText(text);
      final nodeLines = [for (final id in node.wires) ...?lines[id]]
        ..sort(
          (a, b) => (b.$2 - b.$1).distanceSquared.compareTo(
            (a.$2 - a.$1).distanceSquared,
          ),
        );

      Rect beside(Offset point, Offset direction) =>
          textOrigin(point + direction * 4, direction, size) & size;
      final places = [
        for (final part in const [0.5, 0.25, 0.75])
          for (final (a, b) in nodeLines)
            for (final direction
                in a.dy == b.dy
                    ? const [Offset(0, -1), Offset(0, 1)]
                    : const [Offset(1, 0), Offset(-1, 0)])
              beside(Offset.lerp(a, b, part)!, direction),
        for (final terminal in node.terminals)
          for (final direction in const [
            Offset(1, -1),
            Offset(-1, -1),
            Offset(1, 1),
            Offset(-1, 1),
          ])
            beside(toPage(document.terminalPoints[terminal]!), direction),
      ];
      final rect = places.firstWhere(
        (place) => !taken.any(place.overlaps),
        orElse: () => places.first,
      );
      taken.add(rect);
      texts.add((text: text, rect: rect));
    }
    return texts;
  }

  /// The middle of the longest straight part of a wire, on the page.
  static Offset middleOf(CircuitWire wire) {
    var longest = 0.0, middle = toPage(wire.first);
    for (var i = 1; i < wire.points.length; ++i) {
      final a = toPage(wire.points[i - 1]), b = toPage(wire.points[i]);
      final length = (b - a).distance;
      if (length <= longest) continue;
      longest = length;
      middle = (a + b) / 2;
    }
    return middle;
  }

  /// The straight line of a wire that's closest to [point] on the page, as the
  /// index of the point where it starts.
  static ({int index, double distance}) closestLine(
    Offset point,
    CircuitWire wire,
  ) {
    var index = 0, distance = double.infinity;
    for (var i = 1; i < wire.points.length; ++i) {
      final a = toPage(wire.points[i - 1]), b = toPage(wire.points[i]);
      final line = b - a, offset = point - a;
      final along =
          ((offset.dx * line.dx + offset.dy * line.dy) / line.distanceSquared)
              .clamp(0.0, 1.0);
      final here = (offset - line * along).distance;
      if (here >= distance) continue;
      index = i - 1;
      distance = here;
    }
    return (index: index, distance: distance);
  }
}

/// How far the symbol of a straight part goes from its middle. Its leads start
/// there.
double _symbolLength(CircuitComponentType type) => switch (type) {
  .resistor || .inductor => 24,
  .capacitor => 4,
  .diode || .zener || .led => 10,
  .dependentVoltage || .dependentCurrent => 20,
  _ => 18,
};

/// Draws a component's symbol around the origin, without rotation.
///
/// Straight parts go from left to right, and their leads end at [length] from
/// the middle. [paint] should have [PaintingStyle.stroke].
void _paintSymbol(
  Canvas canvas,
  CircuitComponentType type,
  Paint paint, {
  double length = 40,
}) {
  final path = Path();
  void arrow(Offset from, Offset tip, {double size = 9}) {
    final direction = (tip - from) / (tip - from).distance;
    final side = Offset(-direction.dy, direction.dx) * size * 0.42;
    final base = tip - direction * size;
    canvas.drawPath(
      Path()..addPolygon([tip, base + side, base - side], true),
      Paint()..color = paint.color,
    );
  }

  if (type.isStraight) {
    final start = _symbolLength(type);
    path
      ..moveTo(-length, 0)
      ..lineTo(-start, 0)
      ..moveTo(start, 0)
      ..lineTo(length, 0);
  }

  switch (type) {
    case .resistor:
      path.moveTo(-24, 0);
      for (var i = 0; i < 6; ++i) path.lineTo(-20 + i * 8, i.isEven ? -9 : 9);
      path.lineTo(24, 0);
    case .capacitor:
      path
        ..moveTo(-4, -12)
        ..lineTo(-4, 12)
        ..moveTo(4, -12)
        ..lineTo(4, 12);
    case .inductor:
      path.moveTo(-24, 0);
      for (var i = 0; i < 4; ++i)
        path.arcTo(Rect.fromLTWH(-24 + i * 12, -6, 12, 12), pi, pi, false);
    case .dcSource || .acSource:
      path.addOval(Rect.fromCircle(center: Offset.zero, radius: 18));
    case .currentSource:
      path
        ..addOval(Rect.fromCircle(center: Offset.zero, radius: 18))
        ..moveTo(-11, 0)
        ..lineTo(5, 0);
      arrow(Offset.zero, const Offset(12, 0));
    case .dependentVoltage || .dependentCurrent:
      path.addPolygon(const [
        Offset(-20, 0),
        Offset(0, -18),
        Offset(20, 0),
        Offset(0, 18),
      ], true);
      if (type == .dependentCurrent) {
        path
          ..moveTo(-11, 0)
          ..lineTo(5, 0);
        arrow(Offset.zero, const Offset(12, 0));
      }
    case .diode || .zener || .led:
      path
        ..addPolygon(const [
          Offset(-10, -10),
          Offset(-10, 10),
          Offset(10, 0),
        ], true)
        ..moveTo(10, -10)
        ..lineTo(10, 10);
      if (type == .zener)
        path
          ..moveTo(5, -13)
          ..lineTo(10, -10)
          ..moveTo(10, 10)
          ..lineTo(15, 13);
      if (type == .led)
        for (final x in const [-2.0, 7.0]) {
          final from = Offset(x, -12), tip = Offset(x + 9, -21);
          path
            ..moveTo(from.dx, from.dy)
            ..lineTo(tip.dx - 3, tip.dy + 3);
          arrow(from, tip, size: 6);
        }
    case .npn || .pnp:
      path
        ..moveTo(-40, 0)
        ..lineTo(-8, 0)
        ..moveTo(-8, -18)
        ..lineTo(-8, 18)
        ..moveTo(-8, -8)
        ..lineTo(20, -22)
        ..lineTo(20, -40)
        ..moveTo(-8, 8)
        ..lineTo(20, 22)
        ..lineTo(20, 40);
      if (type == .npn) {
        arrow(const Offset(-8, 8), const Offset(17, 20.5), size: 11);
      } else {
        arrow(const Offset(20, -22), const Offset(-6, -9), size: 11);
      }
    case .nmos || .pmos:
      path
        ..moveTo(-40, 0)
        ..lineTo(-13, 0)
        ..moveTo(-13, -14)
        ..lineTo(-13, 14)
        ..moveTo(-6, -18)
        ..lineTo(-6, 18)
        ..moveTo(-6, -13)
        ..lineTo(20, -13)
        ..lineTo(20, -40)
        ..moveTo(-6, 13)
        ..lineTo(20, 13)
        ..lineTo(20, 40);
      if (type == .nmos) {
        arrow(const Offset(-6, 13), const Offset(13, 13), size: 11);
      } else {
        arrow(const Offset(20, -13), const Offset(-4, -13), size: 11);
      }
    case .opAmp:
      path
        ..moveTo(-40, -40)
        ..lineTo(-40, 40)
        ..lineTo(40, 0)
        ..close()
        ..moveTo(-60, -20)
        ..lineTo(-40, -20)
        ..moveTo(-60, 20)
        ..lineTo(-40, 20)
        ..moveTo(40, 0)
        ..lineTo(60, 0);
    case .ground:
      path
        ..moveTo(0, -20)
        ..lineTo(0, 10)
        ..moveTo(-12, 10)
        ..lineTo(12, 10)
        ..moveTo(-8, 16)
        ..lineTo(8, 16)
        ..moveTo(-3, 22)
        ..lineTo(3, 22);
    case .positiveSupply:
      path
        ..moveTo(0, 20)
        ..lineTo(0, -6);
      arrow(Offset.zero, const Offset(0, -16), size: 14);
    case .negativeSupply:
      path
        ..moveTo(0, -20)
        ..lineTo(0, 6);
      arrow(Offset.zero, const Offset(0, 16), size: 14);
    case .port:
      path
        ..moveTo(20, 0)
        ..lineTo(6, 0)
        ..addOval(Rect.fromCircle(center: Offset.zero, radius: 6));
    case .probe:
      path
        ..moveTo(0, 20)
        ..lineTo(0, -6)
        ..addOval(Rect.fromCircle(center: const Offset(0, -16), radius: 10));
  }
  canvas.drawPath(path, paint);
}

/// Draws the signs of a symbol, which stay upright when it's rotated.
///
/// [toPage] converts from the symbol to the canvas.
void _paintSigns(
  Canvas canvas,
  CircuitComponentType type,
  Offset Function(Offset) toPage,
  Paint paint,
) {
  void minus(Offset place) {
    final center = toPage(place);
    canvas.drawLine(
      center - const Offset(4, 0),
      center + const Offset(4, 0),
      paint,
    );
  }

  void plus(Offset place) {
    minus(place);
    final center = toPage(place);
    canvas.drawLine(
      center - const Offset(0, 4),
      center + const Offset(0, 4),
      paint,
    );
  }

  switch (type) {
    case .dcSource || .dependentVoltage:
      plus(const Offset(-9, 0));
      minus(const Offset(9, 0));
    case .acSource:
      plus(const Offset(-26, 9));
      final center = toPage(Offset.zero);
      canvas.drawPath(
        Path()
          ..moveTo(center.dx - 10, center.dy)
          ..relativeCubicTo(5, -12, 15, 12, 20, 0),
        paint,
      );
    case .opAmp:
      minus(const Offset(-30, -20));
      plus(const Offset(-30, 20));
    default:
      break;
  }
}

/// A component's symbol, in the color of the [IconTheme].
class CircuitSymbolIcon extends StatelessWidget {
  const new(this.type, {super.key});

  final CircuitComponentType type;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size.square(28),
      painter: _SymbolIconPainter(
        type: type,
        color: IconTheme.of(context).color ?? ColorScheme.of(context).onSurface,
      ),
    );
  }
}

class _SymbolIconPainter extends CustomPainter {
  const new({required this.type, required this.color});

  final CircuitComponentType type;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale =
        size.shortestSide /
        switch (type) {
          .opAmp => 120,
          _ when type.terminals.length == 1 => 52,
          _ => 80,
        };
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(scale);
    final paint = Paint()
      ..color = color
      ..style = .stroke
      ..strokeCap = .round
      ..strokeJoin = .round
      ..strokeWidth = 1.5 / scale;

    final [first, ...] = type.terminals;
    final isVertical = type.isStraight && first.x == 0;
    canvas.save();
    if (isVertical) canvas.rotate(pi / 2);
    _paintSymbol(canvas, type, paint);
    canvas.restore();
    _paintSigns(
      canvas,
      type,
      (point) => isVertical ? CircuitGeometry.rotate(point, 1) : point,
      paint,
    );
  }

  @override
  bool shouldRepaint(_SymbolIconPainter oldDelegate) =>
      type != oldDelegate.type || color != oldDelegate.color;
}

/// Draws the circuit on a page, and what's needed to edit it.
class CircuitPainter extends CustomPainter {
  const new({
    required this.document,
    required this.ink,
    required this.accent,
    required this.background,
    required this.labelStyle,
    required this.textDirection,
    required this.isEditing,
    required this.gridArea,
    this.selection = const {},
    this.wireStart,
    this.pendingWire,
    this.selectionArea,
  });

  final CircuitDocument document;

  final Color ink;

  /// The color of what's selected.
  final Color accent;

  /// The color of the page.
  final Color background;

  final TextStyle labelStyle;
  final TextDirection textDirection;

  /// Whether to show the grid and the terminals.
  final bool isEditing;

  /// The part of the page that needs a grid.
  final Rect gridArea;

  /// The ids of what's selected.
  final Set<String> selection;

  /// Where a new wire starts, and what it looks like so far.
  final GridPoint? wireStart;
  final List<GridPoint>? pendingWire;

  /// The box that's being dragged around things to select them.
  final Rect? selectionArea;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = document.scale;
    canvas
      ..save()
      ..scale(scale);
    if (document.isOutline) {
      _paintOutline(canvas);
      canvas.restore();
      return;
    }
    if (isEditing) _paintGrid(canvas);

    // A wire that's selected shows everything that it's connected to
    final selectedWire = selection.length == 1
        ? document.wireById(selection.single)
        : null;
    final node = document.nodeOfWire(selectedWire?.id);
    _paintWires(canvas, node);
    for (final component in document.components)
      _paintComponent(canvas, component);
    for (final label in document.labels) _paintText(canvas, label);
    _paintNodeTexts(
      canvas,
      CircuitGeometry.voltagesOf(document),
      ink.computeLuminance() > 0.5 ? _voltageOnDark : _voltageOnLight,
    );
    if (isEditing) _paintTerminals(canvas, node);

    if (selectedWire != null)
      for (final corner in selectedWire.points)
        _paintHandle(canvas, CircuitGeometry.toPage(corner));
    if (pendingWire case final points?)
      _paintLine(canvas, points, _stroke(isSelected: true));
    if (wireStart case final start?)
      canvas.drawCircle(
        CircuitGeometry.toPage(start),
        6,
        Paint()..color = accent,
      );
    if (selectionArea case final area?)
      canvas
        ..drawRect(area, Paint()..color = accent.withValues(alpha: 0.12))
        ..drawRect(area, _stroke(isSelected: true)..strokeWidth = 1.5);
    canvas.restore();
  }

  static const _voltageOnLight = Color(0xFF1565C0);
  static const _voltageOnDark = Color(0xFF8AB4F8);

  void _paintNodeTexts(
    Canvas canvas,
    List<({String text, Rect rect})> texts,
    Color color,
  ) {
    for (final (:text, :rect) in texts) {
      final painter = _layoutText(text, color);
      painter
        ..paint(
          canvas,
          rect.center - painter.size.center(Offset.zero),
        )
        ..dispose();
    }
  }

  /// Only the names of the parts and nodes, at their places in a box.
  void _paintOutline(Canvas canvas) {
    final bounds = CircuitGeometry.boundsOfItems(document);
    if (bounds == null) return;
    canvas.drawRect(bounds.inflate(4), _stroke()..strokeWidth = 1);
    _paintNodeTexts(canvas, [
      for (final component in document.components)
        (
          text: component.type == .ground
              ? CircuitDocument.groundName
              : component.type.isSupply
              ? component.type.prefix
              : component.type == .port
              ? component.note
              : component.id,
          rect: CircuitGeometry.bodyOf(component),
        ),
    ], ink);
    for (final label in document.labels) _paintText(canvas, label);
    final labelled = {for (final label in document.labels) label.text.trim()};
    _paintNodeTexts(canvas, [
      for (final place in CircuitGeometry.placeNodeTexts(document, (n) => n))
        if (!labelled.contains(place.text)) place,
    ], _voltageOnLight);
  }

  void _paintGrid(Canvas canvas) {
    final area = CircuitGeometry.scaleRect(gridArea, 1 / document.scale);
    // A whiteboard that's zoomed out would need too many dots
    if (area.longestSide > 8000) return;
    const step = CircuitGeometry.gridSize;
    final points = <double>[];
    for (var x = (area.left / step).ceil() * step; x <= area.right; x += step)
      for (var y = (area.top / step).ceil() * step; y <= area.bottom; y += step)
        points
          ..add(x)
          ..add(y);
    canvas.drawRawPoints(
      .points,
      Float32List.fromList(points),
      Paint()
        ..color = ink.withValues(alpha: 0.22)
        ..strokeCap = .round
        ..strokeWidth = 2,
    );
  }

  Paint _stroke({bool isSelected = false}) => Paint()
    ..color = isSelected ? accent : ink
    ..style = .stroke
    ..strokeCap = .round
    ..strokeJoin = .round
    ..strokeWidth = isSelected ? 3 : 2;

  void _paintLine(Canvas canvas, List<GridPoint> points, Paint paint) =>
      canvas.drawPath(
        Path()..addPolygon([
          for (final point in points) CircuitGeometry.toPage(point),
        ], false),
        paint,
      );

  void _paintWires(Canvas canvas, CircuitNode? node) {
    final selectedWires = [
      for (final wire in document.wires)
        if (selection.contains(wire.id) ||
            (node?.wires.contains(wire.id) ?? false))
          wire,
    ];
    for (final wire in document.wires)
      _paintLine(
        canvas,
        wire.points,
        _stroke(isSelected: selectedWires.contains(wire)),
      );
    for (final junction in document.junctions)
      canvas.drawCircle(
        CircuitGeometry.toPage(junction),
        4,
        Paint()
          ..color = selectedWires.any((wire) => wire.contains(junction))
              ? accent
              : ink,
      );
  }

  void _paintComponent(Canvas canvas, CircuitComponent component) {
    final type = component.type;
    final paint = _stroke(isSelected: selection.contains(component.id));
    final (:center, :angle) = CircuitGeometry.placeOf(component);
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(angle);
    if (component.isMirrored && !type.isStraight) canvas.scale(-1, 1);
    _paintSymbol(
      canvas,
      type,
      paint,
      length: (CircuitGeometry.toPage(component.terminalPoints.first) - center)
          .distance,
    );
    canvas.restore();
    _paintSigns(
      canvas,
      type,
      CircuitGeometry.transformOf(component),
      paint..strokeWidth = 1.5,
    );

    final text = component.labelText;
    if (text.isEmpty) return;
    final painter = _layoutText(text, paint.color);
    final (:anchor, :direction) = CircuitGeometry.labelPlaceOf(component);
    painter
      ..paint(
        canvas,
        CircuitGeometry.textOrigin(anchor, direction, painter.size),
      )
      ..dispose();
  }

  void _paintText(Canvas canvas, CircuitLabel label) {
    final isSelected = selection.contains(label.id);
    _layoutText(label.text, isSelected ? accent : ink)
      ..paint(canvas, CircuitGeometry.textOriginOf(label))
      ..dispose();
    // Shows which point it names
    if (isEditing && isSelected)
      _paintHandle(canvas, CircuitGeometry.toPage(label.position), size: 6);
  }

  TextPainter _layoutText(String text, Color color) => TextPainter(
    text: TextSpan(
      text: text,
      style: labelStyle.copyWith(
        color: color,
        fontSize: CircuitGeometry.labelSize,
        height: 1.1,
      ),
    ),
    textDirection: textDirection,
  )..layout();

  void _paintHandle(Canvas canvas, Offset center, {double size = 9}) {
    final square = Rect.fromCenter(center: center, width: size, height: size);
    canvas
      ..drawRect(square, Paint()..color = background)
      ..drawRect(
        square,
        Paint()
          ..color = accent
          ..style = .stroke
          ..strokeWidth = 1.5,
      );
  }

  void _paintTerminals(Canvas canvas, CircuitNode? node) {
    final fill = Paint()..color = background;
    void circle(Offset center, Color color, {Paint? fillWith}) => canvas
      ..drawCircle(center, 4, fillWith ?? fill)
      ..drawCircle(
        center,
        4,
        Paint()
          ..color = color
          ..style = .stroke
          ..strokeWidth = 1.5,
      );

    final isWiring = wireStart != null || pendingWire != null;
    for (final MapEntry(key: terminal, value: point)
        in document.terminalPoints.entries) {
      final isSelected = node?.terminals.contains(terminal) ?? false;
      if (isSelected) {
        circle(
          CircuitGeometry.toPage(point),
          accent,
          fillWith: Paint()..color = accent,
        );
      } else if (isWiring || document.openTerminals.contains(terminal)) {
        circle(
          CircuitGeometry.toPage(point),
          isWiring ? accent : ink.withValues(alpha: 0.6),
        );
      }
    }
    for (final end in document.looseEnds)
      circle(CircuitGeometry.toPage(end), ink.withValues(alpha: 0.6));
  }

  @override
  bool shouldRepaint(CircuitPainter oldDelegate) =>
      document != oldDelegate.document ||
      ink != oldDelegate.ink ||
      accent != oldDelegate.accent ||
      background != oldDelegate.background ||
      labelStyle != oldDelegate.labelStyle ||
      textDirection != oldDelegate.textDirection ||
      isEditing != oldDelegate.isEditing ||
      gridArea != oldDelegate.gridArea ||
      !setEquals(selection, oldDelegate.selection) ||
      wireStart != oldDelegate.wireStart ||
      pendingWire != oldDelegate.pendingWire ||
      selectionArea != oldDelegate.selectionArea;
}
