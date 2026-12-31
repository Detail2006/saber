import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/components/toolbar/toolbar_button.dart';
import 'package:saber/i18n/strings.g.dart';

class SelectionBar extends StatelessWidget {
  final Axis axis;
  final VoidCallback duplicateSelection;
  final VoidCallback deleteSelection;

  const new({
    super.key,
    this.axis = Axis.horizontal,
    required this.duplicateSelection,
    required this.deleteSelection,
  });

  @override
  Widget build(BuildContext context) {
    return Flex(
      direction: axis,
      mainAxisSize: .min,
      children: [
        ToolbarIconButton(
          onPressed: duplicateSelection,
          tooltip: t.editor.selectionBar.duplicate,
          child: const AdaptiveIcon(
            icon: Icons.content_copy,
            cupertinoIcon: CupertinoIcons.doc_on_clipboard,
          ),
        ),
        ToolbarIconButton(
          onPressed: deleteSelection,
          tooltip: t.editor.selectionBar.delete,
          child: const AdaptiveIcon(
            icon: Icons.delete,
            cupertinoIcon: CupertinoIcons.delete,
          ),
        ),
      ],
    );
  }
}
