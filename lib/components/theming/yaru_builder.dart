import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/prefs.dart';
import 'package:yaru/yaru.dart';

class YaruBuilder extends HookWidget {
  const new({
    super.key,
    required this.primary,
    this.platform = .linux,
    required this.builder,
  });

  final Color primary;
  final TargetPlatform platform;
  final Widget Function(BuildContext context, ThemeData theme) builder;

  @override
  Widget build(BuildContext context) {
    final themeMode = useValueListenable(stows.appTheme);
    useListenable(stows.hyperlegibleFont);
    final highContrast = MediaQuery.highContrastOf(context);
    final platformBrightness = MediaQuery.platformBrightnessOf(context);
    final Brightness brightness = switch (themeMode) {
      .system => platformBrightness,
      .light => .light,
      .dark => .dark,
    };

    return YaruTheme(
      builder: (context, _, _) => builder(
        context,
        SaberTheme.getThemeFromYaru(
          primary,
          brightness,
          platform,
          highContrast,
        ),
      ),
    );
  }
}
