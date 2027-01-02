import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/page_image.dart';
import 'package:saber/data/ai/page_notes.dart';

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
  final png = PageImage(Uint8List.fromList([1, 2, 3]));
  late List<String> modelsTried;

  AiClient client(http.Response Function(String model) answer) {
    modelsTried = [];
    return AiClient(
      apiKey: 'key',
      baseUrl: 'https://example.com',
      models: const ['gemini-4-hydrogen', 'Ornith-1.5-397B'],
      httpClient: MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer key');
        if (request.url.path.endsWith('/models'))
          return http.Response(
            '{"data":[{"id":"protected.gemini-4-hydrogen"},'
            '{"id":"ornith-ai/Ornith-1.5-397B"}]}',
            200,
          );
        final model = (jsonDecode(request.body) as Map)['model'] as String;
        modelsTried.add(model);
        return answer(model);
      }),
    );
  }

  group('AiClient', () {
    test('uses the server\'s name for the model', () async {
      final reply = await client((_) => _reply('## Notes')).readPage(png);
      expect(reply.text, '## Notes');
      expect(reply.model, 'protected.gemini-4-hydrogen');
    });

    test('switches to the backup when the budget runs out', () async {
      final reply = await client(
        (model) => model.contains('gemini')
            ? http.Response('limit', 429)
            : _reply('ok'),
      ).readPage(png);
      expect(reply.model, 'ornith-ai/Ornith-1.5-397B');
    });

    test('a rejected key stops without trying the backup', () async {
      await expectLater(
        client((_) => http.Response('', 401)).readPage(png),
        throwsA(isA<AiException>()),
      );
      expect(modelsTried, hasLength(1));
    });

    test('says when a page was cut off', () async {
      final reply = await client((_) => _reply('half', finishReason: 'length'))
          .readPage(png);
      expect(reply.text, contains('cut off'));
    });

    test('gets circuits as a netlist', () async {
      final circuit = CircuitDocument()
          .add(.resistor, (x: 5, y: 5))
          .add(.ground, (x: 7, y: 6));
      final page = PageImage(png.png, netlist: PageImage.netlistOf(circuit));
      // Different connections can look the same in the picture
      expect(page.hash, isNot(png.hash));

      late Map<dynamic, dynamic> sent;
      final ai = AiClient(
        apiKey: 'key',
        baseUrl: 'https://example.com',
        models: const ['model'],
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/models'))
            return http.Response('{"data":[]}', 200);
          sent = jsonDecode(request.body) as Map;
          return _reply('## Notes');
        }),
      );
      final reply = await ai.readPage(page);
      final content = ((sent['messages'] as List).single as Map)['content'];
      expect(
        [for (final part in content as List) (part as Map)['type']],
        ['text', 'text', 'image_url'],
      );
      expect((content[1] as Map)['text'], contains('\nR1 N1 0 1k\n'));
      // Flashcards and summaries are made from the typed notes
      expect(reply.text, startsWith('## Notes\n\n### Circuit netlist\n'));
      expect(reply.text, contains('\nR1 N1 0 1k\n'));

      await ai.readPage(png);
      expect((((sent['messages'] as List).single as Map)['content'] as List), hasLength(2));
    });

    test('cleans up model output', () {
      expect(
        AiClient.cleanNotes('<think>hmm</think>```markdown\n## A\n```'),
        '## A',
      );
      expect(
        AiClient.cleanNotes(r'\(x[n-1]\) and \[a \\[4pt] b\]'),
        r'$x[n-1]$ and $$a \\[4pt] b$$',
      );
    });
  });

  test('PageNotesStore.find prefers an exact match over the same place', () {
    const moved = PageNotes(
      pageIndex: 0,
      imageHash: 'a',
      markdown: '',
      model: '',
    );
    const samePlace = PageNotes(
      pageIndex: 2,
      imageHash: 'b',
      markdown: '',
      model: '',
    );
    PageNotes? find(String hash, int page) => PageNotesStore.find(
      const [moved, samePlace],
      pageIndex: page,
      imageHash: hash,
    );
    expect(find('a', 2), moved);
    expect(find('changed', 2), samePlace);
    expect(find('new', 5), isNull);
  });
}
