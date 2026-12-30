import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/ai/explanation_screen.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/page_explainer.dart';
import 'package:saber/data/ai/page_notes.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';

import 'utils/test_mock_channel_handlers.dart';

http.Response _reply(String text, {String finishReason = 'stop'}) =>
    http.Response.bytes(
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
  setupMockPathProvider();

  const folder = '/explain_test';
  final png = Uint8List.fromList([1, 2, 3]);
  final changedPng = Uint8List.fromList([4, 5, 6]);

  /// The body of each chat request.
  late List<Map<String, dynamic>> requests;
  late http.Response Function(String model) answer;

  setUpAll(() => FileManager.init(shouldWatchRootDirectory: false));

  setUp(() {
    requests = [];
    answer = (_) => _reply('An answer');
    final directory = Directory('${FileManager.documentsDirectory}$folder');
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  Future<AiClient> createClient() async => AiClient(
    apiKey: 'key',
    baseUrl: 'https://example.com',
    models: PageExplainer.modelOrder(['gemini-4-hydrogen', 'Ornith-1.5-397B']),
    httpClient: MockClient((request) async {
      if (request.url.path.endsWith('/models'))
        return http.Response(
          '{"data":[{"id":"protected.gpt-6.3-astra"},'
          '{"id":"protected.gemini-4-hydrogen"},'
          '{"id":"ornith-ai/Ornith-1.5-397B"}]}',
          200,
        );
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      requests.add(body);
      return answer(body['model'] as String);
    }),
  );

  PageExplainer explainer(String name, {Uint8List? image}) => PageExplainer(
    notes: PageNotes(
      pageIndex: 0,
      imageHash: PageNotesStore.hashImage(png),
      markdown: r'## Laplace $F(s)$',
      model: 'reader',
    ),
    pageIndex: 0,
    getNotePath: () => '$folder/$name.sbn2',
    getPageImage: () async => image ?? png,
    createClient: createClient,
  );

  List<Map<String, dynamic>> messages(Map<String, dynamic> request) =>
      (request['messages'] as List).cast<Map<String, dynamic>>();

  String firstText(Map<String, dynamic> request) =>
      ((messages(request).first['content'] as List).first as Map)['text']
          as String;

  group('Models', () {
    test('the best model comes first, and only once', () {
      expect(PageExplainer.modelOrder([' a ', '', 'b']), [
        PageExplainer.bestModel,
        'a',
        'b',
      ]);
      expect(PageExplainer.modelOrder(['protected.gpt-6.3-astra', 'b']), [
        PageExplainer.bestModel,
        'b',
      ]);
    });

    test('uses the best model, with a limit that it accepts', () async {
      final page = explainer('best');
      await page.ask('');
      final request = requests.single;
      expect(request['model'], 'protected.gpt-6.3-astra');
      expect(request['max_completion_tokens'], isPositive);
      expect(request.containsKey('max_tokens'), false);
      expect(
        page.explanation!.turns.single.model,
        'protected.gpt-6.3-astra',
      );
    });

    test('falls back to the usual models', () async {
      answer = (model) =>
          model.contains('gpt') ? http.Response('limit', 429) : _reply('ok');
      final page = explainer('fallback');
      await page.ask('');
      expect(requests, hasLength(2));
      expect(requests.last['max_tokens'], isPositive);
      expect(
        page.explanation!.turns.single.model,
        'protected.gemini-4-hydrogen',
      );
    });

    test("tries the limit's other name if the first is rejected", () async {
      answer = (_) => requests.last.containsKey('max_tokens')
          ? _reply('ok')
          : http.Response('Unknown field: max_completion_tokens', 400);
      final page = explainer('limit');
      await page.ask('');
      expect(requests, hasLength(2));
      expect(
        page.explanation!.turns.single.model,
        'protected.gpt-6.3-astra',
      );
    });

    test('other requests still use max_tokens', () async {
      await (await createClient()).readPage(png);
      expect(requests.single['max_tokens'], isPositive);
      expect(requests.single.containsKey('max_completion_tokens'), false);
    });
  });

  group('Conversation', () {
    test('sends the notes, the image and earlier answers', () async {
      final page = explainer('conversation');
      answer = (_) => _reply('First answer');
      await page.ask(' Why 0? ');
      await page.ask('And then?');

      expect(firstText(requests.first), contains(r'## Laplace $F(s)$'));
      expect(firstText(requests.first), endsWith('Why 0?'));

      final sent = messages(requests.last);
      expect(sent.map((message) => message['role']), [
        'user',
        'assistant',
        'user',
      ]);
      expect(firstText(requests.last), endsWith('Why 0?'));
      expect((sent.first['content'] as List).last, containsPair(
        'type',
        'image_url',
      ));
      expect(sent[1]['content'], 'First answer');
      expect(sent[2]['content'], 'And then?');
    });

    test('a blank question is only for the whole page', () async {
      final page = explainer('blank');
      await page.ask('');
      expect(firstText(requests.single), contains('Explain this whole page.'));
      await page.ask('  ');
      expect(requests, hasLength(1));
    });

    test('a double tap only asks once', () async {
      final page = explainer('double');
      await Future.wait([page.ask('Why?'), page.ask('Why?')]);
      expect(requests, hasLength(1));
      expect(page.explanation!.turns, hasLength(1));
    });

    test('only recent turns are sent', () async {
      ExplanationTurn turn(int i, [int length = 1]) =>
          ExplanationTurn(question: 'q$i', answer: 'a' * length, model: 'm');

      expect(PageExplainer.recentTurns(const []), isEmpty);
      final many = [for (var i = 0; i < 20; ++i) turn(i)];
      expect(
        PageExplainer.recentTurns(many),
        many.sublist(20 - PageExplainer.maxTurnsSent),
      );
      final long = [
        for (var i = 0; i < 3; ++i) turn(i, PageExplainer.maxCharactersSent),
      ];
      expect(PageExplainer.recentTurns(long), [long.last]);

      // The notes are still sent when the first question is left out
      final page = explainer('bounded');
      for (var i = 0; i < PageExplainer.maxTurnsSent + 2; ++i)
        await page.ask('Question number $i.');
      final text = firstText(requests.last);
      expect(messages(requests.last), hasLength(1 + 2 * 6));
      expect(text, contains(r'## Laplace $F(s)$'));
      expect(text, contains('was left out'));
      expect(text, endsWith('Question number 1.'));
      expect(page.explanation!.turns, hasLength(8));
    });

    test('a cut off answer can be continued', () async {
      final page = explainer('cut off');
      answer = (_) => _reply('Half', finishReason: 'length');
      await page.ask('');
      expect(page.explanation!.turns.single.isCutOff, true);
      await page.ask('Continue');
      expect(messages(requests.last)[1]['content'], 'Half');
    });

    test('an error keeps the question and what was there', () async {
      final page = explainer('error');
      await page.ask('');
      answer = (_) => http.Response('', 500);
      await page.ask('Why?');
      expect(page.isBusy, false);
      expect(page.error, isNotNull);
      expect(page.question, 'Why?');
      expect(page.explanation!.turns, hasLength(1));

      answer = (_) => _reply('Because');
      await page.ask(page.question!);
      expect(page.error, isNull);
      expect(page.question, isNull);
      expect(page.explanation!.turns, hasLength(2));
    });

    test('reopening finds the question that is being answered', () async {
      final gate = Completer<void>();
      const path = '$folder/reopened.sbn2';
      PageExplainer open() => PageExplainer.open(
        notes: explainer('').notes,
        pageIndex: 0,
        getNotePath: () => path,
        getPageImage: () async => png,
        createClient: () async {
          await gate.future;
          return createClient();
        },
      );
      final page = open();
      // It starts loading by itself
      while (page.isLoading) await pumpEventQueue();
      final asking = page.ask('Why?');
      expect(open(), page);
      gate.complete();
      await asking;
      // Saved even though no screen was listening
      expect(await ExplanationStore.load(path), hasLength(1));

      final reopened = open();
      expect(reopened, isNot(page));
      while (reopened.isLoading) await pumpEventQueue();
      expect(reopened.explanation!.turns.single.question, 'Why?');
      expect(requests, hasLength(1));
    });
  });

  group('Saving', () {
    test('shows the last explanation without asking again', () async {
      await explainer('saved').ask('Why?');

      final same = explainer('saved');
      await same.load();
      expect(same.explanation!.turns.single.question, 'Why?');
      expect(same.hasPageChanged, false);

      final changed = explainer('saved', image: changedPng);
      await changed.load();
      expect(changed.explanation!.turns.single.question, 'Why?');
      expect(changed.hasPageChanged, true);
      expect(requests, hasLength(1));
    });

    test('a new explanation replaces the old one once it arrives', () async {
      final page = explainer('new');
      await page.ask('Old');
      page.startNew();
      expect(page.explanation, isNull);

      answer = (_) => http.Response('', 500);
      await page.ask('New');
      page.goBack();
      expect(page.explanation!.turns.single.question, 'Old');

      page.startNew();
      answer = (_) => _reply('ok');
      await page.ask('New');
      final saved = await ExplanationStore.load('$folder/new.sbn2');
      expect(saved.single.turns.single.question, 'New');
    });

    test('find prefers an exact match, then the newest in place', () {
      Explanation make(int page, String hash) =>
          Explanation(pageIndex: page, imageHash: hash, turns: const []);
      final moved = make(0, 'a');
      final older = make(2, 'b');
      final newer = make(2, 'c');
      Explanation? find(String hash, int page) => ExplanationStore.find(
        [moved, older, newer],
        pageIndex: page,
        imageHash: hash,
      );
      expect(find('a', 2), moved);
      expect(find('b', 2), older);
      expect(find('changed', 2), newer);
      expect(find('new', 5), isNull);
    });

    test('pages that finish together are both saved', () async {
      const path = '$folder/together.sbn2';
      await Future.wait([
        for (var i = 0; i < 5; ++i)
          ExplanationStore.save(
            path,
            Explanation(pageIndex: i, imageHash: '$i', turns: const []),
          ),
      ]);
      expect(await ExplanationStore.load(path), hasLength(5));
    });

    test('explanations move and disappear with their note', () async {
      const from = '$folder/before.sbn2';
      const to = '$folder/after.sbn2';
      await FileManager.writeFile(from, [1], awaitWrite: true);
      await explainer('before').ask('Why?');
      await FileManager.moveFile(from, to);
      expect(await ExplanationStore.load(from), isEmpty);
      expect(await ExplanationStore.load(to), hasLength(1));
      await FileManager.deleteFile(to);
      expect(await ExplanationStore.load(to), isEmpty);
    });
  });

  group('ExplanationScreen', () {
    testWidgets('keeps the question when there is an error', (tester) async {
      final page = PageExplainer(
        notes: explainer('').notes,
        pageIndex: 0,
        getNotePath: () => '$folder/screen error.sbn2',
        getPageImage: () async => png,
        createClient: () async => throw const AiException('No luck.'),
      );
      await tester.pumpWidget(
        MaterialApp(home: ExplanationScreen(explainer: page)),
      );
      await tester.enterText(find.byType(TextField), 'Why 0?');
      await tester.pump();
      await tester.tap(find.text('Explain'));
      await tester.pumpAndSettle();
      expect(find.text('No luck.'), findsOneWidget);
      expect(find.text('Why 0?'), findsOneWidget);
    });

    testWidgets('fits a narrow phone with the keyboard open', (tester) async {
      final page = explainer('screen');
      answer = (_) => _reply(
        [for (var i = 0; i < 100; ++i) 'Line $i with \$x_$i\$.'].join('\n\n'),
        finishReason: 'length',
      );
      await tester.runAsync(() => page.ask(''));

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 480);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: ExplanationScreen(explainer: page)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Page 1 explained'), findsOneWidget);
      expect(
        find.textContaining('protected.gpt-6.3-astra'),
        findsOneWidget,
      );
      expect(find.text('Continue'), findsOneWidget);
      // A follow-up can't be blank
      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.onPressed, isNull);
    });
  });
}
