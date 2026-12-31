import 'dart:io';

import 'package:collapsible/collapsible.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:keybinder/keybinder.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/components/theming/uni_icon.dart';
import 'package:saber/components/toolbar/color_bar.dart';
import 'package:saber/components/toolbar/export_bar.dart';
import 'package:saber/components/toolbar/pen_modal.dart';
import 'package:saber/components/toolbar/selection_bar.dart';
import 'package:saber/components/toolbar/size_picker.dart';
import 'package:saber/components/toolbar/toolbar_button.dart';
import 'package:saber/components/toolbar/toolbar_dock.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/extensions/axis_extensions.dart';
import 'package:saber/data/extensions/color_extensions.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/laser_pointer.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pencil.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';

class Toolbar extends StatefulWidget {
  const new({
    super.key,
    required this.readOnly,
    required this.setTool,
    required this.currentTool,
    required this.setColor,
    required this.quillFocus,
    required this.textEditing,
    required this.toggleTextEditing,
    required this.undo,
    required this.isUndoPossible,
    required this.redo,
    required this.isRedoPossible,
    required this.toggleFingerDrawing,
    required this.pickPhoto,
    required this.paste,
    required this.duplicateSelection,
    required this.deleteSelection,
    required this.exportAsSba,
    required this.exportAsPdf,
    required this.exportAsPng,
    this.isCircuitMode = false,
    this.toggleCircuitMode,
    this.moveToolbar,
  });

  final bool readOnly;

  final ValueChanged<Tool> setTool;
  final Tool currentTool;
  final ValueChanged<Color> setColor;

  final ValueNotifier<QuillStruct?> quillFocus;
  final bool textEditing;
  final VoidCallback toggleTextEditing;

  final VoidCallback undo;
  final bool isUndoPossible;
  final VoidCallback redo;
  final bool isRedoPossible;

  final VoidCallback toggleFingerDrawing;

  final VoidCallback pickPhoto;

  final VoidCallback paste;

  final VoidCallback duplicateSelection;
  final VoidCallback deleteSelection;

  final Future Function(BuildContext)? exportAsSba;
  final Future Function(BuildContext)? exportAsPdf;
  final Future Function(BuildContext)? exportAsPng;

  /// Whether touches on the canvas edit circuits.
  /// Choosing a drawing tool is expected to leave Circuit Mode.
  final bool isCircuitMode;

  /// If null, the Circuit Mode button isn't shown.
  final VoidCallback? toggleCircuitMode;

  /// Moves the toolbar to a side of the canvas.
  /// If null, the button for this isn't shown.
  final ValueChanged<AxisDirection>? moveToolbar;

  @override
  State<Toolbar> createState() => _ToolbarState();

  /// The least space needed to show the Circuit Mode button's label
  /// without pushing other buttons off screen.
  static const _minExtentForLabels = 780.0;

  /// The least space needed to keep the undo, redo and Circuit Mode buttons
  /// in place while the other buttons scroll.
  static const _minExtentForPinning = 330.0;
}

class _ToolbarState extends State<Toolbar> {
  ValueNotifier<bool> showExportOptions = ValueNotifier(false);
  ValueNotifier<bool> showColorOptions = ValueNotifier(false);
  ValueNotifier<ToolOptions> toolOptionsType = ValueNotifier(ToolOptions.hide);

  @override
  void initState() {
    _assignKeybindings();

    DynamicMaterialApp.addFullscreenListener(_setState);

    super.initState();
  }

  void _setState() => setState(() {});

  Keybinding? _ctrlF;
  Keybinding? _ctrlE;
  Keybinding? _ctrlC;
  Keybinding? _ctrlShiftS;
  Keybinding? _f11;
  Keybinding? _ctrlV;
  void _assignKeybindings() {
    _ctrlF = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyF),
    ], inclusive: true);
    _ctrlE = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyE),
    ], inclusive: true);
    _ctrlC = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyC),
    ], inclusive: true);
    _ctrlShiftS = Keybinding([
      KeyCode.ctrl,
      KeyCode.shift,
      KeyCode.from(LogicalKeyboardKey.keyS),
    ], inclusive: true);
    _f11 = Keybinding([KeyCode.from(LogicalKeyboardKey.f11)], inclusive: true);
    _ctrlV = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyV),
    ], inclusive: true);

    Keybinder.bind(_ctrlF!, widget.toggleFingerDrawing);
    Keybinder.bind(_ctrlE!, toggleEraser);
    Keybinder.bind(_ctrlC!, toggleColorOptions);
    Keybinder.bind(_ctrlShiftS!, toggleExportBar);
    Keybinder.bind(_f11!, toggleFullscreen);
    Keybinder.bind(_ctrlV!, widget.paste);
  }

  void _removeKeybindings() {
    if (_ctrlF != null) Keybinder.remove(_ctrlF!);
    if (_ctrlE != null) Keybinder.remove(_ctrlE!);
    if (_ctrlC != null) Keybinder.remove(_ctrlC!);
    if (_ctrlShiftS != null) Keybinder.remove(_ctrlShiftS!);
    if (_f11 != null) Keybinder.remove(_f11!);
    if (_ctrlV != null) Keybinder.remove(_ctrlV!);
  }

  void toggleEraser() {
    toolOptionsType.value = .hide;
    widget.setTool(Eraser()); // this toggles eraser
  }

  /// Selects [tool], or toggles its options if it's already selected.
  void _onPenPressed(Tool tool, ToolOptions options) {
    if (widget.currentTool == tool && !widget.isCircuitMode) {
      toolOptionsType.value = toolOptionsType.value == options
          ? .hide
          : options;
    } else {
      toolOptionsType.value = .hide;
      widget.setTool(tool);
    }
  }

  void _toggleCircuitMode() {
    toolOptionsType.value = .hide;
    showColorOptions.value = false;
    showExportOptions.value = false;
    widget.toggleCircuitMode?.call();
  }

  /// Shows a menu next to the button that [context] is for.
  Future<void> _chooseSide(
    BuildContext context,
    ValueChanged<AxisDirection> moveToolbar,
  ) async {
    final button = context.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final current = stows.editorToolbarAlignment.value;
    final side = await showMenu<AxisDirection>(
      context: context,
      position: RelativeRect.fromRect(
        button.localToGlobal(Offset.zero, ancestor: overlay) & button.size,
        Offset.zero & overlay.size,
      ),
      items: [
        for (final (side, icon, label) in const [
          (AxisDirection.up, Icons.arrow_upward, 'Top'),
          (AxisDirection.down, Icons.arrow_downward, 'Bottom'),
          (AxisDirection.left, Icons.arrow_back, 'Left'),
          (AxisDirection.right, Icons.arrow_forward, 'Right'),
        ])
          CheckedPopupMenuItem(
            value: side,
            checked: side == current,
            child: Row(
              spacing: 12,
              children: [Icon(icon, size: 20), Text(label)],
            ),
          ),
      ],
    );
    if (side != null && side != current && mounted) moveToolbar(side);
  }

  void toggleColorOptions() {
    if (widget.isCircuitMode) return;
    showColorOptions.value = !showColorOptions.value;
  }

  void toggleExportBar() {
    showExportOptions.value = !showExportOptions.value;
  }

  void toggleFullscreen() async {
    DynamicMaterialApp.setFullscreen(
      !DynamicMaterialApp.isFullscreen,
      updateSystem: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);

    final brightness = Theme.brightnessOf(context);
    final invert = stows.editorAutoInvert.value && brightness == .dark;

    final isToolbarVertical =
        stows.editorToolbarAlignment.value == .left ||
        stows.editorToolbarAlignment.value == .right;

    /// The axis along which the buttons are laid out
    final Axis axis = isToolbarVertical ? .vertical : .horizontal;
    final isCircuitMode = widget.isCircuitMode;
    final canEdit = !widget.readOnly && !isCircuitMode;

    final currentColor = switch (widget.currentTool) {
      final Pen pen => pen.color,
      final Select select => select.getDominantStrokeColor(),
      _ => null,
    };

    if (widget.currentTool == Select.currentSelect && !isCircuitMode) {
      // Enable selection bar only when selection is done
      toolOptionsType.value = Select.currentSelect.doneSelecting
          ? .select
          : .hide;
    }

    /// The gaps around a bar that's stacked next to the main dock
    final subDockMargin = switch (stows.editorToolbarAlignment.value) {
      .down => const EdgeInsets.fromLTRB(8, 8, 8, 0),
      .up => const EdgeInsets.fromLTRB(8, 0, 8, 8),
      .left => const EdgeInsets.fromLTRB(0, 8, 8, 8),
      .right => const EdgeInsets.fromLTRB(8, 8, 0, 8),
    };

    /// If [scrollAxis] is null, [child] should handle its own scrolling.
    Widget subDock(Widget child, {Axis? scrollAxis}) => Padding(
      padding: subDockMargin,
      child: ToolbarDock(
        axis: scrollAxis ?? axis,
        scrollable: child is! QuillSimpleToolbar || scrollAxis != null,
        child: child,
      ),
    );

    final subBars = <Widget>[
      ValueListenableBuilder(
        valueListenable: showExportOptions,
        builder: (context, showExportOptions, child) {
          return Collapsible(
            axis: isToolbarVertical ? .horizontal : .vertical,
            maintainState: true,
            collapsed: !showExportOptions,
            child: child!,
          );
        },
        child: subDock(
          ExportBar(
            axis: axis,
            toggleExportBar: toggleExportBar,
            exportAsSba: widget.exportAsSba,
            exportAsPdf: widget.exportAsPdf,
            exportAsPng: widget.exportAsPng,
          ),
        ),
      ),
      ValueListenableBuilder(
        valueListenable: toolOptionsType,
        builder: (context, toolOptionsType, _) {
          return Collapsible(
            axis: isToolbarVertical ? .horizontal : .vertical,
            maintainState: true,
            collapsed: toolOptionsType == .hide,
            child: switch (toolOptionsType) {
              .hide => const SizedBox.square(dimension: SizePicker.smallLength),
              .pen => subDock(
                PenModal(
                  getTool: () => Pen.currentPen,
                  setTool: widget.setTool,
                ),
              ),
              .highlighter => subDock(
                PenModal(
                  getTool: () => Highlighter.currentHighlighter,
                  setTool: widget.setTool,
                ),
              ),
              .pencil => subDock(
                PenModal(
                  getTool: () => Pencil.currentPencil,
                  setTool: widget.setTool,
                ),
              ),
              .select => subDock(
                SelectionBar(
                  axis: axis,
                  duplicateSelection: widget.duplicateSelection,
                  deleteSelection: widget.deleteSelection,
                ),
              ),
            },
          );
        },
      ),
      ValueListenableBuilder(
        valueListenable: showColorOptions,
        builder: (context, showColorOptions, child) {
          return Collapsible(
            axis: isToolbarVertical ? .horizontal : .vertical,
            maintainState: true,
            collapsed: !showColorOptions,
            child: child!,
          );
        },
        child: subDock(
          ColorBar(
            axis: axis,
            setColor: widget.setColor,
            currentColor: currentColor,
            invert: invert,
          ),
        ),
      ),
      ValueListenableBuilder(
        valueListenable: widget.quillFocus,
        builder: (context, quill, _) {
          final baseButtonStyle =
              (IconButtonTheme.of(context).style ?? const ButtonStyle())
                  .copyWith(
                    minimumSize: const WidgetStatePropertyAll(
                      Size.square(ToolbarDock.touchTarget),
                    ),
                    maximumSize: const WidgetStatePropertyAll(Size.infinite),
                    visualDensity: VisualDensity.standard,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  );
          // scrollable on Android and iOS
          final multiRowsDisplay = !Platform.isAndroid && !Platform.isIOS;

          final iconTheme = QuillIconTheme(
            iconButtonUnselectedData: IconButtonData(
              style: baseButtonStyle.copyWith(
                backgroundColor: WidgetStateProperty.all(Colors.transparent),
                foregroundColor: WidgetStateProperty.all(colorScheme.onSurface),
              ),
            ),
            iconButtonSelectedData: IconButtonData(
              style: baseButtonStyle.copyWith(
                backgroundColor: WidgetStateProperty.all(colorScheme.primary),
                foregroundColor: WidgetStateProperty.all(colorScheme.onPrimary),
              ),
            ),
          );
          return Collapsible(
            axis: isToolbarVertical ? .horizontal : .vertical,
            maintainState: false,
            collapsed: !widget.textEditing || isCircuitMode || quill == null,
            child: quill != null
                ? subDock(
                    // The wrapped rows are scrolled across the toolbar's axis,
                    // while the single row handles its own scrolling.
                    scrollAxis: multiRowsDisplay ? axis.opposite : null,
                    QuillSimpleToolbar(
                      controller: quill.controller,
                      config: QuillSimpleToolbarConfig(
                        axis: axis,
                        color: Colors.transparent,
                        // Quill multiplies this by 1.4
                        toolbarSize: ToolbarDock.touchTarget / 1.4,
                        buttonOptions: QuillSimpleToolbarButtonOptions(
                          base: QuillToolbarBaseButtonOptions(
                            iconTheme: iconTheme,
                          ),
                        ),
                        multiRowsDisplay: multiRowsDisplay,
                        showUndo: false,
                        showRedo: false,
                        showFontSize: false,
                        showFontFamily: false,
                        showClearFormat: false,
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          );
        },
      ),
    ];

    final mainDock = LayoutBuilder(
      builder: (context, constraints) {
        final showLabels =
            !isToolbarVertical &&
            constraints.maxWidth >= Toolbar._minExtentForLabels;
        final tools = <Widget>[
          ToolbarIconButton(
            tooltip: Pen.currentPen.name,
            selected: !isCircuitMode && widget.currentTool == Pen.currentPen,
            enabled: !widget.readOnly,
            onPressed: () => _onPenPressed(Pen.currentPen, .pen),
            child: UniIcon(Pen.currentPen.icon, size: 16),
          ),
          ToolbarIconButton(
            tooltip: t.editor.pens.pencil,
            selected:
                !isCircuitMode && widget.currentTool == Pencil.currentPencil,
            enabled: !widget.readOnly,
            onPressed: () => _onPenPressed(Pencil.currentPencil, .pencil),
            child: const FaIcon(Pencil.pencilIcon, size: 16),
          ),
          ToolbarIconButton(
            tooltip: t.editor.pens.highlighter,
            selected:
                !isCircuitMode &&
                widget.currentTool == Highlighter.currentHighlighter,
            enabled: !widget.readOnly,
            onPressed: () =>
                _onPenPressed(Highlighter.currentHighlighter, .highlighter),
            child: const FaIcon(Highlighter.highlighterIcon, size: 16),
          ),
          ValueListenableBuilder(
            valueListenable: showColorOptions,
            builder: (context, showColorOptions, child) {
              return ToolbarIconButton(
                tooltip: t.editor.toolbar.toggleColors,
                selected: showColorOptions,
                enabled: canEdit,
                onPressed: toggleColorOptions,
                child: child!,
              );
            },
            child: currentColor == null
                ? const Icon(Icons.palette)
                : Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: currentColor
                          .withInversion(invert)
                          .withValues(alpha: 1),
                      shape: .circle,
                      border: Border.all(
                        color: colorScheme.outline,
                        width: 1.5,
                      ),
                    ),
                  ),
          ),
          ToolbarIconButton(
            tooltip: t.editor.toolbar.select,
            selected: !isCircuitMode && widget.currentTool is Select,
            enabled: !widget.readOnly,
            onPressed: () {
              toolOptionsType.value = .hide;
              widget.setTool(Select.currentSelect);
            },
            child: Icon(
              CupertinoIcons.lasso,
              // Thicken the icon to match the others
              shadows:
                  !widget.readOnly &&
                      (isCircuitMode || widget.currentTool is! Select)
                  ? [
                      BoxShadow(
                        color: colorScheme.onSurface,
                        blurRadius: 0.1,
                        spreadRadius: 10,
                        blurStyle: BlurStyle.solid,
                      ),
                    ]
                  : null,
            ),
          ),
          ToolbarIconButton(
            tooltip: t.editor.pens.laserPointer,
            selected:
                !isCircuitMode &&
                widget.currentTool == LaserPointer.currentLaserPointer,
            enabled: true, // even in read-only mode
            onPressed: () {
              toolOptionsType.value = .hide;
              widget.setTool(LaserPointer.currentLaserPointer);
            },
            child: const Icon(Symbols.stylus_laser_pointer),
          ),
          ToolbarIconButton(
            tooltip: t.editor.toolbar.toggleEraser,
            selected: !isCircuitMode && widget.currentTool is Eraser,
            enabled: !widget.readOnly,
            onPressed: toggleEraser,
            child: const FaIcon(FontAwesomeIcons.eraser, size: 16),
          ),
          ToolbarIconButton(
            tooltip: t.editor.toolbar.photo,
            enabled: canEdit,
            onPressed: widget.pickPhoto,
            child: const AdaptiveIcon(
              icon: Icons.photo,
              cupertinoIcon: CupertinoIcons.photo,
            ),
          ),
          ToolbarIconButton(
            tooltip: t.editor.toolbar.text,
            selected: !isCircuitMode && widget.textEditing,
            enabled: !widget.readOnly,
            onPressed: widget.toggleTextEditing,
            child: const AdaptiveIcon(
              icon: Icons.text_fields,
              cupertinoIcon: CupertinoIcons.text_cursor,
            ),
          ),
          if (!stows.hideFingerDrawingToggle.value)
            ValueListenableBuilder(
              valueListenable: stows.editorFingerDrawing,
              builder: (context, value, child) {
                return ToolbarIconButton(
                  tooltip: t.editor.toolbar.toggleFingerDrawing,
                  selected: value,
                  enabled: !widget.readOnly,
                  onPressed: widget.toggleFingerDrawing,
                  child: const Icon(CupertinoIcons.hand_draw),
                );
              },
            ),
          ToolbarIconButton(
            tooltip: t.editor.toolbar.fullscreen,
            selected: DynamicMaterialApp.isFullscreen,
            enabled: !widget.readOnly,
            onPressed: toggleFullscreen,
            child: AdaptiveIcon(
              icon: DynamicMaterialApp.isFullscreen
                  ? Icons.fullscreen_exit
                  : Icons.fullscreen,
              cupertinoIcon: DynamicMaterialApp.isFullscreen
                  ? CupertinoIcons.fullscreen_exit
                  : CupertinoIcons.fullscreen,
            ),
          ),
          ValueListenableBuilder(
            valueListenable: showExportOptions,
            builder: (context, showExportOptions, child) {
              return ToolbarIconButton(
                tooltip: t.editor.toolbar.export,
                selected: showExportOptions,
                enabled: !widget.readOnly,
                onPressed: toggleExportBar,
                child: child!,
              );
            },
            child: const AdaptiveIcon(
              icon: Icons.share,
              cupertinoIcon: CupertinoIcons.share,
            ),
          ),
        ];
        // These stay in place while the tools scroll
        final pinned = <Widget>[
          ToolbarDockSeparator(axis: axis),
          ToolbarIconButton(
            tooltip: t.editor.toolbar.undo,
            enabled: !widget.readOnly && widget.isUndoPossible,
            onPressed: widget.undo,
            child: const AdaptiveIcon(
              icon: Icons.undo,
              cupertinoIcon: CupertinoIcons.arrow_uturn_left,
            ),
          ),
          ToolbarIconButton(
            tooltip: t.editor.toolbar.redo,
            enabled: !widget.readOnly && widget.isRedoPossible,
            onPressed: widget.redo,
            child: const AdaptiveIcon(
              icon: Icons.redo,
              cupertinoIcon: CupertinoIcons.arrow_uturn_right,
            ),
          ),
          if (widget.toggleCircuitMode != null) ...[
            ToolbarDockSeparator(axis: axis),
            ToolbarIconButton(
              tooltip: 'Circuit Mode',
              label: showLabels ? 'Circuit' : null,
              selected: isCircuitMode,
              outlined: true,
              // it should always be possible to leave
              enabled: !widget.readOnly || isCircuitMode,
              onPressed: _toggleCircuitMode,
              child: const AdaptiveIcon(
                icon: Icons.electrical_services,
                cupertinoIcon: CupertinoIcons.bolt,
              ),
            ),
          ],
          if (widget.moveToolbar case final moveToolbar?)
            Builder(
              builder: (context) => ToolbarIconButton(
                tooltip: 'Move this bar',
                onPressed: () => _chooseSide(context, moveToolbar),
                child: const Icon(Icons.open_with),
              ),
            ),
        ];

        final maxExtent = isToolbarVertical
            ? constraints.maxHeight
            : constraints.maxWidth;
        final canPin = maxExtent >= Toolbar._minExtentForPinning;
        return ToolbarDock(
          axis: axis,
          scrollable: !canPin,
          child: Flex(
            direction: axis,
            mainAxisSize: .min,
            children: canPin
                ? [
                    Flexible(
                      child: SingleChildScrollView(
                        scrollDirection: axis,
                        child: Flex(
                          direction: axis,
                          mainAxisSize: .min,
                          children: tools,
                        ),
                      ),
                    ),
                    ...pinned,
                  ]
                : [...tools, ...pinned],
          ),
        );
      },
    );

    return Flex(
      direction: axis.opposite,
      mainAxisSize: .min,
      textDirection: switch (stows.editorToolbarAlignment.value) {
        .left => .rtl,
        .right => .ltr,
        _ => null,
      },
      verticalDirection: switch (stows.editorToolbarAlignment.value) {
        .down => .down,
        .up => .up,
        _ => .down,
      },
      children: [
        for (final bar in subBars) Flexible(child: bar),
        Padding(padding: const .all(ToolbarDock.margin), child: mainDock),
      ],
    );
  }

  @override
  void dispose() {
    DynamicMaterialApp.removeFullscreenListener(_setState);
    DynamicMaterialApp.setFullscreen(false, updateSystem: true);

    _removeKeybindings();
    super.dispose();
  }
}

enum ToolOptions { hide, pen, highlighter, pencil, select }
