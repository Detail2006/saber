import 'package:flutter/services.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/ai/ai_settings_dialog.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/page_notes.dart';

/// Shows typed-up notes for one page, reading the page first if needed.
class PageNotesPanel extends StatefulWidget {
  const new({
    super.key,
    required this.pageIndex,
    required this.getNotePath,
    required this.getPageImage,
    required this.onClose,
    this.readPage = _readPageWithSettings,
  });

  final int pageIndex;

  /// The path of the note, including its extension.
  /// This is a function because the note can be renamed while we're reading it.
  final String Function() getNotePath;

  /// Returns a PNG of the page, or null if the page is empty.
  final Future<Uint8List?> Function() getPageImage;

  final VoidCallback onClose;

  final Future<AiReply> Function(Uint8List png) readPage;

  static Future<AiReply> _readPageWithSettings(Uint8List png) async {
    final client = await AiClient.fromSettings();
    try {
      return await client.readPage(png);
    } finally {
      client.close();
    }
  }

  @override
  State<PageNotesPanel> createState() => _PageNotesPanelState();
}

class _PageNotesPanelState extends State<PageNotesPanel> {
  static final log = Logger('PageNotesPanel');

  PageNotes? _notes;
  String? _error;
  var _busy = true;

  /// Whether the page was edited after [_notes] were made.
  var _outdated = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Shows the saved notes, or reads the page if there are none
  /// or if [readAgain] is true.
  Future<void> _load({bool readAgain = false}) async {
    if (mounted) {
      setState(() {
        _busy = true;
        _error = null;
      });
    }

    var notes = _notes;
    var outdated = _outdated;
    String? error;
    try {
      final png = await widget.getPageImage();
      if (png == null) {
        error = 'This page is empty.';
      } else {
        final hash = PageNotesStore.hashImage(png);
        if (!readAgain) {
          notes = PageNotesStore.find(
            await PageNotesStore.load(widget.getNotePath()),
            pageIndex: widget.pageIndex,
            imageHash: hash,
          );
          outdated = notes != null && notes.imageHash != hash;
        }
        if (readAgain || notes == null) {
          final reply = await widget.readPage(png);
          notes = PageNotes(
            pageIndex: widget.pageIndex,
            imageHash: hash,
            markdown: reply.text,
            model: reply.model,
          );
          outdated = false;
          // Save even if the panel was closed, since the reading is paid for.
          await PageNotesStore.save(widget.getNotePath(), notes);
        }
      }
    } on AiException catch (e) {
      error = e.message;
    } catch (e, st) {
      log.severe('Failed to make page notes', e, st);
      error = 'Something went wrong. The logs in Settings have the details.';
    }

    if (!mounted) return;
    setState(() {
      _notes = notes;
      _outdated = outdated;
      _error = error;
      _busy = false;
    });
  }

  Future<void> _openSettings() async {
    final saved = await AiSettingsDialog.show(context);
    if (saved && mounted && _notes == null && !_busy) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final textTheme = TextTheme.of(context);
    final notes = _notes;

    return Material(
      color: colorScheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Padding(
            padding: const .only(left: 16, right: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Page ${widget.pageIndex + 1}',
                    style: textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Read this page again',
                  onPressed: _busy ? null : () => _load(readAgain: true),
                ),
                IconButton(
                  icon: const Icon(Icons.copy),
                  tooltip: 'Copy notes',
                  onPressed: notes == null
                      ? null
                      : () => Clipboard.setData(
                          ClipboardData(text: notes.markdown),
                        ),
                ),
                IconButton(
                  icon: const Icon(Icons.settings),
                  tooltip: 'AI settings',
                  onPressed: _openSettings,
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: widget.onClose,
                ),
              ],
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_error case final error?)
            Padding(
              padding: const .all(16),
              child: Text(error, style: TextStyle(color: colorScheme.error)),
            ),
          if (_outdated && !_busy)
            const Padding(
              padding: .symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'You changed this page after these notes were made. '
                'Tap the refresh button to read it again.',
              ),
            ),
          if (_busy && notes == null)
            const Padding(padding: .all(16), child: Text('Reading your page…')),
          if (notes != null)
            Expanded(
              child: SelectionArea(
                child: ListView(
                  padding: const .fromLTRB(16, 8, 16, 32),
                  children: [
                    GptMarkdown(
                      notes.markdown,
                      style: textTheme.bodyLarge,
                      useDollarSignsForLatex: true,
                      isStreaming: false,
                      autolink: false,
                      html: false,
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Read by ${notes.model}. Check signs and subscripts '
                      'against your page.',
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
