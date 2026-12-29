import 'dart:convert';
import 'dart:typed_data';

import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:pool/pool.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/lecture_recorder.dart';
import 'package:saber/data/ai/page_notes.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// Combines the typed pages of a note with what was said in the lecture.
///
/// The typed pages are used word for word. The AI only writes the summary and
/// the additions, which are labelled, so it can't quietly change any math.
abstract class StudyNotes {
  static const extension = '.md';

  static final log = Logger('StudyNotes');

  /// Returns the study notes that were last made, as Markdown.
  static Future<String?> load(String notePath) async {
    final bytes = await FileManager.readFile('$notePath$extension');
    return bytes == null ? null : utf8.decode(bytes, allowMalformed: true);
  }

  /// Makes the study notes and saves them next to the note.
  static Future<String> make({
    required AiClient client,
    required String title,
    required String Function() getNotePath,
    required int pageCount,

    /// Returns a PNG of a page, or null if the page is empty.
    required Future<Uint8List?> Function(int pageIndex) getPageImage,
    required List<TranscriptEntry> transcript,
    required void Function(String step) onStep,
  }) async {
    final pages = await _readPages(
      client: client,
      getNotePath: getNotePath,
      pageCount: pageCount,
      getPageImage: getPageImage,
      onStep: onStep,
    );
    if (pages.isEmpty && transcript.isEmpty)
      throw const AiException('Write or record something first.');

    onStep('Writing the summary…');
    final reply = await client.finishLecture(
      pages: pages,
      transcript: transcript.map((entry) => entry.text).join('\n'),
    );
    final markdown = combine(title: title, pages: pages, aiReply: reply.text);
    await FileManager.writeFile(
      '${getNotePath()}$extension',
      utf8.encode(markdown),
      awaitWrite: true,
      alsoUpload: false,
    );
    return markdown;
  }

  /// Returns the typed notes by page index, reading any pages that are new or
  /// were edited since they were last read.
  static Future<Map<int, String>> _readPages({
    required AiClient client,
    required String Function() getNotePath,
    required int pageCount,
    required Future<Uint8List?> Function(int pageIndex) getPageImage,
    required void Function(String step) onStep,
  }) async {
    final saved = await PageNotesStore.load(getNotePath());
    final pages = <int, String>{};
    final toRead = <int, (Uint8List png, String hash)>{};
    for (var i = 0; i < pageCount; ++i) {
      onStep('Checking page ${i + 1} of $pageCount…');
      final png = await getPageImage(i);
      if (png == null) continue;
      final hash = PageNotesStore.hashImage(png);
      final notes = PageNotesStore.find(saved, pageIndex: i, imageHash: hash);
      if (notes != null && notes.imageHash == hash) {
        pages[i] = notes.markdown;
      } else {
        toRead[i] = (png, hash);
      }
    }

    var done = 0;
    final pool = Pool(2);
    await Future.wait([
      for (final MapEntry(key: i, value: (png, hash)) in toRead.entries)
        pool.withResource(() async {
          onStep('Reading your handwriting (${done + 1}/${toRead.length})…');
          final AiReply reply;
          try {
            reply = await client.readPage(png);
          } on AiException catch (e) {
            throw AiException(
              'Page ${i + 1}: ${e.message} '
              'Pages that worked are saved, so you can try again.',
            );
          }
          await PageNotesStore.save(
            getNotePath(),
            PageNotes(
              pageIndex: i,
              imageHash: hash,
              markdown: reply.text,
              model: reply.model,
            ),
          );
          pages[i] = reply.text;
          ++done;
        }),
    ]);
    return {
      for (var i = 0; i < pageCount; ++i)
        i: ?pages[i],
    };
  }

  static final _marker = RegExp(
    r'^[ \t]*===[ \t]*(?:SUMMARY|PAGE[ \t]+(\d+))[ \t]*===[ \t]*$',
    multiLine: true,
    caseSensitive: false,
  );

  /// Puts together the summary, the typed pages, and what the AI found in the
  /// transcript that wasn't written on each page.
  @visibleForTesting
  static String combine({
    required String title,
    required Map<int, String> pages,
    required String aiReply,
  }) {
    final summary = StringBuffer();
    final additions = <int, String>{};
    final markers = _marker.allMatches(aiReply).toList();
    if (markers.isEmpty) summary.write(aiReply.trim());
    for (var i = 0; i < markers.length; ++i) {
      final end = i + 1 < markers.length
          ? markers[i + 1].start
          : aiReply.length;
      final text = aiReply.substring(markers[i].end, end).trim();
      if (text.isEmpty || text.toLowerCase() == 'none') continue;

      final pageNumber = int.tryParse(markers[i][1] ?? '');
      if (pageNumber != null && pages.containsKey(pageNumber - 1)) {
        additions[pageNumber - 1] = text;
      } else {
        // Don't lose anything meant for a page that doesn't exist
        if (summary.isNotEmpty) summary.write('\n\n');
        summary.write(text);
      }
    }

    final out = StringBuffer('# $title\n\n## Summary\n\n$summary\n');
    pages.forEach((pageIndex, markdown) {
      out.write('\n---\n\n*Page ${pageIndex + 1}*\n\n$markdown\n');
      if (additions[pageIndex] case final addition?) {
        final quoted = const LineSplitter()
            .convert(addition)
            .map((line) => line.isEmpty ? '>' : '> $line')
            .join('\n');
        out.write(
          '\n> **From the recording (not in your notes)**\n>\n$quoted\n',
        );
      }
    });
    return out.toString();
  }

  /// Splits Markdown into pieces that can be placed on PDF pages one by one.
  ///
  /// Math blocks, code blocks and quotes stay whole, and a heading stays with
  /// whatever comes after it.
  static List<String> splitBlocks(String markdown) {
    final blocks = <String>[];
    final current = <String>[];
    var inMath = false, inCode = false;

    bool isHeading(String line) => RegExp('^#{1,6} ').hasMatch(line);
    void endBlock() {
      final text = current.join('\n').trim();
      if (text.isEmpty) return current.clear();
      // Keep going if there's nothing but headings and page labels so far
      final isOnlyLabels = current.every(
        (line) =>
            line.trim().isEmpty ||
            isHeading(line) ||
            line.trim() == '---' ||
            RegExp(r'^\*Page \d+\*$').hasMatch(line.trim()),
      );
      if (isOnlyLabels) return;
      blocks.add(text);
      current.clear();
    }

    for (final line in const LineSplitter().convert(markdown)) {
      if (!inMath && !inCode) {
        final startsBlock =
            isHeading(line) ||
            line.trim() == '---' ||
            RegExp(r'^(?:[-*+]|\d+[.)]) ').hasMatch(line);
        if (line.trim().isEmpty || startsBlock) endBlock();
      }
      current.add(line);
      if (!inMath && line.trimLeft().startsWith('```')) inCode = !inCode;
      if (!inCode && r'$$'.allMatches(line).length.isOdd) inMath = !inMath;
    }
    endBlock();
    // Only headings can be left over here
    final rest = current.join('\n').trim();
    if (rest.isNotEmpty) blocks.add(rest);
    return blocks;
  }
}
