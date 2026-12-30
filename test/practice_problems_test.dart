import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/ai/practice_screen.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/page_notes.dart';
import 'package:saber/data/ai/practice_answers.dart';
import 'package:saber/data/ai/practice_problems.dart';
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

String _written(int number, String answer) => [
  '===PROBLEM===',
  'Problem text $number',
  '===HINT===',
  'SECRET hint $number',
  '===SOLUTION===',
  'SECRET solution $number',
  '===ANSWER===',
  answer,
  '===END===',
].join('\n');

String _solved(Map<int, String> answers) => [
  for (final MapEntry(key: number, value: answer) in answers.entries)
    '===WORK $number===\nworking\n===ANSWER $number===\n$answer\n===END===',
].join('\n');

PracticeProblem _problem(
  int number,
  String answer, {
  PracticeCheck check = PracticeCheck.notChecked,
  String? hint = 'SECRET hint',
}) => PracticeProblem(
  problem: 'Problem text $number',
  hint: hint,
  solution: 'SECRET solution $number',
  answer: answer,
  check: check,
);

PracticeSet _set(
  List<PracticeProblem> problems, {
  int pageIndex = 0,
  String hash = 'a',
}) => PracticeSet(
  pageIndex: pageIndex,
  imageHash: hash,
  model: 'main-model',
  problems: problems,
);

const _notes = PageNotes(
  pageIndex: 0,
  imageHash: 'a',
  markdown: '## Topic',
  model: 'main-model',
);

void main() {
  FlavorConfig.setup();

  /// Every prompt that was sent, with the model it was sent to.
  late List<(String model, String prompt)> sent;
  setUp(() => sent = []);

  GetAiClient fake(
    FutureOr<http.Response> Function(String model, String prompt) answer, {
    List<String> settings = const ['main-model', 'backup-model'],
  }) =>
      ({List<String>? models}) async => AiClient(
        apiKey: 'key',
        baseUrl: 'https://example.com',
        models: models ?? settings,
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/models'))
            return http.Response(
              '{"data":[{"id":"main-model"},{"id":"backup-model"}]}',
              200,
            );
          final body = jsonDecode(request.body) as Map;
          final message = (body['messages'] as List).single as Map;
          final content = (message['content'] as List).single as Map;
          final prompt = content['text'] as String;
          final model = body['model'] as String;
          sent.add((model, prompt));
          return answer(model, prompt);
        }),
      );

  bool isWriting(String prompt) => prompt.contains('TYPED NOTES:');
  bool isComparing(String prompt) => prompt.contains('PAIRS:');

  group('parseProblems', () {
    test('keeps LaTeX intact and ignores what surrounds the problems', () {
      final problems = PracticeProblems.parseProblems(
        [
          'Sure, here they are:',
          '```',
          '===PROBLEM===',
          r'Find $\frac{1}{2} \times \beta$.',
          '===HINT===',
          'none',
          '===SOLUTION===',
          r'$$\begin{aligned} a &= b \\ c &= \nu \end{aligned}$$',
          '',
          'Second paragraph.',
          '===ANSWER===',
          r'$\frac{\beta}{2}$',
          '===END===',
          '',
          '**=== Problem 2 ===**',
          'Two',
          '===SOLUTION===',
          'Work',
          '===ANSWER===',
          '4 V',
          '```',
          '',
          'Good luck!',
        ].join('\n'),
      );
      expect(problems, hasLength(2));
      expect(problems[0].problem, r'Find $\frac{1}{2} \times \beta$.');
      expect(problems[0].hint, isNull);
      expect(problems[0].solution, contains(r'\begin{aligned} a &= b \\ c'));
      expect(problems[0].solution, endsWith('Second paragraph.'));
      expect(problems[0].answer, r'$\frac{\beta}{2}$');
      expect(problems[1].problem, 'Two');
      expect(problems[1].answer, '4 V');
    });

    test('skips broken problems', () {
      final problems = PracticeProblems.parseProblems(
        [
          '===PROBLEM===\nNo solution\n===ANSWER===\n1\n===END===',
          '===PROBLEM===\nNo answer\n===SOLUTION===\nx\n===END===',
          // The marker of a second problem is missing here
          '===PROBLEM===\nMixed\n===SOLUTION===\nx\n===ANSWER===\n1',
          '===SOLUTION===\ny\n===ANSWER===\n2\n===END===',
          _written(1, '5'),
        ].join('\n'),
      );
      expect(problems.single.problem, 'Problem text 1');
      expect(PracticeProblems.parseProblems('Sorry, I can\'t.'), isEmpty);
    });

    test('drops a last problem that was cut off', () {
      final whole = _written(1, '5');
      final half = _written(2, '12.5').split('.5').first;
      final problems = PracticeProblems.parseProblems(
        '$whole\n$half\n\n${AiClient.cutOffNote}',
      );
      expect(problems.single.answer, '5');
    });
  });

  test('parseAnswers leaves out conflicts and cut off answers', () {
    expect(PracticeProblems.parseAnswers(_solved({1: '5', 2: '6 V'}), 2), {
      0: '5',
      1: '6 V',
    });
    expect(
      PracticeProblems.parseAnswers(_solved({1: '5'}) + _solved({9: '6'}), 2),
      {0: '5'},
    );
    expect(
      PracticeProblems.parseAnswers(
        '===ANSWER 1===\n5\n===END===\n===ANSWER 1===\n6\n===END===',
        2,
      ),
      isEmpty,
    );
    expect(
      PracticeProblems.parseAnswers(
        '===ANSWER 1===\n5\n===ANSWER 2===\n1\n\n${AiClient.cutOffNote}',
        2,
      ),
      {0: '5'},
    );
  });

  test('parseVerdicts only accepts clear verdicts', () {
    expect(
      PracticeProblems.parseVerdicts(
        '1: SAME\n2. **DIFFERENT**\n3: SAME if x > 0\n4: SAME\n4: DIFFERENT\n'
        '9: SAME',
        5,
      ),
      {0: true, 1: false},
    );
  });

  group('PracticeAnswers.compare', () {
    void check(String a, String b, bool? expected) {
      expect(PracticeAnswers.compare(a, b), expected, reason: '$a and $b');
      expect(PracticeAnswers.compare(b, a), expected, reason: '$b and $a');
    }

    test('sees through formatting', () {
      check(r'$\frac{1}{2}$', r'\dfrac{1}{2}.', true);
      check(r'$V_o = 5\,\text{V}$', '5 V', true);
      check(r'$\boxed{3\ \mathrm{k}\Omega}$', '3 kΩ', true);
      check(r'$x[n] = \left(2\right)^n$', r'$x[n]=(2)^n$', true);
    });

    test('compares numbers', () {
      check('0.5', r'$\frac{1}{2}$', true);
      check('1/3', '0.333', true);
      check(r'$2.5 \times 10^{-3}$ A', '0.0025 A', true);
      check('3.33 V', r'\frac{10}{3} V', true);
      check('5 V', '6 V', false);
      check('5 V', '-5 V', false);
    });

    test("doesn't decide when it isn't sure", () {
      check('1000', '1001', null);
      check('5 mV', '5 MV', null);
      check('5 V', '5 A', null);
      check('5 m s', '5 ms', null);
      check('0.005 V', '5 mV', null);
      check('v = 5', 'i = 5', null);
      check('1/2x', '0.5x', null);
      check(r'2\pi', '6.28', null);
      check('(x+1)^2', 'x^2+2x+1', null);
      check('', '', null);
    });
  });

  test('checkingOrder puts the model that wrote the problems last', () {
    expect(
      PracticeProblems.checkingOrder(const [
        'gemini-4-hydrogen',
        'Ornith-1.5-397B',
      ], 'protected.gemini-4-hydrogen'),
      ['Ornith-1.5-397B', 'gemini-4-hydrogen'],
    );
    expect(
      PracticeProblems.checkingOrder(const [
        'gemini-4',
        'gemini-4-pro',
      ], 'gemini-4-pro'),
      ['gemini-4', 'gemini-4-pro'],
    );
    expect(PracticeProblems.checkingOrder(const ['a'], 'a'), ['a']);
  });

  group('check', () {
    test('sends only the problems, to the other model', () async {
      final result = await PracticeProblems.check(
        getClient: fake((_, _) => _reply(_solved({1: '5 V', 2: '7'}))),
        practice: _set([_problem(1, r'$5\,\text{V}$'), _problem(2, '7')]),
      );
      expect(result.warning, isNull);
      expect(
        result.practice.problems.map((problem) => problem.check),
        everyElement(PracticeCheck.checked),
      );
      expect(result.practice.problems.first.checkedBy, 'backup-model');

      final (model, prompt) = sent.single;
      expect(model, 'backup-model');
      expect(prompt, contains('Problem text 1'));
      expect(prompt, isNot(contains('SECRET')));
      expect(prompt, isNot(contains('5 V')));
      expect(prompt, isNot(contains(r'\text{V}')));
    });

    test('works with only one model', () async {
      final result = await PracticeProblems.check(
        getClient: fake(
          (_, _) => _reply(_solved({1: '5'})),
          settings: const ['main-model'],
        ),
        practice: _set([_problem(1, '5')]),
      );
      expect(result.practice.problems.single.check, PracticeCheck.checked);
      expect(result.practice.problems.single.checkedBy, 'main-model');
    });

    test('drops bad problems if enough good ones remain', () async {
      final result = await PracticeProblems.check(
        getClient: fake(
          (_, _) => _reply(_solved({1: '5', 2: '7', 3: '100', 4: 'UNSOLVABLE'})),
        ),
        // The second solution has no answer to number 5
        practice: _set([
          for (final (i, answer) in ['5', '7', '9', '10', '11'].indexed)
            _problem(i + 1, answer),
        ]),
      );
      expect(result.practice.problems.map((problem) => problem.answer), [
        '5',
        '7',
      ]);
    });

    test('labels bad problems if too few good ones remain', () async {
      final result = await PracticeProblems.check(
        getClient: fake((_, _) => _reply(_solved({1: '5', 2: '100'}))),
        practice: _set([
          _problem(1, '5'),
          _problem(2, '7'),
          _problem(3, '9'),
        ]),
      );
      expect(result.practice.problems.map((problem) => problem.check), [
        PracticeCheck.checked,
        PracticeCheck.disagree,
        PracticeCheck.notChecked,
      ]);
    });

    test('asks about answers that are written differently', () async {
      final result = await PracticeProblems.check(
        getClient: fake(
          (_, prompt) => _reply(
            isComparing(prompt)
                ? '1: SAME\n2: DIFFERENT'
                : _solved({1: '5', 2: 'x^2+2x+1', 3: 'y+1'}),
          ),
        ),
        practice: _set([
          _problem(1, '5'),
          _problem(2, '(x+1)^2'),
          _problem(3, 'y-1'),
        ]),
      );
      expect(sent, hasLength(2));
      expect(sent.last.$2, contains('(x+1)^2'));
      expect(sent.last.$2, isNot(contains('Problem text')));
      expect(sent.last.$2, isNot(contains('SECRET')));
      expect(result.practice.problems.map((problem) => problem.answer), [
        '5',
        '(x+1)^2',
      ]);
    });

    test('keeps the problems if a call fails, and can check again', () async {
      final failed = await PracticeProblems.check(
        getClient: fake((_, _) => http.Response('', 500)),
        practice: _set([_problem(1, '5'), _problem(2, '7')]),
      );
      expect(failed.warning, isNotNull);
      expect(failed.practice.problems, hasLength(2));
      expect(
        failed.practice.problems.map((problem) => problem.check),
        everyElement(PracticeCheck.notChecked),
      );

      final unreadable = await PracticeProblems.check(
        getClient: fake((_, _) => _reply('Hello!')),
        practice: failed.practice,
      );
      expect(unreadable.warning, isNotNull);
      expect(unreadable.practice.problems, hasLength(2));

      final again = await PracticeProblems.check(
        getClient: fake((_, _) => _reply(_solved({1: '5', 2: '7'}))),
        practice: unreadable.practice,
      );
      expect(again.warning, isNull);
      expect(
        again.practice.problems.map((problem) => problem.check),
        everyElement(PracticeCheck.checked),
      );
    });

    test('keeps undecided problems if the comparison fails', () async {
      final result = await PracticeProblems.check(
        getClient: fake(
          (_, prompt) => isComparing(prompt)
              ? http.Response('', 500)
              : _reply(_solved({1: '5', 2: '7', 3: 'x^2+2x+1'})),
        ),
        practice: _set([
          _problem(1, '5'),
          _problem(2, '7'),
          _problem(3, '(x+1)^2'),
        ]),
      );
      expect(result.warning, isNotNull);
      expect(result.practice.problems.map((problem) => problem.check), [
        PracticeCheck.checked,
        PracticeCheck.checked,
        PracticeCheck.notChecked,
      ]);
    });
  });

  group('with files', () {
    const parent = '/practice_problems_test';
    const notePath = '$parent/Notes.sbn2';

    setUp(() async {
      setupMockPathProvider();
      await FileManager.init(shouldWatchRootDirectory: false);
      final directory = Directory('${FileManager.documentsDirectory}$parent');
      if (directory.existsSync()) directory.deleteSync(recursive: true);
      addTearDown(() {
        if (directory.existsSync()) directory.deleteSync(recursive: true);
      });
    });

    test('saves, loads and finds problems', () async {
      expect(await PracticeStore.load(notePath), isEmpty);
      await PracticeStore.save(
        notePath,
        _set([_problem(1, r'$\frac{1}{2}$', check: PracticeCheck.disagree)]),
      );
      await PracticeStore.save(
        notePath,
        _set([_problem(2, '2', hint: null)], pageIndex: 1, hash: 'b'),
      );
      // The first one is kept, since it could be from a page that moved
      await PracticeStore.save(
        notePath,
        _set([
          _problem(3, r'$\frac{3}{2}$', check: PracticeCheck.disagree),
        ], hash: 'c'),
      );

      final all = await PracticeStore.load(notePath);
      expect(all, hasLength(3));
      PracticeSet? find(int page, String hash) =>
          PracticeStore.find(all, pageIndex: page, imageHash: hash);
      final first = find(0, 'c')!.problems.single;
      expect(first.answer, r'$\frac{3}{2}$');
      expect(first.check, PracticeCheck.disagree);
      expect(first.hint, 'SECRET hint');
      // An exact match wins over the same place
      expect(find(0, 'b')!.problems.single.hint, isNull);
      expect(find(1, 'changed')!.imageHash, 'b');
      // The newest wins if there's no exact match
      expect(find(0, 'changed')!.imageHash, 'c');
      expect(find(5, 'new'), isNull);
    });

    test('makes, checks and saves problems', () async {
      final steps = <String>[];
      final result = await PracticeProblems.make(
        getClient: fake(
          (_, prompt) => _reply(
            isWriting(prompt)
                ? '${_written(1, '5')}\n${_written(2, '7')}'
                : _solved({1: '5', 2: '7'}),
          ),
        ),
        notes: _notes,
        pageIndex: 3,
        getNotePath: () => notePath,
        onStep: steps.add,
      );
      expect(steps, ['Writing problems…', 'Checking the answers…']);
      expect(sent.map((request) => request.$1), ['main-model', 'backup-model']);
      expect(result.warning, isNull);

      final saved = (await PracticeStore.load(notePath)).single;
      expect(saved.pageIndex, 3);
      expect(saved.imageHash, 'a');
      expect(saved.model, 'main-model');
      expect(
        saved.problems.map((problem) => problem.check),
        everyElement(PracticeCheck.checked),
      );
    });

    test('keeps the old problems if there are no usable new ones', () async {
      await PracticeStore.save(notePath, _set([_problem(1, '5')]));
      await expectLater(
        PracticeProblems.make(
          getClient: fake((_, _) => _reply('No.')),
          notes: _notes,
          pageIndex: 0,
          getNotePath: () => notePath,
          onStep: (_) {},
        ),
        throwsA(isA<AiException>()),
      );
      final saved = await PracticeStore.load(notePath);
      expect(saved.single.problems.single.answer, '5');
    });
  });

  test('a page only has one job at a time', () async {
    final finish = Completer<PracticeResult>();
    var started = 0;
    Future<PracticeResult> work(void Function(String step) onStep) {
      ++started;
      onStep('Working…');
      return finish.future;
    }

    final job = PracticeJobs.start(_notes, 0, work);
    expect(PracticeJobs.start(_notes, 0, work), same(job));
    expect(PracticeJobs.find(_notes, 0), same(job));
    expect(started, 1);
    expect(job.step.value, 'Working…');

    finish.complete((practice: _set(const []), warning: null));
    await job.result;
    expect(PracticeJobs.find(_notes, 0), isNull);
  });

  group('PracticeScreen', () {
    Future<void> pump(
      WidgetTester tester,
      List<PracticeProblem> problems, {
      String pageHash = 'a',
    }) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: PracticeScreen(
            notes: _notes,
            pageIndex: 0,
            pageHash: pageHash,
            saved: _set(problems),
            getNotePath: () => '/Notes.sbn2',
            getClient: fake((_, _) => http.Response('', 500)),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, String text) async {
      await tester.scrollUntilVisible(
        find.text(text),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    testWidgets('reveals the hint, then the solution', (tester) async {
      await pump(tester, [
        _problem(1, '5', check: PracticeCheck.checked),
        _problem(2, '7', check: PracticeCheck.disagree, hint: null),
      ]);
      expect(find.text('1 of 2'), findsOneWidget);
      expect(find.textContaining('Checked: solved twice'), findsOneWidget);
      expect(find.text('Hint'), findsNothing);
      expect(find.text('Final answer'), findsNothing);

      await tap(tester, 'Show hint');
      expect(find.text('Hint'), findsOneWidget);
      expect(find.text('Solution'), findsNothing);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('2 of 2'), findsOneWidget);
      expect(find.text('Show hint'), findsNothing);
      expect(
        find.text("The two solutions disagree, so don't trust this answer"),
        findsOneWidget,
      );
      await tap(tester, 'Show solution');
      expect(find.text('Solution'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('says when it is unchecked or the page changed', (
      tester,
    ) async {
      await pump(tester, [_problem(1, '5')], pageHash: 'changed');
      expect(find.textContaining('Not checked'), findsOneWidget);
      expect(find.text('Check the answers'), findsOneWidget);
      expect(find.textContaining('You changed this page'), findsOneWidget);
    });
  });
}
