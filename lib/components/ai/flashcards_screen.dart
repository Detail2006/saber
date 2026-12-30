import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/flashcards.dart';

/// A screen for studying flashcards by flipping through them.
///
/// Tap a card to show its answer. "Got it" removes it; "Again" sends it to the
/// back of the queue to review later. When every card is learned, a restart is
/// offered. Switches between one page and the whole note.
class FlashcardsScreen extends StatefulWidget {
  const new({
    super.key,
    required this.title,
    required this.pageCards,
    required this.noteCards,
  });

  final String title;

  /// The cards to start with. If this is empty, the whole note is studied.
  final List<Flashcard> pageCards;

  final List<Flashcard> noteCards;

  /// Shows the screen as a full-screen dialog.
  static Future<void> show(
    BuildContext context, {
    required String title,
    required List<Flashcard> pageCards,
    required List<Flashcard> noteCards,
  }) async {
    await showDialog(
      context: context,
      barrierColor: Colors.black,
      builder: (context) => FlashcardsScreen(
        title: title,
        pageCards: pageCards,
        noteCards: noteCards,
      ),
    );
  }

  @override
  State<FlashcardsScreen> createState() => _FlashcardsScreenState();
}

enum _Scope { page, note }

class _FlashcardsScreenState extends State<FlashcardsScreen> {
  /// The current scope's full set of cards.
  late List<Flashcard> _set;

  /// The cards left to review; the front is the current one.
  late List<Flashcard> _queue;

  var _scope = _Scope.page;
  var _showingAnswer = false;

  /// Changes with each card shown, so that every card starts at the top.
  var _turn = 0;

  @override
  void initState() {
    super.initState();
    _begin(widget.pageCards.isEmpty ? _Scope.note : _Scope.page);
  }

  void _begin(_Scope scope) {
    final cards = scope == _Scope.page ? widget.pageCards : widget.noteCards;
    setState(() {
      _set = List.of(cards);
      _queue = List.of(cards);
      _scope = scope;
      _showingAnswer = false;
      ++_turn;
    });
  }

  void _changeScope() =>
      _begin(_scope == _Scope.page ? _Scope.note : _Scope.page);

  void _reveal() => setState(() => _showingAnswer = true);

  void _gotIt() => setState(() {
        _queue.removeAt(0);
        _showingAnswer = false;
        ++_turn;
      });

  void _again() => setState(() {
        _queue.add(_queue.removeAt(0));
        _showingAnswer = false;
        ++_turn;
      });

  void _restart() => _begin(_scope);

  @override
  Widget build(BuildContext context) {
    final learned = _set.length - _queue.length;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          Padding(
            padding: const .only(right: 12),
            child: Center(child: Text('$learned/${_set.length} learned')),
          ),
          if (widget.pageCards.isNotEmpty)
            IconButton(
              icon: Icon(
                _scope == _Scope.page ? Icons.library_books : Icons.looks_one,
              ),
              tooltip: _scope == _Scope.page
                  ? 'Study the whole note'
                  : 'Study this page',
              onPressed: _changeScope,
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _queue.isEmpty ? _done(context) : _card(context)),
          _controls(context),
        ],
      ),
    );
  }

  Widget _card(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final textTheme = TextTheme.of(context);
    final card = _queue.first;

    return SelectionArea(
      key: ValueKey(_turn),
      // This is inside the SelectionArea so that it gets taps first. It has to
      // be around the list, not on top of it, or the list couldn't scroll.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _showingAnswer ? null : _reveal,
        child: ListView(
          padding: const .fromLTRB(20, 16, 20, 24),
          children: [
            _label(context, 'Question'),
            const SizedBox(height: 8),
            _markdown(card.question, textTheme.titleMedium),
            if (_showingAnswer) ...[
              const Divider(height: 48),
              _label(context, 'Answer'),
              const SizedBox(height: 8),
              _markdown(card.answer, textTheme.bodyLarge),
            ] else ...[
              const SizedBox(height: 48),
              Text(
                'Tap to reveal the answer',
                textAlign: .center,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _done(BuildContext context) {
    final textTheme = TextTheme.of(context);
    return Center(
      child: Column(
        mainAxisAlignment: .center,
        children: [
          Text('All cards learned!', style: textTheme.headlineSmall),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _restart,
            icon: const Icon(Icons.refresh),
            label: const Text('Study again'),
          ),
        ],
      ),
    );
  }

  Widget _controls(BuildContext context) {
    if (_queue.isEmpty) return const SizedBox.shrink();
    if (!_showingAnswer)
      return Padding(
        padding: const .all(16),
        child: FilledButton.tonal(
          onPressed: _reveal,
          child: const Text('Show answer'),
        ),
      );
    return Padding(
      padding: const .symmetric(horizontal: 16, vertical: 16),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _again,
              child: const Text('Again — review later'),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: FilledButton(
              onPressed: _gotIt,
              child: const Text('Got it'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(BuildContext context, String text) => Text(
        text,
        style: TextTheme.of(context).labelLarge?.copyWith(
          color: ColorScheme.of(context).primary,
        ),
      );

  Widget _markdown(String text, TextStyle? style) => GptMarkdown(
        text,
        style: style,
        useDollarSignsForLatex: true,
        isStreaming: false,
        autolink: false,
        html: false,
      );
}
