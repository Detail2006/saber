import 'dart:math';

import 'package:collection/collection.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';

/// Finds a way for a new wire.
abstract class CircuitRouter {
  static const _directions = [
    (x: 1, y: 0),
    (x: 0, y: 1),
    (x: -1, y: 0),
    (x: 0, y: -1),
  ];
  static const _horizontal = 1, _vertical = 2;

  /// What a corner costs, compared to one step.
  static const _turnCost = 3;

  /// What crossing another wire costs, compared to one step.
  static const _crossingCost = 2;

  /// How far a wire can go outside the box around its ends.
  static const _margin = 10;

  /// The corners of a square line between two terminals, including its ends.
  ///
  /// It goes around components. It can cross wires of other nodes, but doesn't
  /// run along them or touch their corners, since that would look connected.
  static List<GridPoint> route(
    CircuitDocument document,
    GridPoint start,
    GridPoint end,
  ) {
    // The new wire is part of the nodes at both of its ends
    const ownNode = '';
    final joined = {
      for (final MapEntry(key: terminal, value: point)
          in document.terminalPoints.entries)
        if (point == start || point == end) document.nodeNames[terminal]!,
    };
    String nodeOf(String? name) =>
        name == null || !joined.contains(name) ? name ?? 'loose' : ownNode;

    final bodies = {
      for (final component in document.components) ...component.bodyPoints,
    };
    final terminals = {
      for (final MapEntry(:key, :value) in document.terminalPoints.entries)
        value: nodeOf(document.nodeNames[key]),
    };
    final wiresAt = <GridPoint, List<({String node, int axes})>>{};
    for (final wire in document.wires) {
      final node = nodeOf(document.nodeOfWire(wire.id)?.name);
      for (var i = 1; i < wire.points.length; ++i) {
        final a = wire.points[i - 1], b = wire.points[i];
        for (final point in CircuitWire.pointsBetween(a, b))
          wiresAt.putIfAbsent(point, () => []).add((
            node: node,
            axes: point == a || point == b || a.x != b.x && a.y != b.y
                ? _horizontal | _vertical
                : a.y == b.y
                ? _horizontal
                : _vertical,
          ));
      }
    }

    List<GridPoint>? search({required bool avoidWires}) => _search(
      start,
      end,
      node: ownNode,
      bodies: bodies,
      terminals: terminals,
      wiresAt: avoidWires ? wiresAt : const {},
    );
    return search(avoidWires: true) ??
        search(avoidWires: false) ??
        CircuitWire.squareLine(start, end, isHorizontalFirst: true);
  }

  /// An A* search. A state is a point and the direction it was entered in.
  static List<GridPoint>? _search(
    GridPoint start,
    GridPoint end, {
    required String node,
    required Set<GridPoint> bodies,
    required Map<GridPoint, String> terminals,
    required Map<GridPoint, List<({String node, int axes})>> wiresAt,
  }) {
    if (start == end) return [start];

    final left = min(start.x, end.x) - _margin;
    final top = min(start.y, end.y) - _margin;
    final width = max(start.x, end.x) + _margin - left + 1;
    final height = max(start.y, end.y) + _margin - top + 1;

    int stateOf(GridPoint point, int direction) =>
        ((point.y - top) * width + point.x - left) * 4 + direction;
    GridPoint pointOf(int state) =>
        (x: (state >> 2) % width + left, y: (state >> 2) ~/ width + top);
    int estimate(GridPoint point) =>
        (point.x - end.x).abs() + (point.y - end.y).abs();
    bool isOtherWire(({String node, int axes}) wire) => wire.node != node;

    final costs = <int, int>{};
    final previous = <int, int>{};
    final queue = HeapPriorityQueue<({int total, int cost, int state})>(
      (a, b) => a.total.compareTo(b.total),
    );
    for (var direction = 0; direction < 4; ++direction) {
      final state = stateOf(start, direction);
      costs[state] = 0;
      queue.add((total: estimate(start), cost: 0, state: state));
    }

    while (queue.isNotEmpty) {
      final (total: _, :cost, :state) = queue.removeFirst();
      if (cost > costs[state]!) continue;
      final point = pointOf(state), direction = state & 3;

      if (point == end) {
        final path = <GridPoint>[];
        for (int? from = state; from != null; from = previous[from])
          path.add(pointOf(from));
        return CircuitWire.simplify(path.reversed.toList());
      }

      final isCrossing =
          point != start && (wiresAt[point]?.any(isOtherWire) ?? false);
      for (final (nextDirection, step) in _directions.indexed) {
        final isTurn = nextDirection != direction;
        // Corners aren't allowed on other wires, and U-turns never are
        if (isTurn && isCrossing) continue;
        if (nextDirection == (direction + 2) % 4) continue;

        final next = (x: point.x + step.x, y: point.y + step.y);
        if (next.x < left || next.x >= left + width) continue;
        if (next.y < top || next.y >= top + height) continue;

        var nextCost = cost + 1 + (isTurn ? _turnCost : 0);
        if (next != end) {
          if (bodies.contains(next)) continue;
          if ((terminals[next] ?? node) != node) continue;
          final others = wiresAt[next]?.where(isOtherWire);
          if (others != null && others.isNotEmpty) {
            final axis = nextDirection.isEven ? _horizontal : _vertical;
            if (others.any((other) => other.axes & axis != 0)) continue;
            nextCost += _crossingCost;
          }
        }

        final nextState = stateOf(next, nextDirection);
        if (nextCost >= (costs[nextState] ?? nextCost + 1)) continue;
        costs[nextState] = nextCost;
        previous[nextState] = state;
        queue.add((
          total: nextCost + estimate(next),
          cost: nextCost,
          state: nextState,
        ));
      }
    }
    return null;
  }
}
