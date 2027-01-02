import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/circuit_mode/circuit_controls.dart';
import 'package:saber/components/circuit_mode/circuit_editor.dart';
import 'package:saber/components/circuit_mode/circuit_painter.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/pages/editor/editor.dart';

/// The parts bar and the popover that float over a note in Circuit Mode.
///
/// The circuit itself is drawn on the page, so touches outside of these
/// controls go to the note.
class CircuitOverlay extends StatefulWidget {
  const new({
    super.key,
    required this.isActive,
    required this.editor,
    required this.pages,
    required this.getCurrentPage,
    required this.transformation,
    required this.onDone,
  });

  final bool isActive;
  final CircuitEditor editor;
  final List<EditorPage> pages;
  final EditorPage? Function() getCurrentPage;

  /// Where the pages are on the canvas.
  final TransformationController transformation;
  final VoidCallback onDone;

  @override
  State<CircuitOverlay> createState() => _CircuitOverlayState();
}

class _CircuitOverlayState extends State<CircuitOverlay> {
  static final log = Logger('CircuitOverlay');

  /// Shows for a moment, e.g. after copying.
  String? _message;
  Timer? _messageTimer;

  @override
  void dispose() {
    _messageTimer?.cancel();
    super.dispose();
  }

  void _showMessage(String message) {
    _messageTimer?.cancel();
    setState(() => _message = message);
    _messageTimer = Timer(
      const Duration(seconds: 3),
      () => setState(() => _message = null),
    );
  }

  EditorPage? get _page {
    final edited = widget.editor.page;
    return widget.pages.contains(edited) ? edited : widget.getCurrentPage();
  }

  void _solve() {
    final page = _page;
    if (page == null || page.circuit.isEmpty) {
      _showMessage("There's no circuit on this page");
      return;
    }
    widget.editor.toggleVoltages(page);
    if (page.circuit.showsVoltages)
      if (page.circuit.solved.problem case final problem?)
        _showMessage(problem);
  }

  Future<void> _copySpice() async {
    final circuit = _page?.circuit;
    if (circuit == null || circuit.isEmpty) {
      _showMessage("There's no circuit on this page");
      return;
    }
    try {
      await Clipboard.setData(ClipboardData(text: circuit.toSpiceNetlist()));
    } catch (e, st) {
      log.warning('Could not copy the netlist', e, st);
      if (mounted) _showMessage("Couldn't copy the netlist");
      return;
    }
    if (mounted) _showMessage('SPICE netlist copied');
  }

  /// Converts from [page] to the canvas before it's panned and zoomed.
  Rect? _toScene(Rect rect, EditorPage page, double canvasWidth) {
    var top = Editor.gapBetweenPages * 2;
    for (final other in widget.pages) {
      final width = other.isBoard
          ? other.size.width
          : min(other.size.width, canvasWidth);
      final scale = width / other.size.width;
      if (other == page) {
        final left = other.isBoard ? 0.0 : (canvasWidth - width) / 2;
        return Rect.fromLTRB(
          left + rect.left * scale,
          top + rect.top * scale,
          left + rect.right * scale,
          top + rect.bottom * scale,
        );
      }
      top += other.size.height * scale + Editor.gapBetweenPages;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isActive) return const SizedBox.shrink();

    return ListenableBuilder(
      listenable: widget.editor,
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) => Stack(
          fit: .expand,
          children: [
            Align(
              alignment: .topCenter,
              child: IgnorePointer(child: _buildHint(context)),
            ),
            ?_buildPopover(context, constraints.maxWidth),
            Align(
              alignment: .bottomCenter,
              child: Padding(
                padding: const .all(CircuitDock.margin),
                child: CircuitDock(
                  editor: widget.editor,
                  scale: _page?.circuit.scale ?? 1,
                  onScale: (scale) {
                    if (_page case final page?)
                      widget.editor.resize(page, scale);
                  },
                  isSolved: _page?.circuit.showsVoltages ?? false,
                  onSolve: _solve,
                  onCopySpice: _copySpice,
                  onDone: widget.onDone,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget? _buildPopover(BuildContext context, double canvasWidth) {
    final editor = widget.editor;
    final page = editor.page;
    if (page == null || editor.isDragging) return null;

    final circuit = page.circuit;
    final component = editor.selectedComponent, label = editor.selectedLabel;
    final wire = editor.selectedWire;
    if (editor.selection.isEmpty) return null;

    final area = wire == null
        ? CircuitGeometry.boundsOfItems(circuit, editor.selection)?.inflate(8)
        : Rect.fromCircle(center: CircuitGeometry.middleOf(wire), radius: 12);
    if (area == null) return null;
    final anchor = _toScene(
      CircuitGeometry.scaleRect(area, circuit.scale),
      page,
      canvasWidth,
    );

    final Widget popover;
    if (component != null) {
      // Its designator can change while it's being typed, but not its place in
      // the list
      final index = circuit.components.indexOf(component);
      popover = CircuitComponentPopover(
        // So that each component gets its own text fields
        key: ValueKey((page, index)),
        component: component,
        onChanged: (changed, [field]) => editor.changeComponent(
          changed,
          mergeKey: field == null ? null : '$field of $index',
        ),
        onRename: (name) =>
            editor.renameSelected(name, mergeKey: 'name of $index'),
        onDuplicate: editor.duplicateSelected,
        onDelete: editor.deleteSelected,
      );
    } else if (label != null) {
      popover = CircuitLabelPopover(
        key: ValueKey((page, label.id)),
        label: label,
        onChanged: editor.changeSelectedLabel,
        onDelete: editor.deleteSelected,
      );
    } else if (wire != null) {
      popover = CircuitSelectionPopover(
        title: switch (circuit.nodeOfWire(wire.id)?.name) {
          final name? when circuit.showsVoltages => [
            name,
            ?circuit.solved.solution?.voltageOf(name),
          ].join(' · '),
          final name? => name,
          null => 'Not connected',
        },
        deleteTooltip: 'Delete wire',
        onDelete: editor.deleteSelected,
      );
    } else {
      popover = CircuitSelectionPopover(
        title: '${editor.selection.length} selected',
        deleteTooltip: 'Delete selected',
        onDuplicate: editor.duplicateSelected,
        onDelete: editor.deleteSelected,
      );
    }
    if (anchor == null) return null;

    return CustomSingleChildLayout(
      delegate: CircuitPopoverLayout(
        anchor: anchor,
        transformation: widget.transformation,
        bottomInset: max(
          CircuitDock.height,
          MediaQuery.viewInsetsOf(context).bottom,
        ),
      ),
      child: popover,
    );
  }

  Widget _buildHint(BuildContext context) {
    final editor = widget.editor;
    final circuit = _page?.circuit;
    final open = circuit?.openTerminals.length ?? 0;
    final hint = switch (null) {
      _ when _message != null => _message!,
      _ when editor.armed != null =>
        editor.armed!.isStraight
            ? '${editor.armed!.label}: tap the page, or drag to draw it at '
                  'any angle'
            : '${editor.armed!.label}: tap the page to place it',
      _ when editor.tool != null && editor.wireStart != null =>
        'Tap the next point, or tap the same point again to stop',
      _ when editor.tool != null => editor.tool!.hint,
      _ when editor.selection.length > 1 => 'Drag to move them together',
      _ when editor.selectedWire != null =>
        'Drag the wire or its corners to change its shape',
      _ when editor.wireStart != null => 'Tap another terminal to connect it',
      _ when circuit == null || circuit.isEmpty =>
        'Tap a part, then tap the page',
      _ => [
        if (circuit.showsVoltages) ...[
          ?circuit.solved.problem,
          if (circuit.solved.solution case final solution?) ...[
            if (solution.dc != null) 'DC, after everything settles',
            if (solution.ac != null) 'AC, peak and phase',
            if (solution.assumptions.isNotEmpty)
              'Using ${solution.assumptions.join(', ')}',
          ],
        ] else if (!circuit.hasGround)
          'No ground yet',
        if (open == 1)
          '1 open terminal'
        else if (open > 1)
          '$open open terminals',
      ].join(' · '),
    };
    if (hint.isEmpty) return const SizedBox.shrink();

    final colorScheme = ColorScheme.of(context);
    return Padding(
      padding: const .all(12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainer,
          borderRadius: .circular(16),
          border: .all(color: colorScheme.outlineVariant),
        ),
        child: Padding(
          padding: const .symmetric(horizontal: 12, vertical: 6),
          child: Semantics(
            liveRegion: true,
            child: Text(
              hint,
              textAlign: .center,
              style: TextTheme.of(context).bodySmall
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ),
        ),
      ),
    );
  }
}
