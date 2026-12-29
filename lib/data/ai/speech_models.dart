import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// One file of a speech model. [size] is used to check it downloaded fully.
class const ModelFile(final String url, final String name, final int size);

const _huggingFace = 'https://huggingface.co/csukuangfj';
const _parakeet =
    '$_huggingFace/sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8/resolve/main';
const _whisper = '$_huggingFace/sherpa-onnx-whisper-small.en/resolve/main';

/// Speech-to-text models that run on this device. All are English only.
enum SpeechModel {
  parakeet('Parakeet', 'Faster', [
    ModelFile(
      '$_parakeet/encoder.int8.onnx',
      'parakeet-encoder.onnx',
      652282309,
    ),
    ModelFile('$_parakeet/decoder.int8.onnx', 'parakeet-decoder.onnx', 7257753),
    ModelFile('$_parakeet/joiner.int8.onnx', 'parakeet-joiner.onnx', 1739080),
    ModelFile('$_parakeet/tokens.txt', 'parakeet-tokens.txt', 9384),
  ]),
  whisper('Whisper', 'Smaller download', [
    ModelFile(
      '$_whisper/small.en-encoder.int8.onnx',
      'whisper-encoder.onnx',
      112442483,
    ),
    ModelFile(
      '$_whisper/small.en-decoder.int8.onnx',
      'whisper-decoder.onnx',
      262223042,
    ),
    ModelFile('$_whisper/small.en-tokens.txt', 'whisper-tokens.txt', 835554),
  ]);

  new(this.label, this.description, this._ownFiles);

  final String label;
  final String description;
  final List<ModelFile> _ownFiles;

  /// Finds the parts of a recording that contain speech.
  static const vad = ModelFile(
    '$_huggingFace/vad/resolve/main/silero_vad.onnx',
    'silero_vad.onnx',
    1807522,
  );

  List<ModelFile> get files => [vad, ..._ownFiles];

  int get totalSize => files.fold(0, (sum, file) => sum + file.size);
}

abstract class SpeechModelStore {
  static final log = Logger('SpeechModelStore');

  static const _directoryName = 'speech';

  static Future<Directory> directory() async {
    final support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, _directoryName));
  }

  static bool _isComplete(Directory directory, ModelFile modelFile) {
    final file = File(p.join(directory.path, modelFile.name));
    return file.existsSync() && file.lengthSync() == modelFile.size;
  }

  static Future<bool> isDownloaded(SpeechModel model) async {
    final dir = await directory();
    return model.files.every((file) => _isComplete(dir, file));
  }

  /// How much of the current download is done, or null if there isn't one.
  static final progress = ValueNotifier<double?>(null);

  static Future<bool>? _download;

  /// Downloads whichever files are missing. Returns whether it worked.
  ///
  /// Only one download runs at a time, so calling this again waits for it.
  static Future<bool> download(SpeechModel model) =>
      _download ??= _downloadFiles(model).whenComplete(() {
        _download = null;
        progress.value = null;
      });

  static Future<bool> _downloadFiles(SpeechModel model) async {
    progress.value = 0;
    final dir = await directory();
    var done = 0;
    for (final modelFile in model.files) {
      if (!_isComplete(dir, modelFile)) {
        // An incomplete file could otherwise be mistaken for a finished one
        final file = File(p.join(dir.path, modelFile.name));
        if (file.existsSync()) file.deleteSync();

        final result = await FileDownloader().download(
          DownloadTask(
            url: modelFile.url,
            filename: modelFile.name,
            directory: _directoryName,
            baseDirectory: BaseDirectory.applicationSupport,
            updates: Updates.statusAndProgress,
            // Android stops long downloads unless they can be paused
            allowPause: true,
            retries: 3,
          ),
          onProgress: (fraction) {
            if (fraction < 0) return; // negative values are status codes
            progress.value =
                (done + fraction * modelFile.size) / model.totalSize;
          },
        );
        if (result.status != TaskStatus.complete ||
            !_isComplete(dir, modelFile)) {
          log.warning('Could not download ${modelFile.name}: ${result.status}');
          return false;
        }
      }
      done += modelFile.size;
      progress.value = done / model.totalSize;
    }
    return true;
  }
}
