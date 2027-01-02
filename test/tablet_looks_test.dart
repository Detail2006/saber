import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/file_manager/folder_cover.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/sentry/sentry_init.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/pages/home/home.dart';

import 'utils/opamp_741.dart';
import 'utils/test_mock_channel_handlers.dart';

const _binder = '/Spring 2027';
const _notes = {
  'Metric Spaces Week 1': 'MATH 311/Metric spaces',
  'Golden ratio': 'MATH 311/Golden ratio',
  'You can type notes too!': 'ECEN 314/Lecture 5',
  'Import PDFs': 'ECEN 350/Homework 2',
  'Annotate images and diagrams': 'ECEN 325/Lab photos',
};

CircuitTerminal _terminal(String component, int index) =>
    (component: component, index: index);

/// How the app looks on a tablet, with a semester of notes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  disableSentryForTesting();
  FlavorConfig.setup();
  stows.sentryConsent.value = .granted;

  setUpAll(() async {
    await FileManager.init(shouldWatchRootDirectory: false);
    stows.binderName.value = _binder.substring(1);
    for (final MapEntry(key: from, value: to) in _notes.entries) {
      for (final file in Directory('test/demo_notes').listSync()) {
        final name = file.uri.pathSegments.last;
        if (file is! File || !name.startsWith('$from.')) continue;
        final suffix = name.substring(from.length);
        final copy = FileManager.getFile('$_binder/$to$suffix');
        await copy.create(recursive: true);
        await copy.writeAsBytes(await file.readAsBytes());
      }
    }
    stows.recentFiles.value = [
      for (final path in _notes.values) '$_binder/$path.sbn2',
    ];
    FolderCoverStore.save(
      '$_binder/ECEN 314',
      FolderCover(
        color: FolderCover.colors[1],
        strokes: [
          CoverStroke(
            color: Colors.white,
            width: 0.025,
            points: [
              for (var i = 0; i <= 40; ++i)
                Offset(0.22 + i * 0.017, 0.85 + (i % 10 - 5).abs() * 0.05),
            ],
          ),
        ],
      ),
    );
  });

  for (final (name, size, brightness, child) in [
    (
      'home',
      const Size(1280, 800),
      Brightness.light,
      const HomePage(subpage: HomePage.recentSubpage, path: null),
    ),
    (
      'home_dark',
      const Size(1280, 800),
      Brightness.dark,
      const HomePage(subpage: HomePage.recentSubpage, path: null),
    ),
    (
      'home_portrait',
      const Size(800, 1280),
      Brightness.light,
      const HomePage(subpage: HomePage.recentSubpage, path: null),
    ),
    (
      'notebooks',
      const Size(1280, 800),
      Brightness.light,
      const HomePage(subpage: HomePage.browseSubpage, path: _binder),
    ),
  ])
    testGoldens(name, (tester) async {
      await _show(tester, child, size, brightness);
      for (var i = 0; i < 5; ++i) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
      }
      await _expectLooks(tester, name);
    });

  for (final (name, side) in const [
    ('circuit', AxisDirection.down),
    ('circuit_left', AxisDirection.left),
  ])
    testGoldens(name, (tester) async {
      stows.editorToolbarAlignment.value = side;
      addTearDown(
        () => stows.editorToolbarAlignment.value =
            stows.editorToolbarAlignment.defaultValue,
      );
      await _show(
        tester,
        Editor(path: '$_binder/ECEN 314/Lecture 5'),
        const Size(1280, 800),
        .light,
      );
      final state = tester.state<EditorState>(find.byType(Editor));
      addTearDown(state.cancelAutosaveAndMarkSaved);
      for (var i = 0; i < 50 && state.coreInfo.isEmpty; ++i) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
      }

      state.coreInfo.pages.first.circuit = CircuitDocument()
          .add(.dcSource, (x: 26, y: 14))
          .add(.resistor, (x: 32, y: 9))
          .add(.capacitor, (x: 40, y: 14))
          .add(.ground, (x: 33, y: 20))
          .connect(_terminal('V1', 0), _terminal('R1', 0))
          .connect(_terminal('R1', 1), _terminal('C1', 0))
          .connect(_terminal('C1', 1), _terminal('GND1', 0))
          .connect(_terminal('V1', 1), _terminal('GND1', 0));
      await tester.tap(find.byTooltip('Circuit Mode'));
      await tester.pump();
      await tester.tapAt(
        state.coreInfo.pages.first.renderBox!.localToGlobal(
          const Offset(640, 180),
        ),
      );
      await _expectLooks(tester, name);
    });

  for (final (name, brightness) in const [
    ('circuit_741', Brightness.light),
    ('circuit_741_dark', Brightness.dark),
  ])
    testGoldens(name, (tester) async {
      await _show(
        tester,
        Editor(path: '/A 741 op-amp'),
        const Size(1280, 800),
        brightness,
      );
      final state = tester.state<EditorState>(find.byType(Editor));
      addTearDown(state.cancelAutosaveAndMarkSaved);
      await tester.pump(const Duration(seconds: 1));
      final page = state.coreInfo.pages.first;
      page.circuit = build741();
      await tester.tap(find.byTooltip('Circuit Mode'));
      await tester.pump(const Duration(seconds: 1));
      await _expectLooks(tester, name);
    });

  for (final (name, isOutline) in const [
    ('circuit_solved', false),
    // What an AI sees
    ('circuit_outline', true),
  ])
    testGoldens(name, (tester) async {
      await _show(
        tester,
        Editor(path: '/A solved circuit'),
        const Size(1280, 800),
        .light,
      );
      final state = tester.state<EditorState>(find.byType(Editor));
      addTearDown(state.cancelAutosaveAndMarkSaved);
      await tester.pump(const Duration(seconds: 1));
      var circuit = CircuitDocument()
          .addBetween(.dcSource, (x: 6, y: 6), (x: 6, y: 14))
          .addWire([(x: 6, y: 6), (x: 6, y: 4), (x: 10, y: 4)])
          .addBetween(.resistor, (x: 10, y: 4), (x: 14, y: 4))
          .addWire([(x: 14, y: 4), (x: 24, y: 4)])
          .addBetween(.resistor, (x: 18, y: 6), (x: 18, y: 12))
          .addWire([(x: 18, y: 4), (x: 18, y: 6)])
          .addWire([(x: 18, y: 12), (x: 18, y: 16)])
          .addWire([(x: 6, y: 14), (x: 6, y: 16), (x: 18, y: 16)])
          .add(.ground, (x: 12, y: 17))
          .addBetween(.resistor, (x: 24, y: 4), (x: 28, y: 4))
          .add(.opAmp, (x: 36, y: 5))
          .addWire([(x: 28, y: 4), (x: 33, y: 4)])
          .addWire([(x: 33, y: 6), (x: 33, y: 8)])
          .add(.ground, (x: 33, y: 9))
          .addWire([(x: 31, y: 4), (x: 31, y: 0), (x: 34, y: 0)])
          .addBetween(.resistor, (x: 34, y: 0), (x: 38, y: 0))
          .addWire([(x: 38, y: 0), (x: 41, y: 0), (x: 41, y: 5)])
          .addWire([(x: 39, y: 5), (x: 44, y: 5)])
          .shift((x: 1, y: 2))
          .addLabel((x: 20, y: 6));
      circuit = circuit.copyWith(showsVoltages: true, isOutline: isOutline);
      expect(circuit.solved.problem, isNull);
      state.coreInfo.pages.first.circuit = circuit;
      await tester.tap(find.byTooltip('Circuit Mode'));
      await tester.pump(const Duration(seconds: 1));
      await _expectLooks(tester, name);
    });

  testGoldens('circuit_diagonal', (tester) async {
    await _show(
      tester,
      Editor(path: '/A bridge'),
      const Size(1280, 800),
      .light,
    );
    final state = tester.state<EditorState>(find.byType(Editor));
    addTearDown(state.cancelAutosaveAndMarkSaved);
    await tester.pump(const Duration(seconds: 1));
    // A bridge rectifier, a bridge with a sensor, and every other part
    const top = (x: 12, y: 3), left = (x: 6, y: 9), right = (x: 18, y: 9);
    const bottom = (x: 12, y: 15);
    var circuit = CircuitDocument()
        .addBetween(.diode, left, top)
        .addBetween(.diode, right, top)
        .addBetween(.diode, bottom, left)
        .addBetween(.diode, bottom, right)
        .addWire([top, (x: 22, y: 3)])
        .addWire([bottom, (x: 22, y: 15)])
        .addBetween(.resistor, (x: 22, y: 3), (x: 22, y: 15))
        .add(.ground, (x: 12, y: 16))
        .addBetween(.resistor, (x: 34, y: 3), (x: 28, y: 9))
        .addBetween(.resistor, (x: 34, y: 3), (x: 40, y: 9))
        .addBetween(.capacitor, (x: 28, y: 9), (x: 34, y: 15))
        .addBetween(.inductor, (x: 40, y: 9), (x: 34, y: 15))
        .addBetween(.dependentVoltage, (x: 28, y: 9), (x: 40, y: 9))
        .addWire([(x: 34, y: 3), (x: 45, y: 8)])
        .addWire([(x: 34, y: 15), (x: 45, y: 8)]);
    for (final (i, type) in const <CircuitComponentType>[
      .dcSource, .acSource, .currentSource, .dependentCurrent, .zener, .led, //
      .nmos, .pmos, .npn, .pnp,
    ].indexed)
      circuit = circuit.add(type, (x: 3 + i * 5, y: 21));
    circuit = circuit
        .add(.port, (x: 4, y: 26))
        .add(.probe, (x: 9, y: 26))
        .add(.opAmp, (x: 16, y: 26))
        .add(.positiveSupply, (x: 24, y: 26))
        .add(.negativeSupply, (x: 30, y: 26));
    circuit = circuit
        .update(circuit.componentById('G1')!.copyWith(note: 'gm·vπ'))
        .update(circuit.componentById('L1')!.copyWith(isMirrored: true))
        .update(circuit.componentById('C1')!.copyWith(isMirrored: true));
    state.coreInfo.pages.first.circuit = circuit;
    await tester.tap(find.byTooltip('Circuit Mode'));
    await tester.pump(const Duration(seconds: 1));
    await _expectLooks(tester, 'circuit_diagonal');
  });
}

Future<void> _show(
  WidgetTester tester,
  Widget child,
  Size size,
  Brightness brightness,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    TranslationProvider(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: SaberTheme.createThemeFromSeed(
          brightness == .light
              ? SaberTheme.defaultAccent
              : SaberTheme.defaultDarkAccent,
          brightness,
          .android,
        ),
        home: child,
      ),
    ),
  );
  await tester.pump();
}

Future<void> _expectLooks(WidgetTester tester, String name) async {
  await tester.loadAssets();
  await tester.pump(const Duration(seconds: 1));
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/tablet_$name.png'),
  );
}
