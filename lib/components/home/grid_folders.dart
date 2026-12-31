import 'dart:math';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/binder_face.dart';
import 'package:saber/components/home/delete_folder_button.dart';
import 'package:saber/components/home/folder_cover_editor.dart';
import 'package:saber/components/home/new_folder_dialog.dart';
import 'package:saber/components/home/rename_folder_button.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/data/extensions/list_extensions.dart';
import 'package:saber/data/file_manager/folder_cover.dart';
import 'package:saber/i18n/strings.g.dart';

/// Shows folders as coloured binders standing on shelves.
class GridFolders extends StatefulWidget {
  const new({
    super.key,
    required this.isAtRoot,
    required this.parentPath,
    required this.onTap,
    required this.createFolder,
    required this.renameFolder,
    required this.isFolderEmpty,
    required this.deleteFolder,
    required this.doesFolderExist,
    required this.folders,
  });

  final bool isAtRoot;

  /// The folder that contains [folders], or an empty string for the root.
  final String parentPath;
  final Function(String) onTap;

  final void Function(String) createFolder;
  final bool Function(String) doesFolderExist;
  final Future<void> Function(String oldName, String newName) renameFolder;
  final Future<bool> Function(String) isFolderEmpty;
  final Future<void> Function(String) deleteFolder;

  final List<String> folders;

  @override
  State<GridFolders> createState() => _GridFoldersState();
}

class _GridFoldersState extends State<GridFolders> {
  late Map<String, FolderCover> _covers = _loadCovers();

  Map<String, FolderCover> _loadCovers() =>
      FolderCoverStore.loadAll(widget.parentPath, widget.folders);

  @override
  void didUpdateWidget(GridFolders oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.parentPath != widget.parentPath ||
        !listEquals(oldWidget.folders, widget.folders)) {
      _covers = _loadCovers();
    }
  }

  Future<void> _decorate(String folderName) async {
    final parentPath = widget.parentPath;
    final cover = await showDialog<FolderCover>(
      context: context,
      // Don't lose the drawing because of a stray touch
      barrierDismissible: false,
      builder: (context) => FolderCoverEditor(
        folderName: folderName,
        cover: _covers[folderName]!,
      ),
    );
    if (cover == null) return;

    final saved = FolderCoverStore.save('$parentPath/$folderName', cover);
    if (!mounted) return;
    if (saved) {
      setState(() => _covers = _loadCovers());
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("The cover couldn't be saved.")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    /// The cards that come before the actual folders
    final extraCards = <_FolderCardType>[
      if (!widget.isAtRoot) .backFolder,
      .newFolder,
    ];
    final itemCount = widget.folders.length + extraCards.length;

    return SliverPadding(
      padding: const .symmetric(horizontal: 12, vertical: 8),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.crossAxisExtent;
          // Fit more in the small "move note" dialog
          final perShelf = width < 300 ? 3 : max(2, width ~/ 150);
          return SliverList.builder(
            itemCount: (itemCount / perShelf).ceil(),
            itemBuilder: (context, shelfIndex) => _Shelf(
              children: [
                for (var i = 0; i < perShelf; ++i)
                  if (shelfIndex * perShelf + i case final index
                      when index < itemCount)
                    _buildCard(index, extraCards)
                  else
                    const SizedBox.shrink(),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildCard(int index, List<_FolderCardType> extraCards) {
    final cardType = extraCards.getOrNull(index) ?? .realFolder;
    final folderName = cardType == .realFolder
        ? widget.folders[index - extraCards.length]
        : null;
    return _GridFolder(
      key: ValueKey((widget.parentPath, cardType, folderName)),
      cardType: cardType,
      folderName: folderName,
      cover: _covers[folderName],
      decorate: _decorate,
      createFolder: widget.createFolder,
      doesFolderExist: widget.doesFolderExist,
      renameFolder: widget.renameFolder,
      isFolderEmpty: widget.isFolderEmpty,
      deleteFolder: widget.deleteFolder,
      onTap: widget.onTap,
    );
  }
}

/// A row of binders on a wooden board.
class _Shelf extends StatelessWidget {
  const new({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const .only(top: 12, bottom: 8),
      child: Column(
        mainAxisSize: .min,
        children: [
          Row(
            crossAxisAlignment: .end,
            children: [
              for (final child in children)
                Expanded(
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 124),
                      child: child,
                    ),
                  ),
                ),
            ],
          ),
          const ShelfBoard(),
        ],
      ),
    );
  }
}

/// The wooden board that binders stand on.
class ShelfBoard extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == .dark;
    return Container(
      height: 12,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: .topCenter,
          end: .bottomCenter,
          colors: isDark
              ? const [Color(0xFF6B4D36), Color(0xFF4A3424)]
              : const [Color(0xFFC49A6C), Color(0xFF9C7248)],
        ),
        borderRadius: const .all(.circular(2)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x40000000),
            blurRadius: 6,
            offset: Offset(0, 4),
          ),
        ],
      ),
    );
  }
}

class _GridFolder extends StatefulWidget {
  const new({
    super.key,
    required this.cardType,
    required this.folderName,
    required this.cover,
    required this.decorate,
    required this.createFolder,
    required this.doesFolderExist,
    required this.renameFolder,
    required this.isFolderEmpty,
    required this.deleteFolder,
    required this.onTap,
  }) : assert(
         (folderName == null) ^ (cardType == .realFolder),
         'Real folders must specify a folder name',
       );

  final _FolderCardType cardType;
  final String? folderName;
  final FolderCover? cover;
  final void Function(String) decorate;
  final void Function(String) createFolder;
  final bool Function(String) doesFolderExist;
  final Future<void> Function(String oldName, String newName) renameFolder;
  final Future<bool> Function(String) isFolderEmpty;
  final Future<void> Function(String) deleteFolder;
  final Function(String) onTap;

  @override
  State<_GridFolder> createState() => _GridFolderState();
}

class _GridFolderState extends State<_GridFolder> {
  final ValueNotifier<bool> expanded = ValueNotifier(false);

  @override
  void dispose() {
    expanded.dispose();
    super.dispose();
  }

  void _toggleExpanded() => expanded.value = !expanded.value;

  @override
  Widget build(BuildContext context) {
    final isRealFolder = widget.cardType == .realFolder;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () {
          if (expanded.value) return;
          switch (widget.cardType) {
            case .newFolder:
              showDialog(
                context: context,
                builder: (context) => NewFolderDialog(
                  createFolder: widget.createFolder,
                  doesFolderExist: widget.doesFolderExist,
                ),
              );
            case .backFolder:
              widget.onTap('..');
            case .realFolder:
              widget.onTap(widget.folderName!);
          }
        },
        onLongPress: isRealFolder ? _toggleExpanded : null,
        onSecondaryTap: isRealFolder ? _toggleExpanded : null,
        child: isRealFolder
            ? Stack(
                children: [
                  BinderFace(name: widget.folderName!, cover: widget.cover!),
                  Positioned.fill(child: _buildActions(context)),
                ],
              )
            : _buildExtraCard(context),
      ),
    );
  }

  Widget _buildExtraCard(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isBack = widget.cardType == .backFolder;
    final label = isBack ? t.home.backFolder : t.home.newFolder.newFolder;
    return Tooltip(
      message: label,
      child: AspectRatio(
        aspectRatio: BinderFace.aspectRatio,
        child: Container(
          margin: const .only(top: 24),
          padding: const .all(8),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
            border: .all(color: colorScheme.outlineVariant),
            borderRadius: const .vertical(top: .circular(8)),
          ),
          child: Column(
            mainAxisAlignment: .center,
            children: [
              if (isBack)
                const Icon(Icons.arrow_back, size: 36)
              else
                const AdaptiveIcon(
                  icon: Icons.create_new_folder,
                  cupertinoIcon: CupertinoIcons.folder_fill_badge_plus,
                  size: 36,
                ),
              const SizedBox(height: 8),
              Flexible(
                child: Text(
                  label,
                  textAlign: .center,
                  maxLines: 2,
                  overflow: .ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The buttons that show up when holding down on a folder.
  Widget _buildActions(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return ValueListenableBuilder(
      valueListenable: expanded,
      builder: (context, expanded, child) => AnimatedOpacity(
        opacity: expanded ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: IgnorePointer(ignoring: !expanded, child: child),
      ),
      child: GestureDetector(
        onTap: _toggleExpanded,
        child: ColoredBox(
          color: colorScheme.surface.withValues(alpha: 0.85),
          child: FittedBox(
            fit: .scaleDown,
            child: Column(
              mainAxisSize: .min,
              children: [
                IconButton(
                  padding: .zero,
                  tooltip: 'Decorate',
                  icon: const Icon(Icons.brush),
                  onPressed: () {
                    expanded.value = false;
                    widget.decorate(widget.folderName!);
                  },
                ),
                RenameFolderButton(
                  folderName: widget.folderName!,
                  doesFolderExist: widget.doesFolderExist,
                  renameFolder: (String folderName) async {
                    await widget.renameFolder(widget.folderName!, folderName);
                    if (mounted) expanded.value = false;
                  },
                ),
                DeleteFolderButton(
                  folderName: widget.folderName!,
                  deleteFolder: (String folderName) async {
                    await widget.deleteFolder(folderName);
                    if (mounted) expanded.value = false;
                  },
                  isFolderEmpty: widget.isFolderEmpty,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _FolderCardType { backFolder, newFolder, realFolder }
