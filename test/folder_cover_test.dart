import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/folder_cover_editor.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/file_manager/folder_cover.dart';
import 'package:saber/data/flavor_config.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  test('covers survive being saved', () {
    final cover = FolderCover.decode(
      FolderCover(
        color: FolderCover.colors[2],
        strokes: [
          CoverStroke(
            color: Colors.white,
            width: 0.025,
            points: const [Offset(0.1, 0.2), Offset(0.5, 1.25)],
          ),
        ],
      ).encode(),
    );
    expect(cover.color, FolderCover.colors[2]);
    expect(cover.strokes.single.width, 0.025);
    expect(cover.strokes.single.points, const [
      Offset(0.1, 0.2),
      Offset(0.5, 1.25),
    ]);
  });

  test('pickColor avoids colors that are taken', () {
    final used = <Color>[];
    for (var i = 0; i < FolderCover.colors.length; ++i)
      used.add(FolderCover.pickColor('ECEN 314', used));
    expect(used.toSet().length, FolderCover.colors.length);
    expect(FolderCover.colors, contains(FolderCover.pickColor('A', used)));
  });

  test('the eraser only touches nearby lines', () {
    final line = CoverStroke(
      color: Colors.white,
      width: 0.02,
      points: const [Offset(0, 0.5), Offset(1, 0.5)],
    );
    expect(line.isTouching(const Offset(0.5, 0.52), 0.03), true);
    expect(line.isTouching(const Offset(0.5, 0.6), 0.03), false);
  });

  test('colors are remembered and the cover is not listed as a note', () async {
    FlavorConfig.setup();
    setupMockPathProvider();
    await FileManager.init(shouldWatchRootDirectory: false);
    const parent = '/folder_cover_test';
    final directory = Directory('${FileManager.documentsDirectory}$parent');
    if (directory.existsSync()) directory.deleteSync(recursive: true);
    addTearDown(() => directory.deleteSync(recursive: true));
    await FileManager.createFolder('$parent/MATH 311');

    final before = FolderCoverStore.loadAll(parent, ['MATH 311']);
    await FileManager.createFolder('$parent/ECEN 314');
    final after = FolderCoverStore.loadAll(parent, ['ECEN 314', 'MATH 311']);
    expect(after['MATH 311']!.color, before['MATH 311']!.color);
    expect(after['ECEN 314']!.color, isNot(after['MATH 311']!.color));

    final children = await FileManager.getChildrenOfDirectory(
      '$parent/MATH 311',
    );
    expect(children!.isEmpty, true);

    // Folders that are gone shouldn't be brought back
    FolderCoverStore.loadAll(parent, ['Deleted']);
    expect(Directory('${directory.path}/Deleted').existsSync(), false);
  });

  testWidgets('drawing on a cover', (tester) async {
    FolderCover? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<FolderCover>(
              context: context,
              builder: (context) => FolderCoverEditor(
                folderName: 'ECEN 314',
                cover: FolderCover(color: FolderCover.colors.first),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final start = tester.getCenter(find.text('ECEN 314')) + const Offset(0, 90);
    await tester.dragFrom(start, const Offset(40, 20));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(result!.strokes.length, 1);
    expect(result!.strokes.single.points.length, greaterThan(1));
  });
}
