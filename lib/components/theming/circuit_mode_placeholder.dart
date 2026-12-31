import 'package:material_ui/material_ui.dart';

/// Stands in for the real Circuit Mode overlay until it's merged.
///
/// See `CONTRACT.md` for the behaviour the editor relies on.
class CircuitModeOverlay extends StatefulWidget {
  const new({
    super.key,
    required this.isActive,
    required this.onNetlistChanged,
    this.notePath,
  });

  final bool isActive;
  final ValueChanged<Map<String, dynamic>> onNetlistChanged;

  /// The path of the note, including its extension.
  final String? notePath;

  @override
  State<CircuitModeOverlay> createState() => _CircuitModeOverlayState();
}

class _CircuitModeOverlayState extends State<CircuitModeOverlay> {
  @override
  Widget build(BuildContext context) {
    if (!widget.isActive) return const SizedBox.shrink();

    final colorScheme = ColorScheme.of(context);
    // Opaque to pointers so that nothing is inked underneath
    return ColoredBox(
      color: colorScheme.surface,
      child: Center(
        child: Text(
          'Circuit Mode',
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}
