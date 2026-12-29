import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/lecture_recorder.dart';
import 'package:saber/data/ai/page_notes.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/editor/editor.dart';

/// A class that notes can be filed under. [folder] is also its folder name.
class const ClassFolder(final String folder, final String description);

/// Files new notes into a folder for each class, inside the semester's binder.
///
/// Only notes that aren't in a class folder yet are ever moved.
abstract class NoteOrganizer {
  static final log = Logger('NoteOrganizer');

  /// Models that can read handwriting and don't use up the main AI budget.
  static const _models = [
    'ornith-ai/Ornith-1.5-397B',
    'mistralai/Mistral-Medium-3.5-128B',
  ];

  /// Notes that are being sorted. Opening one again takes it out of this set,
  /// which stops it from being moved while it's being edited.
  static final _pending = <String>{};

  static Future<void> _waitForSettings() => Future.wait([
    stows.autoOrganize.waitUntilRead(),
    stows.binderName.waitUntilRead(),
    stows.classList.waitUntilRead(),
    stows.organizerSkippedNotes.waitUntilRead(),
  ]);

  /// Reads one class per line, e.g. `ECEN 314: Signals and Systems`.
  @visibleForTesting
  static List<ClassFolder> parseClasses(String lines) {
    final classes = <String, ClassFolder>{};
    for (final line in const LineSplitter().convert(lines)) {
      final colon = line.indexOf(':');
      final folder = cleanFolderName(
        colon < 0 ? line : line.substring(0, colon),
      );
      if (folder.isEmpty) continue;
      final description = colon < 0 ? '' : line.substring(colon + 1).trim();
      classes.putIfAbsent(
        folder.toLowerCase(),
        () => ClassFolder(folder, description),
      );
    }
    return classes.values.toList();
  }

  /// Removes characters that can't be used in folder names.
  static String cleanFolderName(String name) => name
      .replaceAll(RegExp(r'[/\\:*?"<>|]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp(r'^[. ]+'), '')
      .replaceFirst(RegExp(r'[. ]+$'), '');

  static String _folderPath(String binder, String folder) =>
      binder.isEmpty ? '/$folder' : '/$binder/$folder';

  /// Whether a note is still loose, i.e. on the home screen or directly in the
  /// binder. [notePath] has no extension.
  @visibleForTesting
  static bool isLoose(String notePath, String binder) {
    final parent = p.posix.dirname(notePath);
    return parent == '/' || (binder.isNotEmpty && parent == '/$binder');
  }

  /// Makes the folders for the binder and its classes, if they don't exist.
  static Future<void> createFolders() async {
    await _waitForSettings();
    final binder = cleanFolderName(stows.binderName.value);
    for (final ClassFolder(:folder) in parseClasses(stows.classList.value))
      await FileManager.createFolder(_folderPath(binder, folder));
  }

  /// Whether [notePath], without its extension, should be sorted.
  static Future<bool> shouldOrganize(String notePath) async {
    await _waitForSettings();
    return stows.autoOrganize.value &&
        parseClasses(stows.classList.value).isNotEmpty &&
        isLoose(notePath, cleanFolderName(stows.binderName.value)) &&
        !stows.organizerSkippedNotes.value.split('\n').contains(notePath) &&
        !Editor.isReservedPath(notePath);
  }

  /// Call this when a note is opened, so that it isn't moved while in use.
  static void onNoteOpened(String notePath, ScaffoldMessengerState? messenger) {
    _pending.remove(
      notePath.endsWith(Editor.extension)
          ? notePath.substring(0, notePath.length - Editor.extension.length)
          : notePath,
    );
    // "Undo" would move a note that might be open now
    if (_undoMessage != null) messenger?.hideCurrentSnackBar();
  }

  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>?
  _undoMessage;

  /// Files a note that was just closed under the class it belongs to.
  ///
  /// Returns its new path, or null if it wasn't moved. Paths don't have
  /// extensions. [firstPage] is a PNG.
  static Future<String?> organize({
    required String notePath,
    required Uint8List firstPage,
    required ScaffoldMessengerState? messenger,
  }) async {
    if (!_pending.add(notePath)) return null;
    try {
      final file = notePath + Editor.extension;
      final typedNotes = (await PageNotesStore.load(
        file,
      )).map((notes) => notes.markdown).join('\n\n');
      final transcript = (await TranscriptStore.load(
        file,
      )).map((entry) => entry.text).join(' ');

      final classes = parseClasses(stows.classList.value);
      final client = await AiClient.fromSettings(models: _models);
      final int? choice;
      try {
        choice = await client.chooseClass(
          classes: [
            for (final ClassFolder(:folder, :description) in classes)
              if (description.isEmpty)
                folder
              else
                '$folder: $description',
          ],
          title: p.posix.basename(notePath),
          typedNotes: typedNotes,
          transcript: transcript,
          firstPage: firstPage,
        );
      } finally {
        client.close();
      }
      if (choice == null) {
        log.info('Not sure which class a note belongs to, so it stays put');
        return null;
      }

      // Don't move the note if it was opened or deleted in the meantime
      if (!_pending.contains(notePath)) return null;
      if (!FileManager.doesFileExist(file)) return null;

      final folder = classes[choice].folder;
      final binder = cleanFolderName(stows.binderName.value);
      final newPath = await _move(
        notePath,
        '${_folderPath(binder, folder)}/${p.posix.basename(notePath)}',
      );
      _showUndo(messenger, folder: folder, oldPath: notePath, newPath: newPath);
      return newPath;
    } on AiException catch (e) {
      log.warning('Could not sort a note: $e');
      return null;
    } catch (e, st) {
      log.severe('Could not sort a note', e, st);
      return null;
    } finally {
      _pending.remove(notePath);
    }
  }

  static Future<String> _move(String from, String to) async {
    final moved = await FileManager.moveFile(
      from + Editor.extension,
      to + Editor.extension,
    );
    return moved.substring(0, moved.length - Editor.extension.length);
  }

  static void _showUndo(
    ScaffoldMessengerState? messenger, {
    required String folder,
    required String oldPath,
    required String newPath,
  }) {
    if (messenger == null || !messenger.mounted) return;
    final message = _undoMessage = messenger.showSnackBar(
      SnackBar(
        content: Text('Filed in $folder'),
        duration: const Duration(seconds: 8),
        persist: false,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => unawaited(_undo(oldPath: oldPath, newPath: newPath)),
        ),
      ),
    );
    unawaited(
      message.closed.then((_) {
        if (_undoMessage == message) _undoMessage = null;
      }),
    );
  }

  static Future<void> _undo({
    required String oldPath,
    required String newPath,
  }) async {
    try {
      final restored = await _move(newPath, oldPath);
      // Leave this note alone from now on
      stows.organizerSkippedNotes.value =
          '${stows.organizerSkippedNotes.value}\n$restored'.trim();
    } catch (e, st) {
      log.severe('Could not undo filing a note', e, st);
    }
  }
}
