import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/circuit_mode/circuit_controls.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';
import 'package:saber/components/circuit_mode/circuit_painter.dart';
import 'package:saber/components/circuit_mode/circuit_router.dart';
import 'package:saber/components/circuit_mode/circuit_store.dart';

/// Draws a circuit on top of a note.
///
/// This should stay mounted, since it keeps its state while it isn't active.
class CircuitModeOverlay extends StatefulWidget {
  const new({
    super.key,
    required this.isActive,
    required this.onNetlistChanged,
    this.notePath,
  });

  /// If false, nothing is drawn and all input goes to what's below.
  final bool isActive;

  /// Called with the netlist that CONTRACT.md describes when it has changed.
  final ValueChanged<Map<String, dynamic>> onNetlistChanged;

  /// The path of the note, including its extension.
  /// If null, the circuit is only kept in memory.
  final String? notePath;

  @override
  State<CircuitModeOverlay> createState() => _CircuitModeOverlayState();
}

class _CircuitModeOverlayState extends State<CircuitModeOverlay> {
  static final log = Logger('CircuitModeOverlay');

  static const _minScale = 0.4, _maxScale = 4.0;

  /// How far a tap can be from what it's meant for, on the screen.
  static const _touchRadius = 22.0;

  final _history = CircuitHistory();
  final _transformation = TransformationController();

  /// The circuit while a component is being dragged.
  CircuitDocument? _preview;
  CircuitDocument get _document => _preview ?? _history.current;

  var _layout = const CircuitLayout();

  /// The last netlist that was reported, as text.
  var _reported = jsonEncode(CircuitDocument().toNetlistJson());

  var _isLoading = false;
  var _loadFailed = false;
  var _saveFailed = false;

  /// The part that the next tap on the grid places.
  CircuitComponentType? _armed;

  /// The terminal that a new wire starts from.
  CircuitTerminal? _wireStart;
  String? _selectedComponent;
  CircuitWire? _selectedWire;

  /// Shows for a moment, e.g. after copying.
  String? _message;
  Timer? _messageTimer;

  /// The component that was just tapped, in case it's the start of a double tap.
  String? _justTapped;
  Timer? _doubleTapTimer;

  final _pointers = <int>{};
  String? _dragged;
  var _dragStart = Offset.zero;

  Size? _viewport;
  var _shouldFit = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CircuitModeOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.notePath != oldWidget.notePath)
      _load(keepUnsaved: oldWidget.notePath == null);
    if (oldWidget.isActive && !widget.isActive) {
      _clearSelection();
      _clearMessage();
      _pointers.clear();
      _preview = null;
      _dragged = null;
      _layout = CircuitLayout.route(_document);
    }
  }

  @override
  void dispose() {
    // Every edit is already being saved, so there's nothing to write here
    _messageTimer?.cancel();
    _doubleTapTimer?.cancel();
    _transformation.dispose();
    super.dispose();
  }

  /// If [keepUnsaved] is true, the current circuit stays if there's no saved one.
  Future<void> _load({bool keepUnsaved = false}) async {
    final notePath = widget.notePath;
    _loadFailed = false;
    _saveFailed = false;
    _isLoading = notePath != null;
    if (notePath == null) return;

    CircuitDocument? document;
    var failed = false;
    try {
      document = await CircuitStore.load(notePath);
    } catch (e, st) {
      log.warning('Could not load the circuit', e, st);
      failed = true;
    }
    if (!mounted || widget.notePath != notePath) return;

    if (keepUnsaved && document == null && !failed && !_document.isEmpty) {
      setState(() => _isLoading = false);
      await _save();
      return;
    }

    setState(() {
      _isLoading = false;
      _loadFailed = failed;
      _clearSelection();
      _history.reset(document ?? CircuitDocument());
      _layout = CircuitLayout.route(_document);
    });
    _report();
    if (widget.isActive && _viewport != null) {
      _fit();
    } else {
      _shouldFit = true;
    }
  }

  Future<void> _save() async {
    final notePath = widget.notePath;
    // Don't replace a file that we couldn't read
    if (notePath == null || _loadFailed) return;

    var failed = false;
    try {
      await CircuitStore.save(notePath, _history.current);
    } catch (e, st) {
      log.severe('Could not save the circuit', e, st);
      failed = true;
    }
    if (mounted && widget.notePath == notePath && failed != _saveFailed)
      setState(() => _saveFailed = failed);
  }

  void _report() {
    final netlist = _document.toNetlistJson();
    final text = jsonEncode(netlist);
    if (text == _reported) return;
    _reported = text;
    widget.onNetlistChanged(netlist);
  }

  void _edit(CircuitDocument document, {String? mergeKey}) {
    if (_isLoading || document == _history.current) return;
    setState(() {
      _clearMessage();
      _history.push(document, mergeKey: mergeKey);
      _onHistoryChanged();
    });
    _save();
    _report();
  }

  void _undoOrRedo(VoidCallback action) {
    setState(() {
      action();
      _clearMessage();
      _onHistoryChanged();
    });
    _save();
    _report();
  }

  /// Updates what depends on the circuit. Call this in [setState].
  void _onHistoryChanged() {
    _preview = null;
    _layout = CircuitLayout.route(_document);
    if (_document.componentById(_selectedComponent) == null)
      _selectedComponent = null;
    if (!_document.wires.contains(_selectedWire)) _selectedWire = null;
    if (!_document.terminalPoints.containsKey(_wireStart)) _wireStart = null;
  }

  void _clearSelection() {
    _armed = null;
    _wireStart = null;
    _selectedComponent = null;
    _selectedWire = null;
    _justTapped = null;
    _history.endMerge();
  }

  void _clearMessage() {
    _message = null;
    _messageTimer?.cancel();
  }

  void _showMessage(String message) {
    setState(() {
      _clearMessage();
      _message = message;
    });
    _messageTimer = Timer(
      const Duration(seconds: 3),
      () => setState(_clearMessage),
    );
  }

  double get _scale => _transformation.value.getMaxScaleOnAxis();

  CircuitComponent? _componentAt(Offset point) {
    final radius = _touchRadius / _scale;
    CircuitComponent? closest;
    var closestDistance = double.infinity;
    for (final component in _document.components) {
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

  (CircuitTerminal, double)? _terminalAt(Offset point) {
    (CircuitTerminal, double)? closest;
    var closestDistance = _touchRadius / _scale;
    for (final MapEntry(key: terminal, value: place)
        in _document.terminalPoints.entries) {
      final distance = (point - CircuitGeometry.toBoard(place)).distance;
      if (distance > closestDistance) continue;
      closest = (terminal, distance);
      closestDistance = distance;
    }
    return closest;
  }

  CircuitWire? _wireAt(Offset point) {
    CircuitWire? closest;
    var closestDistance = _touchRadius / _scale;
    for (final MapEntry(key: wire, value: route) in _layout.routes.entries) {
      final distance = CircuitGeometry.distanceToWire(point, route);
      if (distance > closestDistance) continue;
      closest = wire;
      closestDistance = distance;
    }
    return closest;
  }

  void _onTap(Offset point) {
    if (_isLoading) return;
    final justTapped = _justTapped;
    _justTapped = null;

    var component = _componentAt(point);
    final terminal = _terminalAt(point);
    if (terminal != null && component != null) {
      // Small symbols are close to their terminals, so choose the closest
      final center = CircuitGeometry.bodyOf(component).center;
      if (terminal.$2 < (point - center).distance) component = null;
    }

    if (_armed case final armed? when component == null) {
      setState(_clearSelection);
      _edit(_document.add(armed, CircuitGeometry.toGrid(point)));
    } else if (component != null) {
      _onTapComponent(component.id, isDoubleTap: component.id == justTapped);
    } else if (terminal != null) {
      _onTapTerminal(terminal.$1);
    } else {
      final wire = _wireAt(point);
      final wireStart = _wireStart;
      if (wire != null && wireStart != null) {
        // Any end will do, since they're all the same node
        _onTapTerminal(_closestEnd(wire, point));
      } else {
        setState(() {
          _clearSelection();
          _selectedWire = wire;
        });
      }
    }
  }

  CircuitTerminal _closestEnd(CircuitWire wire, Offset point) {
    double distanceTo(CircuitTerminal terminal) =>
        (CircuitGeometry.toBoard(_document.terminalPoints[terminal]!) - point)
            .distance;
    return distanceTo(wire.a) <= distanceTo(wire.b) ? wire.a : wire.b;
  }

  void _onTapComponent(String id, {required bool isDoubleTap}) {
    setState(() {
      _clearSelection();
      _selectedComponent = id;
    });
    if (isDoubleTap) {
      _rotate(id);
      return;
    }
    // The first tap has already done its part, so there's no need to wait
    _justTapped = id;
    _doubleTapTimer?.cancel();
    _doubleTapTimer = Timer(kDoubleTapTimeout, () => _justTapped = null);
  }

  void _onTapTerminal(CircuitTerminal terminal) {
    final start = _wireStart;
    setState(() {
      _clearSelection();
      if (start == null) _wireStart = terminal;
    });
    if (start != null) _edit(_document.connect(start, terminal));
  }

  void _rotate(String id) {
    final component = _document.componentById(id);
    if (component == null) return;
    _edit(
      _document.update(
        component.copyWith(quarterTurns: component.quarterTurns + 1),
      ),
    );
  }

  /// Whether a touch at [point] can become a drag of a component.
  bool _canDrag(Offset point) {
    if (_isLoading || _pointers.length > 1) return false;
    final component = _componentAt(point);
    if (component == null) return false;
    _dragged = component.id;
    _dragStart = point;
    return true;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final component = _history.current.componentById(_dragged);
    if (component == null) return;
    final offset =
        (details.localPosition - _dragStart) / CircuitGeometry.gridSize;
    final position = CircuitGeometry.clamp((
      x: component.position.x + offset.dx.round(),
      y: component.position.y + offset.dy.round(),
    ));
    if (_document.componentById(_dragged)?.position == position) return;

    setState(() {
      _clearSelection();
      final preview = _history.current.update(
        component.copyWith(position: position),
      );
      _preview = preview;
      // The other wires stay where they are until the end
      _layout = CircuitLayout.route(
        preview,
        keep: {
          for (final MapEntry(key: wire, value: route)
              in _layout.routes.entries)
            if (wire.a.component != component.id &&
                wire.b.component != component.id)
              wire: route,
        },
      );
    });
  }

  void _onDragEnd() {
    final preview = _preview, id = _dragged;
    _dragged = null;
    if (preview == null) return;
    final hasMoved =
        preview.componentById(id)?.position !=
        _history.current.componentById(id)?.position;
    if (hasMoved) {
      _edit(preview);
    } else {
      _onDragCancel();
    }
  }

  void _onDragCancel() {
    _dragged = null;
    if (_preview == null || !mounted) return;
    setState(() {
      _preview = null;
      _layout = CircuitLayout.route(_document);
    });
  }

  /// Shows the whole circuit, or the middle of the board if it's empty.
  void _fit() {
    final viewport = _viewport;
    if (viewport == null) return;
    _shouldFit = false;

    Rect? bounds;
    for (final component in _document.components) {
      final rect = CircuitGeometry.boundsOf(component);
      bounds = bounds?.expandToInclude(rect) ?? rect;
    }
    for (final route in _layout.routes.values) {
      for (final corner in route) {
        final point = CircuitGeometry.toBoard(corner);
        bounds = bounds?.expandToInclude(
          Rect.fromCircle(center: point, radius: 0),
        );
      }
    }

    // Leave space for the labels and the dock
    final area = Rect.fromLTRB(
      0,
      0,
      viewport.width,
      max(1, viewport.height - CircuitDock.height),
    );
    final padded = bounds?.inflate(60);
    final scale = padded == null
        ? 1.0
        : min(
            area.width / padded.width,
            area.height / padded.height,
          ).clamp(_minScale, 1.5);
    final offset =
        area.center - (padded?.center ?? CircuitGeometry.origin) * scale;
    _transformation.value = Matrix4.identity()
      ..translateByDouble(offset.dx, offset.dy, 0, 1)
      ..scaleByDouble(scale, scale, scale, 1);
  }

  Future<void> _copySpice() async {
    try {
      await Clipboard.setData(ClipboardData(text: _document.toSpiceNetlist()));
    } catch (e, st) {
      log.warning('Could not copy the netlist', e, st);
      if (mounted) _showMessage("Couldn't copy the netlist");
      return;
    }
    if (mounted) _showMessage('SPICE netlist copied');
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isActive) return const SizedBox.shrink();

    return Material(
      color: ColorScheme.of(context).surface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _viewport = constraints.biggest;
          if (_shouldFit && !_isLoading) {
            // The viewer isn't listening yet, so this is fine during a build
            _fit();
          }
          return Stack(
            fit: .expand,
            children: [
              _buildBoard(context, constraints.biggest),
              Align(
                alignment: .topCenter,
                child: IgnorePointer(child: _buildHints(context)),
              ),
              ?_buildPopover(context),
              Align(
                alignment: .bottomCenter,
                child: SafeArea(
                  minimum: const .all(CircuitDock.margin),
                  child: CircuitDock(
                    armed: _armed,
                    onArm: (type) => setState(() {
                      final wasArmed = _armed == type;
                      _clearSelection();
                      if (!wasArmed) _armed = type;
                    }),
                    onUndo: _history.canUndo
                        ? () => _undoOrRedo(_history.undo)
                        : null,
                    onRedo: _history.canRedo
                        ? () => _undoOrRedo(_history.redo)
                        : null,
                    onFit: _document.isEmpty ? null : _fit,
                    onCopySpice: _document.isEmpty ? null : _copySpice,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildBoard(BuildContext context, Size viewport) {
    final node = _selectedNode;
    return InteractiveViewer(
      transformationController: _transformation,
      constrained: false,
      minScale: _minScale,
      maxScale: _maxScale,
      child: RawGestureDetector(
        behavior: .opaque,
        gestures: {
          TapGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                TapGestureRecognizer.new,
                (recognizer) =>
                    recognizer.onTapUp = (details) =>
                        _onTap(details.localPosition),
              ),
          _ComponentDragRecognizer:
              GestureRecognizerFactoryWithHandlers<_ComponentDragRecognizer>(
                _ComponentDragRecognizer.new,
                (recognizer) => recognizer
                  ..canDrag = _canDrag
                  ..onUpdate = _onDragUpdate
                  ..onEnd = ((_) => _onDragEnd())
                  ..onCancel = _onDragCancel,
              ),
        },
        child: Listener(
          onPointerDown: (event) => _pointers.add(event.pointer),
          onPointerUp: (event) => _pointers.remove(event.pointer),
          onPointerCancel: (event) => _pointers.remove(event.pointer),
          behavior: .opaque,
          child: Semantics(
            label: _document.isEmpty
                ? 'Empty circuit'
                : 'Circuit with ${[for (final component in _document.components) component.id].join(', ')}',
            child: CustomPaint(
              size: const Size.square(CircuitGeometry.boardSize),
              painter: CircuitPainter(
                document: _document,
                layout: _layout,
                transformation: _transformation,
                viewport: viewport,
                colorScheme: ColorScheme.of(context),
                labelStyle:
                    TextTheme.of(context).labelMedium ?? const TextStyle(),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                selectedComponent: _selectedComponent,
                highlighted: node?.terminals ?? const {},
                wireStart: _wireStart,
              ),
            ),
          ),
        ),
      ),
    );
  }

  CircuitNode? get _selectedNode {
    final wire = _selectedWire;
    if (wire == null) return null;
    for (final node in _document.nodes)
      if (node.terminals.contains(wire.a)) return node;
    return null;
  }

  Widget? _buildPopover(BuildContext context) {
    final component = _document.componentById(_selectedComponent);
    final wire = _selectedWire;
    final route = _layout.routes[wire];

    final Rect anchor;
    final Widget popover;
    if (component != null) {
      // This includes the label above it
      anchor = CircuitGeometry.boundsOf(component).inflate(24);
      popover = CircuitComponentPopover(
        // So that each component gets its own text fields
        key: ValueKey(component.id),
        component: component,
        onChanged: (changed, field) => _edit(
          _document.update(changed),
          mergeKey: '$field of ${component.id}',
        ),
        onRotate: () => _rotate(component.id),
        onDelete: () => _edit(_document.remove(component.id)),
      );
    } else if (wire != null && route != null) {
      anchor = Rect.fromCircle(
        center: CircuitGeometry.middleOf(route),
        radius: 8,
      );
      popover = CircuitNodePopover(
        name: _document.nodeNames[wire.a]!,
        onDeleteWire: () => _edit(_document.disconnect(wire)),
      );
    } else {
      return null;
    }

    return CustomSingleChildLayout(
      delegate: CircuitPopoverLayout(
        anchor: anchor,
        transformation: _transformation,
        bottomInset: max(
          CircuitDock.height + MediaQuery.paddingOf(context).bottom,
          MediaQuery.viewInsetsOf(context).bottom,
        ),
      ),
      child: popover,
    );
  }

  Widget _buildHints(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final style = TextTheme.of(context).bodySmall;
    final open = _document.openTerminals.length;

    final errors = [
      if (_loadFailed)
        "Couldn't open the saved circuit. It's still there, "
            "but what you draw now won't be saved.",
      if (_saveFailed) "Couldn't save the circuit",
    ];
    final hints = [
      if (_isLoading)
        'Opening…'
      else if (_message case final message?)
        message
      else if (_armed case final armed?)
        'Tap the grid to place: ${armed.label}'
      else if (_wireStart != null)
        'Tap another terminal to connect it'
      else if (_document.isEmpty)
        'Tap a part, then tap the grid'
      else ...[
        if (!_document.hasGround) 'No ground yet',
        if (open == 1)
          '1 open terminal'
        else if (open > 1)
          '$open open terminals',
      ],
    ];
    if (errors.isEmpty && hints.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const .all(12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainer,
          borderRadius: .circular(16),
        ),
        child: Padding(
          padding: const .symmetric(horizontal: 12, vertical: 6),
          child: Semantics(
            liveRegion: true,
            child: Column(
              mainAxisSize: .min,
              children: [
                for (final error in errors)
                  Text(
                    error,
                    textAlign: .center,
                    style: style?.copyWith(color: colorScheme.error),
                  ),
                if (hints.isNotEmpty)
                  Text(
                    hints.join(' · '),
                    textAlign: .center,
                    style: style?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Moves a component with one finger or the pen.
///
/// Other touches are left to the [InteractiveViewer], for panning and zooming.
class _ComponentDragRecognizer extends PanGestureRecognizer {
  new()
    : super(
        supportedDevices: const {
          .touch,
          .stylus,
          .invertedStylus,
          .mouse,
          .unknown,
        },
      ) {
    // A bit less than the InteractiveViewer needs, so that this one wins
    gestureSettings = const DeviceGestureSettings(touchSlop: 6);
  }

  bool Function(Offset position)? canDrag;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (canDrag?.call(event.localPosition) ?? false) {
      super.addAllowedPointer(event);
    } else {
      // This could be the second finger of a pinch
      resolve(.rejected);
    }
  }
}
