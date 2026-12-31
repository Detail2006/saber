import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// A line drawn on a folder's cover.
///
/// The [width] and [points] are relative to the width of the cover,
/// so that it can be drawn at any size.
class CoverStroke {
  new({required this.color, required this.width, List<Offset>? points})
    : points = points ?? [];

  factory fromJson(Map<String, dynamic> json) {
    final numbers = (json['p'] as List).cast<num>();
    return CoverStroke(
      color: Color((json['c'] as num).toInt()),
      width: (json['w'] as num).toDouble(),
      points: [
        for (var i = 0; i + 1 < numbers.length; i += 2)
          Offset(numbers[i].toDouble(), numbers[i + 1].toDouble()),
      ],
    );
  }

  final Color color;
  final double width;
  final List<Offset> points;

  Map<String, dynamic> toJson() => {
    'c': color.toARGB32(),
    'w': width,
    'p': [
      for (final point in points) ...[_round(point.dx), _round(point.dy)],
    ],
  };

  static double _round(double value) => (value * 10000).round() / 10000;

  /// Whether an eraser at [position] touches this line.
  bool isTouching(Offset position, double radius) {
    final reach = radius + width / 2;
    if (points.length == 1) return (points.single - position).distance <= reach;
    for (var i = 1; i < points.length; ++i) {
      final start = points[i - 1], line = points[i] - start;
      final fromStart = position - start;
      final along = line.distanceSquared == 0
          ? 0.0
          : ((fromStart.dx * line.dx + fromStart.dy * line.dy) /
                    line.distanceSquared)
                .clamp(0.0, 1.0);
      if ((fromStart - line * along).distance <= reach) return true;
    }
    return false;
  }
}

/// What a folder looks like on the shelf.
class FolderCover {
  const new({required this.color, this.strokes = const []});

  /// Throws if [source] isn't a valid cover.
  factory decode(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    return FolderCover(
      color: Color((json['color'] as num).toInt()),
      strokes: [
        for (final stroke in json['strokes'] as List? ?? const [])
          CoverStroke.fromJson(stroke as Map<String, dynamic>),
      ],
    );
  }

  final Color color;
  final List<CoverStroke> strokes;

  String encode() => jsonEncode({
    'color': color.toARGB32(),
    'strokes': [for (final stroke in strokes) stroke.toJson()],
  });

  static const colors = [
    Color(0xFFC0392B), // red
    Color(0xFF2F6DB5), // blue
    Color(0xFF3F8F5B), // green
    Color(0xFFE0A526), // yellow
    Color(0xFF8149A0), // purple
    Color(0xFFD9772B), // orange
    Color(0xFF2A8C8C), // teal
    Color(0xFFC24E85), // pink
    Color(0xFF7A5540), // brown
    Color(0xFF51606E), // grey
  ];

  /// Picks a color that isn't in [used] yet, if there's one left.
  static Color pickColor(String folderName, Iterable<Color> used) {
    final usedValues = {for (final color in used) color.toARGB32()};
    final start =
        folderName.codeUnits.fold(0, (sum, unit) => sum + unit) % colors.length;
    for (var i = 0; i < colors.length; ++i) {
      final color = colors[(start + i) % colors.length];
      if (!usedValues.contains(color.toARGB32())) return color;
    }
    return colors[start];
  }
}

/// Keeps each cover in a small file inside its folder, so that it stays with
/// the folder when it's renamed, moved or deleted.
///
/// Covers are only a few kilobytes, so they're read synchronously to avoid the
/// shelf flickering.
abstract class FolderCoverStore {
  static final _log = Logger('FolderCoverStore');

  static const fileName = '.cover.json';

  static File _getFile(String folderPath) =>
      FileManager.getFile('$folderPath/$fileName');

  /// Loads the covers of [folderNames], which are inside [parentPath].
  /// Folders that don't have one yet are given a color.
  static Map<String, FolderCover> loadAll(
    String parentPath,
    List<String> folderNames,
  ) {
    final covers = {
      for (final name in folderNames) name: ?_load('$parentPath/$name'),
    };
    for (final name in folderNames) {
      if (covers.containsKey(name)) continue;
      final cover = FolderCover(
        color: FolderCover.pickColor(
          name,
          covers.values.map((cover) => cover.color),
        ),
      );
      covers[name] = cover;
      // Remember the color so it doesn't change when other folders are added.
      // An unreadable cover is left alone in case it can be recovered.
      final folderPath = '$parentPath/$name';
      if (!_getFile(folderPath).existsSync()) save(folderPath, cover);
    }
    return covers;
  }

  /// The color of a folder's binder, or null if it doesn't have one yet.
  static Color? colorOf(String folderPath) => _load(folderPath)?.color;

  static FolderCover? _load(String folderPath) {
    final file = _getFile(folderPath);
    try {
      if (!file.existsSync()) return null;
      return FolderCover.decode(file.readAsStringSync());
    } catch (e, st) {
      _log.warning('Failed to read the cover of $folderPath', e, st);
      return null;
    }
  }

  /// Returns whether the cover was saved.
  static bool save(String folderPath, FolderCover cover) {
    final file = _getFile(folderPath);
    try {
      if (!file.parent.existsSync()) return false;
      file.writeAsStringSync(cover.encode(), flush: true);
      return true;
    } catch (e, st) {
      _log.warning('Failed to save the cover of $folderPath', e, st);
      return false;
    }
  }
}
