import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/circuit_mode/circuit_mode_overlay.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';
import 'package:saber/components/circuit_mode/circuit_store.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlavorConfig.setup();

  late List<Map<String, dynamic>> netlists;
  late int tapsBelow;
  setUp(() {
    netlists = [];
    tapsBelow = 0;
  });

  Future<void> pump(
    WidgetTester tester, {
    bool isActive = true,
    String? notePath,
    Size size = const Size(1000, 600),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                onTap: () => ++tapsBelow,
                child: const ColoredBox(color: Colors.white),
              ),
              CircuitModeOverlay(
                isActive: isActive,
                onNetlistChanged: netlists.add,
                notePath: notePath,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// The grid's origin is in the middle of the window when it's empty.
  Offset at(int x, int y) => Offset(500 + x * 20, 300 + y * 20);

  /// Taps, and waits so that the next tap isn't a double tap.
  Future<void> tapAt(WidgetTester tester, Offset position) async {
    await tester.tapAt(position);
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> place(
    WidgetTester tester,
    CircuitComponentType type,
    int x,
    int y,
  ) async {
    await tester.tap(find.byTooltip(type.label));
    await tester.pump();
    await tapAt(tester, at(x, y));
  }

  List<Map<String, dynamic>> components() =>
      (netlists.last['components'] as List).cast();

  testWidgets('does nothing while inactive', (tester) async {
    await pump(tester, isActive: false);
    await tester.tapAt(at(0, 0));
    expect(tapsBelow, 1);
    expect(find.byType(InteractiveViewer), findsNothing);
    expect(find.byType(Tooltip), findsNothing);
    expect(netlists, isEmpty);
  });

  testWidgets('places two parts and wires them', (tester) async {
    await pump(tester);
    await place(tester, .resistor, 0, -5);
    await place(tester, .capacitor, 0, 0);
    expect(components().map((component) => component['id']), ['R1', 'C1']);
    expect(components().first['to'], isNot(components().last['to']));
    expect(find.textContaining('No ground yet'), findsOneWidget);
    expect(find.textContaining('4 open terminals'), findsOneWidget);

    await tapAt(tester, at(2, -5));
    await tapAt(tester, at(2, 0));
    expect(components().first['to'], components().last['to']);
    expect(find.textContaining('2 open terminals'), findsOneWidget);
    expect(tapsBelow, 0);

    // The wire goes straight down between the terminals
    await tapAt(tester, at(2, 0) - const Offset(0, 50));
    expect(find.text('N2'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete wire'));
    await tester.pump();
    expect(components().first['to'], isNot(components().last['to']));
    expect(find.byTooltip('Delete wire'), findsNothing);

    await tester.tap(find.byTooltip('Undo circuit edit'));
    await tester.pump();
    expect(components().first['to'], components().last['to']);
    await tester.tap(find.byTooltip('Redo circuit edit'));
    await tester.pump();
    expect(components().first['to'], isNot(components().last['to']));
  });

  testWidgets('keeps its state while inactive', (tester) async {
    await pump(tester);
    await place(tester, .resistor, 0, 0);
    await pump(tester, isActive: false);
    await pump(tester);
    await tapAt(tester, at(0, 0));
    expect(find.text('R1'), findsOneWidget);
    expect(netlists, hasLength(1));
  });

  testWidgets('edits a value and its unit', (tester) async {
    await pump(tester);
    await place(tester, .resistor, 0, 0);
    await tapAt(tester, at(0, 0));

    await tester.enterText(find.byType(TextField), '4.7');
    await tester.pump();
    expect(components().single['value'], 4.7);

    await tester.enterText(find.byType(TextField), '0');
    await tester.pump();
    expect(components().single['value'], 4.7);
    expect(find.byTooltip('Enter a number above 0'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '4.7');
    await tester.pump();

    await tester.tap(find.byTooltip('Unit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MΩ'));
    await tester.pumpAndSettle();
    expect(components().single['unit'], 'MΩ');

    // Taps on the popover aren't for the grid
    await tapAt(tester, tester.getCenter(find.text('R1')));
    expect(find.text('R1'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete R1'));
    await tester.pump();
    expect(components(), isEmpty);
    expect(find.text('R1'), findsNothing);
  });

  testWidgets('the popover stays above the keyboard', (tester) async {
    await pump(tester);
    await place(tester, .acSource, 0, 8);
    await tapAt(tester, at(0, 8));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    final rect = tester.getRect(find.byType(TextField).first);
    expect(rect.bottom, lessThanOrEqualTo(300));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a double tap rotates', (tester) async {
    await pump(tester);
    await place(tester, .resistor, 0, 0);
    await tester.tapAt(at(0, 0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('R1'), findsOneWidget);
    await tester.tapAt(at(0, 0));
    await tester.pump(const Duration(milliseconds: 400));

    // Its first terminal is at the top now
    await place(tester, .ground, 6, 0);
    await tapAt(tester, at(0, -2));
    await tapAt(tester, at(6, -1));
    expect(components().single['from'], 'GND');
  });

  testWidgets('dragging a component keeps its wires', (tester) async {
    await pump(tester);
    await place(tester, .resistor, 0, -5);
    await place(tester, .ground, 6, 0);
    await tapAt(tester, at(2, -5));
    await tapAt(tester, at(6, -1));
    expect(components().single['to'], 'GND');

    await tester.dragFrom(at(0, -5), const Offset(-100, 60));
    await tester.pump(const Duration(milliseconds: 400));
    await tapAt(tester, at(-5, -2));
    expect(find.text('R1'), findsOneWidget);
    expect(components().single['to'], 'GND');

    await tester.tap(find.byTooltip('Undo circuit edit'));
    await tester.pump();
    await tapAt(tester, at(-5, -2));
    expect(find.text('R1'), findsNothing);
  });

  testWidgets('dragging the background pans, and fit goes back', (
    tester,
  ) async {
    await pump(tester);
    await place(tester, .resistor, 0, 0);
    await tester.dragFrom(at(-10, -5), const Offset(200, 100));
    await tester.pumpAndSettle();
    await tapAt(tester, at(0, 0));
    expect(find.text('R1'), findsNothing);

    await tester.tap(find.byTooltip('Fit to view'));
    await tester.pump();
    // Above the dock
    await tapAt(tester, const Offset(500, 260));
    expect(find.text('R1'), findsOneWidget);
    expect(netlists, hasLength(1));
  });

  testWidgets('a pinch that starts on a component zooms', (tester) async {
    await pump(tester);
    await place(tester, .resistor, 0, 0);
    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer),
    );
    double scale() =>
        viewer.transformationController!.value.getMaxScaleOnAxis();
    expect(scale(), 1);

    final first = await tester.startGesture(at(0, 0), pointer: 11);
    final second = await tester.startGesture(at(5, 0), pointer: 12);
    for (var i = 0; i < 5; ++i) {
      await first.moveBy(const Offset(-20, 0));
      await second.moveBy(const Offset(20, 0));
      await tester.pump();
    }
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    expect(scale(), greaterThan(1.2));
    // The component wasn't moved
    expect(find.byTooltip('Redo circuit edit'), findsOneWidget);
    await tester.tap(find.byTooltip('Undo circuit edit'));
    await tester.pump();
    expect(components(), isEmpty);
  });

  testWidgets('copies a SPICE netlist', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData')
          copied = (call.arguments as Map)['text'] as String;
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pump(tester);
    await place(tester, .resistor, 0, 0);
    await tester.tap(find.byTooltip('Copy SPICE netlist'));
    await tester.pump();
    expect(copied, contains('R1 N1 N2 1k'));
    expect(find.text('SPICE netlist copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('SPICE netlist copied'), findsNothing);
  });

  testWidgets('fits in a narrow window', (tester) async {
    await pump(tester, size: const Size(320, 500));
    await tester.tap(find.byTooltip('Resistor'));
    await tester.pump();
    await tapAt(tester, const Offset(160, 250));
    await tapAt(tester, const Offset(160, 250));
    expect(find.text('R1'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Copy SPICE netlist'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Copy SPICE netlist').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('with files', () {
    const parent = '/circuit_overlay_test';
    const notePath = '$parent/Notes.sbn2';
    late File file;

    setUp(() async {
      setupMockPathProvider();
      await FileManager.init(shouldWatchRootDirectory: false);
      final directory = Directory('${FileManager.documentsDirectory}$parent');
      if (directory.existsSync()) directory.deleteSync(recursive: true);
      directory.createSync(recursive: true);
      file = FileManager.getFile('$notePath${CircuitStore.extension}');
      addTearDown(() {
        if (directory.existsSync()) directory.deleteSync(recursive: true);
      });
    });

    /// Lets reads and writes finish.
    Future<void> settleFiles(WidgetTester tester) async {
      for (var i = 0; i < 10; ++i) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    test('saves in order, and loads what was saved last', () async {
      expect(await CircuitStore.load(notePath), isNull);
      var document = CircuitDocument();
      for (var i = 0; i < 5; ++i) {
        document = document.add(.resistor, (x: i * 5, y: 0));
        unawaited(CircuitStore.save(notePath, document));
      }
      final loaded = await CircuitStore.load(notePath);
      expect(jsonEncode(loaded), jsonEncode(document));
    });

    test('refuses to load a broken file', () async {
      for (final content in ['', '{"version":1', '[]', '{"version":99}']) {
        file.writeAsStringSync(content);
        await expectLater(CircuitStore.load(notePath), throwsA(anything));
      }
    });

    testWidgets('saves the last edit even if it closes', (tester) async {
      await pump(tester, notePath: notePath);
      await settleFiles(tester);
      expect(netlists, isEmpty);
      await place(tester, .resistor, 0, 0);
      await tapAt(tester, at(0, 0));
      await tester.enterText(find.byType(TextField), '47');
      await tester.pumpWidget(const SizedBox());
      await settleFiles(tester);
      expect(file.existsSync(), isTrue);

      netlists.clear();
      await pump(tester, notePath: notePath, isActive: false);
      await settleFiles(tester);
      expect(components().single['value'], 47);
    });

    testWidgets("doesn't overwrite a file it couldn't read", (tester) async {
      file.writeAsStringSync('{"version":99}');
      await pump(tester, notePath: notePath);
      await settleFiles(tester);
      expect(find.textContaining("Couldn't open"), findsOneWidget);
      await place(tester, .resistor, 0, 0);
      await settleFiles(tester);
      expect(components(), hasLength(1));
      expect(file.readAsStringSync(), '{"version":99}');
    });
  });
}
