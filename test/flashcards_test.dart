import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/ai/flashcards_screen.dart';
import 'package:saber/components/ai/page_notes_panel.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/flashcards.dart';
import 'package:saber/data/ai/page_notes.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';

import 'utils/test_mock_channel_handlers.dart';

http.Response _reply(String text, {String finishReason = 'stop'}) => http
    .Response.bytes(
      utf8.encode(
        jsonEncode({
          'choices': [
            {
              'message': {'content': text},
              'finish_reason': finishReason,
            },
          ],
        }),
      ),
      200,
    );

Flashcard _card(int pageIndex, String imageHash, {String? notesHash}) =>
    Flashcard(
      pageIndex: pageIndex,
      imageHash: imageHash,
      notesHash: notesHash,
      question: 'Q $imageHash',
      answer: 'A $imageHash',
    );

/// Prepares an empty folder for notes, and deletes it after the test.
Future<void> _setUpFolder(String parent) async {
  setupMockPathProvider();
  await FileManager.init(shouldWatchRootDirectory: false);
  final directory = Directory('${FileManager.documentsDirectory}$parent');
  if (directory.existsSync()) directory.deleteSync(recursive: true);
  addTearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });
}

void main() {
  FlavorConfig.setup();

  group('FlashcardsStore.parse', () {
    test('splits Q/A blocks and keeps LaTeX intact', () {
      final reply = [
        '===Q===',
        r'Express $\frac{1}{2}$ as a decimal.',
        '===A===',
        r'$\frac{1}{2} = 0.5$',
        '',
        '===Q===',
        "State Newton's second law.",
        '===A===',
        'Force equals mass times acceleration.',
      ].join('\n');

      final cards = FlashcardsStore.parse(
        reply,
        pageIndex: 3,
        imageHash: 'hash',
      );

      expect(cards, hasLength(2));
      expect(cards[0].question, r'Express $\frac{1}{2}$ as a decimal.');
      expect(cards[0].answer, r'$\frac{1}{2} = 0.5$');
      expect(cards[1].question, "State Newton's second law.");
      expect(cards[1].answer, 'Force equals mass times acceleration.');
      expect(cards.every((c) => c.pageIndex == 3 && c.imageHash == 'hash'),
          true);
    });

    test('skips cards with a blank question or answer', () {
      final reply = [
        '===Q===',
        '',
        '===A===',
        'An answer with no question.',
        '',
        '===Q===',
        'A question with no answer.',
      ].join('\n');

      expect(FlashcardsStore.parse(reply, pageIndex: 0, imageHash: 'h'),
          isEmpty);
    });

    test('a stray question before a complete card is dropped', () {
      final reply = [
        '===Q===',
        'orphan',
        '===Q===',
        'real question',
        '===A===',
        'real answer',
      ].join('\n');

      final cards = FlashcardsStore.parse(reply, pageIndex: 0, imageHash: 'h');
      expect(cards, hasLength(1));
      expect(cards.single.question, 'real question');
    });

    List<(String, String)> parse(String reply, {bool cutOff = false}) => [
      for (final card in FlashcardsStore.parse(
        reply,
        pageIndex: 0,
        imageHash: 'h',
        cutOff: cutOff,
      ))
        (card.question, card.answer),
    ];

    test('allows markers with bold, spaces and text on the same line', () {
      expect(
        parse(
          '**===Q===**\nQ1\n**===A===**\nA1\n'
          '  === q === \nQ2\n### ===A===\nA2\n'
          '===Q=== Q3\n===A=== **A3**',
        ),
        [('Q1', 'A1'), ('Q2', 'A2'), ('Q3', '**A3**')],
      );
    });

    test('drops fences around cards but keeps code blocks', () {
      expect(
        parse(
          '```text\n===Q===\nQ1\n===A===\nA1\n```\n\n'
          '```text\n===Q===\nQ2\n===A===\nA2\n```',
        ),
        [('Q1', 'A1'), ('Q2', 'A2')],
      );
      expect(parse('===Q===\nQ\n===A===\nCode:\n```c\nx = 1;\n```'), [
        ('Q', 'Code:\n```c\nx = 1;\n```'),
      ]);
    });

    test('an answer without a question makes no card', () {
      expect(parse('===A===\nA0\n===Q===\nQ1\n===A===\nA1'), [('Q1', 'A1')]);
    });

    test('joins several answers to one question', () {
      expect(parse('===Q===\nQ\n===A===\nA1\n===A===\nA2'), [
        ('Q', 'A1\n\n\nA2'),
      ]);
    });

    test('skips the unfinished card at the end of a cut off reply', () {
      const reply = '===Q===\nQ1\n===A===\nA1\n===Q===\nQ2\n===A===\nHal';
      expect(parse(reply, cutOff: true), [('Q1', 'A1')]);
      expect(parse(reply), hasLength(2));
    });
  });

  group('FlashcardsStore.find', () {
    test('prefers an exact match over the same place', () {
      final moved = _card(0, 'a');
      final samePlace = _card(2, 'b');
      List<Flashcard> find(
        String hash,
        int page, {
        Set<String> elsewhere = const {},
      }) => FlashcardsStore.find(
        [moved, samePlace],
        pageIndex: page,
        imageHash: hash,
        elsewhere: elsewhere,
      );
      expect(find('a', 2), [moved]);
      expect(find('changed', 2), [samePlace]);
      expect(find('new', 5), isEmpty);
      expect(find('inserted', 0, elsewhere: {'a'}), isEmpty);
    });
  });

  group('FlashcardsStore.areOutdated', () {
    PageNotes notes(String hash, String markdown) => PageNotes(
      pageIndex: 0,
      imageHash: hash,
      markdown: markdown,
      model: '',
    );
    final cards = [
      _card(0, 'a', notesHash: FlashcardsStore.hashNotes('first')),
    ];
    bool outdated(String pageHash, PageNotes? notes) =>
        FlashcardsStore.areOutdated(cards, imageHash: pageHash, notes: notes);

    test('is false while the page and notes are the same', () {
      expect(outdated('a', notes('a', 'first')), false);
      expect(outdated('a', null), false);
    });

    test('notices an edited page, even if the notes are old too', () {
      expect(outdated('b', notes('a', 'first')), true);
      expect(outdated('b', notes('b', 'second')), true);
    });

    test('notices new notes for an unchanged page', () {
      expect(outdated('a', notes('a', 'second')), true);
    });

    test('is false if an edit was undone', () {
      expect(outdated('a', notes('b', 'second')), false);
    });
  });

  group('FlashcardsStore save and load', () {
    test('save replaces only that page\'s cards', () async {
      const parent = '/flashcards_test';
      await _setUpFolder(parent);

      const notePath = '$parent/Notes.sbn2';
      await FlashcardsStore.save(
        notePath,
        const [
          Flashcard(pageIndex: 0, imageHash: 'a', question: 'Q0', answer: 'A0'),
          Flashcard(pageIndex: 1, imageHash: 'b', question: 'Q1', answer: 'A1'),
        ],
      );

      expect(
        FlashcardsStore.find(
          await FlashcardsStore.load(notePath),
          pageIndex: 0,
          imageHash: 'a',
        ).single.question,
        'Q0',
      );

      // Remaking page 0 leaves page 1's cards alone.
      await FlashcardsStore.save(
        notePath,
        const [
          Flashcard(
            pageIndex: 0,
            imageHash: 'c',
            question: 'Q0 new',
            answer: 'A0 new',
          ),
        ],
      );
      final all = await FlashcardsStore.load(notePath);
      expect(all, hasLength(2));
      expect(
        FlashcardsStore.find(
          all,
          pageIndex: 0,
          imageHash: 'c',
        ).single.question,
        'Q0 new',
      );
      expect(
        FlashcardsStore.find(
          all,
          pageIndex: 1,
          imageHash: 'b',
        ).single.question,
        'Q1',
      );
    });

    test('save keeps the cards of pages that moved', () async {
      const parent = '/flashcards_moved_test';
      await _setUpFolder(parent);
      const notePath = '$parent/Notes.sbn2';
      Future<List<(int, String)>> saved() async => [
        for (final card in await FlashcardsStore.load(notePath))
          (card.pageIndex, card.imageHash),
      ];
      await FlashcardsStore.save(notePath, [_card(0, 'a'), _card(1, 'b')]);

      // A page is inserted at the start, so a is now page 1 and b is page 2.
      // Remaking a's cards must not leave the old ones, or delete b's.
      await FlashcardsStore.save(notePath, [_card(1, 'a')]);
      expect(await saved(), unorderedEquals([(1, 'a'), (1, 'b')]));

      // The new first page is known not to be an edited a or b
      await FlashcardsStore.save(
        notePath,
        [_card(1, 'c')],
        elsewhere: {'a', 'b'},
      );
      expect(await saved(), unorderedEquals([(1, 'a'), (1, 'b'), (1, 'c')]));
    });

    test('save replaces all of a page\'s old cards with all new ones', () async {
      const parent = '/flashcards_several_test';
      await _setUpFolder(parent);
      const notePath = '$parent/Notes.sbn2';
      await FlashcardsStore.save(notePath, [_card(0, 'a'), _card(0, 'a')]);
      await FlashcardsStore.save(notePath, [_card(0, 'b'), _card(0, 'b')]);
      final all = await FlashcardsStore.load(notePath);
      expect(all.map((card) => card.imageHash), ['b', 'b']);
    });

    test('one bad entry does not lose the other cards', () {
      List<Flashcard> decode(String json) =>
          FlashcardsStore.decode(utf8.encode(json));
      final good = jsonEncode(_card(0, 'a', notesHash: 'n'));
      final cards = decode('[{"page":"zero"}, null, $good, {"page":1}]');
      expect(cards.single.question, 'Q a');
      expect(cards.single.notesHash, 'n');
      expect(decode('[$good'), isEmpty);
      expect(decode('{}'), isEmpty);
    });

    test('make drops the half card and the cut off message', () async {
      final client = AiClient(
        apiKey: 'key',
        baseUrl: 'https://example.com',
        models: const ['gemini-4-hydrogen'],
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/models'))
            return http.Response('{"data":[{"id":"gemini-4-hydrogen"}]}', 200);
          return _reply(
            '===Q===\nQ1\n===A===\nA1\n===Q===\nQ2\n===A===\nHal',
            finishReason: 'length',
          );
        }),
      );
      final cards = await FlashcardsStore.make(
        client: client,
        markdown: 'notes',
        pageIndex: 0,
        imageHash: 'h',
      );
      expect(cards.single.answer, 'A1');
      expect(cards.single.notesHash, FlashcardsStore.hashNotes('notes'));
    });

    test('make throws when the model returns nothing usable', () async {
      final client = AiClient(
        apiKey: 'key',
        baseUrl: 'https://example.com',
        models: const ['gemini-4-hydrogen'],
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/models'))
            return http.Response('{"data":[{"id":"gemini-4-hydrogen"}]}', 200);
          return _reply('no cards here, just prose');
        }),
      );
      await expectLater(
        FlashcardsStore.make(
          client: client,
          markdown: 'notes',
          pageIndex: 0,
          imageHash: 'h',
        ),
        throwsA(isA<AiException>()),
      );
    });
  });

  group('AiClient.flashcards', () {
    AiClient client(String answer) => AiClient(
          apiKey: 'key',
          baseUrl: 'https://example.com',
          models: const ['gemini-4-hydrogen'],
          httpClient: MockClient((request) async {
            if (request.url.path.endsWith('/models'))
              return http.Response(
                '{"data":[{"id":"gemini-4-hydrogen"}]}',
                200,
              );
            return _reply(answer);
          }),
        );

    test('sends the notes and reports the model', () async {
      final reply = await client('===Q===\nQ?\n===A===\nA.\n').flashcards(
        'notes',
      );
      // cleanNotes trims the reply, so the trailing newline is dropped.
      expect(reply.text, '===Q===\nQ?\n===A===\nA.');
      expect(reply.model, 'gemini-4-hydrogen');
    });

    test('falls back to the backup model', () async {
      final client = AiClient(
        apiKey: 'key',
        baseUrl: 'https://example.com',
        models: const ['first-model', 'second-model'],
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/models'))
            return http.Response(
              '{"data":[{"id":"first-model"},{"id":"second-model"}]}',
              200,
            );
          final model = (jsonDecode(request.body) as Map)['model'] as String;
          return model.contains('first') ? http.Response('no', 429) : _reply('ok');
        }),
      );
      final reply = await client.flashcards('notes');
      expect(reply.model, 'second-model');
    });
  });

  group('assetFileRegex', () {
    test('matches .cards files', () {
      expect(FileManager.assetFileRegex.hasMatch('name.sbn2.cards'), true);
      expect(FileManager.assetFileRegex.hasMatch('name.sbn.cards'), true);
      expect(FileManager.assetFileRegex.hasMatch('name.sbn2.ai'), true);
      expect(FileManager.assetFileRegex.hasMatch('name.cards'), false);
    });
  });

  group('FlashcardsScreen', () {
    Future<void> pump(List<Flashcard> cards, WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: FlashcardsScreen(
            title: 'Notes',
            pageCards: cards,
            noteCards: cards,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('reveals, learns cards, and restarts', (tester) async {
      await pump(
        const [
          Flashcard(pageIndex: 0, imageHash: 'a', question: 'Q1', answer: 'A1'),
          Flashcard(pageIndex: 0, imageHash: 'a', question: 'Q2', answer: 'A2'),
        ],
        tester,
      );

      expect(find.text('0/2 learned'), findsOneWidget);
      expect(find.text('Show answer'), findsOneWidget);
      expect(find.text('Got it'), findsNothing);

      await tester.tap(find.text('Show answer'));
      await tester.pumpAndSettle();
      expect(find.text('Got it'), findsOneWidget);
      expect(find.text('Again — review later'), findsOneWidget);

      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(find.text('1/2 learned'), findsOneWidget);

      await tester.tap(find.text('Show answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(find.text('All cards learned!'), findsOneWidget);
      expect(find.text('Study again'), findsOneWidget);

      await tester.tap(find.text('Study again'));
      await tester.pumpAndSettle();
      expect(find.text('0/2 learned'), findsOneWidget);
      expect(find.text('Show answer'), findsOneWidget);
    });

    testWidgets('tapping the card reveals the answer', (tester) async {
      await pump(
        const [
          Flashcard(pageIndex: 0, imageHash: 'a', question: 'Q1', answer: 'A1'),
        ],
        tester,
      );

      expect(find.text('Got it'), findsNothing);
      await tester.tap(find.text('Tap to reveal the answer'));
      await tester.pumpAndSettle();
      expect(find.text('Got it'), findsOneWidget);
      expect(find.text('Show answer'), findsNothing);
    });

    testWidgets('Again keeps the card and the progress', (tester) async {
      await pump(
        const [
          Flashcard(pageIndex: 0, imageHash: 'a', question: 'Q1', answer: 'A1'),
        ],
        tester,
      );

      await tester.tap(find.text('Show answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Again — review later'));
      await tester.pumpAndSettle();

      expect(find.text('0/1 learned'), findsOneWidget);
      expect(find.text('Show answer'), findsOneWidget);
      expect(find.text('Got it'), findsNothing);
    });

    testWidgets('long answers scroll instead of overflowing', (tester) async {
      final longAnswer = [
        for (var i = 0; i < 200; i++) 'Line number $i of a very long answer.',
      ].join('\n');
      await tester.pumpWidget(
        MaterialApp(
          home: FlashcardsScreen(
            title: 'Notes',
            noteCards: const [],
            pageCards: [
              Flashcard(
                pageIndex: 0,
                imageHash: 'a',
                question: 'Q',
                answer: longAnswer,
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Show answer'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a long question scrolls before the answer shows', (
      tester,
    ) async {
      await pump([
        Flashcard(
          pageIndex: 0,
          imageHash: 'a',
          question: [for (var i = 0; i < 100; i++) 'Line $i.'].join('\n\n'),
          answer: 'A',
        ),
        _card(0, 'b'),
      ], tester);
      double offset() => tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels;

      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(offset(), greaterThan(0));
      expect(find.text('Show answer'), findsOneWidget);

      // The next card starts at the top
      await tester.tap(find.text('Show answer'));
      await tester.pumpAndSettle();
      expect(offset(), greaterThan(0));
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(offset(), 0);
    });

    testWidgets('switches between the page and the whole note', (tester) async {
      Future<void> pumpWith(List<Flashcard> pageCards) => tester.pumpWidget(
        MaterialApp(
          home: FlashcardsScreen(
            key: UniqueKey(),
            title: 'Notes',
            pageCards: pageCards,
            noteCards: [_card(0, 'a'), _card(1, 'b')],
          ),
        ),
      );
      await pumpWith([_card(0, 'a')]);
      expect(find.text('0/1 learned'), findsOneWidget);
      await tester.tap(find.byTooltip('Study the whole note'));
      await tester.pumpAndSettle();
      expect(find.text('0/2 learned'), findsOneWidget);
      await tester.tap(find.byTooltip('Study this page'));
      await tester.pumpAndSettle();
      expect(find.text('0/1 learned'), findsOneWidget);

      await pumpWith(const []);
      await tester.pumpAndSettle();
      expect(find.text('0/2 learned'), findsOneWidget);
      expect(find.byTooltip('Study this page'), findsNothing);
    });
  });

  group('PageNotesPanel flashcards', () {
    const parent = '/flashcards_panel_test';
    const notePath = '$parent/Notes.sbn2';
    final oldPng = Uint8List.fromList([1]);
    final newPng = Uint8List.fromList([2]);
    final oldHash = PageNotesStore.hashImage(oldPng);
    final newHash = PageNotesStore.hashImage(newPng);

    var pagesRead = 0;
    var cardsMade = 0;

    /// Lets file operations finish until [isDone].
    Future<void> waitUntil(WidgetTester tester, bool Function() isDone) async {
      for (var i = 0; i < 200 && !isDone(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(isDone(), true);
      // Finish any opening animation
      await tester.pump(const Duration(seconds: 1));
    }

    /// Opens the panel for page 0, which now looks like [newPng].
    Future<void> openPanel(
      WidgetTester tester, {
      required List<Flashcard> cards,
      PageNotes? notes,
      Uint8List? nextPage,
      double width = 400,
    }) async {
      pagesRead = 0;
      cardsMade = 0;
      await tester.runAsync(() async {
        await _setUpFolder(parent);
        await FlashcardsStore.save(notePath, cards);
        if (notes != null) await PageNotesStore.save(notePath, notes);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: width,
              child: PageNotesPanel(
                pageIndex: 0,
                getNotePath: () => notePath,
                getPageImage: () async => newPng,
                getOtherPageImage: (i) async => i == 1 ? nextPage : null,
                onClose: () {},
                readPage: (png) async {
                  ++pagesRead;
                  return const AiReply('new notes', 'model');
                },
                makeCards: (notes, pageIndex) async {
                  ++cardsMade;
                  return [_card(pageIndex, notes.imageHash)];
                },
              ),
            ),
          ),
        ),
      );
      await waitUntil(
        tester,
        () => find.textContaining('Read by').evaluate().isNotEmpty,
      );
    }

    Future<void> choose(WidgetTester tester, String action) async {
      await tester.tap(find.byTooltip('Flashcards'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text(action));
      await tester.pump();
    }

    bool isStudying() => find.byType(FlashcardsScreen).evaluate().isNotEmpty;

    final oldNotes = PageNotes(
      pageIndex: 0,
      imageHash: oldHash,
      markdown: 'old notes',
      model: 'model',
    );

    testWidgets('an edited page is read again and the notes are saved', (
      tester,
    ) async {
      await openPanel(tester, cards: [_card(0, oldHash)], notes: oldNotes);
      expect(pagesRead, 0);

      await choose(tester, 'Study this page');
      await waitUntil(
        tester,
        () => find.text('Remake').evaluate().isNotEmpty,
      );
      await tester.tap(find.text('Remake'));
      await waitUntil(tester, isStudying);

      expect((pagesRead, cardsMade), (1, 1));
      final notes = await tester.runAsync(() => PageNotesStore.load(notePath));
      expect(notes!.single.imageHash, newHash);
      final cards = await tester.runAsync(() => FlashcardsStore.load(notePath));
      expect(cards!.single.imageHash, newHash);
    });

    testWidgets('an inserted page does not take the next page\'s cards', (
      tester,
    ) async {
      await openPanel(
        tester,
        cards: [_card(0, oldHash)],
        notes: oldNotes,
        nextPage: oldPng,
      );
      await choose(tester, 'Study this page');
      await waitUntil(tester, isStudying);

      final cards = await tester.runAsync(() => FlashcardsStore.load(notePath));
      expect(
        cards!.map((card) => card.imageHash),
        unorderedEquals([oldHash, newHash]),
      );
    });

    testWidgets('current cards open for free, and can still be remade', (
      tester,
    ) async {
      final newNotes = PageNotes(
        pageIndex: 0,
        imageHash: newHash,
        markdown: 'new notes',
        model: 'model',
      );
      await openPanel(tester, cards: [_card(0, newHash)], notes: newNotes);
      await choose(tester, 'Study this page');
      await waitUntil(tester, isStudying);
      expect((pagesRead, cardsMade), (0, 0));

      await tester.tap(find.byType(BackButton));
      await waitUntil(tester, () => !isStudying());
      await choose(tester, 'Make new cards for this page');
      await waitUntil(tester, isStudying);
      expect((pagesRead, cardsMade), (0, 1));
    });

    testWidgets('the whole note opens without making cards', (tester) async {
      await openPanel(tester, cards: [_card(4, 'other')], notes: oldNotes);
      await choose(tester, 'Study the whole note');
      await waitUntil(tester, isStudying);
      expect((pagesRead, cardsMade), (0, 0));
    });

    testWidgets('the header fits in a narrow panel', (tester) async {
      await openPanel(tester, cards: const [], notes: oldNotes, width: 220);
      expect(tester.takeException(), isNull);
    });
  });
}
