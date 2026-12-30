import 'dart:async';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/ai/ai_settings_dialog.dart';
import 'package:saber/components/ai/explanation_screen.dart';
import 'package:saber/components/ai/flashcards_screen.dart';
import 'package:saber/components/ai/practice_screen.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/flashcards.dart';
import 'package:saber/data/ai/page_explainer.dart';
import 'package:saber/data/ai/page_notes.dart';
import 'package:saber/data/ai/practice_problems.dart';

/// Shows typed-up notes for one page, reading the page first if needed.
class PageNotesPanel extends StatefulWidget {
  const new({
    super.key,
    required this.pageIndex,
    required this.getNotePath,
    required this.getPageImage,
    this.getOtherPageImage,
    required this.onClose,
    this.readPage = _readPageWithSettings,
    this.makeCards = _makeCardsWithSettings,
  });

  final int pageIndex;

  /// The path of the note, including its extension.
  /// This is a function because the note can be renamed while we're reading it.
  final String Function() getNotePath;

  /// Returns a PNG of the page, or null if the page is empty.
  final Future<Uint8List?> Function() getPageImage;

  /// Like [getPageImage] for any page of the note, or null if there's no such
  /// page. Used to tell an edited page from one that was inserted.
  final Future<Uint8List?> Function(int pageIndex)? getOtherPageImage;

  final VoidCallback onClose;

  final Future<AiReply> Function(Uint8List png) readPage;

  final Future<List<Flashcard>> Function(PageNotes notes, int pageIndex)
  makeCards;

  static Future<AiReply> _readPageWithSettings(Uint8List png) async {
    final client = await AiClient.fromSettings();
    try {
      return await client.readPage(png);
    } finally {
      client.close();
    }
  }

  static Future<List<Flashcard>> _makeCardsWithSettings(
    PageNotes notes,
    int pageIndex,
  ) async {
    final client = await AiClient.fromSettings();
    try {
      return await FlashcardsStore.make(
        client: client,
        markdown: notes.markdown,
        pageIndex: pageIndex,
        imageHash: notes.imageHash,
      );
    } finally {
      client.close();
    }
  }

  @override
  State<PageNotesPanel> createState() => _PageNotesPanelState();
}

enum _CardsAction { studyPage, studyNote, remake }

class _PageNotesPanelState extends State<PageNotesPanel> {
  static final log = Logger('PageNotesPanel');

  PageNotes? _notes;
  String? _error;
  var _busy = true;

  /// Whether the page was edited after [_notes] were made.
  var _outdated = false;

  var _cardsBusy = false;
  String? _cardsError;

  /// Stops a double tap from opening the explanation twice.
  var _explaining = false;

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
    if (saved && mounted && _notes == null && !_busy && !_cardsBusy)
      await _load();
  }

  /// Opens this page's flashcards. Makes them first if there are none, or if
  /// [remake] is true. Any old cards are kept if making new ones fails.
  Future<void> _studyPage({bool remake = false}) async {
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
        return;
      }

      final hash = PageNotesStore.hashImage(png);
      var all = await FlashcardsStore.load(widget.getNotePath());
      var elsewhere = const <String>{};
      List<Flashcard> find() => FlashcardsStore.find(
        all,
        pageIndex: widget.pageIndex,
        imageHash: hash,
        elsewhere: elsewhere,
      );
      var cards = find();
      if (cards.isNotEmpty && cards.first.imageHash != hash) {
        // Either this page was edited, or the cards' page has moved
        elsewhere = await _hashNearbyPages();
        cards = find();
      }
      if (!mounted) return;

      if (!remake &&
          FlashcardsStore.areOutdated(cards, imageHash: hash, notes: _notes)) {
        final confirmed = await _confirmRemake();
        if (confirmed == null || !mounted) return;
        remake = confirmed;
      }

      if (cards.isEmpty || remake) {
        final notes = await _getCurrentNotes(png, hash);
        if (!mounted) return;
        cards = await widget.makeCards(notes, widget.pageIndex);
        // Save even if the panel was closed, since the cards are paid for.
        try {
          await FlashcardsStore.save(
            widget.getNotePath(),
            cards,
            elsewhere: elsewhere,
          );
        } catch (e, st) {
          log.severe('Failed to save flashcards', e, st);
          error = "These cards couldn't be saved. The logs have the details.";
        }
        all = await FlashcardsStore.load(widget.getNotePath());
        if (!mounted) return;
      }

      _openCards(pageCards: cards, noteCards: all);
    } on AiException catch (e) {
      error = e.message;
    } catch (e, st) {
      log.severe('Failed to make flashcards', e, st);
      error = 'Something went wrong. The logs in Settings have the details.';
    } finally {
      if (mounted) {
        setState(() {
          _cardsBusy = false;
          _cardsError = error;
        });
      }
    }
  }

  /// Opens every card made for this note, without making any.
  Future<void> _studyNote() async {
    final all = await FlashcardsStore.load(widget.getNotePath());
    if (!mounted) return;
    setState(() {
      _cardsError = all.isEmpty ? 'This note has no flashcards yet.' : null;
    });
    if (all.isNotEmpty) _openCards(pageCards: const [], noteCards: all);
  }

  /// The image hashes of the pages around this one. Inserting or deleting a
  /// page moves the others by one, so there's no need to draw the whole note.
  Future<Set<String>> _hashNearbyPages() async {
    final getImage = widget.getOtherPageImage;
    final hashes = <String>{};
    if (getImage == null) return hashes;
    for (var i = widget.pageIndex - 3; i <= widget.pageIndex + 3; ++i) {
      if (i < 0 || i == widget.pageIndex) continue;
      if (!mounted) break;
      final png = await getImage(i);
      if (png != null) hashes.add(PageNotesStore.hashImage(png));
    }
    return hashes;
  }

  /// Returns typed notes for the page as it looks now, reading it if it's new
  /// or was edited since it was last read.
  Future<PageNotes> _getCurrentNotes(Uint8List png, String hash) async {
    final existing = _notes;
    if (existing != null && existing.imageHash == hash) return existing;

    final reply = await widget.readPage(png);
    final notes = PageNotes(
      pageIndex: widget.pageIndex,
      imageHash: hash,
      markdown: reply.text,
      model: reply.model,
    );
    if (mounted) {
      setState(() {
        _notes = notes;
        _outdated = false;
        _error = null;
      });
    }
    // Save even if the panel was closed, since the reading is paid for.
    await PageNotesStore.save(widget.getNotePath(), notes);
    return notes;
  }

  /// Returns null if the dialog was dismissed.
  Future<bool?> _confirmRemake() => showDialog<bool>(
    context: context,
    builder: (context) => AdaptiveAlertDialog(
      title: const Text('Remake these flashcards?'),
      content: const Text(
        'This page or its typed notes changed after these cards were made.',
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
  );

  void _openCards({
    required List<Flashcard> pageCards,
    required List<Flashcard> noteCards,
  }) {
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
        pageCards: pageCards,
        noteCards: noteCards,
      ),
    );
  }

  Future<void> _explain(PageNotes notes) async {
    if (_explaining) return;
    _explaining = true;
    try {
      await ExplanationScreen.show(
        context,
        explainer: PageExplainer.open(
          notes: notes,
          pageIndex: widget.pageIndex,
          getNotePath: widget.getNotePath,
          getPageImage: widget.getPageImage,
        ),
      );
    } finally {
      _explaining = false;
    }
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
                Text(
                  'Page ${widget.pageIndex + 1}',
                  style: textTheme.titleMedium,
                ),
                // Moves buttons to a second line if the panel is too narrow
                Expanded(
                  child: Wrap(
                    alignment: .end,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.refresh),
                        tooltip: 'Read this page again',
                        onPressed: _busy || _cardsBusy
                            ? null
                            : () => _load(readAgain: true),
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
                      PopupMenuButton<_CardsAction>(
                        icon: const Icon(Icons.school),
                        tooltip: 'Flashcards',
                        enabled: !_cardsBusy,
                        onSelected: (action) => switch (action) {
                          .studyPage => _studyPage(),
                          .studyNote => _studyNote(),
                          .remake => _studyPage(remake: true),
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: _CardsAction.studyPage,
                            enabled: !_busy,
                            child: const Text('Study this page'),
                          ),
                          const PopupMenuItem(
                            value: _CardsAction.studyNote,
                            child: Text('Study the whole note'),
                          ),
                          PopupMenuItem(
                            value: _CardsAction.remake,
                            enabled: !_busy,
                            child: const Text('Make new cards for this page'),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.settings),
                        tooltip: 'AI settings',
                        onPressed: _openSettings,
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).closeButtonTooltip,
                        onPressed: widget.onClose,
                      ),
                    ],
                  ),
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
                        FilledButton.tonalIcon(
                          icon: const Icon(Icons.lightbulb_outline),
                          label: const Text('Explain this properly'),
                          onPressed: _busy ? null : () => _explain(notes),
                        ),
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
