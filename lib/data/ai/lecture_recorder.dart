import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:record/record.dart';
import 'package:saber/data/ai/speech_models.dart';
import 'package:saber/data/ai/speech_transcriber.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// Something the lecturer said, and when they said it.
class const TranscriptEntry(final DateTime time, final String text) {
  factory fromJson(Map<String, dynamic> json) => TranscriptEntry(
    DateTime.fromMillisecondsSinceEpoch(json['t'] as int),
    json['text'] as String,
  );

  Map<String, dynamic> toJson() => {
    't': time.millisecondsSinceEpoch,
    'text': text,
  };
}

/// Saves what was said in a file next to the note, with one entry per line so
/// that a crash can't lose more than the last line.
abstract class TranscriptStore {
  static const extension = '.speech';

  static Future<List<TranscriptEntry>> load(String notePath) async {
    final bytes = await FileManager.readFile('$notePath$extension');
    return bytes == null ? [] : parse(utf8.decode(bytes, allowMalformed: true));
  }

  @visibleForTesting
  static List<TranscriptEntry> parse(String lines) {
    final entries = <TranscriptEntry>[];
    for (final line in const LineSplitter().convert(lines)) {
      try {
        entries.add(
          TranscriptEntry.fromJson(jsonDecode(line) as Map<String, dynamic>),
        );
      } catch (_) {
        // Skip a line that was cut short by a crash
      }
    }
    return entries;
  }

  static Future<void> append(String notePath, TranscriptEntry entry) async {
    final file = FileManager.getFile('$notePath$extension');
    await file.parent.create(recursive: true);
    await file.writeAsString(
      '${jsonEncode(entry)}\n',
      mode: FileMode.append,
      flush: true,
    );
  }

  /// The end of the lecture, going back [duration] from the last thing said.
  static List<TranscriptEntry> latest(
    List<TranscriptEntry> entries,
    Duration duration,
  ) {
    if (entries.isEmpty) return const [];
    final start = entries.last.time.subtract(duration);
    return entries.where((entry) => !entry.time.isBefore(start)).toList();
  }
}

enum LectureRecorderState { idle, starting, recording, paused, stopping }

/// Records a lecture and turns it into text as it goes.
///
/// The audio itself is never saved and never leaves the device.
class LectureRecorder extends ChangeNotifier {
  new({required this.getNotePath});

  static final log = Logger('LectureRecorder');
  static const _service = MethodChannel('lecture_notes/recording');

  /// The path of the note, including its extension.
  final String Function() getNotePath;

  LectureRecorderState get state => _state;
  var _state = LectureRecorderState.idle;

  String? get error => _error;
  String? _error;

  List<TranscriptEntry> get entries => List.unmodifiable(_entries);
  final _entries = <TranscriptEntry>[];
  Future<void>? _loading;

  AudioRecorder? _recorder;
  SpeechTranscriber? _transcriber;
  // Cancelled when the recorder is cleaned up
  // ignore: cancel_subscriptions
  StreamSubscription<Uint8List>? _audio;
  // Cancelled when the recorder is cleaned up
  // ignore: cancel_subscriptions
  StreamSubscription<RecordState>? _states;
  Future<void> _saving = Future.value();
  var _disposed = false;

  /// Completes once everything is saved after calling [dispose].
  Future<void> get closed => _closed;
  Future<void> _closed = Future.value();

  void _update(LectureRecorderState state, {String? error}) {
    _state = state;
    _error = error;
    if (!_disposed) notifyListeners();
  }

  /// Loads what was said in earlier recordings for this note.
  Future<void> load() => _loading ??= () async {
    _entries.insertAll(0, await TranscriptStore.load(getNotePath()));
    if (!_disposed) notifyListeners();
  }();

  Future<void> start(SpeechModel model) async {
    if (_state != .idle) return;
    _update(.starting);
    try {
      await load();
      final recorder = _recorder ??= AudioRecorder();
      if (!await recorder.hasPermission()) {
        _update(.idle, error: 'Allow the microphone to record lectures.');
        return;
      }
      final transcriber = _transcriber = await SpeechTranscriber.start(
        model,
        onText: _addText,
        onError: (error) {
          log.severe('Transcriber failed: $error');
          unawaited(stop(error: 'Transcription stopped unexpectedly.'));
        },
      );
      if (_state != .starting) return await _release();
      await _setServiceRunning(true);

      final stream = await recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: SpeechTranscriber.sampleRate,
          numChannels: 1,
          audioInterruption: AudioInterruptionMode.pauseResume,
          androidConfig: AndroidRecordConfig(
            audioSource: AndroidAudioSource.voiceRecognition,
            manageBluetooth: false,
          ),
        ),
      );
      _audio = stream.listen(transcriber.add);
      if (_state != .starting) return await _release();
      _states = recorder.onStateChanged().listen((state) {
        if (_state != .recording && _state != .paused) return;
        switch (state) {
          case .pause:
            _update(.paused);
          case .record:
            _update(.recording);
          case .stop:
            unawaited(stop(error: 'The microphone stopped.'));
        }
      });
      _update(.recording);
    } catch (e, st) {
      log.severe('Could not start recording', e, st);
      await _release();
      _update(.idle, error: "Couldn't start recording.");
    }
  }

  Future<void> resume() async => _recorder?.resume();

  /// Stops recording, after transcribing whatever was said last.
  Future<void> stop({String? error}) async {
    if (_state == .idle || _state == .stopping) return;
    _update(.stopping);
    await _release();
    _update(.idle, error: error);
  }

  /// Frees the microphone and the model. If [start] is still going when this
  /// is called, it calls this again for anything it made in the meantime.
  Future<void> _release() async {
    final states = _states, audio = _audio, transcriber = _transcriber;
    _states = null;
    _audio = null;
    _transcriber = null;
    try {
      await states?.cancel();
      if (audio != null) await _recorder?.stop();
      await audio?.cancel();
      await transcriber?.finish();
      await _saving;
    } catch (e, st) {
      log.severe('Could not stop recording cleanly', e, st);
    }
    await _setServiceRunning(false);
    if (_disposed) {
      final recorder = _recorder;
      _recorder = null;
      await recorder?.dispose();
    }
  }

  void _addText(String text) {
    final entry = TranscriptEntry(DateTime.now(), text);
    _entries.add(entry);
    // One at a time, so that lines can't be mixed up
    _saving = _saving
        .then((_) => TranscriptStore.append(getNotePath(), entry))
        .catchError((Object e, StackTrace st) {
          log.severe('Could not save transcript', e, st);
        });
    if (!_disposed) notifyListeners();
  }

  /// Lets recording go on while the screen is off or another app is open.
  Future<void> _setServiceRunning(bool running) async {
    if (!Platform.isAndroid) return;
    try {
      await _service.invokeMethod<void>(running ? 'start' : 'stop');
    } on PlatformException catch (e, st) {
      log.warning('Could not change the recording service', e, st);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (_state == .idle) {
      unawaited(_recorder?.dispose());
    } else {
      _closed = stop();
    }
    super.dispose();
  }
}
