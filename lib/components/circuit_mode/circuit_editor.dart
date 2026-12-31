import 'dart:math';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';
import 'package:saber/components/circuit_mode/circuit_painter.dart';
import 'package:saber/components/circuit_mode/circuit_router.dart';
import 'package:saber/data/editor/page.dart';

/// Called with a page's new circuit. Edits in a row with the same [mergeKey]
/// should be undone together, e.g. the digits of a value.
typedef OnCircuitEdit = void Function(
  EditorPage page,
  CircuitDocument circuit, {
  String? mergeKey,
});

/// What's selected and being dragged while circuits are edited on the pages.
///
/// The circuits themselves are in [EditorPage.circuit], so that they're saved,
/// moved and undone with the rest of the page.
class CircuitEditor extends ChangeNotifier {
  new({required this.onEdit});

  final OnCircuitEdit onEdit;

  /// How far a touch can be from what it's meant for, on the screen.
  static const _touchRadius = 22.0;

  /// How far a pointer can move for it to still be a tap, on the screen.
  static const _tapSlop = 10.0;

  /// The page that was edited last. The selection is always on this page.
  EditorPage? get page => _page;
  EditorPage? _page;

  /// The part that the next tap on a page places.
  CircuitComponentType? get armed => _armed;
  CircuitComponentType? _armed;

  /// The terminal that a new wire starts from.
  CircuitTerminal? get wireStart => _wireFrom ?? _wireStart;
  CircuitTerminal? _wireStart;

  /// Where the wire that's being dragged ends, on the page.
  Offset? get wireEnd => _wireEnd;
  Offset? _wireEnd;

  String? get selectedComponent => _selectedComponent;
  String? _selectedComponent;

  CircuitWire? get selectedWire => _selectedWire;
  CircuitWire? _selectedWire;

  /// The circuit while a component is being dragged.
  CircuitDocument? _preview;
  CircuitLayout? _previewLayout;

  /// The component or the terminal that's being dragged.
  String? _dragged;
  CircuitTerminal? _wireFrom;
  var _dragScale = 1.0;
  var _isDragging = false;
  bool get isDragging => _isDragging;

  /// The pointers that are down, and the first of them.
  final _pointers = <int>{};
  ({EditorPage page, Offset point, double scale})? _down;
  var _canBeTap = false;

  ({String component, Duration time})? _lastTap;

  CircuitDocument circuitOf(EditorPage page) =>
      page == _page ? _preview ?? page.circuit : page.circuit;

  CircuitLayout layoutOf(EditorPage page) =>
      page == _page ? _previewLayout ?? page.circuitLayout : page.circuitLayout;

  /// The node of the wire that's selected.
  CircuitNode? get selectedNode {
    final page = _page, wire = _selectedWire;
    if (page == null || wire == null) return null;
    for (final node in page.circuit.nodes)
      if (node.terminals.contains(wire.a)) return node;
    return null;
  }

  /// Chooses the part to place next, or none if it's already chosen.
  void arm(CircuitComponentType type) {
    final wasArmed = _armed == type;
    _clearSelection();
    if (!wasArmed) _armed = type;
    notifyListeners();
  }

  /// Forgets the selection, e.g. when leaving Circuit Mode.
  void reset() {
    _clearSelection();
    _clearDrag();
    _pointers.clear();
    _down = null;
    notifyListeners();
  }

  /// Call this when circuits have changed, e.g. after an undo.
  void onCircuitsChanged() {
    final circuit = _page?.circuit;
    if (circuit?.componentById(_selectedComponent) == null)
      _selectedComponent = null;
    if (!(circuit?.wires.contains(_selectedWire) ?? false))
      _selectedWire = null;
    if (!(circuit?.terminalPoints.containsKey(_wireStart) ?? false))
      _wireStart = null;
    notifyListeners();
  }

  void changeComponent(CircuitComponent changed, {String? mergeKey}) {
    final page = _page;
    if (page == null) return;
    onEdit(page, page.circuit.update(changed), mergeKey: mergeKey);
  }

  void rotateSelected() {
    final component = _page?.circuit.componentById(_selectedComponent);
    if (component == null) return;
    changeComponent(
      component.copyWith(quarterTurns: component.quarterTurns + 1),
    );
  }

  void deleteSelected() {
    final page = _page, id = _selectedComponent, wire = _selectedWire;
    if (page == null) return;
    if (id != null) {
      onEdit(page, page.circuit.remove(id));
    } else if (wire != null) {
      onEdit(page, page.circuit.disconnect(wire));
    }
  }

  void _clearSelection() {
    _armed = null;
    _wireStart = null;
    _selectedComponent = null;
    _selectedWire = null;
  }

  void _clearDrag() {
    _isDragging = false;
    _dragged = null;
    _wireFrom = null;
    _wireEnd = null;
    _preview = null;
    _previewLayout = null;
  }

  // Taps are found here instead of with a gesture recognizer, since the canvas
  // can claim a gesture after a very small movement.

  /// [point] is on the page, and [scale] is the size of the page on the screen.
  void onPointerDown(
    PointerDownEvent event,
    EditorPage page,
    Offset point,
    double scale,
  ) {
    _canBeTap = _pointers.isEmpty && event.buttons == kPrimaryButton;
    _pointers.add(event.pointer);
    if (_pointers.length == 1) _down = (page: page, point: point, scale: scale);
  }

  void onPointerMove(PointerMoveEvent event, Offset point) {
    final down = _down;
    if (down == null || !_canBeTap) return;
    if ((point - down.point).distance * down.scale > _tapSlop)
      _canBeTap = false;
  }

  void onPointerUp(PointerUpEvent event) {
    final down = _down;
    _pointers.remove(event.pointer);
    if (_pointers.isNotEmpty || down == null) return;
    _down = null;
    if (!_canBeTap) return;
    _clearDrag();
    _onTap(down.page, down.point, down.scale, event.timeStamp);
  }

  void onPointerCancel(PointerCancelEvent event) {
    _pointers.remove(event.pointer);
    _canBeTap = false;
    if (_pointers.isEmpty) _down = null;
    if (_isDragging) {
      _clearDrag();
      notifyListeners();
    }
  }

  /// Whether the pointer that's down is on something that can be dragged.
  /// If not, the gesture should move the canvas.
  bool startDrag() {
    final down = _down;
    if (down == null || _pointers.length != 1) return false;
    final hit = _hitTest(down.page, down.point, down.scale);
    if (hit.component == null && hit.terminal == null) return false;

    if (down.page != _page) _clearSelection();
    _page = down.page;
    _isDragging = true;
    _dragScale = down.scale;
    _dragged = hit.component?.id;
    _wireFrom = hit.component == null ? hit.terminal : null;
    return true;
  }

  /// [point] is on [page].
  void updateDrag(Offset point) {
    final page = _page, down = _down;
    if (page == null || down == null || !_isDragging || _canBeTap) return;

    if (_wireFrom != null) {
      _clearSelection();
      _wireEnd = point;
      notifyListeners();
      return;
    }

    final component = page.circuit.componentById(_dragged);
    if (component == null) return;
    final offset = (point - down.point) / CircuitGeometry.gridSize;
    final position = CircuitGeometry.clamp((
      x: component.position.x + offset.dx.round(),
      y: component.position.y + offset.dy.round(),
    ), page.size);
    if (circuitOf(page).componentById(_dragged)?.position == position) return;

    _clearSelection();
    final preview = page.circuit.update(component.copyWith(position: position));
    // The other wires stay where they are until the end
    _previewLayout = CircuitLayout.route(
      preview,
      keep: {
        for (final MapEntry(key: wire, value: route) in layoutOf(
          page,
        ).routes.entries)
          if (wire.a.component != component.id &&
              wire.b.component != component.id)
            wire: route,
      },
    );
    _preview = preview;
    notifyListeners();
  }

  void endDrag() {
    final page = _page, preview = _preview;
    final wireFrom = _wireFrom, wireEnd = _wireEnd;
    final id = _dragged;
    final scale = _dragScale;
    _clearDrag();
    if (page == null) return;

    if (preview != null) {
      final hasMoved =
          preview.componentById(id)?.position !=
          page.circuit.componentById(id)?.position;
      if (hasMoved) onEdit(page, preview);
    } else if (wireFrom != null && wireEnd != null) {
      final hit = _hitTest(page, wireEnd, scale);
      final target =
          _terminalAt(page, wireEnd, scale)?.$1 ??
          (hit.wire == null ? null : _closestEnd(page, hit.wire!, wireEnd));
      if (target != null) onEdit(page, page.circuit.connect(wireFrom, target));
    }
    notifyListeners();
  }

  void _onTap(EditorPage page, Offset point, double scale, Duration time) {
    final lastTap = _lastTap;
    _lastTap = null;

    // A wire can't go to another page
    if (page != _page) _wireStart = null;
    _page = page;

    final circuit = page.circuit;
    final hit = _hitTest(page, point, scale);
    if (_armed case final armed? when hit.component == null) {
      final id = circuit.nextId(armed);
      _clearSelection();
      onEdit(
        page,
        circuit.add(armed, CircuitGeometry.toGrid(point, page.size)),
      );
      // So that its value can be typed straight away
      if (armed.units.isNotEmpty) _selectedComponent = id;
    } else if (hit.component case final component?) {
      _clearSelection();
      _selectedComponent = component.id;
      if (lastTap?.component == component.id &&
          time - lastTap!.time < kDoubleTapTimeout) {
        rotateSelected();
      } else {
        _lastTap = (component: component.id, time: time);
      }
    } else if (hit.terminal case final terminal?) {
      _tapTerminal(page, terminal);
    } else if (hit.wire case final wire? when _wireStart != null) {
      // Any end will do, since they're all the same node
      _tapTerminal(page, _closestEnd(page, wire, point));
    } else {
      _clearSelection();
      _selectedWire = hit.wire;
    }
    notifyListeners();
  }

  void _tapTerminal(EditorPage page, CircuitTerminal terminal) {
    final start = _wireStart;
    _clearSelection();
    if (start == null) {
      _wireStart = terminal;
    } else {
      onEdit(page, page.circuit.connect(start, terminal));
    }
  }

  /// Finds what's at [point]. At most one of these isn't null.
  ({CircuitComponent? component, CircuitTerminal? terminal, CircuitWire? wire})
  _hitTest(EditorPage page, Offset point, double scale) {
    var component = _componentAt(page, point, scale);
    final terminal = _terminalAt(page, point, scale);
    if (terminal != null && component != null) {
      // Small symbols are close to their terminals, so choose the closest
      final center = CircuitGeometry.bodyOf(component).center;
      if (terminal.$2 < (point - center).distance) component = null;
    }
    return (
      component: component,
      terminal: component == null ? terminal?.$1 : null,
      wire: component == null && terminal == null
          ? _wireAt(page, point, scale)
          : null,
    );
  }

  CircuitComponent? _componentAt(EditorPage page, Offset point, double scale) {
    final radius = _touchRadius / scale;
    CircuitComponent? closest;
    var closestDistance = double.infinity;
    for (final component in page.circuit.components) {
      final body = CircuitGeometry.bodyOf(component);
      final target = Rect.fromCenter(
        center: body.center,
        width: max(body.width, radius * 2),
        height: max(body.height, radius * 2),
      );
      final distance = (point - body.center).distance;
      if (!target.contains(point) || distance >= closestDistance) continue;
      closest = component;
      closestDistance = distance;
    }
    return closest;
  }

  (CircuitTerminal, double)? _terminalAt(
    EditorPage page,
    Offset point,
    double scale,
  ) {
    (CircuitTerminal, double)? closest;
    var closestDistance = _touchRadius / scale;
    for (final MapEntry(key: terminal, value: place)
        in page.circuit.terminalPoints.entries) {
      final distance = (point - CircuitGeometry.toPage(place)).distance;
      if (distance > closestDistance) continue;
      closest = (terminal, distance);
      closestDistance = distance;
    }
    return closest;
  }

  CircuitWire? _wireAt(EditorPage page, Offset point, double scale) {
    CircuitWire? closest;
    var closestDistance = _touchRadius / scale;
    for (final MapEntry(key: wire, value: route)
        in page.circuitLayout.routes.entries) {
      final distance = CircuitGeometry.distanceToWire(point, route);
      if (distance > closestDistance) continue;
      closest = wire;
      closestDistance = distance;
    }
    return closest;
  }

  CircuitTerminal _closestEnd(EditorPage page, CircuitWire wire, Offset point) {
    double distanceTo(CircuitTerminal terminal) =>
        (CircuitGeometry.toPage(page.circuit.terminalPoints[terminal]!) - point)
            .distance;
    return distanceTo(wire.a) <= distanceTo(wire.b) ? wire.a : wire.b;
  }
}
