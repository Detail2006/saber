import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/toolbar_dock.dart';

class ToolbarIconButton extends StatelessWidget {
  const new({
    super.key,
    this.tooltip,
    this.selected = false,
    this.enabled = true,
    this.outlined = false,
    this.label,
    required this.onPressed,
    required this.child,
  });

  final String? tooltip;
  final bool selected;
  final bool enabled;

  /// Whether to draw a border around the button when it's not selected.
  final bool outlined;

  /// Text to show beside the icon.
  final String? label;

  final VoidCallback? onPressed;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final backgroundColor = WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled) ||
          !states.contains(WidgetState.selected)) {
        return Colors.transparent;
      }
      return colorScheme.primary;
    });
    final foregroundColor = WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return colorScheme.onSurface.withValues(alpha: 0.4);
      }
      if (states.contains(WidgetState.selected)) {
        return colorScheme.onPrimary;
      }
      return colorScheme.onSurface;
    });
    final label = this.label;
    const size = Size.square(ToolbarDock.touchTarget);
    final buttonStyle = ButtonStyle(
      backgroundColor: backgroundColor,
      iconColor: foregroundColor,
      foregroundColor: foregroundColor,
      iconSize: const WidgetStatePropertyAll(20),
      textStyle: WidgetStatePropertyAll(TextTheme.of(context).labelLarge),
      padding: WidgetStatePropertyAll(
        label == null
            ? const EdgeInsets.all(8)
            : const EdgeInsets.symmetric(horizontal: 14),
      ),
      minimumSize: const WidgetStatePropertyAll(size),
      // Yaru has a smaller maximum size
      maximumSize: const WidgetStatePropertyAll(Size.infinite),
      fixedSize: WidgetStatePropertyAll(
        label == null
            ? size
            // As wide as the label needs
            : const Size.fromHeight(ToolbarDock.touchTarget),
      ),
      side: outlined && !selected
          ? WidgetStatePropertyAll(
              BorderSide(color: colorScheme.outlineVariant),
            )
          : null,
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    return IconButton.filled(
      style: buttonStyle,
      onPressed: (enabled) ? onPressed : null,
      tooltip: tooltip,
      isSelected: selected,
      icon: label == null
          ? child
          : Row(
              mainAxisSize: .min,
              spacing: 6,
              children: [child, Text(label, maxLines: 1)],
            ),
    );
  }
}
