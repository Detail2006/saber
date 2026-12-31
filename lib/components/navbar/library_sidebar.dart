import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/new_note_button.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/class_folders.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/routes.dart';

/// The chalkboard at the side of the home screen, with the pages and classes.
class LibrarySidebar extends StatefulWidget {
  const new({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.isCompact,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  /// Whether to only show icons.
  final bool isCompact;

  static const width = 248.0, compactWidth = 80.0;

  static const _ink = Color(0xFFF1F4EC);
  static const _button = Color(0xFFF3E9C6), _onButton = Color(0xFF23301F);

  @override
  State<LibrarySidebar> createState() => _LibrarySidebarState();
}

class _LibrarySidebarState extends State<LibrarySidebar> {
  var _classes = ClassFolders.empty;
  StreamSubscription<FileOperation>? _fileSubscription;
  Timer? _reloadTimer;

  @override
  void initState() {
    super.initState();
    _load();
    _fileSubscription = FileManager.fileWriteStream.stream.listen((_) {
      // Notes are saved often, and this doesn't need to be instant
      _reloadTimer?.cancel();
      _reloadTimer = Timer(const Duration(seconds: 2), _load);
    });
  }

  @override
  void didUpdateWidget(LibrarySidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Folders could have been made or changed on the page we came from
    _load();
  }

  @override
  void dispose() {
    _reloadTimer?.cancel();
    _fileSubscription?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final classes = await ClassFolders.load();
    if (mounted) setState(() => _classes = classes);
  }

  /// The folder that's open in the library, if any.
  String? _getOpenFolder(BuildContext context) =>
      GoRouter.maybeOf(context)?.state.uri.queryParameters['path'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCompact = widget.isCompact;
    final openFolder = _getOpenFolder(context);
    final routes = HomeRoutes.routes;
    final textTheme = theme.textTheme.apply(
      bodyColor: LibrarySidebar._ink,
      displayColor: LibrarySidebar._ink,
    );

    return Material(
      color: theme.brightness == .dark
          ? SaberTheme.darkChalkboard
          : SaberTheme.chalkboard,
      child: SafeArea(
        right: false,
        child: SizedBox(
          width: isCompact ? LibrarySidebar.compactWidth : LibrarySidebar.width,
          child: ListView(
            padding: const .fromLTRB(12, 20, 12, 20),
            children: [
              if (!isCompact)
                Padding(
                  padding: const .fromLTRB(12, 0, 12, 20),
                  child: Text(
                    'Lecture Notes',
                    style: textTheme.titleLarge?.copyWith(fontWeight: .w700),
                  ),
                ),
              _NewNoteMenu(isCompact: isCompact, folder: openFolder),
              const SizedBox(height: 16),
              for (final (i, route) in routes.indexed)
                _Tile(
                  isCompact: isCompact,
                  isSelected: i == widget.selectedIndex && openFolder == null,
                  onTap: () => widget.onDestinationSelected(i),
                  icon: route.destination.icon,
                  label: route.destination.label,
                ),
              if (_classes.covers.isNotEmpty) ...[
                const Padding(
                  padding: .fromLTRB(12, 16, 12, 12),
                  child: Divider(height: 1, color: Color(0x33F1F4EC)),
                ),
                for (final MapEntry(key: name, value: cover)
                    in _classes.covers.entries)
                  _Tile(
                    isCompact: isCompact,
                    isSelected: openFolder == '${_classes.parentPath}/$name',
                    onTap: () => context.go(
                      HomeRoutes.browseFilePath('${_classes.parentPath}/$name'),
                    ),
                    icon: _BinderSpine(color: cover.color),
                    label: name,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BinderSpine extends StatelessWidget {
  const new({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 24,
      child: Center(
        child: Container(
          width: 12,
          height: 22,
          decoration: BoxDecoration(
            color: color,
            // Some colors are close to the chalkboard's
            border: .all(color: const Color(0x99F1F4EC)),
            borderRadius: .circular(3),
          ),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const new({
    required this.isCompact,
    required this.isSelected,
    required this.onTap,
    required this.icon,
    required this.label,
  });

  final bool isCompact, isSelected;
  final VoidCallback onTap;
  final Widget icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tile = Padding(
      padding: const .symmetric(vertical: 2),
      child: Material(
        color: isSelected ? const Color(0x26F1F4EC) : Colors.transparent,
        borderRadius: .circular(10),
        clipBehavior: .antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Semantics(
            selected: isSelected,
            button: true,
            child: SizedBox(
              height: 48,
              child: Padding(
                padding: const .symmetric(horizontal: 12),
                child: Row(
                  mainAxisAlignment: isCompact ? .center : .start,
                  spacing: 14,
                  children: [
                    IconTheme.merge(
                      data: const IconThemeData(
                        color: LibrarySidebar._ink,
                        size: 24,
                      ),
                      child: icon,
                    ),
                    if (!isCompact)
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: TextTheme.of(context).bodyLarge?.copyWith(
                            color: LibrarySidebar._ink,
                            fontWeight: isSelected ? .w700 : .w400,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return isCompact ? Tooltip(message: label, child: tile) : tile;
  }
}

class _NewNoteMenu extends StatelessWidget {
  const new({required this.isCompact, required this.folder});

  final bool isCompact;

  /// Where to put the note, or null for the main folder.
  final String? folder;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<VoidCallback>(
      tooltip: 'New note',
      position: .under,
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: () => NewNoteButton.createNote(context, folder),
          child: const Text('Blank note'),
        ),
        PopupMenuItem(
          value: () => NewNoteButton.importNote(context, folder),
          child: const Text('Import a PDF or note'),
        ),
      ],
      child: Container(
        height: 48,
        padding: const .symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: LibrarySidebar._button,
          borderRadius: .circular(10),
        ),
        child: Row(
          mainAxisAlignment: isCompact ? .center : .start,
          spacing: 14,
          children: [
            const Icon(Icons.edit, color: LibrarySidebar._onButton, size: 24),
            if (!isCompact)
              Expanded(
                child: Text(
                  'New note',
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: TextTheme.of(context).bodyLarge?.copyWith(
                    color: LibrarySidebar._onButton,
                    fontWeight: .w700,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
