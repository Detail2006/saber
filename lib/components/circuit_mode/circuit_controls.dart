import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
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

/// The bar at the bottom with the parts and the actions.
class CircuitDock extends StatelessWidget {
  const new({
    super.key,
    required this.armed,
    required this.onArm,
    required this.onUndo,
    required this.onRedo,
    required this.onFit,
    required this.onCopySpice,
  });

  /// The space that the dock takes at the bottom, with its margin.
  static const height = 56.0 + margin * 2;
  static const margin = 12.0;

  /// The part that the next tap on the grid places.
  final CircuitComponentType? armed;
  final ValueChanged<CircuitComponentType> onArm;
  final VoidCallback? onUndo, onRedo, onFit, onCopySpice;

  @override
  Widget build(BuildContext context) {
    const divider = SizedBox(height: 32, child: VerticalDivider(width: 17));
    return CircuitPill(
      child: Row(
        mainAxisSize: .min,
        children: [
          CircuitIconButton(
            tooltip: 'Undo circuit edit',
            icon: const Icon(Icons.undo),
            onPressed: onUndo,
          ),
          CircuitIconButton(
            tooltip: 'Redo circuit edit',
            icon: const Icon(Icons.redo),
            onPressed: onRedo,
          ),
          divider,
          for (final type in CircuitComponentType.values)
            CircuitIconButton(
              tooltip: type.label,
              icon: CircuitSymbolIcon(type),
              isSelected: type == armed,
              onPressed: () => onArm(type),
            ),
          divider,
          CircuitIconButton(
            tooltip: 'Fit to view',
            icon: const Icon(Icons.fit_screen),
            onPressed: onFit,
          ),
          CircuitIconButton(
            tooltip: 'Copy SPICE netlist',
            icon: const Icon(Icons.copy),
            onPressed: onCopySpice,
          ),
        ],
      ),
    );
  }
}

/// Edits one component.
class CircuitComponentPopover extends StatelessWidget {
  const new({
    super.key,
    required this.component,
    required this.onChanged,
    required this.onRotate,
    required this.onDelete,
  });

  final CircuitComponent component;

  /// Called with the changed component, and what was changed.
  final void Function(CircuitComponent component, String field) onChanged;
  final VoidCallback onRotate, onDelete;

  @override
  Widget build(BuildContext context) {
    final type = component.type;
    return CircuitPill(
      child: Row(
        mainAxisSize: .min,
        children: [
          Padding(
            padding: const .symmetric(horizontal: 8),
            child: Text(component.id, style: TextTheme.of(context).labelLarge),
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
          CircuitIconButton(
            tooltip: 'Rotate',
            icon: const Icon(Icons.rotate_90_degrees_cw_outlined),
            onPressed: onRotate,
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

/// Shows the name of a node, for the wire that was tapped.
class CircuitNodePopover extends StatelessWidget {
  const new({super.key, required this.name, required this.onDeleteWire});

  final String name;
  final VoidCallback onDeleteWire;

  @override
  Widget build(BuildContext context) {
    return CircuitPill(
      child: Row(
        mainAxisSize: .min,
        children: [
          Padding(
            padding: const .symmetric(horizontal: 8),
            child: Text(name, style: TextTheme.of(context).labelLarge),
          ),
          CircuitIconButton(
            tooltip: 'Delete wire',
            icon: const Icon(Icons.delete_outline),
            onPressed: onDeleteWire,
          ),
        ],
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

  /// What the popover is about, on the board.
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
