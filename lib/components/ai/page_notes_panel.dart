import 'dart:async';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/ai/ai_settings_dialog.dart';
import 'package:saber/components/ai/flashcards_screen.dart';
import 'package:saber/components/ai/practice_screen.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/flashcards.dart';
import 'package:saber/data/ai/page_notes.dart';
import 'package:saber/data/ai/practice_problems.dart';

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

  var _cardsBusy = false;
  String? _cardsError;

  var _practiceBusy = false;
  String? _practiceError;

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

  /// Makes this page's flashcards (or remakes them if the page changed), then
  /// opens the study screen. Keeps any old cards if making new ones fails.
  Future<void> _flashcards() async {
    if (_cardsBusy || _busy) return;
    setState(() {
      _cardsBusy = true;
      _cardsError = null;
    });

    String? error;
    try {
      final png = await widget.getPageImage();
      if (!mounted) return;
      if (png == null) {
        error = 'This page is empty, so there are no notes to make cards from.';
      } else {
        final hash = PageNotesStore.hashImage(png);
        var notes = await _ensureNotes(png, hash);
        if (!mounted) return;
        if (notes == null) {
          error = 'This page has no typed notes to make cards from.';
        } else {
          final allCards = await FlashcardsStore.load(widget.getNotePath());
          if (!mounted) return;
          final pageCards = FlashcardsStore.forPage(allCards, widget.pageIndex);
          var outdated =
              pageCards.isNotEmpty && pageCards.first.imageHash != notes.imageHash;

          if (outdated) {
            final confirmed = await _confirmRemake();
            if (!mounted) return;
            if (confirmed) {
              final reread = await _ensureNotes(png, hash, readAgain: true);
              if (!mounted) return;
              if (reread != null) notes = reread;
            }
            // Only remake when the user agreed; otherwise study the old cards.
            outdated = confirmed;
          }

          final make = pageCards.isEmpty || outdated;
          var cards = pageCards;
          if (make) {
            final client = await AiClient.fromSettings();
            try {
              cards = await FlashcardsStore.make(
                client: client,
                markdown: notes.markdown,
                pageIndex: widget.pageIndex,
                imageHash: notes.imageHash,
              );
            } on AiException catch (e) {
              error = e.message;
              cards = pageCards;
            } catch (e, st) {
              log.severe('Failed to make flashcards', e, st);
              error =
                  'Something went wrong. The logs in Settings have the details.';
              cards = pageCards;
            } finally {
              client.close();
            }

            if (!mounted) {
              // The panel closed mid-reply; still keep the cards that were made.
              await FlashcardsStore.save(widget.getNotePath(), cards);
              return;
            }
            try {
              await FlashcardsStore.save(widget.getNotePath(), cards);
            } catch (e, st) {
              log.severe('Failed to save flashcards', e, st);
              error =
                  'Something went wrong saving the cards. The logs have details.';
              cards = pageCards;
            }
          }

          if (mounted && cards.isNotEmpty) _openCards(cards);
        }
      }
    } on AiException catch (e) {
      error = e.message;
    } catch (e, st) {
      log.severe('Failed to make flashcards', e, st);
      error = 'Something went wrong. The logs in Settings have the details.';
    }

    if (!mounted) return;
    setState(() {
      _cardsBusy = false;
      _cardsError = error;
    });
  }

  /// Returns the typed notes for this page, reading the page first if it hasn't
  /// been read yet (or if [readAgain] is true). Returns null if the panel was
  /// closed during the read, after still saving the notes.
  Future<PageNotes?> _ensureNotes(
    Uint8List png,
    String hash, {
    bool readAgain = false,
  }) async {
    final existing = _notes;
    if (existing != null && !readAgain) return existing;

    final reply = await widget.readPage(png);
    final notes = PageNotes(
      pageIndex: widget.pageIndex,
      imageHash: hash,
      markdown: reply.text,
      model: reply.model,
    );
    if (!mounted) {
      await PageNotesStore.save(widget.getNotePath(), notes);
      return null;
    }
    setState(() {
      _notes = notes;
      _outdated = false;
    });
    return notes;
  }

  Future<bool> _confirmRemake() async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AdaptiveAlertDialog(
            title: const Text('Remake these flashcards?'),
            content: const Text(
              'You changed this page since these cards were made. '
              'Remake them from the new notes?',
            ),
            actions: [
              CupertinoDialogAction(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Study these'),
              ),
              CupertinoDialogAction(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Remake'),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _openCards(List<Flashcard> cards) {
    final path = widget.getNotePath();
    final title =
        path.substring(path.lastIndexOf('/') + 1).replaceAll(
              RegExp(r'\.sbn2?$'),
              '',
            );
    unawaited(
      FlashcardsScreen.show(
        context,
        title: title,
        cards: cards,
        getNotePath: widget.getNotePath,
        pageIndex: widget.pageIndex,
      ),
    );
  }

  /// Opens the practice problems, which are made there if there are none yet.
  Future<void> _practice() async {
    final notes = _notes;
    if (notes == null || _busy || _practiceBusy) return;
    setState(() {
      _practiceBusy = true;
      _practiceError = null;
    });

    String? error;
    try {
      final png = await widget.getPageImage();
      final saved = PracticeStore.find(
        await PracticeStore.load(widget.getNotePath()),
        pageIndex: widget.pageIndex,
        imageHash: notes.imageHash,
      );
      if (!mounted) return;
      unawaited(
        PracticeScreen.show(
          context,
          notes: notes,
          pageIndex: widget.pageIndex,
          pageHash: png == null ? null : PageNotesStore.hashImage(png),
          saved: saved,
          getNotePath: widget.getNotePath,
        ),
      );
    } catch (e) {
      log.severe('Failed to open practice problems: ${e.runtimeType}');
      error = 'Something went wrong. Try again.';
    }

    if (!mounted) return;
    setState(() {
      _practiceBusy = false;
      _practiceError = error;
    });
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
                  icon: const Icon(Icons.school),
                  tooltip: 'Make flashcards',
                  onPressed: _cardsBusy || _busy ? null : _flashcards,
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
          if (_busy || _cardsBusy) const LinearProgressIndicator(),
          if (_error case final error?)
            Padding(
              padding: const .all(16),
              child: Text(error, style: TextStyle(color: colorScheme.error)),
            ),
          if (_cardsError case final error?)
            Padding(
              padding: const .all(16),
              child: Text(error, style: TextStyle(color: colorScheme.error)),
            ),
          if (_practiceError case final error?)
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
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _busy || _practiceBusy ? null : _practice,
                          icon: const Icon(Icons.edit_note),
                          label: const Text('Practice problems'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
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
