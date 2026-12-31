import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/circuit_mode/circuit_editor.dart';
import 'package:saber/components/circuit_mode/circuit_painter.dart';
import 'package:saber/data/editor/page.dart';

/// Draws the circuit on a page, and lets it be edited if [editor] isn't null.
///
/// This should fill the page.
class CircuitLayer extends StatelessWidget {
  const new({
    super.key,
    required this.page,
    required this.editor,
    required this.invert,
    required this.backgroundColor,
  });

  final EditorPage page;
  final CircuitEditor? editor;
  final bool invert;

  /// The color of the page, after it's been inverted.
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    final editor = this.editor;
    if (editor == null) {
      if (page.circuit.isEmpty) return const SizedBox.shrink();
      return IgnorePointer(child: _paint(context, null));
    }

    return Listener(
      behavior: .opaque,
      onPointerDown: (event) => editor.onPointerDown(
        event,
        page,
        event.localPosition,
        _scaleOf(context),
      ),
      onPointerMove: (event) =>
          editor.onPointerMove(event, event.localPosition),
      onPointerUp: editor.onPointerUp,
      onPointerCancel: editor.onPointerCancel,
      child: ListenableBuilder(
        listenable: editor,
        builder: (context, _) => _paint(context, editor),
      ),
    );
  }

  /// How big the page is on the screen.
  static double _scaleOf(BuildContext context) {
    final renderObject = context.findRenderObject();
    if (renderObject == null || !renderObject.attached) return 1;
    final scale = renderObject.getTransformTo(null).getMaxScaleOnAxis();
    return scale > 0 ? scale : 1;
  }

  Widget _paint(BuildContext context, CircuitEditor? editor) {
    final isEdited = editor != null && editor.page == page;
    final circuit = editor?.circuitOf(page) ?? page.circuit;
    return Semantics(
      label: circuit.isEmpty
          ? null
          : 'Circuit with ${[for (final component in circuit.components) component.id].join(', ')}',
      child: CustomPaint(
        size: Size.infinite,
        painter: CircuitPainter(
          document: circuit,
          layout: editor?.layoutOf(page) ?? page.circuitLayout,
          ink: invert ? Colors.white : Colors.black,
          accent: ColorScheme.of(context).primary,
          background: backgroundColor,
          labelStyle: DefaultTextStyle.of(context).style,
          textDirection: Directionality.of(context),
          isEditing: editor != null,
          gridArea: page.isBoard
              ? page.visibleRect ?? Rect.zero
              : Offset.zero & page.size,
          selectedComponent: isEdited ? editor.selectedComponent : null,
          highlighted: isEdited
              ? editor.selectedNode?.terminals ?? const {}
              : const {},
          wireStart: isEdited ? editor.wireStart : null,
          wireEnd: isEdited ? editor.wireEnd : null,
        ),
      ),
    );
  }
}
