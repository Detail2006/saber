import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_canvas_background_painter.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:sbn/has_size.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Stroke makeStroke(Offset start) =>
      Stroke(
          color: Colors.black,
          pressureEnabled: false,
          options: StrokeOptions(size: 5),
          pageIndex: 0,
          page: const HasSize(EditorPage.defaultSize),
          toolId: .fountainPen,
        )
        ..points.addAll([
          for (var i = 0; i < 20; ++i)
            PointVector(start.dx + i * 10, start.dy + i * 5),
        ]);

  test('an old whiteboard moves onto the board, page below page', () {
    final board = EditorPage.boardFrom([
      EditorPage(strokes: [makeStroke(const Offset(100, 100))]),
      EditorPage(strokes: [makeStroke(const Offset(100, 100))]),
      EditorPage(),
    ]);
    expect(board.isBoard, true);
    expect(board.strokes.length, 2);
    final tops = [for (final s in board.strokes) s.points.first.dy]..sort();
    expect(tops.first, EditorPage.boardOrigin.dy + 100);
    expect(tops.last - tops.first, EditorPage.defaultHeight + 16);

    // Loading it again shouldn't move anything
    final again = EditorPage.boardFrom([board, EditorPage()]);
    expect(identical(again, board), true);
  });

  test('exports only include what has been drawn', () {
    final board = EditorPage.boardFrom([
      EditorPage(strokes: [makeStroke(const Offset(100, 100))]),
    ]);
    final originalStart = board.strokes.single.points.first;
    final cropped = board.croppedToContent();
    expect(cropped.isBoard, false);
    expect(cropped.size.width, inInclusiveRange(200, 400));
    expect(cropped.strokes.single.points.first.dx, inInclusiveRange(30, 60));
    expect(cropped.strokes.single.page.size, cropped.size);
    // the board itself must not change
    expect(board.strokes.single.points.first, originalStart);
  });

  test('an empty board can still be exported', () {
    final board = EditorPage.boardFrom([]);
    expect(board.contentBounds, null);
    expect(board.croppedToContent().size, EditorPage.defaultSize);
  });

  test('the background only covers the visible area', () {
    Float32List points(Rect area) => CanvasBackgroundPainter.getBoardPoints(
      pattern: .dots,
      area: area,
      lineHeight: 40,
    )!;
    expect(points(const Rect.fromLTWH(20000, 20000, 400, 400)).length, 242);
    // zoomed all the way out on a big screen
    expect(
      points(const Rect.fromLTWH(10000, 10000, 16000, 12000)).length,
      lessThan(30000),
    );
  });
}
