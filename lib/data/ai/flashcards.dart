import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:mutex/mutex.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/page_notes.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// One question and its answer, made from a single handwritten page.
class const Flashcard({
  /// The page this card was made from.
  required final int pageIndex,

  /// Identifies what the page looked like when its typed notes were made.
  required final String imageHash,

  /// Identifies the typed notes this card was made from, since reading an
  /// unchanged page again can give different notes. Null if it's not known.
  final String? notesHash,
  required final String question,
  required final String answer,
}) {
  /// Returns null if [json] isn't a complete card.
  static Flashcard? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final pageIndex = json['page'];
    final imageHash = json['hash'];
    final notesHash = json['notesHash'];
    final question = json['question'];
    final answer = json['answer'];
    if (pageIndex is! int ||
        imageHash is! String ||
        question is! String ||
        answer is! String)
      return null;
    return Flashcard(
      pageIndex: pageIndex,
      imageHash: imageHash,
      notesHash: notesHash is String ? notesHash : null,
      question: question,
      answer: answer,
    );
  }

  Map<String, dynamic> toJson() => {
    'page': pageIndex,
    'hash': imageHash,
    'notesHash': notesHash,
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

  static String hashNotes(String markdown) =>
      sha256.convert(utf8.encode(markdown)).toString();

  /// The cards that were last made for this note, in any order.
  static Future<List<Flashcard>> load(String notePath) async {
    try {
      return await _read(notePath);
    } catch (e, st) {
      log.warning('Could not load flashcards', e, st);
      return [];
    }
  }

  /// Like [load], but throws if the file exists and can't be read.
  static Future<List<Flashcard>> _read(String notePath) async {
    final bytes = await FileManager.readFile('$notePath$extension');
    return bytes == null ? [] : decode(bytes);
  }

  /// Skips anything that isn't a complete card, so one bad entry doesn't lose
  /// the rest.
  @visibleForTesting
  static List<Flashcard> decode(List<int> bytes) {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      // Don't log the exception, since it quotes the cards
      log.warning('The flashcards file is damaged');
      return [];
    }
    if (json is! List) return [];
    return [for (final entry in json) ?Flashcard.tryFromJson(entry)];
  }

  /// Finds the cards for a page, with the same rules as [PageNotesStore.find].
  ///
  /// An exact match wins, so that cards follow a page that has moved.
  /// Otherwise this returns the cards last made at [pageIndex], whose
  /// [Flashcard.imageHash] is then different from [imageHash].
  ///
  /// [elsewhere] has the image hashes of other pages in the note. Their cards
  /// are never returned just because they were made at [pageIndex].
  static List<Flashcard> find(
    List<Flashcard> all, {
    required int pageIndex,
    required String imageHash,
    Set<String> elsewhere = const {},
  }) {
    final found = all.any((card) => card.imageHash == imageHash)
        ? imageHash
        : all
              .where(
                (card) =>
                    card.pageIndex == pageIndex &&
                    !elsewhere.contains(card.imageHash),
              )
              .lastOrNull
              ?.imageHash;
    return all.where((card) => card.imageHash == found).toList();
  }

  /// Whether the page, or its typed [notes], changed after [cards] were made.
  /// [imageHash] is for the page as it looks now.
  static bool areOutdated(
    List<Flashcard> cards, {
    required String imageHash,
    required PageNotes? notes,
  }) {
    // Notes for an older version of the page can't tell us anything
    final notesHash = notes != null && notes.imageHash == imageHash
        ? hashNotes(notes.markdown)
        : null;
    return cards.any(
      (card) =>
          card.imageHash != imageHash ||
          (notesHash != null &&
              card.notesHash != null &&
              card.notesHash != notesHash),
    );
  }

  /// Saves [cards], replacing only the cards that [find] returns for the pages
  /// they came from.
  ///
  /// Throws if the existing cards can't be read, instead of overwriting them.
  static Future<void> save(
    String notePath,
    List<Flashcard> cards, {
    Set<String> elsewhere = const {},
  }) => _saveLock.protect(() => _save(notePath, cards, elsewhere));

  static Future<void> _save(
    String notePath,
    List<Flashcard> cards,
    Set<String> elsewhere,
  ) async {
    final all = await _read(notePath);
    final replaced = {
      for (final card in cards)
        ...find(
          all,
          pageIndex: card.pageIndex,
          imageHash: card.imageHash,
          elsewhere: elsewhere,
        ),
    };
    all.removeWhere(replaced.contains);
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
    final cards = parse(
      reply.text,
      pageIndex: pageIndex,
      imageHash: imageHash,
      notesHash: hashNotes(markdown),
      cutOff: reply.text.endsWith(AiClient.cutOffNote),
    );
    if (cards.isEmpty)
      throw const AiException(
        'The model didn\'t return any usable flashcards. Try again.',
      );
    return cards;
  }

  /// `===Q===` or `===A===`, allowing for bold, stray spaces, and text that
  /// starts on the same line.
  static final _marker = RegExp(
    r'^[\s*_#>`]*===[ \t]*([QA])[ \t]*===[*_`]*(.*)$',
    caseSensitive: false,
  );

  static final _fence = RegExp(r'^[ \t]*```', multiLine: true);
  static final _emptyFenceAtEnd = RegExp(
    r'(?:^|\n)[ \t]*```\s*\n[ \t]*```\w*$',
  );
  static final _fenceAtEnd = RegExp(r'(?:^|\n)[ \t]*```\w*$');

  /// Trims [text], and removes what's left of a code fence that was put around
  /// a card. A code block inside the card is kept.
  static String _clean(String text) {
    text = text.trim().replaceFirst(_emptyFenceAtEnd, '');
    if (_fence.allMatches(text).length.isOdd)
      text = text.replaceFirst(_fenceAtEnd, '');
    return text.trim();
  }

  /// Splits a plain-text AI reply into cards.
  ///
  /// Each card is two markers on their own lines, `===Q===` then `===A===`.
  /// A card with a blank question or answer, or an answer with no question,
  /// is skipped, so a broken reply just yields fewer cards.
  /// If the reply was [cutOff], its last card is incomplete and is skipped too.
  @visibleForTesting
  static List<Flashcard> parse(
    String reply, {
    required int pageIndex,
    required String imageHash,
    String? notesHash,
    bool cutOff = false,
  }) {
    final cards = <Flashcard>[];
    final question = StringBuffer();
    final answer = StringBuffer();
    var inQuestion = false;
    var inAnswer = false;

    void flush() {
      final q = _clean(question.toString());
      final a = _clean(answer.toString());
      if (q.isNotEmpty && a.isNotEmpty)
        cards.add(
          Flashcard(
            pageIndex: pageIndex,
            imageHash: imageHash,
            notesHash: notesHash,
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
      final marker = _marker.firstMatch(line);
      if (marker == null) {
        if (inAnswer) {
          answer.writeln(line);
        } else if (inQuestion) {
          question.writeln(line);
        }
      } else if (marker[1]!.toUpperCase() == 'Q') {
        // A new question starts; finish any card we were answering. A question
        // with no answer yet is broken, so it's dropped by the clear below.
        if (inAnswer) {
          flush();
        } else {
          question.clear();
          answer.clear();
        }
        inQuestion = true;
        question.writeln(marker[2]);
      } else {
        // A second answer to the same question becomes its own paragraph
        if (inAnswer) answer.writeln();
        inQuestion = false;
        inAnswer = true;
        answer.writeln(marker[2]);
      }
    }
    if (!cutOff) flush();
    return cards;
  }
}
