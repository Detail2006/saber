import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/inner_canvas.dart';
import 'package:saber/components/canvas/invert_widget.dart';
import 'package:saber/data/extensions/color_extensions.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/is_this_a_test.dart';
import 'package:saber/data/note_meta.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/editor/editor.dart';

/// The note that was open last, ready to go on with.
class ContinueCard extends StatelessWidget {
  const new({super.key, required this.filePath});

  /// The path of the note, without its extension.
  final String filePath;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final textTheme = TextTheme.of(context);
    final meta = NoteMeta.of(filePath);
    final invert =
        colorScheme.brightness == .dark && stows.editorAutoInvert.value;
    final previewFile = FileManager.getFile(
      '$filePath${Editor.extension}.p',
    );
    final hasPreview = previewFile.existsSync();

    return Card(
      margin: .zero,
      clipBehavior: .antiAlias,
      child: InkWell(
        onTap: () => context.push(RoutePaths.editFilePath(filePath)),
        child: SizedBox(
          height: 200,
          child: Row(
            crossAxisAlignment: .stretch,
            children: [
              ColoredBox(
                color: meta.color ?? colorScheme.primary,
                child: const SizedBox(width: 10),
              ),
              Expanded(
                flex: 5,
                child: Padding(
                  padding: const .all(24),
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Text(
                        meta.title,
                        maxLines: 2,
                        overflow: .ellipsis,
                        style: textTheme.headlineSmall?.copyWith(
                          fontWeight: .w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        [
                          ?meta.folder,
                          NoteMeta.lastEdited(filePath),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const Spacer(),
                      Row(
                        spacing: 8,
                        children: [
                          Flexible(
                            child: Text(
                              'Continue writing',
                              maxLines: 1,
                              overflow: .ellipsis,
                              style: textTheme.titleSmall?.copyWith(
                                color: colorScheme.primary,
                                fontWeight: .w700,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.arrow_forward,
                            size: 18,
                            color: colorScheme.primary,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                flex: 6,
                child: ColoredBox(
                  color: InnerCanvas.defaultBackgroundColor.withInversion(
                    invert,
                  ),
                  child: hasPreview
                      ? InvertWidget(
                          invert: invert,
                          child: Image(
                            image: isThisATest
                                ? MemoryImage(previewFile.readAsBytesSync())
                                      as ImageProvider
                                : FileImage(previewFile),
                            fit: .cover,
                            alignment: .topCenter,
                          ),
                        )
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
