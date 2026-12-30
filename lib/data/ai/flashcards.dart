import 'dart:convert';

import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:mutex/mutex.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// One question and its answer, made from a single handwritten page.
class const Flashcard({
  /// The page this card was made from.
  required final int pageIndex,

  /// Identifies what the page looked like when the cards were made, so we can
  /// tell when the typed notes have changed since.
  required final String imageHash,
  required final String question,
  required final String answer,
}) {
  factory fromJson(Map<String, dynamic> json) => Flashcard(
        pageIndex: json['page'] as int,
        imageHash: json['hash'] as String,
        question: json['question'] as String,
        answer: json['answer'] as String,
      );

  Map<String, dynamic> toJson() => {
        'page': pageIndex,
        'hash': imageHash,
        'question': question,
        'answer': answer,
      };
}

/// Saves question/answer cards in a file next to the note, e.g.
/// `/ECEN 314/Lecture 5.sbn2.cards`, mirroring [PageNotesStore].
abstract class FlashcardsStore {
  static const extension = '.cards';

  static final log = Logger('FlashcardsStore');

  /// Stops two pages that finish together from overwriting each other.
  static final _saveLock = Mutex();

  /// The cards that were last made for this note, in any order.
  static Future<List<Flashcard>> load(String notePath) async {
    try {
      final bytes = await FileManager.readFile('$notePath$extension');
      if (bytes == null) return const [];
      final json = jsonDecode(utf8.decode(bytes)) as List;
      return [
        for (final entry in json)
          Flashcard.fromJson(entry as Map<String, dynamic>),
      ];
    } catch (e, st) {
      log.warning('Could not load flashcards', e, st);
      return const [];
    }
  }

  /// The cards made from [pageIndex].
  static List<Flashcard> forPage(List<Flashcard> all, int pageIndex) =>
      all.where((card) => card.pageIndex == pageIndex).toList();

  /// Saves [cards], replacing only the cards for the pages they came from.
  static Future<void> save(String notePath, List<Flashcard> cards) =>
      _saveLock.protect(() => _save(notePath, cards));

  static Future<void> _save(String notePath, List<Flashcard> cards) async {
    // List.of so we can mutate it even when load returned const [].
    final all = List.of(await load(notePath));
    final pages = <int>{for (final card in cards) card.pageIndex};
    all.removeWhere((card) => pages.contains(card.pageIndex));
    all.addAll(cards);
    await FileManager.writeFile(
      '$notePath$extension',
      utf8.encode(jsonEncode(all)),
      awaitWrite: true,
      alsoUpload: false,
    );
  }

  /// Turns one page's typed notes into cards. Throws [AiException] if the model
  /// returned nothing usable, so the caller can keep any old cards.
  static Future<List<Flashcard>> make({
    required AiClient client,
    required String markdown,
    required int pageIndex,
    required String imageHash,
  }) async {
    final reply = await client.flashcards(markdown);
    final cards = parse(reply.text, pageIndex: pageIndex, imageHash: imageHash);
    if (cards.isEmpty)
      throw const AiException(
        'The model didn\'t return any usable flashcards. Try again.',
      );
    return cards;
  }

  /// Splits a plain-text AI reply into cards.
  ///
  /// Each card is two markers on their own lines, `===Q===` then `===A===`.
  /// A card with a blank question or answer, or an answer with no question,
  /// is skipped, so a broken reply just yields fewer cards.
  @visibleForTesting
  static List<Flashcard> parse(
    String reply, {
    required int pageIndex,
    required String imageHash,
  }) {
    final cards = <Flashcard>[];
    final question = StringBuffer();
    final answer = StringBuffer();
    var inQuestion = false;
    var inAnswer = false;

    void flush() {
      final q = question.toString().trim();
      final a = answer.toString().trim();
      if (q.isNotEmpty && a.isNotEmpty)
        cards.add(
          Flashcard(
            pageIndex: pageIndex,
            imageHash: imageHash,
            question: q,
            answer: a,
          ),
        );
      question.clear();
      answer.clear();
      inQuestion = false;
      inAnswer = false;
    }

    for (final line in const LineSplitter().convert(reply)) {
      final trimmed = line.trim();
      if (trimmed == '===Q===') {
        // A new question starts; finish any card we were answering. A question
        // with no answer yet is broken, so it's dropped by the clear below.
        if (inAnswer) {
          flush();
        } else {
          question.clear();
          answer.clear();
        }
        inQuestion = true;
      } else if (trimmed == '===A===') {
        inQuestion = false;
        inAnswer = true;
      } else if (inAnswer) {
        answer.writeln(line);
      } else if (inQuestion) {
        question.writeln(line);
      }
    }
    flush();
    return cards;
  }
}
