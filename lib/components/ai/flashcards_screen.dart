import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/flashcards.dart';

/// A screen for studying flashcards by flipping through them.
///
/// Tap a card to show its answer. "Got it" removes it; "Again" sends it to the
/// back of the queue to review later. When every card is learned, a restart is
/// offered. Opens for one page, and can switch to the whole note.
class FlashcardsScreen extends StatefulWidget {
  const new({
    super.key,
    required this.title,
    required this.cards,
    required this.getNotePath,
    required this.pageIndex,
  });

  final String title;

  /// The cards to start with, usually just one page's.
  final List<Flashcard> cards;

  /// The note's path, so the whole note's cards can be loaded.
  final String Function() getNotePath;

  final int pageIndex;

  /// Shows the screen as a full-screen dialog.
  static Future<void> show(
    BuildContext context, {
    required String title,
    required List<Flashcard> cards,
    required String Function() getNotePath,
    required int pageIndex,
  }) async {
    await showDialog(
      context: context,
      barrierColor: Colors.black,
      builder: (context) => FlashcardsScreen(
        title: title,
        cards: cards,
        getNotePath: getNotePath,
        pageIndex: pageIndex,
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

  @override
  void initState() {
    super.initState();
    _begin(widget.cards, _Scope.page);
  }

  void _begin(List<Flashcard> cards, _Scope scope) {
    setState(() {
      _set = List.of(cards);
      _queue = List.of(cards);
      _scope = scope;
      _showingAnswer = false;
    });
  }

  Future<void> _changeScope() async {
    final all = await FlashcardsStore.load(widget.getNotePath());
    if (!mounted) return;
    _begin(
      _scope == _Scope.page
          ? all
          : FlashcardsStore.forPage(all, widget.pageIndex),
      _scope == _Scope.page ? _Scope.note : _Scope.page,
    );
  }

  void _reveal() => setState(() => _showingAnswer = true);

  void _gotIt() => setState(() {
        _queue.removeAt(0);
        _showingAnswer = false;
      });

  void _again() => setState(() {
        _queue.add(_queue.removeAt(0));
        _showingAnswer = false;
      });

  void _restart() => _begin(_set, _scope);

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
          IconButton(
            icon: Icon(
              _scope == _Scope.page ? Icons.library_books : Icons.looks_one,
            ),
            tooltip: _scope == _Scope.page ? 'Study the whole note' : 'Study this page',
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

    return Stack(
      children: [
        SelectionArea(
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
              ],
            ],
          ),
        ),
        // Before the answer shows, a transparent layer on top lets the whole
        // card reveal on tap, without fighting SelectionArea's own gestures.
        if (!_showingAnswer)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _reveal,
              child: Center(
                child: Text(
                  'Tap to reveal the answer',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
      ],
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
