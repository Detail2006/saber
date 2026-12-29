import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:logging/logging.dart';
import 'package:mutex/mutex.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// The typed-up notes for one handwritten page.
class const PageNotes({
  /// The index of the page when it was read.
  required final int pageIndex,

  /// Identifies what the page looked like when it was read.
  required final String imageHash,
  required final String markdown,
  required final String model,
}) {
  factory fromJson(Map<String, dynamic> json) => PageNotes(
    pageIndex: json['page'] as int,
    imageHash: json['hash'] as String,
    markdown: json['markdown'] as String,
    model: json['model'] as String,
  );

  Map<String, dynamic> toJson() => {
    'page': pageIndex,
    'hash': imageHash,
    'markdown': markdown,
    'model': model,
  };
}

/// Saves [PageNotes] in a file next to the note, e.g. `/ECEN 314/Lecture 5.sbn2.ai`.
abstract class PageNotesStore {
  static const extension = '.ai';

  static final log = Logger('PageNotesStore');

  /// Stops two pages that finish together from overwriting each other.
  static final _saveLock = Mutex();

  static String hashImage(Uint8List png) => sha256.convert(png).toString();

  /// [notePath] includes the note's own extension.
  static Future<List<PageNotes>> load(String notePath) async {
    try {
      final bytes = await FileManager.readFile('$notePath$extension');
      if (bytes == null) return [];
      final json = jsonDecode(utf8.decode(bytes)) as List;
      return [
        for (final entry in json)
          PageNotes.fromJson(entry as Map<String, dynamic>),
      ];
    } catch (e, st) {
      log.warning('Could not load page notes', e, st);
      return [];
    }
  }

  /// Finds the notes for a page.
  ///
  /// An exact match wins, so that notes follow a page that has moved.
  /// Otherwise this returns the notes last made at [pageIndex], whose
  /// [PageNotes.imageHash] is then different from [imageHash].
  static PageNotes? find(
    List<PageNotes> all, {
    required int pageIndex,
    required String imageHash,
  }) {
    PageNotes? samePlace;
    for (final notes in all) {
      if (notes.imageHash == imageHash) return notes;
      if (notes.pageIndex == pageIndex) samePlace = notes;
    }
    return samePlace;
  }

  static Future<void> save(String notePath, PageNotes notes) =>
      _saveLock.protect(() => _save(notePath, notes));

  static Future<void> _save(String notePath, PageNotes notes) async {
    final all = await load(notePath);
    all.removeWhere(
      (other) =>
          other.pageIndex == notes.pageIndex ||
          other.imageHash == notes.imageHash,
    );
    all.add(notes);
    await FileManager.writeFile(
      '$notePath$extension',
      utf8.encode(jsonEncode(all)),
      awaitWrite: true,
      alsoUpload: false,
    );
  }
}
