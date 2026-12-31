import 'dart:convert';

import 'package:logging/logging.dart';
import 'package:mutex/mutex.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// Saves a [CircuitDocument] in a file next to the note,
/// e.g. `/ECEN 314/Lecture 5.sbn2.circuit`.
abstract class CircuitStore {
  static const extension = '.circuit';

  static final log = Logger('CircuitStore');

  /// Keeps writes in order, and makes a load wait for the writes before it.
  static final _lock = Mutex();

  /// Returns null if there's no saved circuit.
  ///
  /// Throws if there is one but it can't be read. It shouldn't be overwritten
  /// then, since it could be fine later or in a newer version.
  ///
  /// [notePath] includes the note's own extension.
  static Future<CircuitDocument?> load(String notePath) =>
      _lock.protect(() async {
        final path = '$notePath$extension';
        final bytes = await FileManager.readFile(path);
        if (bytes == null) {
          if (FileManager.doesFileExist(path))
            throw const FormatException('The file is empty');
          return null;
        }
        return CircuitDocument.fromJson(
          jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
        );
      });

  static Future<void> save(String notePath, CircuitDocument document) =>
      _lock.protect(
        () => FileManager.writeFile(
          '$notePath$extension',
          utf8.encode(jsonEncode(document)),
          awaitWrite: true,
          alsoUpload: false,
        ),
      );
}
