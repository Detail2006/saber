import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ai/lecture_recorder.dart';
import 'package:saber/data/ai/speech_transcriber.dart';

void main() {
  test('PcmDecoder handles chunks that split a sample', () {
    final decoder = PcmDecoder();
    // -32768 is 0x8000 and 16384 is 0x4000, both little endian
    expect(decoder.decode(Uint8List.fromList([0x00, 0x80, 0x00])), [-1]);
    expect(decoder.decode(Uint8List.fromList([0x40])), [0.5]);
    expect(decoder.decode(Uint8List(0)), isEmpty);
  });

  group('TranscriptStore', () {
    test('skips a line that was cut short', () {
      final entries = TranscriptStore.parse(
        '{"t":0,"text":"Convolution"}\n{"t":1000,"te',
      );
      expect(entries.single.text, 'Convolution');
    });

    test('latest goes back from the last thing said', () {
      final start = DateTime(2027, 1, 20, 9);
      final entries = [
        for (final minute in [0, 4, 6, 10])
          TranscriptEntry(start.add(Duration(minutes: minute)), '$minute'),
      ];
      expect(
        TranscriptStore.latest(
          entries,
          const Duration(minutes: 5),
        ).map((entry) => entry.text),
        ['6', '10'],
      );
      expect(TranscriptStore.latest([], const Duration(minutes: 5)), isEmpty);
    });
  });
}
