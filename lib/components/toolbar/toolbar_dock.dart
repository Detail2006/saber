import 'package:material_ui/material_ui.dart';
import 'package:saber/data/constants.dart';

/// A translucent pill that holds toolbar buttons and floats over the canvas.
///
/// The content scrolls along [axis] if there isn't enough space for it.
///
/// This deliberately uses an alpha fill instead of a backdrop blur, which
/// would need to be redrawn with every ink stroke.
class ToolbarDock extends StatelessWidget {
  const new({
    super.key,
    required this.axis,
    this.scrollable = true,
    required this.child,
  });

  final Axis axis;

  /// Whether the dock should make [child] scrollable.
  /// Set this to false if [child] handles its own scrolling.
  final bool scrollable;

  final Widget child;

  /// The minimum size of anything that can be tapped in a dock.
  static const double touchTarget = 44;

  /// The space between the dock's edge and its buttons.
  static const double padding = 4;

  /// The space between a dock and the edges of the canvas.
  static const double margin = 8;

  /// The thickness of a dock with a single row of buttons.
  static const double thickness = touchTarget + padding * 2;

  /// The space at the edge of the canvas that's taken by the main dock.
  static const double reservedExtent = thickness + margin * 2;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final highContrast = MediaQuery.highContrastOf(context);

    return Material(
      color: colorScheme.surfaceContainer.withValues(
        alpha: highContrast ? 1 : 0.9,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: const .all(.circular(thickness / 2)),
        side: BorderSide(
          color: colorScheme.outlineVariant,
          width: highContrast
              ? kSaberBorderWidthAccessible
              : kSaberBorderWidthInaccessible,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: scrollable
          ? SingleChildScrollView(
              scrollDirection: axis,
              padding: const .all(padding),
              child: child,
            )
          : Padding(padding: const .all(padding), child: child),
    );
  }
}

/// A thin line between groups of buttons in a [ToolbarDock].
class ToolbarDockSeparator extends StatelessWidget {
  const new({super.key, required this.axis});

  /// The axis of the dock, i.e. perpendicular to this line.
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final isHorizontal = axis == .horizontal;
    return Padding(
      padding: isHorizontal
          ? const .symmetric(horizontal: 4)
          : const .symmetric(vertical: 4),
      child: SizedBox(
        width: isHorizontal ? 1 : 20,
        height: isHorizontal ? 20 : 1,
        child: ColoredBox(color: ColorScheme.of(context).outlineVariant),
      ),
    );
  }
}
