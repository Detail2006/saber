import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/circuit_mode/circuit_editor.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';
import 'package:saber/components/circuit_mode/circuit_painter.dart';
import 'package:saber/components/circuit_mode/circuit_store.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

CircuitTerminal _terminal(String component, int index) =>
    (component: component, index: index);

/// Opens an editor in Circuit Mode.
Future<EditorState> _openCircuitMode(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  stows.lastTool.value = .fountainPen;

  await tester.pumpWidget(MaterialApp(home: Editor(path: '/circuit-test')));
  final state = tester.state<EditorState>(find.byType(Editor));
  addTearDown(state.cancelAutosaveAndMarkSaved);
  await tester.pump();
  await tester.tap(find.byTooltip('Circuit Mode'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  return state;
}

/// Where a grid point of the first page is on the screen.
Offset _onScreen(EditorState state, GridPoint point) => state
    .coreInfo
    .pages
    .first
    .renderBox!
    .localToGlobal(CircuitGeometry.toPage(point));

Future<void> _place(
  WidgetTester tester,
  EditorState state,
  CircuitComponentType type,
  GridPoint point,
) async {
  final button = find.byTooltip(type.label);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
  await tester.tapAt(_onScreen(state, point));
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _drag(
  WidgetTester tester,
  EditorState state,
  GridPoint from,
  GridPoint to,
) async {
  final start = _onScreen(state, from), end = _onScreen(state, to);
  final gesture = await tester.startGesture(start);
  for (var i = 1; i <= 10; ++i) {
    await gesture.moveTo(Offset.lerp(start, end, i / 10)!);
    await tester.pump();
  }
  await gesture.up();
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _tapAt(
  WidgetTester tester,
  EditorState state,
  GridPoint point,
) async {
  await tester.tapAt(_onScreen(state, point));
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _choose(WidgetTester tester, CircuitTool tool) async {
  await tester.ensureVisible(find.byTooltip(tool.title));
  await tester.tap(find.byTooltip(tool.title));
  await tester.pump();
}

void main() {
  setUpAll(() {
    FlavorConfig.setup();
    FileManager.documentsDirectory =
        '$tmpDir/circuit_on_page_test/${FileManager.appRootDirectoryPrefix}';
  });

  testWidgets('parts are placed on the page, and not inked', (tester) async {
    final state = await _openCircuitMode(tester);
    final page = state.coreInfo.pages.first;

    await _place(tester, state, .resistor, (x: 14, y: 12));
    expect(page.circuit.components.single.position, (x: 14, y: 12));
    expect(page.strokes, isEmpty);
    // Its value can be changed straight away
    expect(find.byTooltip('Delete R1'), findsOneWidget);

    state.undo();
    await tester.pump();
    expect(page.circuit.isEmpty, isTrue);
    expect(find.byTooltip('Delete R1'), findsNothing);
    state.redo();
    await tester.pump();
    expect(page.circuit.components.single.id, 'R1');
  });

  testWidgets('a wire can be dragged between terminals', (tester) async {
    final state = await _openCircuitMode(tester);
    final page = state.coreInfo.pages.first;
    await _place(tester, state, .resistor, (x: 12, y: 12));
    await _place(tester, state, .capacitor, (x: 26, y: 12));

    final from = page.circuit.terminalPoints[_terminal('R1', 1)]!;
    final to = page.circuit.terminalPoints[_terminal('C1', 0)]!;
    final start = _onScreen(state, from), end = _onScreen(state, to);
    final gesture = await tester.startGesture(start);
    for (var i = 1; i <= 10; ++i) {
      await gesture.moveTo(Offset.lerp(start, end, i / 10)!);
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();

    expect(page.circuit.wires.single.points, [from, to]);
    expect(page.strokes, isEmpty);
  });

  testWidgets('dragging a part moves it, and undo moves it back', (
    tester,
  ) async {
    final state = await _openCircuitMode(tester);
    final page = state.coreInfo.pages.first;
    await _place(tester, state, .resistor, (x: 14, y: 12));

    final start = _onScreen(state, (x: 14, y: 12));
    final end = _onScreen(state, (x: 20, y: 16));
    final gesture = await tester.startGesture(start);
    for (var i = 1; i <= 10; ++i) {
      await gesture.moveTo(Offset.lerp(start, end, i / 10)!);
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    expect(page.circuit.components.single.position, (x: 20, y: 16));

    state.undo();
    await tester.pump();
    expect(page.circuit.components.single.position, (x: 14, y: 12));
  });

  testWidgets('wires can be drawn anywhere, at any angle', (tester) async {
    final state = await _openCircuitMode(tester);
    final page = state.coreInfo.pages.first;

    await _choose(tester, .diagonalWire);
    await _drag(tester, state, (x: 10, y: 8), (x: 17, y: 13));
    expect(page.circuit.wires.single.points, [(x: 10, y: 8), (x: 17, y: 13)]);

    await _choose(tester, .wire);
    await _drag(tester, state, (x: 22, y: 8), (x: 30, y: 13));
    expect(page.circuit.wires.last.points, [
      (x: 22, y: 8),
      (x: 30, y: 8),
      (x: 30, y: 13),
    ]);
    expect(page.strokes, isEmpty);
  });

  testWidgets('a wire can be tapped from point to point', (tester) async {
    final state = await _openCircuitMode(tester);
    final page = state.coreInfo.pages.first;
    await _choose(tester, .diagonalWire);
    const points = [(x: 10, y: 8), (x: 16, y: 11), (x: 22, y: 8)];
    for (final point in points) await _tapAt(tester, state, point);
    await _tapAt(tester, state, points.last);
    expect(page.circuit.wires.single.points, points);
    // It stopped, so this starts another one
    await _tapAt(tester, state, (x: 30, y: 12));
    expect(page.circuit.wires, hasLength(1));
  });

  testWidgets('a part can be drawn at an angle', (tester) async {
    final state = await _openCircuitMode(tester);
    final page = state.coreInfo.pages.first;
    await tester.tap(find.byTooltip('Resistor'));
    await tester.pump();
    await _drag(tester, state, (x: 14, y: 8), (x: 18, y: 12));
    expect(page.circuit.components.single.terminalPoints, [
      (x: 14, y: 8),
      (x: 18, y: 12),
    ]);
  });

  testWidgets('parts can be selected, moved and deleted together', (
    tester,
  ) async {
    final state = await _openCircuitMode(tester);
    final page = state.coreInfo.pages.first;
    await _place(tester, state, .resistor, (x: 14, y: 10));
    await _place(tester, state, .capacitor, (x: 24, y: 10));
    await _place(tester, state, .inductor, (x: 38, y: 10));

    await _choose(tester, .select);
    await _drag(tester, state, (x: 9, y: 6), (x: 29, y: 13));
    expect(find.text('2 selected'), findsOneWidget);
    await _drag(tester, state, (x: 14, y: 10), (x: 16, y: 14));
    expect(page.circuit.components.map((part) => part.position), [
      (x: 16, y: 14),
      (x: 26, y: 14),
      (x: 38, y: 10),
    ]);

    await tester.tap(find.byTooltip('Delete selected'));
    await tester.pump();
    expect(page.circuit.components.single.id, 'L1');
    state.undo();
    await tester.pump();
    expect(page.circuit.components, hasLength(3));
  });

  testWidgets('transistors come from a menu, and can be renamed', (
    tester,
  ) async {
    final state = await _openCircuitMode(tester);
    final page = state.coreInfo.pages.first;
    await tester.tap(find.byTooltip('Transistors'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PNP transistor'));
    await tester.pumpAndSettle();
    await _tapAt(tester, state, (x: 20, y: 12));
    expect(page.circuit.components.single.type, CircuitComponentType.pnp);

    await tester.enterText(find.widgetWithText(TextField, 'Q1'), 'Q13B');
    await tester.pump();
    expect(page.circuit.components.single.id, 'Q13B');
    await tester.tap(find.byTooltip('Mirror'));
    await tester.pump();
    expect(page.circuit.components.single.isMirrored, isTrue);
  });

  testWidgets('the eraser deletes what it touches', (tester) async {
    final state = await _openCircuitMode(tester);
    final page = state.coreInfo.pages.first;
    page.circuit = CircuitDocument()
        .add(.resistor, (x: 14, y: 10))
        .add(.npn, (x: 22, y: 10))
        .add(.capacitor, (x: 30, y: 6))
        .addWire([(x: 26, y: 7), (x: 26, y: 13)]);
    await _choose(tester, .erase);

    // Over the resistor, the transistor and the wire
    await _drag(tester, state, (x: 10, y: 10), (x: 28, y: 10));
    expect(page.circuit.components.single.id, 'C1');
    expect(page.circuit.wires, isEmpty);
    state.undo();
    await tester.pump();
    expect(page.circuit.components, hasLength(3));
    expect(page.circuit.wires, hasLength(1));

    // Next to a part is nothing
    await _tapAt(tester, state, (x: 14, y: 13));
    expect(page.circuit.components, hasLength(3));
    await _tapAt(tester, state, (x: 14, y: 10));
    await _tapAt(tester, state, (x: 26, y: 8));
    expect(page.circuit.components.map((part) => part.id), ['Q1', 'C1']);
    expect(page.circuit.wires, isEmpty);
  });

  testWidgets('solving writes the voltages on the page', (tester) async {
    final state = await _openCircuitMode(tester);
    final page = state.coreInfo.pages.first;
    page.circuit = CircuitDocument()
        .add(.dcSource, (x: 10, y: 10))
        .add(.resistor, (x: 16, y: 8))
        .add(.ground, (x: 10, y: 13));
    await tester.ensureVisible(find.byTooltip('Solve'));
    await tester.tap(find.byTooltip('Solve'));
    await tester.pump();
    expect(page.circuit.showsVoltages, isTrue);
    expect(CircuitGeometry.voltagesOf(page.circuit), isNotEmpty);
    expect(find.textContaining('DC'), findsOneWidget);

    await tester.tap(find.byTooltip('Hide the voltages'));
    await tester.pump();
    expect(CircuitGeometry.voltagesOf(page.circuit), isEmpty);
  });

  testWidgets('a label names a node', (tester) async {
    final state = await _openCircuitMode(tester);
    final page = state.coreInfo.pages.first;
    await _place(tester, state, .resistor, (x: 14, y: 12));
    await _choose(tester, .label);
    await _tapAt(tester, state, (x: 16, y: 12));
    expect(page.circuit.nodeNames[_terminal('R1', 1)], '1');
    await tester.enterText(find.widgetWithText(TextField, '1'), 'Vo');
    await tester.pump();
    expect(page.circuit.nodeNames[_terminal('R1', 1)], 'Vo');
  });

  testWidgets('a small circuit is still edited in the right place', (
    tester,
  ) async {
    final state = await _openCircuitMode(tester);
    final page = state.coreInfo.pages.first;
    await _place(tester, state, .resistor, (x: 20, y: 12));
    await tester.tap(find.byTooltip('Circuit size'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tiny, for big schematics'));
    await tester.pumpAndSettle();
    expect(page.circuit.scale, 0.5);

    final before = page.circuit.components.single.position;
    final start = page.renderBox!.localToGlobal(
      CircuitGeometry.toPage(before) * 0.5,
    );
    // It was at the same place on the page before
    expect((start - _onScreen(state, (x: 20, y: 12))).distance, lessThan(40));
    final gesture = await tester.startGesture(start);
    for (var i = 1; i <= 10; ++i) {
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump(const Duration(seconds: 1));
    expect(page.circuit.components.single.position, (
      x: before.x + 10,
      y: before.y,
    ));
  });

  testWidgets('dragging an empty place scrolls the note', (tester) async {
    final state = await _openCircuitMode(tester);
    await _place(tester, state, .resistor, (x: 14, y: 12));
    final before = _onScreen(state, (x: 14, y: 12));

    await tester.timedDragFrom(
      _onScreen(state, (x: 34, y: 24)),
      const Offset(0, -200),
      const Duration(milliseconds: 300),
    );
    await tester.pump();
    expect(_onScreen(state, (x: 14, y: 12)).dy, lessThan(before.dy - 50));
    expect(state.coreInfo.pages.first.circuit.components.single.position, (
      x: 14,
      y: 12,
    ));
    // Wait for the zoom controls to hide
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('the pen bar can be moved', (tester) async {
    addTearDown(
      () => stows.editorToolbarAlignment.value =
          stows.editorToolbarAlignment.defaultValue,
    );
    await _openCircuitMode(tester);
    for (final (label, side) in const [
      ('Left', AxisDirection.left),
      ('Top', AxisDirection.up),
      ('Right', AxisDirection.right),
      ('Bottom', AxisDirection.down),
    ]) {
      await tester.tap(find.byTooltip('Move this bar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(stows.editorToolbarAlignment.value, side);
      // The parts stay at the bottom
      expect(tester.getCenter(find.byTooltip('Resistor')).dy, greaterThan(600));
    }
  });

  test('a circuit is saved with its page', () async {
    final circuit = CircuitDocument()
        .add(.dcSource, (x: 5, y: 10))
        .add(.resistor, (x: 15, y: 5))
        .connect(_terminal('V1', 0), _terminal('R1', 0));
    final page = EditorPage(circuit: circuit);
    expect(page.isEmpty, isFalse);

    final info = EditorCoreInfo(filePath: '/circuit-save-test')
      ..pages.add(page);
    final (bson, _) = info.saveToBinary(currentPageIndex: null);
    final path =
        '${FileManager.documentsDirectory}/circuit-save-test${Editor.extension}';
    File(path)
      ..createSync(recursive: true)
      ..writeAsBytesSync(bson);
    final loaded = await EditorCoreInfo.loadFromFilePath('/circuit-save-test');
    expect(loaded.pages.first.circuit.toJson(), circuit.toJson());
  });

  test('exporting a whiteboard keeps its circuit in place', () {
    final board = EditorPage.boardFrom([]);
    board.circuit = CircuitDocument().add(.resistor, (x: 1000, y: 960));
    final cropped = board.croppedToContent();
    expect(cropped.isBoard, isFalse);
    final bounds = CircuitGeometry.boundsOfCircuit(cropped.circuit)!;
    expect((Offset.zero & cropped.size).contains(bounds.topLeft), isTrue);
    expect((Offset.zero & cropped.size).contains(bounds.bottomRight), isTrue);
  });

  testWidgets('an old circuit is moved onto a page', (tester) async {
    const notePath = '/old-circuit-test${Editor.extension}';
    final state = await tester.runAsync(() async {
      await CircuitStore.save(
        notePath,
        CircuitDocument().add(.resistor, (x: -3, y: 2)),
      );
      await tester.pumpWidget(
        MaterialApp(home: Editor(path: '/old-circuit-test')),
      );
      final state = tester.state<EditorState>(find.byType(Editor));
      for (var i = 0; i < 50; ++i) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        if (state.coreInfo.pages.any((page) => !page.circuit.isEmpty)) break;
      }
      return state;
    });
    addTearDown(state!.cancelAutosaveAndMarkSaved);
    final page = state.coreInfo.pages.firstWhere(
      (page) => !page.circuit.isEmpty,
    );
    final position = page.circuit.components.single.position;
    expect(position.x, greaterThan(0));
    expect(position.y, greaterThan(0));
  });
}
