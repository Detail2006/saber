import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/circuit_mode/circuit_overlay.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/toolbar/toolbar_dock.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  group('Theme', () {
    setUpAll(() {
      FlavorConfig.setup();
    });

    for (final platform in TargetPlatform.values)
      for (final hyperlegible in const [false, true])
        for (final hasAccent in const [false, true])
          _testTheme(
            platform: platform,
            hyperlegible: hyperlegible,
            hasAccent: hasAccent,
          );

    for (final platform in TargetPlatform.values)
      for (final brightness in Brightness.values)
        test('${platform.name}_${brightness.name} high contrast', () {
          final theme = SaberTheme.createThemeFromSeed(
            SaberTheme.defaultAccent,
            brightness,
            platform,
          );
          final highContrast = SaberTheme.withHighContrast(theme);
          final background = brightness == .light ? Colors.white : Colors.black;
          expect(highContrast.scaffoldBackgroundColor, background);
          expect(highContrast.colorScheme.surface, background);
          expect(
            highContrast.cardTheme.shape,
            isNot(equals(theme.cardTheme.shape)),
            reason: 'Borders should be stronger',
          );
        });
  });

  group('Editor docks', () {
    setUpAll(() {
      FlavorConfig.setup();
      FileManager.documentsDirectory =
          '$tmpDir/theme_test/${FileManager.appRootDirectoryPrefix}';
    });

    for (final alignment in AxisDirection.values)
      for (final size in const [
        Size(753, 1205), // tablet portrait
        Size(1205, 753), // tablet landscape
        Size(700, 360), // phone landscape
        Size(400, 800), // phone portrait
      ])
        for (final platform in const [
          TargetPlatform.android,
          TargetPlatform.linux,
        ])
          testWidgets('${alignment.name} at $size on ${platform.name}', (
            tester,
          ) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            stows.editorToolbarAlignment.value = alignment;
            stows.lastTool.value = .fountainPen;
            addTearDown(() {
              stows.editorToolbarAlignment.value =
                  stows.editorToolbarAlignment.defaultValue;
              stows.lastTool.value = stows.lastTool.defaultValue;
            });

            await tester.pumpWidget(
              MaterialApp(
                theme: SaberTheme.createThemeFromSeed(
                  SaberTheme.defaultAccent,
                  .dark,
                  platform,
                ),
                home: Editor(path: '/dock-test'),
              ),
            );
            final state = tester.state<EditorState>(find.byType(Editor));
            addTearDown(state.cancelAutosaveAndMarkSaved);
            await tester.pump();

            CircuitOverlay overlay() =>
                tester.widget(find.byType(CircuitOverlay));
            expect(overlay().isActive, isFalse);

            // Any overflow in the docks fails the test
            final penButton = find.byTooltip(Pen.currentPen.name);
            expect(tester.getSize(penButton).shortestSide, 44);
            await tester.tap(penButton);
            await tester.tap(find.byTooltip(t.editor.toolbar.toggleColors));
            await tester.pump();
            await tester.pump(const Duration(seconds: 1));
            expect(find.byTooltip(t.editor.pens.ballpointPen), findsOneWidget);

            final circuitButton = find.byTooltip('Circuit Mode');
            await tester.ensureVisible(circuitButton);
            await tester.pump();
            await tester.tap(circuitButton);
            await tester.pump();
            await tester.pump(const Duration(seconds: 1));
            expect(overlay().isActive, isTrue);
            expect(find.byTooltip(t.editor.pens.ballpointPen), findsNothing);

            // The overlay shouldn't be covered by the main dock
            final overlayRect = tester.getRect(find.byType(CircuitOverlay));
            final dockRect = tester.getRect(
              find.ancestor(
                of: circuitButton,
                matching: find.byType(ToolbarDock),
              ),
            );
            expect(overlayRect.overlaps(dockRect), isFalse);

            await tester.binding.handlePopRoute();
            await tester.pump();
            expect(overlay().isActive, isFalse);
            expect(find.byType(Editor), findsOneWidget);
          });
  });
}

void _testTheme({
  required TargetPlatform platform,
  required bool hyperlegible,
  required bool hasAccent,
}) {
  final repr =
      '${platform.name}_'
      '${hyperlegible ? 'hyperlegible' : 'inter'}_'
      '${hasAccent ? 'with-accent' : 'no-accent'}';
  testWidgets(repr, (tester) async {
    final router = GoRouter(
      routes: [GoRoute(path: '/', builder: (_, _) => const Text('hi'))],
    );

    stows.platform.value = platform;
    stows.hyperlegibleFont.value = hyperlegible;
    stows.accentColor.value = hasAccent ? const Color(0xFF00FF00) : null;
    addTearDown(() {
      stows.platform.value = stows.platform.defaultValue;
      stows.hyperlegibleFont.value = stows.hyperlegibleFont.defaultValue;
      stows.accentColor.value = stows.accentColor.defaultValue;
    });

    await tester.pumpWidget(
      TranslationProvider(
        child: DynamicMaterialApp(title: 'title', router: router),
      ),
    );

    final app = tester.widget<ExplicitlyThemedApp>(
      find.byType(ExplicitlyThemedApp),
    );
    for (final theme in [app.theme, ?app.darkTheme]) {
      expect(theme.platform, platform);

      final isLight = theme.colorScheme.brightness == .light;
      expect(
        theme.scaffoldBackgroundColor,
        isLight ? SaberTheme.lightCanvas : SaberTheme.darkCanvas,
      );
      expect(
        theme.colorScheme.outlineVariant,
        isLight ? SaberTheme.lightBorder : SaberTheme.darkBorder,
      );
      if (!hasAccent && platform != .linux)
        expect(
          theme.colorScheme.primary,
          isLight ? SaberTheme.defaultAccent : SaberTheme.defaultDarkAccent,
        );

      if (hasAccent) {
        final actualAccent = HSVColor.fromColor(theme.colorScheme.primary);
        expect(
          actualAccent.hue,
          inInclusiveRange(90, 150),
          reason: 'Accent should be green',
        );
      }

      final expectedFontFamily = hyperlegible
          ? 'AtkinsonHyperlegibleNext'
          : switch (platform) {
              .iOS => RegExp('CupertinoSystem(Display|Text)'),
              .linux => 'Adwaita Sans',
              .macOS => '.AppleSystemUIFont',
              .windows => 'Segoe UI',
              _ => 'Roboto',
            };
      for (final font in _extractFonts(theme.textTheme)) {
        expect(font, matches(expectedFontFamily));
      }
    }
  });
}

List<String?> _extractFonts(TextTheme textTheme) {
  return [textTheme.displayLarge?.fontFamily, textTheme.bodyLarge?.fontFamily];
}
