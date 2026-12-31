// Temporary: renders the merged UI so it can be looked at. Removed after.
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  setupMockPrinting();
  FlavorConfig.setup();
  setUpAll(() => FileManager.init(shouldWatchRootDirectory: false));

  for (final brightness in Brightness.values) {
    testGoldens('preview ${brightness.name}', (tester) async {
      stows.platform.value = TargetPlatform.android;
      tester.view.physicalSize = const Size(2560, 1600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: SaberTheme.createThemeFromSeed(
              SaberTheme.defaultAccent,
              brightness,
              TargetPlatform.android,
            ),
            home: Editor(path: '/preview-${brightness.name}'),
          ),
        ),
      );
      final state = tester.state<EditorState>(find.byType(Editor));
      addTearDown(state.cancelAutosaveAndMarkSaved);
      await tester.pump();
      await tester.loadAssets();
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('tmp_preview/editor_${brightness.name}.png'),
      );

      final circuit = find.byTooltip('Circuit Mode');
      await tester.ensureVisible(circuit);
      await tester.tap(circuit);
      await tester.pumpAndSettle();

      Future<void> place(String label, Offset at) async {
        await tester.tap(find.byTooltip(label));
        await tester.pump();
        await tester.tapAt(at);
        await tester.pump(const Duration(milliseconds: 400));
      }

      await place('Resistor', const Offset(540, 300));
      await place('Capacitor', const Offset(720, 300));
      await place('Op-amp', const Offset(640, 460));
      await tester.tapAt(const Offset(540, 300));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('tmp_preview/circuit_${brightness.name}.png'),
      );
    });
  }
}
