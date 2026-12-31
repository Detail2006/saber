import 'package:material_ui/material_ui.dart';

class PathComponents extends StatelessWidget {
  new(String? path, {super.key, required this.onPathComponentTap})
    : components = _splitPath(path);

  final List<String> components;
  final void Function(String? path) onPathComponentTap;

  @override
  Widget build(BuildContext context) {
    if (components.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const .symmetric(horizontal: 12),
      child: Wrap(
        crossAxisAlignment: .center,
        children: [
          TextButton(
            onPressed: () => onPathComponentTap(null),
            child: const Text('Notebooks'),
          ),
          for (final (i, component) in components.indexed) ...[
            const Icon(Icons.chevron_right, size: 16),
            TextButton(
              onPressed: () => onPathComponentTap(
                '/${components.sublist(0, i + 1).join('/')}',
              ),
              child: Text(component),
            ),
          ],
        ],
      ),
    );
  }

  static List<String> _splitPath(String? path) {
    return (path ?? '')
        .split(RegExp(r'[\\/]'))
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
  }
}
