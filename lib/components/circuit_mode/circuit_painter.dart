import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';
import 'package:saber/components/circuit_mode/circuit_router.dart';

/// Converts between the grid and the page that it's drawn on.
///
/// The grid starts at the top left corner of the page.
abstract class CircuitGeometry {
  static const gridSize = 20.0;

  static Offset toPage(GridPoint point) =>
      Offset(point.x * gridSize, point.y * gridSize);

  /// The nearest grid point to [point] that's on the page.
  static GridPoint toGrid(Offset point, Size pageSize) => clamp((
    x: (point.dx / gridSize).round(),
    y: (point.dy / gridSize).round(),
  ), pageSize);

  /// Keeps the middle of a component on the page.
  static GridPoint clamp(GridPoint point, Size pageSize) => (
    x: point.x.clamp(1, max(1, pageSize.width ~/ gridSize - 1)),
    y: point.y.clamp(1, max(1, pageSize.height ~/ gridSize - 1)),
  );

  /// The space that a circuit takes with its labels, or null if it's empty.
  static Rect? boundsOfCircuit(CircuitDocument document, CircuitLayout layout) {
    Rect? bounds;
    void include(Rect rect) => bounds = bounds?.expandToInclude(rect) ?? rect;

    for (final component in document.components) {
      final rect = boundsOf(component);
      include(rect.inflate(24));
      // The label is next to it if it's vertical
      if (component.valueText.isNotEmpty)
        include(Rect.fromLTRB(rect.left, rect.top, rect.right + 110, rect.bottom));
    }
    for (final route in layout.routes.values)
      for (final corner in route)
        include(Rect.fromCircle(center: toPage(corner), radius: 4));
    return bounds;
  }

  static Offset rotate(Offset offset, int quarterTurns) =>
      switch (quarterTurns % 4) {
        1 => Offset(-offset.dy, offset.dx),
        2 => -offset,
        3 => Offset(offset.dy, -offset.dx),
        _ => offset,
      };

  /// The symbol without its leads, relative to the component's position.
  static Rect _localBody(CircuitComponentType type) => switch (type) {
    .resistor ||
    .capacitor ||
    .inductor => const Rect.fromLTRB(-24, -12, 24, 12),
    .dcSource || .acSource => const Rect.fromLTRB(-18, -18, 18, 18),
    .opAmp => const Rect.fromLTRB(-40, -40, 40, 40),
    .ground => const Rect.fromLTRB(-12, 8, 12, 24),
    .probe => const Rect.fromLTRB(-10, -26, 10, -6),
  };

  /// The symbol without its leads, on the page.
  static Rect bodyOf(CircuitComponent component) {
    final body = _localBody(component.type);
    return Rect.fromPoints(
      rotate(body.topLeft, component.quarterTurns),
      rotate(body.bottomRight, component.quarterTurns),
    ).shift(toPage(component.position));
  }

  /// The whole symbol with its leads, on the page.
  static Rect boundsOf(CircuitComponent component) {
    var bounds = bodyOf(component);
    for (final terminal in component.type.terminals) {
      final point = toPage(component.toGrid(terminal));
      bounds = bounds.expandToInclude(
        Rect.fromCircle(center: point, radius: 0),
      );
    }
    return bounds;
  }

  /// The middle of the longest straight part of a wire, on the page.
  static Offset middleOf(List<GridPoint> route) {
    var longest = 0.0, middle = toPage(route.first);
    for (var i = 1; i < route.length; ++i) {
      final a = toPage(route[i - 1]), b = toPage(route[i]);
      final length = (b - a).distance;
      if (length <= longest) continue;
      longest = length;
      middle = (a + b) / 2;
    }
    return middle;
  }

  /// How far [point] is from a wire, both on the page.
  static double distanceToWire(Offset point, List<GridPoint> route) {
    var distance = double.infinity;
    for (var i = 1; i < route.length; ++i) {
      // The parts of a wire are never diagonal
      final line = Rect.fromPoints(toPage(route[i - 1]), toPage(route[i]));
      final nearest = Offset(
        point.dx.clamp(line.left, line.right),
        point.dy.clamp(line.top, line.bottom),
      );
      distance = min(distance, (point - nearest).distance);
    }
    return distance;
  }
}

/// Draws a component's symbol around the origin, without rotation.
///
/// [paint] should have [PaintingStyle.stroke].
void _paintSymbol(Canvas canvas, CircuitComponentType type, Paint paint) {
  final path = Path();
  switch (type) {
    case .resistor:
      path
        ..moveTo(-40, 0)
        ..lineTo(-24, 0);
      for (var i = 0; i < 6; ++i) path.lineTo(-20 + i * 8, i.isEven ? -9 : 9);
      path
        ..lineTo(24, 0)
        ..lineTo(40, 0);
    case .capacitor:
      path
        ..moveTo(-40, 0)
        ..lineTo(-4, 0)
        ..moveTo(-4, -12)
        ..lineTo(-4, 12)
        ..moveTo(4, -12)
        ..lineTo(4, 12)
        ..moveTo(4, 0)
        ..lineTo(40, 0);
    case .inductor:
      path
        ..moveTo(-40, 0)
        ..lineTo(-24, 0);
      for (var i = 0; i < 4; ++i)
        path.arcTo(Rect.fromLTWH(-24 + i * 12, -6, 12, 12), pi, pi, false);
      path.lineTo(40, 0);
    case .dcSource || .acSource:
      path
        ..moveTo(0, -40)
        ..lineTo(0, -18)
        ..moveTo(0, 18)
        ..lineTo(0, 40)
        ..addOval(Rect.fromCircle(center: Offset.zero, radius: 18));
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
    case .probe:
      path
        ..moveTo(0, 20)
        ..lineTo(0, -6)
        ..addOval(Rect.fromCircle(center: const Offset(0, -16), radius: 10));
  }
  canvas.drawPath(path, paint);
}

/// Draws the signs of a symbol, which stay upright when it's rotated.
void _paintSigns(
  Canvas canvas,
  CircuitComponentType type,
  int quarterTurns,
  Paint paint,
) {
  void minus(Offset place) {
    final center = CircuitGeometry.rotate(place, quarterTurns);
    canvas.drawLine(
      center - const Offset(4, 0),
      center + const Offset(4, 0),
      paint,
    );
  }

  void plus(Offset place) {
    minus(place);
    final center = CircuitGeometry.rotate(place, quarterTurns);
    canvas.drawLine(
      center - const Offset(0, 4),
      center + const Offset(0, 4),
      paint,
    );
  }

  switch (type) {
    case .dcSource:
      plus(const Offset(0, -9));
      minus(const Offset(0, 9));
    case .acSource:
      plus(const Offset(-9, -26));
      canvas.drawPath(
        Path()
          ..moveTo(-10, 0)
          ..cubicTo(-5, -12, 5, 12, 10, 0),
        paint,
      );
    case .opAmp:
      minus(const Offset(-30, -20));
      plus(const Offset(-30, 20));
    case .resistor || .capacitor || .inductor || .ground || .probe:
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
          .ground || .probe => 52,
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
    _paintSymbol(canvas, type, paint);
    _paintSigns(canvas, type, 0, paint);
  }

  @override
  bool shouldRepaint(_SymbolIconPainter oldDelegate) =>
      type != oldDelegate.type || color != oldDelegate.color;
}

/// Draws the circuit on a page, and what's needed to edit it.
class CircuitPainter extends CustomPainter {
  const new({
    required this.document,
    required this.layout,
    required this.ink,
    required this.accent,
    required this.background,
    required this.labelStyle,
    required this.textDirection,
    required this.isEditing,
    required this.gridArea,
    this.selectedComponent,
    this.highlighted = const {},
    this.wireStart,
    this.wireEnd,
  });

  final CircuitDocument document;
  final CircuitLayout layout;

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

  final String? selectedComponent;

  /// The terminals of the node that's selected.
  final Set<CircuitTerminal> highlighted;

  /// The terminal that a new wire starts from, and where it's dragged to.
  final CircuitTerminal? wireStart;
  final Offset? wireEnd;

  @override
  void paint(Canvas canvas, Size size) {
    if (isEditing) _paintGrid(canvas);
    _paintWires(canvas);
    for (final component in document.components)
      _paintComponent(canvas, component);
    if (isEditing) _paintTerminals(canvas);

    final start = document.terminalPoints[wireStart], end = wireEnd;
    if (start != null && end != null)
      canvas.drawLine(
        CircuitGeometry.toPage(start),
        end,
        _stroke(isSelected: true),
      );
  }

  void _paintGrid(Canvas canvas) {
    // A whiteboard that's zoomed out would need too many dots
    if (gridArea.longestSide > 8000) return;
    const step = CircuitGeometry.gridSize;
    final points = <double>[];
    for (
      var x = (gridArea.left / step).ceil() * step;
      x <= gridArea.right;
      x += step
    )
      for (
        var y = (gridArea.top / step).ceil() * step;
        y <= gridArea.bottom;
        y += step
      )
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

  void _paintWires(Canvas canvas) {
    final highlightedPoints = <GridPoint>{};
    for (final MapEntry(key: wire, value: route) in layout.routes.entries) {
      final isSelected = highlighted.contains(wire.a);
      if (isSelected) highlightedPoints.addAll(route);

      final first = CircuitGeometry.toPage(route.first);
      final path = Path()..moveTo(first.dx, first.dy);
      for (final corner in route.skip(1)) {
        final point = CircuitGeometry.toPage(corner);
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(path, _stroke(isSelected: isSelected));
    }

    for (final junction in layout.junctions)
      canvas.drawCircle(
        CircuitGeometry.toPage(junction),
        4,
        Paint()
          ..color = highlightedPoints.contains(junction)
              ? accent
              : ink,
      );
  }

  void _paintComponent(Canvas canvas, CircuitComponent component) {
    final isSelected = component.id == selectedComponent;
    final paint = _stroke(isSelected: isSelected);
    final center = CircuitGeometry.toPage(component.position);
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..save()
      ..rotate(component.quarterTurns * pi / 2);
    _paintSymbol(canvas, component.type, paint);
    canvas.restore();
    _paintSigns(
      canvas,
      component.type,
      component.quarterTurns,
      paint..strokeWidth = 1.5,
    );
    canvas.restore();

    if (component.type != .ground) _paintLabel(canvas, component, paint.color);
  }

  void _paintLabel(Canvas canvas, CircuitComponent component, Color color) {
    final painter = TextPainter(
      text: TextSpan(
        text: '${component.id}  ${component.valueText}'.trim(),
        style: labelStyle.copyWith(color: color, fontSize: 15, height: 1.1),
      ),
      textDirection: textDirection,
    )..layout();

    final body = CircuitGeometry.bodyOf(component);
    final [first, ...] = component.type.terminals;
    final lead = rotateGridPoint(first, component.quarterTurns);
    // Keep the label off the leads
    final isBeside = lead.y != 0 && component.type != .opAmp;
    painter
      ..paint(
        canvas,
        isBeside
            ? body.centerRight + Offset(6, -painter.height / 2)
            : body.topCenter - Offset(painter.width / 2, painter.height + 4),
      )
      ..dispose();
  }

  void _paintTerminals(Canvas canvas) {
    final fill = Paint()..color = background;
    final isWiring = wireStart != null;
    for (final MapEntry(key: terminal, value: point)
        in document.terminalPoints.entries) {
      final isSelected =
          terminal == wireStart || highlighted.contains(terminal);
      if (!isSelected &&
          !isWiring &&
          !document.openTerminals.contains(terminal))
        continue;

      final center = CircuitGeometry.toPage(point);
      final radius = terminal == wireStart ? 7.0 : 4.0;
      canvas
        ..drawCircle(
          center,
          radius,
          isSelected ? (Paint()..color = accent) : fill,
        )
        ..drawCircle(
          center,
          radius,
          Paint()
            ..color = isSelected || isWiring
                ? accent
                : ink.withValues(alpha: 0.6)
            ..style = .stroke
            ..strokeWidth = 1.5,
        );
    }
  }

  @override
  bool shouldRepaint(CircuitPainter oldDelegate) =>
      document != oldDelegate.document ||
      layout != oldDelegate.layout ||
      ink != oldDelegate.ink ||
      accent != oldDelegate.accent ||
      background != oldDelegate.background ||
      labelStyle != oldDelegate.labelStyle ||
      textDirection != oldDelegate.textDirection ||
      isEditing != oldDelegate.isEditing ||
      gridArea != oldDelegate.gridArea ||
      selectedComponent != oldDelegate.selectedComponent ||
      !setEquals(highlighted, oldDelegate.highlighted) ||
      wireStart != oldDelegate.wireStart ||
      wireEnd != oldDelegate.wireEnd;
}
