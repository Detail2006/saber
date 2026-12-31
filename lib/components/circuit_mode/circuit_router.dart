import 'dart:math';

import 'package:collection/collection.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';

/// Where the wires of a circuit go.
class const CircuitLayout({
  /// The corners of each wire, including its ends.
  final Map<CircuitWire, List<GridPoint>> routes = const {},

  /// Where three or more parts of the same node meet.
  final Set<GridPoint> junctions = const {},
}) {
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

  /// Finds a path for every wire.
  ///
  /// Wires go around components. They can cross wires of other nodes, but don't
  /// run along them or touch their corners, since that would look connected.
  ///
  /// The paths in [keep] aren't changed.
  factory route(
    CircuitDocument document, {
    Map<CircuitWire, List<GridPoint>> keep = const {},
  }) {
    final bodies = {
      for (final component in document.components)
        for (final point in component.type.body) component.toGrid(point),
    };
    final terminals = {
      for (final MapEntry(:key, :value) in document.terminalPoints.entries)
        value: document.nodeNames[key]!,
    };
    final wiresAt = <GridPoint, List<({String node, int axes})>>{};

    void register(List<GridPoint> corners, String node) {
      for (final (i, corner) in corners.indexed) {
        wiresAt.putIfAbsent(corner, () => []).add((
          node: node,
          axes: _horizontal | _vertical,
        ));
        if (i == 0) continue;
        final points = _between(corners[i - 1], corner);
        final axes = corner.y == corners[i - 1].y ? _horizontal : _vertical;
        for (final point in points)
          wiresAt.putIfAbsent(point, () => []).add((node: node, axes: axes));
      }
    }

    String nodeOf(CircuitWire wire) => document.nodeNames[wire.a]!;

    for (final wire in document.wires)
      if (keep[wire] case final route?) register(route, nodeOf(wire));

    final routes = <CircuitWire, List<GridPoint>>{};
    for (final wire in document.wires) {
      var route = keep[wire];
      if (route == null) {
        final start = document.terminalPoints[wire.a]!;
        final end = document.terminalPoints[wire.b]!;
        final node = nodeOf(wire);
        List<GridPoint>? search({required bool avoidWires}) => _search(
          start,
          end,
          node: node,
          bodies: bodies,
          terminals: terminals,
          wiresAt: avoidWires ? wiresAt : const {},
        );
        route =
            search(avoidWires: true) ??
            search(avoidWires: false) ??
            _corners([start, (x: end.x, y: start.y), end]);
        register(route, node);
      }
      routes[wire] = route;
    }

    return CircuitLayout(
      routes: routes,
      junctions: _findJunctions(document, routes),
    );
  }

  /// The points of a straight line, without its ends.
  static Iterable<GridPoint> _between(GridPoint a, GridPoint b) sync* {
    final dx = (b.x - a.x).sign, dy = (b.y - a.y).sign;
    final length = (b.x - a.x).abs() + (b.y - a.y).abs();
    for (var i = 1; i < length; ++i) yield (x: a.x + dx * i, y: a.y + dy * i);
  }

  /// Leaves out the points where a path goes straight on.
  static List<GridPoint> _corners(List<GridPoint> path) {
    final corners = <GridPoint>[];
    for (final point in path) {
      if (corners.isNotEmpty && corners.last == point) continue;
      if (corners.length >= 2) {
        final a = corners[corners.length - 2], b = corners.last;
        if (a.x == b.x && b.x == point.x || a.y == b.y && b.y == point.y)
          corners.removeLast();
      }
      corners.add(point);
    }
    return corners;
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
        return _corners(path.reversed.toList());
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

  static Set<GridPoint> _findJunctions(
    CircuitDocument document,
    Map<CircuitWire, List<GridPoint>> routes,
  ) {
    /// The points next to each point that it has a wire to.
    final arms = <(String, GridPoint), Set<GridPoint>>{};
    for (final MapEntry(key: wire, value: corners) in routes.entries) {
      final node = document.nodeNames[wire.a]!;
      for (var i = 1; i < corners.length; ++i) {
        final points = [
          corners[i - 1],
          ..._between(corners[i - 1], corners[i]),
          corners[i],
        ];
        for (var j = 1; j < points.length; ++j) {
          arms.putIfAbsent((node, points[j]), () => {}).add(points[j - 1]);
          arms.putIfAbsent((node, points[j - 1]), () => {}).add(points[j]);
        }
      }
    }

    final leads = <(String, GridPoint), int>{};
    for (final MapEntry(key: terminal, value: point)
        in document.terminalPoints.entries)
      leads.update(
        (document.nodeNames[terminal]!, point),
        (count) => count + 1,
        ifAbsent: () => 1,
      );

    return {
      for (final key in {...arms.keys, ...leads.keys})
        if ((arms[key]?.length ?? 0) + (leads[key] ?? 0) >= 3) key.$2,
    };
  }
}
