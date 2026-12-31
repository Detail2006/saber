import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/bottom_navbar.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

class NewNoteButton extends StatefulWidget {
  const new({super.key, required this.cupertino, this.path});

  final bool cupertino;
  final String? path;

  @override
  State<NewNoteButton> createState() => _NewNoteButtonState();

  /// Opens a new note in the folder at [path], or in the main folder.
  static Future<void> createNote(BuildContext context, String? path) async {
    if (path == null) {
      unawaited(context.push(RoutePaths.edit));
      return;
    }
    final newFilePath = await FileManager.newFilePath('$path/');
    if (!context.mounted) return;
    unawaited(context.push(RoutePaths.editFilePath(newFilePath)));
  }

  /// Asks for a file, and opens it as a new note in the folder at [path].
  static Future<void> importNote(BuildContext context, String? path) async {
    final file = await FilePicker.pickFile(type: FileType.any);
    if (file == null) return;

    final filePath = file.path;
    final fileName = file.name;
    if (filePath == null) return;

    final lowerCasePath = filePath.toLowerCase();
    if (lowerCasePath.endsWith('.sbn') ||
        lowerCasePath.endsWith('.sbn2') ||
        lowerCasePath.endsWith('.sba')) {
      final notePath = await FileManager.importFile(filePath, '${path ?? ''}/');
      if (notePath == null || !context.mounted) return;
      unawaited(context.push(RoutePaths.editFilePath(notePath)));
    } else if (lowerCasePath.endsWith('.pdf')) {
      if (!Editor.canRasterPdf) return;
      final notePath = await FileManager.suffixFilePathToMakeItUnique(
        '${path ?? ''}/'
        '${fileName.substring(0, fileName.length - '.pdf'.length)}',
      );
      if (!context.mounted) return;
      unawaited(context.push(RoutePaths.editImportPdf(notePath, filePath)));
    } else if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(t.home.invalidFormat)));
    }
  }
}

class _NewNoteButtonState extends State<NewNoteButton> {
  final ValueNotifier<bool> isDialOpen = ValueNotifier(false);

  @override
  Widget build(BuildContext context) {
    const materialBorderRadius = BorderRadius.all(.circular(16));
    return SpeedDial(
      spacing: 3,
      mini: true,
      openCloseDial: isDialOpen,
      childPadding: const .all(5),
      spaceBetweenChildren: 4,
      switchLabelPosition: Directionality.of(context) == .rtl,
      shape: widget.cupertino
          ? const CircleBorder()
          : const RoundedRectangleBorder(borderRadius: materialBorderRadius),
      dialRoot: (context, open, toggleChildren) {
        final platform = Theme.of(context).platform;
        return GlassyContainer(
          height: 56,
          borderRadius: platform.isCupertino ? null : materialBorderRadius,
          child: AspectRatio(
            aspectRatio: 1,
            child: IconButton(
              onPressed: toggleChildren,
              tooltip: t.home.tooltips.newNote,
              visualDensity: VisualDensity.compact,
              style: IconButton.styleFrom(
                padding: .zero,
                shape: platform.isCupertino
                    ? const CircleBorder()
                    : const RoundedRectangleBorder(
                        borderRadius: materialBorderRadius,
                      ),
              ),
              icon: const Center(child: Icon(Icons.add)),
            ),
          ),
        );
      },
      children: [
        SpeedDialChild(
          child: const Icon(Icons.create),
          label: t.home.create.newNote,
          onTap: () => NewNoteButton.createNote(context, widget.path),
        ),
        SpeedDialChild(
          child: const Icon(Icons.note_add),
          label: t.home.create.importNote,
          onTap: () => NewNoteButton.importNote(context, widget.path),
        ),
      ],
    );
  }
}
