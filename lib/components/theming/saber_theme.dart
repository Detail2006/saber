import 'package:cupertino_ui/cupertino_ui.dart'
    show NoDefaultCupertinoThemeData;
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/constants.dart';
import 'package:saber/data/prefs.dart';
import 'package:sbn/font_fallbacks.dart';
import 'package:yaru/yaru.dart';

abstract class SaberTheme {
  /// The accent color that's used if the user hasn't chosen one.
  static const defaultAccent = Color(0xFF2F7A5F);

  /// The background of the app and the workspace around the pages.
  static const darkCanvas = Color(0xFF111513);
  static const lightCanvas = Color(0xFFF5F7F3);

  /// The sidebar of the home screen.
  static const chalkboard = Color(0xFF20372E);
  static const darkChalkboard = Color(0xFF17231D);

  /// The thin borders used instead of shadows.
  static const darkBorder = Color(0xFF2B332F);
  static const lightBorder = Color(0xFFD9DFD6);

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
        surfaceDim: const Color(0xFFE1E7DE),
        surfaceBright: Colors.white,
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: const Color(0xFFFDFEFC),
        surfaceContainer: const Color(0xFFEEF2EB),
        surfaceContainerHigh: const Color(0xFFE8EDE5),
        surfaceContainerHighest: const Color(0xFFE1E7DE),
        surfaceTint: Colors.transparent,
        onSurface: const Color(0xFF18201C),
        onSurfaceVariant: const Color(0xFF525D56),
        outline: const Color(0xFF7F8A82),
        outlineVariant: lightBorder,
      );
    } else {
      return colorScheme.copyWith(
        surface: darkCanvas,
        surfaceDim: darkCanvas,
        surfaceBright: const Color(0xFF2B332F),
        surfaceContainerLowest: const Color(0xFF0C0F0E),
        surfaceContainerLow: const Color(0xFF161B18),
        surfaceContainer: const Color(0xFF19201C),
        surfaceContainerHigh: const Color(0xFF1F2622),
        surfaceContainerHighest: const Color(0xFF272F2A),
        surfaceTint: Colors.transparent,
        onSurface: const Color(0xFFE5EAE6),
        onSurfaceVariant: const Color(0xFFA2ADA6),
        outline: const Color(0xFF6A766F),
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
