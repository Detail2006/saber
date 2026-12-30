import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/ai/flashcards_screen.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/flashcards.dart';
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
  });

  group('FlashcardsStore save and load', () {
    test('save replaces only that page\'s cards', () async {
      setupMockPathProvider();
      await FileManager.init(shouldWatchRootDirectory: false);
      const parent = '/flashcards_test';
      final directory = Directory('${FileManager.documentsDirectory}$parent');
      if (directory.existsSync()) directory.deleteSync(recursive: true);
      addTearDown(() => directory.deleteSync(recursive: true));

      const notePath = '$parent/Notes.sbn2';
      await FlashcardsStore.save(
        notePath,
        const [
          Flashcard(pageIndex: 0, imageHash: 'a', question: 'Q0', answer: 'A0'),
          Flashcard(pageIndex: 1, imageHash: 'b', question: 'Q1', answer: 'A1'),
        ],
      );

      expect(
        FlashcardsStore.forPage(await FlashcardsStore.load(notePath), 0).single
            .question,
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
      expect(FlashcardsStore.forPage(all, 0).single.question, 'Q0 new');
      expect(FlashcardsStore.forPage(all, 1).single.question, 'Q1');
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
            cards: cards,
            getNotePath: () => '/Notes.sbn2',
            pageIndex: 0,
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
            cards: [
              Flashcard(
                pageIndex: 0,
                imageHash: 'a',
                question: 'Q',
                answer: longAnswer,
              ),
            ],
            getNotePath: () => '/Notes.sbn2',
            pageIndex: 0,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Show answer'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
