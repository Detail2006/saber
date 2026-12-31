import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/file_manager/folder_cover.dart';
import 'package:saber/data/is_this_a_test.dart';
import 'package:saber/pages/editor/editor.dart';

/// What to show about a note besides its preview.
class const NoteMeta({
  required final String title,

  /// The name of the folder it's in, or null if it's not in one.
  required final String? folder,

  /// The color of that folder's binder.
  required final Color? color,
}) {
  /// [filePath] has no extension.
  factory of(String filePath) {
    final parent = p.posix.dirname(filePath);
    final isLoose = parent == '/' || parent == '.';
    return NoteMeta(
      title: p.posix.basename(filePath),
      folder: isLoose ? null : p.posix.basename(parent),
      color: isLoose ? null : FolderCoverStore.colorOf(parent),
    );
  }

  /// When a note was last changed, e.g. `Today, 2:30 PM`.
  static String lastEdited(String filePath, {DateTime? now}) {
    // Files in tests are always new
    if (isThisATest && now == null) return 'Today, 2:30 PM';

    now ??= DateTime.now();
    final edited = FileManager.lastModified('$filePath${Editor.extension}');
    return describeDate(edited, now);
  }

  @visibleForTesting
  static String describeDate(DateTime date, DateTime now) {
    // UTC so that daylight saving time doesn't matter
    final days = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(date.year, date.month, date.day)).inDays;
    final time = DateFormat.jm().format(date);
    return switch (days) {
      0 => 'Today, $time',
      1 => 'Yesterday, $time',
      > 1 && < 7 => DateFormat.EEEE().format(date),
      _ when date.year == now.year => DateFormat.MMMd().format(date),
      _ => DateFormat.yMMMd().format(date),
    };
  }
}
