import 'package:material_ui/material_ui.dart';

/// The title at the top of a home page, which stays there while scrolling.
class SliverPageTitle extends StatelessWidget {
  const new(this.title, {super.key, this.actions = const []});

  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return SliverAppBar(
      pinned: true,
      toolbarHeight: 72,
      titleSpacing: 24,
      automaticallyImplyLeading: false,
      // No line below it, since the page is a single surface
      shape: const Border(),
      title: Text(
        title,
        style: TextTheme.of(
          context,
        ).headlineMedium?.copyWith(fontWeight: .w700),
      ),
      actions: [...actions, const SizedBox(width: 12)],
    );
  }
}
