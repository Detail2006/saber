import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/binder_face.dart';
import 'package:saber/components/home/grid_folders.dart';
import 'package:saber/data/file_manager/folder_cover.dart';

/// Shown on the home screen until there's a note.
class const Welcome({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final textTheme = TextTheme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const .all(24),
          child: Column(
            mainAxisSize: .min,
            children: [
              const SizedBox(height: 24),
              ExcludeSemantics(
                child: SizedBox(
                  width: 120,
                  child: BinderFace(
                    name: 'Your notes',
                    cover: FolderCover(color: FolderCover.colors[2]),
                  ),
                ),
              ),
              const ShelfBoard(),
              const SizedBox(height: 32),
              Text(
                'No notes yet',
                style: textTheme.headlineSmall?.copyWith(fontWeight: .w700),
              ),
              const SizedBox(height: 8),
              Text(
                'Start a blank note, or import a PDF to write on.',
                textAlign: .center,
                style: textTheme.bodyLarge,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
