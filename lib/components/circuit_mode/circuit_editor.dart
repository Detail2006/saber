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

/// What touches do in Circuit Mode, other than placing a part.
enum CircuitTool({required final String title, required final String hint}) {
  select(
    title: 'Select an area',
    hint: 'Drag around parts to select them together',
  ),

  /// Wires with square corners.
  wire(title: 'Wire', hint: 'Drag to draw a wire, or tap from point to point'),

  /// Wires at any angle.
  diagonalWire(
    title: 'Diagonal wire',
    hint:
        'Drag to draw a straight line at any angle, or tap from point to point',
  ),
  label(
    title: 'Label',
    hint: 'Tap a wire to name its node, or tap anywhere to write',
  ),
  erase(
    title: 'Erase parts',
    hint: 'Tap or drag over parts, wires and labels to delete them',
  ),
}

/// What's selected and being dragged while circuits are edited on the pages.
///
/// The circuits themselves are in [EditorPage.circuit], so that they're saved,
/// moved and undone with the rest of the page.
///
/// Places on a page are divided by its [CircuitDocument.scale] here, so that
/// they match [CircuitGeometry].
class CircuitEditor extends ChangeNotifier {
  new({required this.onEdit});

  final OnCircuitEdit onEdit;

  /// How far a touch can be from what it's meant for, on the screen.
  static const _touchRadius = 22.0;

  /// How far the eraser reaches while it's dragged, on the screen. This is
  /// small, so that it doesn't delete what's next to its path.
  static const _eraserRadius = 5.0;

  /// How far a pointer can move for it to still be a tap, on the screen.
  static const _tapSlop = 10.0;

  /// The page that was edited last. The selection is always on this page.
  EditorPage? get page => _page;
  EditorPage? _page;

  /// The part that the next tap on a page places.
  CircuitComponentType? get armed => _armed;
  CircuitComponentType? _armed;

  CircuitTool? get tool => _tool;
  CircuitTool? _tool;

  /// Where a new wire starts.
  GridPoint? get wireStart => _wireStart;
  GridPoint? _wireStart;

  /// The new wire that's being dragged.
  List<GridPoint>? get pendingWire => _pendingWire;
  List<GridPoint>? _pendingWire;

  /// The box that's being dragged around things to select them.
  Rect? get selectionArea => _selectionArea;
  Rect? _selectionArea;

  /// The ids of the parts, wires and labels that are selected.
  Set<String> get selection => _selection;
  Set<String> _selection = const {};

  /// The circuit while something is being dragged.
  CircuitDocument? _preview;

  /// What the drag does. It's called with where the pointer is.
  void Function(Offset point)? _onDrag;

  /// Where the wire that's being dragged starts.
  GridPoint? _dragStart;
  bool? _isHorizontalFirst;
  bool get isDragging => _onDrag != null;

  /// The pointers that are down, and the first of them.
  final _pointers = <int>{};
  ({EditorPage page, Offset point, double scale})? _down;
  var _canBeTap = false;

  ({String component, Duration time})? _lastTap;

  CircuitDocument circuitOf(EditorPage page) =>
      page == _page ? _preview ?? page.circuit : page.circuit;

  /// The part, wire or label that's selected, if it's the only one.
  CircuitComponent? get selectedComponent => _selection.length == 1
      ? _page?.circuit.componentById(_selection.single)
      : null;
  CircuitWire? get selectedWire => _selection.length == 1
      ? _page?.circuit.wireById(_selection.single)
      : null;
  CircuitLabel? get selectedLabel => _selection.length == 1
      ? _page?.circuit.labelById(_selection.single)
      : null;

  /// Chooses the part to place next, or none if it's already chosen.
  void arm(CircuitComponentType type) {
    final wasArmed = _armed == type;
    _clearSelection();
    _tool = null;
    if (!wasArmed) _armed = type;
    notifyListeners();
  }

  /// Chooses a tool, or none if it's already chosen.
  void chooseTool(CircuitTool tool) {
    final wasChosen = _tool == tool;
    _clearSelection();
    _tool = wasChosen ? null : tool;
    notifyListeners();
  }

  /// Forgets the selection, e.g. when leaving Circuit Mode.
  void reset() {
    _clearSelection();
    _clearDrag();
    _tool = null;
    _pointers.clear();
    _down = null;
    notifyListeners();
  }

  /// Call this when circuits have changed, e.g. after an undo.
  void onCircuitsChanged() {
    _selection = _selection.intersection(_page?.circuit.ids ?? const {});
    _wireStart = null;
    notifyListeners();
  }

  void changeComponent(CircuitComponent changed, {String? mergeKey}) {
    final page = _page;
    if (page == null) return;
    onEdit(page, page.circuit.update(changed), mergeKey: mergeKey);
  }

  /// Returns whether the name could be used.
  bool renameSelected(String name, {String? mergeKey}) {
    final page = _page, component = selectedComponent;
    if (page == null || component == null) return false;
    final renamed = page.circuit.rename(component.id, name);
    if (renamed == null) return false;
    _selection = {name};
    onEdit(page, renamed, mergeKey: mergeKey);
    return true;
  }

  void changeSelectedLabel(String text) {
    final page = _page, label = selectedLabel;
    if (page == null || label == null) return;
    onEdit(
      page,
      page.circuit.setLabel(label.id, text),
      mergeKey: 'text of ${label.id}',
    );
  }

  void rotateSelected() {
    if (selectedComponent case final component?)
      changeComponent(component.rotated());
  }

  void deleteSelected() {
    final page = _page;
    if (page == null || _selection.isEmpty) return;
    final ids = _selection;
    _clearSelection();
    onEdit(page, page.circuit.remove(ids));
    notifyListeners();
  }

  /// Copies what's selected, and selects the copies.
  void duplicateSelected() {
    final page = _page;
    if (page == null || _selection.isEmpty) return;
    final (circuit, copies) = page.circuit.duplicate(
      _selection,
      _keepOnPage(page, _selection, (x: 3, y: 3)),
    );
    _selection = copies;
    onEdit(page, circuit);
    notifyListeners();
  }

  /// Changes how big the circuit is, without moving its top left corner much.
  void resize(EditorPage page, double scale) {
    final circuit = page.circuit;
    if (circuit.scale == scale) return;
    final bounds = CircuitGeometry.boundsOfCircuit(circuit);
    var resized = circuit.copyWith(scale: scale);
    if (bounds != null) {
      // Moves it back onto the page if it doesn't fit there
      final size = bounds.size * (scale / circuit.scale);
      final corner = page.isBoard
          ? bounds.topLeft
          : Offset(
              max(0, min(bounds.left, page.size.width - size.width)),
              max(0, min(bounds.top, page.size.height - size.height)),
            );
      final after = CircuitGeometry.boundsOfCircuit(resized)!;
      resized = resized.shift(
        CircuitGeometry.toGrid((corner - after.topLeft) / scale),
      );
    }
    _page = page;
    onEdit(page, resized);
    notifyListeners();
  }

  /// Writes the voltages on the page, or removes them.
  void toggleVoltages(EditorPage page) {
    _page = page;
    final circuit = page.circuit;
    onEdit(page, circuit.copyWith(showsVoltages: !circuit.showsVoltages));
    notifyListeners();
  }

  void _clearSelection() {
    _armed = null;
    _wireStart = null;
    _selection = const {};
  }

  void _clearDrag() {
    _onDrag = null;
    _dragStart = null;
    _isHorizontalFirst = null;
    _pendingWire = null;
    _selectionArea = null;
    _preview = null;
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
    if (_pointers.length > 1) return;
    final circuitScale = page.circuit.scale;
    _down = (
      page: page,
      point: point / circuitScale,
      scale: scale * circuitScale,
    );
  }

  void onPointerMove(PointerMoveEvent event, Offset point) {
    final down = _down;
    if (down == null || !_canBeTap) return;
    final distance = (point / down.page.circuit.scale - down.point).distance;
    if (distance * down.scale > _tapSlop) _canBeTap = false;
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
    if (isDragging) {
      _clearDrag();
      notifyListeners();
    }
  }

  /// Whether the pointer that's down is on something that can be dragged.
  /// If not, the gesture should move the canvas.
  bool startDrag() {
    final down = _down;
    if (down == null || _pointers.length != 1) return false;
    final onDrag = _dragFor(down.page, down.point, down.scale);
    if (onDrag == null) return false;
    if (down.page != _page) {
      _selection = const {};
      _wireStart = null;
    }
    _page = down.page;
    _onDrag = onDrag;
    return true;
  }

  void Function(Offset point)? _dragFor(
    EditorPage page,
    Offset start,
    double scale,
  ) {
    final circuit = page.circuit;
    GridPoint offsetTo(Offset point) => CircuitGeometry.toGrid(point - start);

    if (_armed case final armed?)
      return (point) => _dragNewPart(page, armed, start, point);
    switch (_tool) {
      case .select:
        return (point) => _selectionArea = Rect.fromPoints(start, point);
      case .wire || .diagonalWire:
        _dragStart = _snap(page, start, scale);
        return (point) => _dragWire(page, point, scale);
      case .label:
        return null;
      case .erase:
        final erased = <String>{};
        var last = start;
        return (point) {
          // A fast swipe can skip over a wire between two events
          final steps = ((point - last).distance / 5).ceil();
          for (var i = 0; i <= steps; ++i) {
            final place = steps == 0
                ? point
                : Offset.lerp(last, point, i / steps)!;
            final left = _preview ?? circuit;
            final id = _erasableAt(left, place, _eraserRadius / scale);
            if (id == null) continue;
            erased.add(id);
            _preview = circuit.remove(erased);
          }
          last = point;
        };
      case null:
        break;
    }

    if (page == _page) {
      if (selectedWire case final wire?) {
        for (final (i, corner) in wire.points.indexed) {
          final place = CircuitGeometry.toPage(corner);
          if ((start - place).distance > _touchRadius / scale) continue;
          return (point) => _preview = circuit.moveCorner(
            wire.id,
            i,
            _snap(page, point, scale, except: wire.id),
          );
        }
        final line = CircuitGeometry.closestLine(start, wire);
        if (line.distance <= _touchRadius / scale)
          return (point) =>
              _preview = circuit.moveLine(wire.id, line.index, offsetTo(point));
      }
    }

    final hit = _hitTest(page, start, scale);
    if (page == _page && _selection.length > 1 && _selection.contains(hit.id)) {
      final ids = _selection;
      return (point) =>
          _preview = circuit.move(ids, _keepOnPage(page, ids, offsetTo(point)));
    }
    if (hit.component?.id ?? hit.label?.id case final id?)
      return (point) {
        _clearSelection();
        _preview = circuit.move({id}, _keepOnPage(page, {id}, offsetTo(point)));
      };
    if (hit.terminal case final terminal?) {
      _dragStart = circuit.terminalPoints[terminal];
      return (point) => _dragWire(page, point, scale);
    }
    return null;
  }

  /// [point] is on [page].
  void updateDrag(Offset point) {
    final page = _page, down = _down;
    if (page == null || down == null || !isDragging || _canBeTap) return;
    _onDrag!(point / page.circuit.scale);
    notifyListeners();
  }

  void endDrag() {
    final page = _page;
    final preview = _preview, wire = _pendingWire, area = _selectionArea;
    _clearDrag();
    if (page == null) return;

    if (preview != null) {
      if (_armed != null) {
        // So that its value can be typed straight away
        _clearSelection();
        _selection = {preview.components.last.id};
      }
      onEdit(page, preview);
    } else if (wire != null) {
      _wireStart = null;
      onEdit(page, page.circuit.addWire(wire));
    } else if (area != null) {
      _tool = null;
      _selection = _itemsIn(page.circuit, area);
    }
    notifyListeners();
  }

  void _dragNewPart(
    EditorPage page,
    CircuitComponentType type,
    Offset start,
    Offset point,
  ) {
    final from = _clamp(page, CircuitGeometry.toGrid(start));
    final to = _clamp(page, CircuitGeometry.toGrid(point));
    if (!type.isStraight) {
      _preview = page.circuit.add(type, to);
      return;
    }
    final length = sqrt(pow(to.x - from.x, 2) + pow(to.y - from.y, 2));
    _preview = length < CircuitComponent.minLength
        ? page.circuit.add(type, from)
        : page.circuit.addBetween(type, from, to);
  }

  void _dragWire(EditorPage page, Offset point, double scale) {
    final start = _dragStart!;
    final end = _snap(page, point, scale);
    if (end == start) {
      _isHorizontalFirst = null;
      _pendingWire = null;
      return;
    }
    // The way that it started stays, even if it goes further the other way
    _isHorizontalFirst ??= (end.x - start.x).abs() >= (end.y - start.y).abs();
    if (_tool == null && page.circuit.terminalPoints.containsValue(end)) {
      _pendingWire = CircuitRouter.route(page.circuit, start, end);
    } else {
      _pendingWire = _line(start, end, isHorizontalFirst: _isHorizontalFirst!);
    }
  }

  List<GridPoint> _line(
    GridPoint start,
    GridPoint end, {
    bool? isHorizontalFirst,
  }) => _tool == .diagonalWire
      ? [start, end]
      : CircuitWire.squareLine(
          start,
          end,
          isHorizontalFirst:
              isHorizontalFirst ??
              (end.x - start.x).abs() >= (end.y - start.y).abs(),
        );

  GridPoint _clamp(EditorPage page, GridPoint point) =>
      CircuitGeometry.clamp(point, page.size / page.circuit.scale);

  /// Makes [offset] smaller, so that what's moved stays on the page.
  GridPoint _keepOnPage(EditorPage page, Set<String> ids, GridPoint offset) {
    final circuit = page.circuit;
    var (:x, :y) = offset;
    for (final point in [
      for (final component in circuit.components)
        if (ids.contains(component.id)) component.position,
      for (final wire in circuit.wires)
        if (ids.contains(wire.id)) ...wire.points,
      for (final label in circuit.labels)
        if (ids.contains(label.id)) label.position,
    ]) {
      final moved = _clamp(page, addGridPoints(point, (x: x, y: y)));
      x = moved.x - point.x;
      y = moved.y - point.y;
    }
    return (x: x, y: y);
  }

  static Set<String> _itemsIn(CircuitDocument circuit, Rect area) => {
    for (final component in circuit.components)
      if (area.overlaps(CircuitGeometry.bodyOf(component))) component.id,
    for (final wire in circuit.wires)
      if (wire.points.every(
        (point) => area.contains(CircuitGeometry.toPage(point)),
      ))
        wire.id,
    for (final label in circuit.labels)
      if (area.overlaps(CircuitGeometry.textRectOf(label))) label.id,
  };

  void _onTap(EditorPage page, Offset point, double scale, Duration time) {
    final lastTap = _lastTap;
    _lastTap = null;

    if (page != _page) {
      _wireStart = null;
      _selection = const {};
    }
    _page = page;

    if (_tool case .wire || .diagonalWire) {
      _tapWithWire(page, point, scale);
      notifyListeners();
      return;
    }
    if (_tool == .erase) {
      final id = _erasableAt(page.circuit, point, _tapSlop / scale);
      if (id != null) onEdit(page, page.circuit.remove({id}));
      notifyListeners();
      return;
    }

    final circuit = page.circuit;
    final hit = _hitTest(page, point, scale);
    if (_armed case final armed? when hit.component == null) {
      final added = circuit.add(
        armed,
        _clamp(page, CircuitGeometry.toGrid(point)),
      );
      _clearSelection();
      // So that its value can be typed straight away
      _selection = {added.components.last.id};
      onEdit(page, added);
    } else if (hit.component case final component?) {
      _clearSelection();
      _selection = {component.id};
      if (lastTap?.component == component.id &&
          time - lastTap!.time < kDoubleTapTimeout) {
        rotateSelected();
      } else {
        _lastTap = (component: component.id, time: time);
      }
    } else if (_tool == .label && hit.label == null) {
      final added = circuit.addLabel(_snap(page, point, scale));
      _selection = {added.labels.last.id};
      onEdit(page, added);
    } else if (_wireStart case final start?
        when hit.terminal != null || hit.wire != null) {
      final end = _snap(page, point, scale);
      _clearSelection();
      onEdit(
        page,
        circuit.addWire(
          hit.terminal != null && start != end
              ? CircuitRouter.route(circuit, start, end)
              : _line(start, end),
        ),
      );
    } else if (hit.terminal case final terminal?) {
      _clearSelection();
      _wireStart = circuit.terminalPoints[terminal];
    } else {
      _clearSelection();
      if (hit.id case final id?) _selection = {id};
    }
    notifyListeners();
  }

  /// Every tap adds a straight or a square line, until it ends on something.
  void _tapWithWire(EditorPage page, Offset point, double scale) {
    final start = _wireStart, end = _snap(page, point, scale);
    if (start == null) {
      _selection = const {};
      _wireStart = end;
      return;
    }
    if (start == end) {
      _wireStart = null;
      return;
    }
    final circuit = page.circuit;
    final isConnected =
        circuit.terminalPoints.containsValue(end) ||
        circuit.wires.any((wire) => wire.contains(end));
    onEdit(page, circuit.addWire(_line(start, end)));
    _wireStart = isConnected ? null : end;
  }

  /// The grid point for something that's put at [point]. It's on a terminal or
  /// a wire if one is close.
  GridPoint _snap(
    EditorPage page,
    Offset point,
    double scale, {
    String? except,
  }) {
    final circuit = page.circuit;
    const gridSize = CircuitGeometry.gridSize;
    double distanceTo(GridPoint place) =>
        (point - CircuitGeometry.toPage(place)).distance;

    GridPoint? closest;
    var closestDistance = min(_touchRadius / scale, gridSize * 1.4);
    void consider(GridPoint place) {
      final distance = distanceTo(place);
      if (distance > closestDistance) return;
      closest = place;
      closestDistance = distance;
    }

    circuit.terminalPoints.values.forEach(consider);
    if (closest != null) return closest!;

    closestDistance = min(_touchRadius / scale, gridSize * 0.8);
    for (final wire in circuit.wires) {
      if (wire.id == except) continue;
      final line = CircuitGeometry.closestLine(point, wire);
      if (line.distance > closestDistance) continue;
      CircuitWire.pointsBetween(
        wire.points[line.index],
        wire.points[line.index + 1],
      ).forEach(consider);
    }
    return closest ?? _clamp(page, CircuitGeometry.toGrid(point));
  }

  /// Finds what's at [point]. At most one of these isn't null, and it's [id]
  /// unless it's a terminal.
  ({
    String? id,
    CircuitComponent? component,
    CircuitTerminal? terminal,
    CircuitLabel? label,
    CircuitWire? wire,
  })
  _hitTest(EditorPage page, Offset point, double scale) {
    var component = _componentAt(page, point, scale);
    final terminal = _terminalAt(page, point, scale);
    if (terminal != null && component != null) {
      // Small symbols are close to their terminals, so choose the closest
      final center = CircuitGeometry.bodyOf(component).center;
      if (terminal.$2 < (point - center).distance) component = null;
    }
    final isFound = component != null || terminal != null;
    final label = isFound ? null : _labelAt(page, point, scale);
    final wire = isFound || label != null ? null : _wireAt(page, point, scale);
    return (
      id: component?.id ?? label?.id ?? wire?.id,
      component: component,
      terminal: component == null ? terminal?.$1 : null,
      label: label,
      wire: wire,
    );
  }

  /// The id of what the eraser deletes at [point], or null if nothing is
  /// closer than [radius].
  static String? _erasableAt(
    CircuitDocument circuit,
    Offset point,
    double radius,
  ) {
    for (final component in circuit.components.reversed)
      if (CircuitGeometry.bodyOf(component).inflate(radius).contains(point))
        return component.id;
    for (final label in circuit.labels.reversed)
      if (CircuitGeometry.textRectOf(label).inflate(radius).contains(point))
        return label.id;
    String? closest;
    var closestDistance = radius;
    for (final wire in circuit.wires) {
      final (:distance, index: _) = CircuitGeometry.closestLine(point, wire);
      if (distance > closestDistance) continue;
      closest = wire.id;
      closestDistance = distance;
    }
    return closest;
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

  CircuitLabel? _labelAt(EditorPage page, Offset point, double scale) {
    CircuitLabel? closest;
    var closestDistance = double.infinity;
    for (final label in page.circuit.labels) {
      final rect = CircuitGeometry.textRectOf(label);
      final distance = (point - rect.center).distance;
      if (!rect.inflate(_touchRadius / 2 / scale).contains(point)) continue;
      if (distance >= closestDistance) continue;
      closest = label;
      closestDistance = distance;
    }
    return closest;
  }

  CircuitWire? _wireAt(EditorPage page, Offset point, double scale) {
    CircuitWire? closest;
    var closestDistance = _touchRadius / scale;
    for (final wire in page.circuit.wires) {
      final (:distance, index: _) = CircuitGeometry.closestLine(point, wire);
      if (distance > closestDistance) continue;
      closest = wire;
      closestDistance = distance;
    }
    return closest;
  }
}
