import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/binder_face.dart';
import 'package:saber/data/file_manager/folder_cover.dart';
import 'package:saber/i18n/strings.g.dart';

/// A dialog for choosing a binder's color and doodling on it.
/// Returns the new [FolderCover], or null if it was cancelled.
class FolderCoverEditor extends StatefulWidget {
  const new({super.key, required this.folderName, required this.cover});

  final String folderName;
  final FolderCover cover;

  @override
  State<FolderCoverEditor> createState() => _FolderCoverEditorState();
}

class _FolderCoverEditorState extends State<FolderCoverEditor> {
  static const _inks = [
    Color(0xFFFFFFFF),
    Color(0xFF1B1D21),
    Color(0xFFFFD84D),
    Color(0xFFFF6B5E),
    Color(0xFF7CE0A3),
    Color(0xFF7CC4FF),
    Color(0xFFFFA6D5),
  ];
  static const _widths = [0.012, 0.025, 0.055];
  static const _eraserRadius = 0.03;

  late var _color = widget.cover.color;
  late var _strokes = [...widget.cover.strokes];

  /// Earlier versions of [_strokes]
  final _undoStack = <List<CoverStroke>>[];

  var _ink = _inks.first;
  var _width = _widths[1];
  var _isErasing = false;

  /// The finger or pen that's drawing
  int? _pointer;

  /// Once a pen is used, touches are ignored so you can rest your hand
  var _hasUsedPen = false;

  void _onPointerDown(PointerDownEvent event, double size) {
    final isPen =
        event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus;
    if (isPen && !_hasUsedPen) {
      _hasUsedPen = true;
      // The hand may have touched the screen before the pen did
      if (_pointer != null) {
        _strokes = _undoStack.removeLast();
        _pointer = null;
      }
    }
    if (_pointer != null || (_hasUsedPen && !isPen)) return;

    _pointer = event.pointer;
    setState(() {
      _undoStack.add([..._strokes]);
      if (!_isErasing) _strokes.add(CoverStroke(color: _ink, width: _width));
      _drawTo(event.localPosition / size);
    });
  }

  void _onPointerMove(PointerMoveEvent event, double size) {
    if (event.pointer != _pointer) return;
    setState(() => _drawTo(event.localPosition / size));
  }

  void _onPointerUp(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
  }

  void _drawTo(Offset position) {
    if (_isErasing) {
      _strokes.removeWhere(
        (stroke) => stroke.isTouching(position, _eraserRadius),
      );
    } else {
      _strokes.last.points.add(position);
    }
  }

  void _undo() => setState(() {
    _pointer = null;
    _strokes = _undoStack.removeLast();
  });

  void _clear() => setState(() {
    _pointer = null;
    _undoStack.add(_strokes);
    _strokes = [];
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const .all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Padding(
          padding: const .all(20),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth > 560;
              return isWide
                  ? Row(
                      mainAxisSize: .min,
                      children: [
                        Flexible(child: _buildFace()),
                        const SizedBox(width: 24),
                        SizedBox(
                          width: 260,
                          child: SingleChildScrollView(
                            child: _buildControls(context),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: .min,
                      children: [
                        Flexible(flex: 3, child: _buildFace()),
                        const SizedBox(height: 16),
                        Flexible(
                          flex: 2,
                          child: SingleChildScrollView(
                            child: _buildControls(context),
                          ),
                        ),
                      ],
                    );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildFace() {
    return AspectRatio(
      aspectRatio: BinderFace.aspectRatio,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.maxWidth;
          return Listener(
            behavior: .opaque,
            onPointerDown: (event) => _onPointerDown(event, size),
            onPointerMove: (event) => _onPointerMove(event, size),
            onPointerUp: _onPointerUp,
            onPointerCancel: _onPointerUp,
            child: BinderFace(
              name: widget.folderName,
              cover: FolderCover(color: _color, strokes: _strokes),
            ),
          );
        },
      ),
    );
  }

  Widget _buildControls(BuildContext context) {
    final textTheme = TextTheme.of(context);
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .start,
      children: [
        Text('Binder color', style: textTheme.titleSmall),
        Wrap(
          children: [
            for (final color in FolderCover.colors)
              _Swatch(
                color: color,
                isSelected: _color == color,
                onTap: () => setState(() => _color = color),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text('Pen', style: textTheme.titleSmall),
        Wrap(
          children: [
            for (final ink in _inks)
              _Swatch(
                color: ink,
                isSelected: !_isErasing && _ink == ink,
                onTap: () => setState(() {
                  _ink = ink;
                  _isErasing = false;
                }),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SegmentedButton<double>(
          showSelectedIcon: false,
          segments: [
            for (final (i, width) in _widths.indexed)
              ButtonSegment(
                value: width,
                tooltip: const ['Thin', 'Medium', 'Thick'][i],
                icon: Icon(Icons.circle, size: 6.0 + 6 * i),
              ),
          ],
          selected: {_width},
          onSelectionChanged: (selection) => setState(() {
            _width = selection.single;
            _isErasing = false;
          }),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            IconButton(
              tooltip: 'Eraser',
              isSelected: _isErasing,
              icon: const Icon(Icons.auto_fix_normal),
              onPressed: () => setState(() => _isErasing = !_isErasing),
            ),
            IconButton(
              tooltip: t.editor.toolbar.undo,
              icon: const Icon(Icons.undo),
              onPressed: _undoStack.isEmpty ? null : _undo,
            ),
            IconButton(
              tooltip: 'Clear the drawing',
              icon: const Icon(Icons.delete_outline),
              onPressed: _strokes.isEmpty ? null : _clear,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: .end,
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(t.common.cancel),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context)
                      .pop(FolderCover(color: _color, strokes: _strokes)),
              child: const Text('Save'),
            ),
          ],
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const new({
    required this.color,
    required this.isSelected,
    required this.onTap,
  });

  final Color color;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return InkResponse(
      onTap: onTap,
      radius: 22,
      child: Padding(
        padding: const .all(6),
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: color,
            shape: .circle,
            border: .all(
              color: isSelected
                  ? colorScheme.primary
                  : colorScheme.outlineVariant,
              width: isSelected ? 4 : 1,
            ),
          ),
        ),
      ),
    );
  }
}
