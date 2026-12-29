import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:saber/data/ai/speech_models.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Turns 16-bit PCM bytes into the -1 to 1 samples that the models expect.
///
/// Chunks can end halfway through a sample, so this remembers the spare byte.
class PcmDecoder {
  int? _spareByte;

  Float32List decode(Uint8List bytes) {
    if (_spareByte case final spare?) {
      bytes = Uint8List(bytes.length + 1)
        ..[0] = spare
        ..setAll(1, bytes);
      _spareByte = null;
    }
    if (bytes.length.isOdd) _spareByte = bytes.last;

    final data = ByteData.sublistView(bytes);
    final samples = Float32List(bytes.length ~/ 2);
    for (var i = 0; i < samples.length; ++i) {
      samples[i] = data.getInt16(i * 2, Endian.little) / 32768;
    }
    return samples;
  }
}

/// Transcribes live audio in a background isolate, one sentence or so at a time.
class SpeechTranscriber {
  new _(this._isolate, this._audioPort, this._fromWorker);

  static const sampleRate = 16000;

  final Isolate _isolate;
  final SendPort _audioPort;
  final ReceivePort _fromWorker;
  final _finished = Completer<void>();

  /// Loads the model, which takes a few seconds.
  static Future<SpeechTranscriber> start(
    SpeechModel model, {
    required void Function(String text) onText,
    required void Function(Object error) onError,
  }) async {
    final directory = await SpeechModelStore.directory();
    final fromWorker = ReceivePort();
    final ready = Completer<SendPort>();
    SpeechTranscriber? transcriber;

    void fail(Object error) {
      if (!ready.isCompleted) {
        ready.completeError(error);
      } else {
        onError(error);
        transcriber?._complete();
      }
    }

    fromWorker.listen((message) {
      switch (message) {
        case final SendPort port:
          ready.complete(port);
        case final String text:
          onText(text);
        case _workerFinished:
          transcriber?._complete();
        case [final Object error, _]:
          fail(error);
      }
    });

    final isolate = await Isolate.spawn(
      _runWorker,
      (toMain: fromWorker.sendPort, model: model, directory: directory.path),
      onError: fromWorker.sendPort,
      debugName: 'SpeechTranscriber',
    );
    try {
      return transcriber = SpeechTranscriber._(
        isolate,
        await ready.future,
        fromWorker,
      );
    } catch (_) {
      isolate.kill();
      fromWorker.close();
      rethrow;
    }
  }

  void add(Uint8List pcm) => _audioPort.send(pcm);

  /// Transcribes any audio that's still waiting, then frees the model.
  Future<void> finish() async {
    _audioPort.send(null);
    await _finished.future;
    _isolate.kill();
    _fromWorker.close();
  }

  void _complete() {
    if (!_finished.isCompleted) _finished.complete();
  }
}

const _workerFinished = true;

typedef _WorkerArgs = ({
  SendPort toMain,
  SpeechModel model,
  String directory,
});

void _runWorker(_WorkerArgs args) {
  sherpa.initBindings();
  String path(String name) => p.join(args.directory, name);

  final recognizer = sherpa.OfflineRecognizer(
    sherpa.OfflineRecognizerConfig(
      model: switch (args.model) {
        SpeechModel.parakeet => sherpa.OfflineModelConfig(
          transducer: sherpa.OfflineTransducerModelConfig(
            encoder: path('parakeet-encoder.onnx'),
            decoder: path('parakeet-decoder.onnx'),
            joiner: path('parakeet-joiner.onnx'),
          ),
          tokens: path('parakeet-tokens.txt'),
          modelType: 'nemo_transducer',
          numThreads: 4,
          debug: false,
        ),
        SpeechModel.whisper => sherpa.OfflineModelConfig(
          whisper: sherpa.OfflineWhisperModelConfig(
            encoder: path('whisper-encoder.onnx'),
            decoder: path('whisper-decoder.onnx'),
          ),
          tokens: path('whisper-tokens.txt'),
          modelType: 'whisper',
          numThreads: 4,
          debug: false,
        ),
      },
    ),
  );
  final vad = sherpa.VoiceActivityDetector(
    config: sherpa.VadModelConfig(
      sileroVad: sherpa.SileroVadModelConfig(
        model: path(SpeechModel.vad.name),
        minSilenceDuration: 0.4,
        maxSpeechDuration: 20,
      ),
      debug: false,
    ),
    bufferSizeInSeconds: 60,
  );
  final decoder = PcmDecoder();

  void transcribeFinishedSpeech() {
    while (!vad.isEmpty()) {
      final samples = vad.front().samples;
      vad.pop();
      final stream = recognizer.createStream();
      stream.acceptWaveform(
        samples: samples,
        sampleRate: SpeechTranscriber.sampleRate,
      );
      recognizer.decode(stream);
      final text = recognizer.getResult(stream).text.trim();
      stream.free();
      if (text.isNotEmpty) args.toMain.send(text);
    }
  }

  final audio = ReceivePort();
  audio.listen((message) {
    if (message is Uint8List) {
      vad.acceptWaveform(decoder.decode(message));
      transcribeFinishedSpeech();
    } else {
      vad.flush();
      transcribeFinishedSpeech();
      audio.close();
      vad.free();
      recognizer.free();
      args.toMain.send(_workerFinished);
    }
  });
  args.toMain.send(audio.sendPort);
}
