import 'dart:math';

import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/circuit_mode/circuit_editor.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';
import 'package:saber/components/circuit_mode/circuit_painter.dart';

/// A floating surface that doesn't let taps through to the grid.
class CircuitPill extends StatelessWidget {
  const new({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Listener(
      behavior: .opaque,
      child: Material(
        color: colorScheme.surfaceContainerHigh,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: .circular(28),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
        clipBehavior: .antiAlias,
        child: SingleChildScrollView(
          scrollDirection: .horizontal,
          padding: const .symmetric(horizontal: 8, vertical: 4),
          child: child,
        ),
      ),
    );
  }
}

/// An icon button that is easy to tap on any platform.
class CircuitIconButton extends StatelessWidget {
  const new({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.isSelected = false,
  });

  final String tooltip;
  final Widget icon;
  final VoidCallback? onPressed;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    const style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size.square(48)),
      // Yaru caps icon buttons at 34px, which would contradict the minimum
      maximumSize: WidgetStatePropertyAll(Size.infinite),
      padding: WidgetStatePropertyAll(EdgeInsets.all(8)),
      visualDensity: .standard,
    );
    return isSelected
        ? IconButton.filled(
            style: style,
            tooltip: tooltip,
            onPressed: onPressed,
            icon: icon,
          )
        : IconButton(
            style: style,
            tooltip: tooltip,
            onPressed: onPressed,
            icon: icon,
          );
  }
}

/// The bar at the bottom with the tools, the parts and the actions.
class CircuitDock extends StatelessWidget {
  const new({
    super.key,
    required this.editor,
    required this.scale,
    required this.onScale,
    required this.isSolved,
    required this.onSolve,
    required this.onCopySpice,
    required this.onDone,
  });

  /// The space that the dock takes at the bottom, with its margin.
  static const height = 56.0 + margin * 2;
  static const margin = 12.0;

  final CircuitEditor editor;

  /// How big the circuit on this page is.
  final double scale;
  final ValueChanged<double> onScale;

  /// Whether the voltages are on the page.
  final bool isSolved;
  final VoidCallback onSolve, onCopySpice, onDone;

  static const _sizes = [
    (label: 'Normal', scale: 1.0),
    (label: 'Small', scale: 0.75),
    (label: 'Tiny, for big schematics', scale: 0.5),
  ];

  static const List<({String label, List<CircuitComponentType> types})>
  _groups = [
    (
      label: 'Sources',
      types: [
        .dcSource,
        .acSource,
        .currentSource,
        .dependentVoltage,
        .dependentCurrent,
      ],
    ),
    (label: 'Diodes', types: [.diode, .zener, .led]),
    (label: 'Transistors', types: [.npn, .pnp, .nmos, .pmos]),
    (
      label: 'Ground and supplies',
      types: [.ground, .positiveSupply, .negativeSupply],
    ),
    (label: 'Inputs, outputs and probes', types: [.port, .probe]),
  ];

  @override
  Widget build(BuildContext context) {
    const divider = SizedBox(height: 32, child: VerticalDivider(width: 13));

    Widget partButton(CircuitComponentType type) => CircuitIconButton(
      tooltip: type.label,
      icon: CircuitSymbolIcon(type),
      isSelected: type == editor.armed,
      onPressed: () => editor.arm(type),
    );
    Widget groupButton(
      ({String label, List<CircuitComponentType> types}) group,
    ) {
      final armed = editor.armed;
      return _GroupButton(
        label: group.label,
        types: group.types,
        armed: group.types.contains(armed) ? armed : null,
        onArm: editor.arm,
      );
    }

    final [sources, diodes, transistors, supplies, ends] = _groups;
    return CircuitPill(
      child: Row(
        mainAxisSize: .min,
        children: [
          for (final tool in CircuitTool.values)
            CircuitIconButton(
              tooltip: tool.title,
              icon: switch (tool) {
                .select => const Icon(Icons.highlight_alt),
                .wire => const _WireIcon(isDiagonal: false),
                .diagonalWire => const _WireIcon(isDiagonal: true),
                .label => const Icon(Icons.new_label_outlined),
                .erase => const FaIcon(FontAwesomeIcons.eraser, size: 20),
              },
              isSelected: tool == editor.tool,
              onPressed: () => editor.chooseTool(tool),
            ),
          divider,
          partButton(.resistor),
          partButton(.capacitor),
          partButton(.inductor),
          groupButton(sources),
          groupButton(diodes),
          groupButton(transistors),
          partButton(.opAmp),
          groupButton(supplies),
          groupButton(ends),
          divider,
          CircuitIconButton(
            tooltip: isSolved ? 'Hide the voltages' : 'Solve',
            icon: const Icon(Icons.bolt),
            isSelected: isSolved,
            onPressed: onSolve,
          ),
          PopupMenuButton<double>(
            tooltip: 'Circuit size',
            initialValue: scale,
            onSelected: onScale,
            itemBuilder: (context) => [
              for (final (:label, :scale) in _sizes)
                PopupMenuItem(value: scale, child: Text(label)),
            ],
            child: const SizedBox.square(
              dimension: 48,
              child: Icon(Icons.photo_size_select_small),
            ),
          ),
          CircuitIconButton(
            tooltip: 'Copy SPICE netlist',
            icon: const Icon(Icons.copy),
            onPressed: onCopySpice,
          ),
          CircuitIconButton(
            tooltip: 'Done',
            icon: const Icon(Icons.check),
            onPressed: onDone,
          ),
        ],
      ),
    );
  }
}

/// A menu of parts that are alike.
class _GroupButton extends StatelessWidget {
  const new({
    required this.label,
    required this.types,
    required this.armed,
    required this.onArm,
  });

  final String label;
  final List<CircuitComponentType> types;

  /// The part from this group that the next tap places.
  final CircuitComponentType? armed;
  final ValueChanged<CircuitComponentType> onArm;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final color = armed == null
        ? colorScheme.onSurfaceVariant
        : colorScheme.onPrimary;
    return PopupMenuButton<CircuitComponentType>(
      tooltip: label,
      onSelected: onArm,
      itemBuilder: (context) => [
        for (final type in types)
          PopupMenuItem(
            value: type,
            child: Row(
              children: [
                CircuitSymbolIcon(type),
                const SizedBox(width: 12),
                Text(type.label),
              ],
            ),
          ),
      ],
      child: Container(
        height: 40,
        margin: const .symmetric(vertical: 4),
        padding: const .only(left: 8),
        decoration: BoxDecoration(
          color: armed == null ? null : colorScheme.primary,
          borderRadius: .circular(20),
        ),
        child: IconTheme.merge(
          data: IconThemeData(color: color),
          child: Row(
            children: [
              CircuitSymbolIcon(armed ?? types.first),
              const Icon(Icons.arrow_drop_down, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _WireIcon extends StatelessWidget {
  const new({required this.isDiagonal});

  final bool isDiagonal;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(28),
    painter: _WireIconPainter(
      isDiagonal: isDiagonal,
      color: IconTheme.of(context).color ?? ColorScheme.of(context).onSurface,
    ),
  );
}

class _WireIconPainter extends CustomPainter {
  const new({required this.isDiagonal, required this.color});

  final bool isDiagonal;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final start = size.bottomLeft(const Offset(5, -5));
    final end = size.topRight(const Offset(-5, 5));
    canvas
      ..drawPath(
        Path()..addPolygon([
          start,
          if (!isDiagonal) Offset(start.dx, end.dy),
          end,
        ], false),
        Paint()
          ..color = color
          ..style = .stroke
          ..strokeJoin = .round
          ..strokeWidth = 1.5,
      )
      ..drawCircle(start, 3, Paint()..color = color)
      ..drawCircle(end, 3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_WireIconPainter oldDelegate) =>
      isDiagonal != oldDelegate.isDiagonal || color != oldDelegate.color;
}

/// Edits one component.
class CircuitComponentPopover extends StatelessWidget {
  const new({
    super.key,
    required this.component,
    required this.onChanged,
    required this.onRename,
    required this.onDuplicate,
    required this.onDelete,
  });

  final CircuitComponent component;

  /// Called with the changed component, and what's being typed if it can be
  /// changed again by the next letter.
  final void Function(CircuitComponent component, [String? field]) onChanged;

  /// Returns whether the name can be used.
  final bool Function(String name) onRename;
  final VoidCallback onDuplicate, onDelete;

  @override
  Widget build(BuildContext context) {
    final type = component.type;
    return CircuitPill(
      child: Row(
        mainAxisSize: .min,
        children: [
          if (type.showsId)
            _TextField(
              label: 'Name',
              text: component.id,
              width: 64,
              onChanged: onRename,
            )
          else
            Padding(
              padding: const .symmetric(horizontal: 8),
              child: Text(type.label, style: TextTheme.of(context).labelLarge),
            ),
          if (component.value case final value?) ...[
            _NumberField(
              label: 'Value of ${component.id}',
              value: value,
              isPositive: type.isPositive,
              onChanged: (value) =>
                  onChanged(component.copyWith(value: value), 'value'),
            ),
            _UnitButton(
              tooltip: 'Unit',
              unit: component.unit,
              units: type.units,
              onChanged: (unit) =>
                  onChanged(component.copyWith(unit: unit), 'unit'),
            ),
          ],
          if (component.frequency case final frequency?) ...[
            _NumberField(
              label: 'Frequency of ${component.id}',
              value: frequency,
              isPositive: true,
              onChanged: (value) =>
                  onChanged(component.copyWith(frequency: value), 'frequency'),
            ),
            _UnitButton(
              tooltip: 'Frequency unit',
              unit: component.frequencyUnit ?? '',
              units: CircuitComponentType.frequencyUnits,
              onChanged: (unit) => onChanged(
                component.copyWith(frequencyUnit: unit),
                'frequencyUnit',
              ),
            ),
          ],
          if (type != .ground)
            _TextField(
              label: type == .port ? 'Name of the node' : 'Text',
              hint: switch (type) {
                .port => 'Name',
                .dependentVoltage || .dependentCurrent => '2*V(1)',
                _ => 'Text',
              },
              text: component.note,
              width: 88,
              onChanged: (text) {
                onChanged(component.copyWith(note: text), 'note');
                return true;
              },
            ),
          CircuitIconButton(
            tooltip: 'Rotate',
            icon: const Icon(Icons.rotate_90_degrees_cw_outlined),
            onPressed: () => onChanged(component.rotated()),
          ),
          if (type.isStraight)
            CircuitIconButton(
              tooltip: 'Tilt by 45°',
              icon: const Icon(Icons.north_east),
              onPressed: () => onChanged(component.tilted()),
            ),
          if (type.terminals.length > 1)
            CircuitIconButton(
              tooltip: type.isStraight
                  ? 'Move the text to the other side'
                  : 'Mirror',
              icon: Icon(type.isStraight ? Icons.swap_vert : Icons.flip),
              onPressed: () => onChanged(
                component.copyWith(isMirrored: !component.isMirrored),
              ),
            ),
          if (type != .ground)
            CircuitIconButton(
              tooltip: component.isLabelHidden
                  ? 'Show the text'
                  : 'Hide the text',
              icon: Icon(
                component.isLabelHidden
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
              onPressed: () => onChanged(
                component.copyWith(isLabelHidden: !component.isLabelHidden),
              ),
            ),
          CircuitIconButton(
            tooltip: 'Duplicate',
            icon: const Icon(Icons.library_add_outlined),
            onPressed: onDuplicate,
          ),
          CircuitIconButton(
            tooltip: 'Delete ${component.id}',
            icon: const Icon(Icons.delete_outline),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

/// For a wire or a few things that are selected.
class CircuitSelectionPopover extends StatelessWidget {
  const new({
    super.key,
    required this.title,
    required this.deleteTooltip,
    required this.onDelete,
    this.onDuplicate,
  });

  final String title, deleteTooltip;
  final VoidCallback onDelete;
  final VoidCallback? onDuplicate;

  @override
  Widget build(BuildContext context) {
    return CircuitPill(
      child: Row(
        mainAxisSize: .min,
        children: [
          Padding(
            padding: const .symmetric(horizontal: 8),
            child: Text(title, style: TextTheme.of(context).labelLarge),
          ),
          if (onDuplicate != null)
            CircuitIconButton(
              tooltip: 'Duplicate',
              icon: const Icon(Icons.library_add_outlined),
              onPressed: onDuplicate,
            ),
          CircuitIconButton(
            tooltip: deleteTooltip,
            icon: const Icon(Icons.delete_outline),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

/// Edits the text of a label.
class CircuitLabelPopover extends StatelessWidget {
  const new({
    super.key,
    required this.label,
    required this.onChanged,
    required this.onDelete,
  });

  final CircuitLabel label;
  final ValueChanged<String> onChanged;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return CircuitPill(
      child: Row(
        mainAxisSize: .min,
        children: [
          _TextField(
            label: 'Text of the label',
            text: label.text,
            width: 160,
            onChanged: (text) {
              // It couldn't be seen or tapped without any text
              if (text.trim().isEmpty) return false;
              onChanged(text);
              return true;
            },
          ),
          CircuitIconButton(
            tooltip: 'Delete label',
            icon: const Icon(Icons.delete_outline),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

/// A field that reports its text while it's being typed.
class _TextField extends StatefulWidget {
  const new({
    required this.label,
    required this.text,
    required this.width,
    required this.onChanged,
    this.hint,
  });

  final String label, text;
  final String? hint;
  final double width;

  /// Returns whether the text can be used.
  final bool Function(String text) onChanged;

  @override
  State<_TextField> createState() => _TextFieldState();
}

class _TextFieldState extends State<_TextField> {
  late final _controller = TextEditingController(text: widget.text);
  var _isValid = true;

  @override
  void didUpdateWidget(_TextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The text can also change from outside, e.g. when it's undone
    if (widget.text != oldWidget.text && widget.text != _controller.text) {
      _controller.text = widget.text;
      _isValid = true;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    final isValid = text == widget.text || widget.onChanged(text);
    if (mounted && isValid != _isValid) setState(() => _isValid = isValid);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.label,
      child: SizedBox(
        width: widget.width,
        height: 48,
        child: TextField(
          controller: _controller,
          onChanged: _onChanged,
          textAlign: .center,
          textAlignVertical: .center,
          style: TextTheme.of(context).bodyLarge?.copyWith(
            color: _isValid ? null : ColorScheme.of(context).error,
          ),
          decoration: InputDecoration(
            isDense: true,
            hintText: widget.hint,
            contentPadding: const .symmetric(horizontal: 4, vertical: 12),
          ),
        ),
      ),
    );
  }
}

/// A field that reports every valid number while it's being typed, so that
/// nothing is lost when it closes.
class _NumberField extends StatefulWidget {
  const new({
    required this.label,
    required this.value,
    required this.isPositive,
    required this.onChanged,
  });

  final String label;
  final double value;
  final bool isPositive;
  final ValueChanged<double> onChanged;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final _controller = TextEditingController(
    text: formatCircuitNumber(widget.value),
  );

  double? get _typed =>
      parseCircuitNumber(_controller.text, isPositive: widget.isPositive);

  @override
  void didUpdateWidget(_NumberField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The value can also change from outside, e.g. when it's undone
    if (widget.value != oldWidget.value && widget.value != _typed)
      _controller.text = formatCircuitNumber(widget.value);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String _) {
    // Also shows or hides the error
    setState(() {});
    final typed = _typed;
    if (typed != null && typed != widget.value) widget.onChanged(typed);
  }

  @override
  Widget build(BuildContext context) {
    final isValid = _typed != null;
    final color = isValid ? null : ColorScheme.of(context).error;
    return Semantics(
      label: widget.label,
      child: SizedBox(
        width: isValid ? 72 : 96,
        height: 48,
        child: TextField(
          controller: _controller,
          onChanged: _onChanged,
          keyboardType: TextInputType.numberWithOptions(
            decimal: true,
            signed: !widget.isPositive,
          ),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,eE+\-]')),
          ],
          textAlign: .center,
          textAlignVertical: .center,
          style: TextTheme.of(context).bodyLarge?.copyWith(color: color),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const .symmetric(horizontal: 4, vertical: 12),
            suffixIconConstraints: const BoxConstraints(),
            suffixIcon: isValid
                ? null
                : Tooltip(
                    message: widget.isPositive
                        ? 'Enter a number above 0'
                        : 'Enter a number',
                    child: Icon(Icons.error_outline, size: 20, color: color),
                  ),
          ),
        ),
      ),
    );
  }
}

class _UnitButton extends StatelessWidget {
  const new({
    required this.tooltip,
    required this.unit,
    required this.units,
    required this.onChanged,
  });

  final String tooltip, unit;
  final List<String> units;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: tooltip,
      initialValue: unit,
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final unit in units) PopupMenuItem(value: unit, child: Text(unit)),
      ],
      child: SizedBox(
        height: 48,
        child: Padding(
          padding: const .symmetric(horizontal: 8),
          child: Row(
            mainAxisSize: .min,
            children: [
              Text(unit, style: TextTheme.of(context).bodyLarge),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      ),
    );
  }
}

/// Puts a popover above [anchor], or below it if there's no space.
/// It always stays inside the overlay, above [bottomInset].
class CircuitPopoverLayout extends SingleChildLayoutDelegate {
  const new({
    required this.anchor,
    required this.transformation,
    required this.bottomInset,
  }) : super(relayout: transformation);

  /// What the popover is about, on the canvas before it's transformed.
  final Rect anchor;
  final TransformationController transformation;

  /// The space that the dock or the keyboard takes.
  final double bottomInset;

  static const _margin = 8.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.deflate(const .all(_margin)).loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final target = MatrixUtils.transformRect(transformation.value, anchor);
    final maxX = max(_margin, size.width - childSize.width - _margin);
    final maxY = max(
      _margin,
      size.height - bottomInset - childSize.height - _margin,
    );

    var y = target.top - childSize.height - _margin;
    if (y < _margin) y = target.bottom + _margin;
    return Offset(
      (target.center.dx - childSize.width / 2).clamp(_margin, maxX),
      y.clamp(_margin, maxY),
    );
  }

  @override
  bool shouldRelayout(CircuitPopoverLayout oldDelegate) =>
      anchor != oldDelegate.anchor ||
      transformation != oldDelegate.transformation ||
      bottomInset != oldDelegate.bottomInset;
}
