import 'package:cupertino_ui/cupertino_ui.dart'
    show NoDefaultCupertinoThemeData;
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/prefs.dart';
import 'package:sbn/font_fallbacks.dart';
import 'package:yaru/yaru.dart';

abstract class SaberTheme {
  /// The accent color that's used if the user hasn't chosen one.
  static const defaultAccent = Color(0xFFC0322F);

  /// The same in dark mode, where the usual one would be hard to read.
  static const defaultDarkAccent = Color(0xFFEC6A62);

  /// The background of the app and the workspace around the pages.
  static const darkCanvas = Color(0xFF151213);
  static const lightCanvas = Color(0xFFF8F6F5);

  /// The sidebar of the home screen.
  static const sidebar = Color(0xFF6B1423);
  static const darkSidebar = Color(0xFF2B1317);

  /// The thin borders used instead of shadows.
  static const darkBorder = Color(0xFF362D2F);
  static const lightBorder = Color(0xFFE3DDDA);

  static ThemeData createTheme(
    ColorScheme colorScheme,
    TargetPlatform platform,
  ) {
    colorScheme = _adjustColorScheme(colorScheme, colorScheme.primary);

    return _applyStudioLook(
      ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        textTheme: _Components.textTheme(platform, colorScheme),
        platform: platform,
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ButtonStyle(
            elevation: const WidgetStatePropertyAll(0),
            side: WidgetStatePropertyAll(
              BorderSide(color: colorScheme.outlineVariant),
            ),
          ),
        ),
      ),
      colorScheme,
    );
  }

  static ThemeData createThemeFromSeed(
    Color seedColor,
    Brightness brightness,
    TargetPlatform platform,
  ) {
    if (platform == .linux) {
      return getThemeFromYaru(seedColor, brightness, platform, false);
    }

    final colorScheme = ColorScheme.fromSeed(
      brightness: brightness,
      seedColor: seedColor,
      dynamicSchemeVariant: platform.isCupertino ? .neutral : .tonalSpot,
    );
    return createTheme(_withSharpAccent(colorScheme, seedColor), platform);
  }

  /// Returns a version of [theme] with a pure black or white background
  /// and stronger borders.
  static ThemeData withHighContrast(ThemeData theme) {
    final brightness = theme.colorScheme.brightness;
    var colorScheme = ColorScheme.fromSeed(
      brightness: brightness,
      seedColor: theme.colorScheme.primary,
      surface: brightness == .light ? Colors.white : Colors.black,
      contrastLevel: 1,
    );
    colorScheme = colorScheme.copyWith(
      outlineVariant: colorScheme.outline,
      surfaceTint: Colors.transparent,
    );
    return _applyStudioLook(
      theme.copyWith(
        textTheme: theme.textTheme.apply(
          bodyColor: colorScheme.onSurface,
          displayColor: colorScheme.onSurface,
        ),
      ),
      colorScheme,
      borderWidth: kSaberBorderWidthAccessible,
    );
  }

  /// Uses [accent] exactly as it is, unless it would be hard to see.
  static ColorScheme _withSharpAccent(ColorScheme colorScheme, Color accent) {
    final canvas = colorScheme.brightness == .light ? lightCanvas : darkCanvas;
    if (_contrastBetween(accent, canvas) < 3) return colorScheme;
    return colorScheme.copyWith(
      primary: accent,
      onPrimary: _contrastBetween(accent, Colors.white) >= 3
          ? Colors.white
          : Colors.black,
    );
  }

  static double _contrastBetween(Color a, Color b) {
    final luminanceA = a.computeLuminance() + 0.05;
    final luminanceB = b.computeLuminance() + 0.05;
    return luminanceA > luminanceB
        ? luminanceA / luminanceB
        : luminanceB / luminanceA;
  }

  /// Replaces the neutral colors in the [ColorScheme]
  /// and sharpens its [accent].
  static ColorScheme _adjustColorScheme(ColorScheme colorScheme, Color accent) {
    colorScheme = _withSharpAccent(colorScheme, accent);
    if (colorScheme.brightness == .light) {
      return colorScheme.copyWith(
        surface: lightCanvas,
        surfaceDim: const Color(0xFFEAE4E1),
        surfaceBright: Colors.white,
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: const Color(0xFFFEFDFC),
        surfaceContainer: const Color(0xFFF3EFED),
        surfaceContainerHigh: const Color(0xFFEEE9E6),
        surfaceContainerHighest: const Color(0xFFEAE4E1),
        surfaceTint: Colors.transparent,
        onSurface: const Color(0xFF211A1B),
        onSurfaceVariant: const Color(0xFF625557),
        outline: const Color(0xFF8F8183),
        outlineVariant: lightBorder,
      );
    } else {
      return colorScheme.copyWith(
        surface: darkCanvas,
        surfaceDim: darkCanvas,
        surfaceBright: const Color(0xFF362D2F),
        surfaceContainerLowest: const Color(0xFF0F0C0D),
        surfaceContainerLow: const Color(0xFF1B1718),
        surfaceContainer: const Color(0xFF1F1A1B),
        surfaceContainerHigh: const Color(0xFF252021),
        surfaceContainerHighest: const Color(0xFF2E2829),
        surfaceTint: Colors.transparent,
        onSurface: const Color(0xFFECE6E6),
        onSurfaceVariant: const Color(0xFFB1A6A7),
        outline: const Color(0xFF7B6F70),
        outlineVariant: darkBorder,
      );
    }
  }

  /// Applies [colorScheme] to [base], using thin borders instead of shadows.
  static ThemeData _applyStudioLook(
    ThemeData base,
    ColorScheme colorScheme, {
    double borderWidth = kSaberBorderWidthInaccessible,
  }) {
    final side = BorderSide(
      color: colorScheme.outlineVariant,
      width: borderWidth,
    );
    final menuStyle = MenuStyle(
      backgroundColor: WidgetStatePropertyAll(colorScheme.surfaceContainerLow),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      elevation: const WidgetStatePropertyAll(0),
      side: WidgetStatePropertyAll(side),
      shape: const WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.all(.circular(kSaberCardRadius)),
        ),
      ),
    );
    return base.copyWith(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      canvasColor: colorScheme.surface,
      cardColor: colorScheme.surface,
      dividerColor: colorScheme.outlineVariant,
      cupertinoOverrideTheme: _Components.cupertinoOverrideTheme,
      progressIndicatorTheme: _Components.progressIndicatorTheme,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: Border(bottom: side),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: colorScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const .all(.circular(kSaberCardRadius)),
          side: side,
        ),
      ),
      dialogTheme: base.dialogTheme.copyWith(
        elevation: 0,
        backgroundColor: colorScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const .all(.circular(16)),
          side: side,
        ),
      ),
      bottomSheetTheme: base.bottomSheetTheme.copyWith(
        elevation: 0,
        modalElevation: 0,
        backgroundColor: colorScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: .circular(16)),
          side: side,
        ),
      ),
      popupMenuTheme: base.popupMenuTheme.copyWith(
        elevation: 0,
        color: colorScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const .all(.circular(kSaberCardRadius)),
          side: side,
        ),
      ),
      menuTheme: MenuThemeData(style: menuStyle),
      dropdownMenuTheme: base.dropdownMenuTheme.copyWith(menuStyle: menuStyle),
      floatingActionButtonTheme: base.floatingActionButtonTheme.copyWith(
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        disabledElevation: 0,
        highlightElevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: const .all(.circular(16)),
          side: side,
        ),
      ),
      snackBarTheme: base.snackBarTheme.copyWith(elevation: 0),
    );
  }

  static ThemeData getThemeFromYaru(
    Color primaryColor,
    Brightness brightness,
    TargetPlatform platform,
    bool highContrast,
  ) {
    var base = brightness == .light
        ? createYaruLightTheme(
            primaryColor: primaryColor,
            fontFamily: stows.hyperlegibleFont.value
                ? 'AtkinsonHyperlegibleNext'
                : 'Adwaita Sans',
            fontFamilyFallback: saberSansSerifFontFallbacks,
          )
        : createYaruDarkTheme(
            primaryColor: primaryColor,
            fontFamily: stows.hyperlegibleFont.value
                ? 'AtkinsonHyperlegibleNext'
                : 'Adwaita Sans',
            fontFamilyFallback: saberSansSerifFontFallbacks,
          );
    base = base.copyWith(visualDensity: .defaultDensityForPlatform(platform));
    final theme = _fixYaruTheme(base, platform, primaryColor);
    return highContrast ? withHighContrast(theme) : theme;
  }

  static ThemeData _fixYaruTheme(
    ThemeData base,
    TargetPlatform platform,
    Color accent,
  ) {
    final colorScheme = _adjustColorScheme(base.colorScheme, accent);
    final textTheme = _Components.textTheme(platform, colorScheme);
    final fontFamily = textTheme.bodyMedium!.fontFamily;
    final fontFamilyFallback = textTheme.bodyMedium!.fontFamilyFallback;
    return _applyStudioLook(
      base.copyWith(
        platform: platform,
        textTheme: textTheme,
        listTileTheme: base.listTileTheme.copyWith(
          // Yaru forces list tiles to use Ubuntu font, fix that
          titleTextStyle: base.listTileTheme.titleTextStyle?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
          ),
          subtitleTextStyle: base.listTileTheme.subtitleTextStyle?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
          ),
          leadingAndTrailingTextStyle: base
              .listTileTheme
              .leadingAndTrailingTextStyle
              ?.copyWith(
                fontFamily: fontFamily,
                fontFamilyFallback: fontFamilyFallback,
              ),
        ),
      ),
      colorScheme,
    );
  }
}

abstract class _Components {
  static TextTheme textTheme(TargetPlatform platform, ColorScheme colorScheme) {
    final typography = Typography.material2021(
      platform: platform,
      colorScheme: colorScheme,
    );
    final textTheme = colorScheme.brightness == .dark
        ? typography.white
        : typography.black;

    if (stows.hyperlegibleFont.value) {
      return textTheme.withFont(
        fontFamily: 'AtkinsonHyperlegibleNext',
        fontFamilyFallback: saberSansSerifFontFallbacks,
      );
    } else if (platform == .linux) {
      // Flutter picks Roboto but Adwaita Sans is a better default
      return textTheme.withFont(fontFamily: 'Adwaita Sans');
    } else {
      return textTheme;
    }
  }

  static const progressIndicatorTheme = ProgressIndicatorThemeData(
    // ignore: deprecated_member_use
    year2023: false,
    stopIndicatorColor: Colors.transparent,
  );

  static const cupertinoOverrideTheme = NoDefaultCupertinoThemeData(
    applyThemeToAll: true,
  );
}

extension SaberThemePlatform on TargetPlatform {
  bool get isCupertino => switch (this) {
    .iOS => true,
    .macOS => true,
    _ => false,
  };

  bool get isMaterialNative => switch (this) {
    .android => true,
    .fuchsia => true,
    _ => false,
  };
}
