import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';
import 'package:saber/components/circuit_mode/circuit_router.dart';

/// Converts between the grid and the board that it's drawn on.
abstract class CircuitGeometry {
  static const gridSize = 20.0;

  /// The furthest a component can be from the middle, in grid squares.
  static const maxPosition = 190;

  /// The width and height of the board, with the grid's origin in the middle.
  static const boardSize = (maxPosition + 10) * 2 * gridSize;

  static const origin = Offset(boardSize / 2, boardSize / 2);

  static Offset toBoard(GridPoint point) =>
      origin + Offset(point.x * gridSize, point.y * gridSize);

  /// The nearest grid point to a place on the board.
  static GridPoint toGrid(Offset board) {
    final offset = (board - origin) / gridSize;
    return clamp((x: offset.dx.round(), y: offset.dy.round()));
  }

  static GridPoint clamp(GridPoint point) => (
    x: point.x.clamp(-maxPosition, maxPosition),
    y: point.y.clamp(-maxPosition, maxPosition),
  );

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

  /// The symbol without its leads, on the board.
  static Rect bodyOf(CircuitComponent component) {
    final body = _localBody(component.type);
    return Rect.fromPoints(
      rotate(body.topLeft, component.quarterTurns),
      rotate(body.bottomRight, component.quarterTurns),
    ).shift(toBoard(component.position));
  }

  /// The whole symbol with its leads, on the board.
  static Rect boundsOf(CircuitComponent component) {
    var bounds = bodyOf(component);
    for (final terminal in component.type.terminals) {
      final point = toBoard(component.toGrid(terminal));
      bounds = bounds.expandToInclude(
        Rect.fromCircle(center: point, radius: 0),
      );
    }
    return bounds;
  }

  /// The middle of the longest straight part of a wire, on the board.
  static Offset middleOf(List<GridPoint> route) {
    var longest = 0.0, middle = toBoard(route.first);
    for (var i = 1; i < route.length; ++i) {
      final a = toBoard(route[i - 1]), b = toBoard(route[i]);
      final length = (b - a).distance;
      if (length <= longest) continue;
      longest = length;
      middle = (a + b) / 2;
    }
    return middle;
  }

  /// How far [point] is from a wire, both on the board.
  static double distanceToWire(Offset point, List<GridPoint> route) {
    var distance = double.infinity;
    for (var i = 1; i < route.length; ++i) {
      // The parts of a wire are never diagonal
      final line = Rect.fromPoints(toBoard(route[i - 1]), toBoard(route[i]));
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

/// Draws the grid and the circuit on a board of [CircuitGeometry.boardSize].
class CircuitPainter extends CustomPainter {
  const new({
    required this.document,
    required this.layout,
    required this.transformation,
    required this.viewport,
    required this.colorScheme,
    required this.labelStyle,
    required this.textDirection,
    required this.textScaler,
    this.selectedComponent,
    this.highlighted = const {},
    this.wireStart,
  }) : super(repaint: transformation);

  final CircuitDocument document;
  final CircuitLayout layout;

  /// Where the board is in the [viewport], so that only that part is drawn.
  final TransformationController transformation;
  final Size viewport;

  final ColorScheme colorScheme;
  final TextStyle labelStyle;
  final TextDirection textDirection;
  final TextScaler textScaler;

  final String? selectedComponent;

  /// The terminals of the node that's selected.
  final Set<CircuitTerminal> highlighted;

  /// The terminal that a new wire starts from.
  final CircuitTerminal? wireStart;

  @override
  void paint(Canvas canvas, Size size) {
    final visible = Rect.fromPoints(
      transformation.toScene(Offset.zero),
      transformation.toScene(viewport.bottomRight(Offset.zero)),
    ).intersect(Offset.zero & size);
    if (visible.isEmpty) return;

    _paintGrid(canvas, visible);
    _paintWires(canvas);
    for (final component in document.components) {
      // The labels can stick out a lot
      final bounds = CircuitGeometry.boundsOf(component).inflate(200);
      if (bounds.overlaps(visible)) _paintComponent(canvas, component);
    }
    _paintTerminals(canvas);
  }

  void _paintGrid(Canvas canvas, Rect visible) {
    final scale = transformation.value.getMaxScaleOnAxis();
    // Skip every second dot when they would get too close together
    final step = CircuitGeometry.gridSize * (scale < 0.6 ? 2 : 1);
    final points = [
      for (
        var x = (visible.left / step).ceil() * step;
        x <= visible.right;
        x += step
      )
        for (
          var y = (visible.top / step).ceil() * step;
          y <= visible.bottom;
          y += step
        )
          Offset(x, y),
    ];
    canvas.drawPoints(
      .points,
      points,
      Paint()
        ..color = colorScheme.onSurface.withValues(alpha: 0.2)
        ..strokeCap = .round
        ..strokeWidth = 2 / scale,
    );
  }

  Paint _stroke({bool isSelected = false}) => Paint()
    ..color = isSelected ? colorScheme.primary : colorScheme.onSurface
    ..style = .stroke
    ..strokeCap = .round
    ..strokeJoin = .round
    ..strokeWidth = isSelected ? 3 : 2;

  void _paintWires(Canvas canvas) {
    final highlightedPoints = <GridPoint>{};
    for (final MapEntry(key: wire, value: route) in layout.routes.entries) {
      final isSelected = highlighted.contains(wire.a);
      if (isSelected) highlightedPoints.addAll(route);

      final first = CircuitGeometry.toBoard(route.first);
      final path = Path()..moveTo(first.dx, first.dy);
      for (final corner in route.skip(1)) {
        final point = CircuitGeometry.toBoard(corner);
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(path, _stroke(isSelected: isSelected));
    }

    for (final junction in layout.junctions)
      canvas.drawCircle(
        CircuitGeometry.toBoard(junction),
        4,
        Paint()
          ..color = highlightedPoints.contains(junction)
              ? colorScheme.primary
              : colorScheme.onSurface,
      );
  }

  void _paintComponent(Canvas canvas, CircuitComponent component) {
    final isSelected = component.id == selectedComponent;
    final paint = _stroke(isSelected: isSelected);
    final center = CircuitGeometry.toBoard(component.position);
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
        style: labelStyle.copyWith(color: color),
      ),
      textDirection: textDirection,
      textScaler: textScaler,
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
    final fill = Paint()..color = colorScheme.surface;
    final isWiring = wireStart != null;
    for (final MapEntry(key: terminal, value: point)
        in document.terminalPoints.entries) {
      final isSelected =
          terminal == wireStart || highlighted.contains(terminal);
      if (!isSelected &&
          !isWiring &&
          !document.openTerminals.contains(terminal))
        continue;

      final center = CircuitGeometry.toBoard(point);
      final radius = terminal == wireStart ? 7.0 : 4.0;
      canvas
        ..drawCircle(
          center,
          radius,
          isSelected ? (Paint()..color = colorScheme.primary) : fill,
        )
        ..drawCircle(
          center,
          radius,
          Paint()
            ..color = isSelected || isWiring
                ? colorScheme.primary
                : colorScheme.outline
            ..style = .stroke
            ..strokeWidth = 1.5,
        );
    }
  }

  @override
  bool shouldRepaint(CircuitPainter oldDelegate) =>
      document != oldDelegate.document ||
      layout != oldDelegate.layout ||
      transformation != oldDelegate.transformation ||
      viewport != oldDelegate.viewport ||
      colorScheme != oldDelegate.colorScheme ||
      labelStyle != oldDelegate.labelStyle ||
      textDirection != oldDelegate.textDirection ||
      textScaler != oldDelegate.textScaler ||
      selectedComponent != oldDelegate.selectedComponent ||
      !setEquals(highlighted, oldDelegate.highlighted) ||
      wireStart != oldDelegate.wireStart;
}
