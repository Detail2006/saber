import 'package:saber/data/ai/note_organizer.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/file_manager/folder_cover.dart';
import 'package:saber/data/prefs.dart';

/// The folders to show as classes, with how they look.
class const ClassFolders({
  /// The folder that the classes are in, or an empty string for the root.
  required final String parentPath,
  required final Map<String, FolderCover> covers,
}) {
  static const empty = ClassFolders(parentPath: '', covers: {});

  /// Loads the folders in this semester's binder,
  /// or the main folders if there's no binder.
  static Future<ClassFolders> load() async {
    await stows.binderName.waitUntilRead();
    final binder = NoteOrganizer.cleanFolderName(stows.binderName.value);
    if (binder.isNotEmpty) {
      final children = await FileManager.getChildrenOfDirectory('/$binder');
      if (children != null && children.directories.isNotEmpty)
        return ClassFolders(
          parentPath: '/$binder',
          covers: FolderCoverStore.loadAll('/$binder', children.directories),
        );
    }
    final children = await FileManager.getChildrenOfDirectory('/');
    return ClassFolders(
      parentPath: '',
      covers: FolderCoverStore.loadAll('', children?.directories ?? const []),
    );
  }
}
