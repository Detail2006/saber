import 'package:flutter/services.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/page_explainer.dart';

/// Explains one page in depth, and answers follow-up questions about it.
class ExplanationScreen extends StatefulWidget {
  const new({super.key, required this.explainer});

  final PageExplainer explainer;

  /// Shows the screen as a full-screen dialog.
  static Future<void> show(
    BuildContext context, {
    required PageExplainer explainer,
  }) async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (context) => ExplanationScreen(explainer: explainer),
    );
  }

  @override
  State<ExplanationScreen> createState() => _ExplanationScreenState();
}

class _ExplanationScreenState extends State<ExplanationScreen> {
  static const _maxWidth = 800.0;

  /// Has the question that failed or is being answered, if there is one.
  late final _question = TextEditingController(text: explainer.question);

  /// Marks the newest question and answer, so that we can scroll to it.
  final _newestKey = GlobalKey();

  /// Marks the end of the conversation.
  final _endKey = GlobalKey();

  late bool _wasBusy;

  PageExplainer get explainer => widget.explainer;

  @override
  void initState() {
    super.initState();
    _wasBusy = explainer.isBusy;
    explainer.addListener(_onExplainerChanged);
  }

  void _onExplainerChanged() {
    if (_wasBusy == explainer.isBusy) return;
    _wasBusy = explainer.isBusy;
    final isAnswered = !explainer.isBusy && explainer.question == null;
    if (isAnswered) _question.clear();
    _scrollTo(isAnswered ? _newestKey : _endKey);
  }

  /// Scrolls to a widget after the next frame, when it's been laid out.
  void _scrollTo(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = key.currentContext;
      if (!mounted || target == null) return;
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 300),
      );
    });
  }

  void _ask(String question) {
    FocusScope.of(context).unfocus();
    explainer.ask(question);
  }

  void _startNew() {
    explainer.startNew();
    _question.clear();
  }

  void _goBack() {
    explainer.goBack();
    _question.clear();
  }

  void _copy() {
    final turns = explainer.explanation!.turns;
    Clipboard.setData(
      ClipboardData(
        text: turns.length == 1
            ? turns.single.answer
            : [
                for (final turn in turns)
                  '**${_questionLabel(turn)}**\n\n${turn.answer}',
              ].join('\n\n---\n\n'),
      ),
    );
  }

  static String _questionLabel(ExplanationTurn turn) =>
      turn.question.isEmpty ? 'The whole page' : turn.question;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: explainer,
      builder: (context, _) {
        final hasExplanation = explainer.explanation != null;
        return Scaffold(
          appBar: AppBar(
            title: Text('Page ${explainer.pageIndex + 1} explained'),
            actions: [
              IconButton(
                icon: const Icon(Icons.copy),
                tooltip: 'Copy explanation',
                onPressed: hasExplanation ? _copy : null,
              ),
              IconButton(
                icon: const Icon(Icons.restart_alt),
                tooltip: 'Start a new explanation',
                onPressed: hasExplanation && !explainer.isBusy
                    ? _startNew
                    : null,
              ),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) => Column(
              crossAxisAlignment: .stretch,
              children: [
                if (explainer.isLoading || explainer.isBusy)
                  const LinearProgressIndicator(),
                Expanded(child: _conversation(context)),
                // Leave room to read when the keyboard is open on a phone
                _input(context, maxLines: constraints.maxHeight < 320 ? 1 : 4),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _conversation(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final explanation = explainer.explanation;

    return SelectionArea(
      child: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxWidth),
            child: Padding(
              padding: const .fromLTRB(16, 16, 16, 24),
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  if (explanation == null && !explainer.isLoading)
                    ..._introduction(context),
                  if (explanation != null && explainer.hasPageChanged)
                    Padding(
                      padding: const .only(bottom: 16),
                      child: Text(
                        'You changed this page after it was explained.',
                        style: TextTheme.of(context).bodySmall,
                      ),
                    ),
                  if (explanation != null)
                    for (final (index, turn) in explanation.turns.indexed)
                      _turn(
                        context,
                        turn,
                        isNewest: index == explanation.turns.length - 1,
                      ),
                  if (explainer.isBusy)
                    const Text(
                      'Thinking it through. This can take a few minutes. '
                      'You can close this, and the answer will be saved.',
                    ),
                  if (explainer.error case final error?)
                    Text(error, style: TextStyle(color: colorScheme.error)),
                  SizedBox(key: _endKey),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _introduction(BuildContext context) => [
    Text(
      'What confused you?',
      style: TextTheme.of(context).titleLarge,
    ),
    const SizedBox(height: 8),
    const Text(
      'Ask about one part of the page, or leave the box empty to have the '
      'whole page explained.',
    ),
    if (explainer.canGoBack && !explainer.isBusy) ...[
      const SizedBox(height: 16),
      const Text('Your last explanation is kept until you get a new one.'),
      Align(
        alignment: .centerLeft,
        child: TextButton(
          onPressed: _goBack,
          child: const Text('Back to the last explanation'),
        ),
      ),
    ],
    const SizedBox(height: 16),
  ];

  Widget _turn(
    BuildContext context,
    ExplanationTurn turn, {
    required bool isNewest,
  }) {
    final textTheme = TextTheme.of(context);
    return Column(
      key: isNewest ? _newestKey : null,
      crossAxisAlignment: .stretch,
      children: [
        Text(
          _questionLabel(turn),
          style: textTheme.titleMedium?.copyWith(
            color: ColorScheme.of(context).primary,
          ),
        ),
        const SizedBox(height: 8),
        GptMarkdown(
          turn.answer,
          style: textTheme.bodyLarge,
          useDollarSignsForLatex: true,
          isStreaming: false,
          autolink: false,
          html: false,
        ),
        const SizedBox(height: 16),
        Text(
          'Explained by ${turn.model}. It can make mistakes too.',
          style: textTheme.bodySmall,
        ),
        if (isNewest && turn.isCutOff && !explainer.isBusy)
          Align(
            alignment: .centerLeft,
            child: OutlinedButton(
              onPressed: () => _ask('Continue from where you were cut off.'),
              child: const Text('Continue'),
            ),
          ),
        const Divider(height: 32),
      ],
    );
  }

  Widget _input(BuildContext context, {required int maxLines}) {
    final isFirst = explainer.explanation == null;
    final isWaiting = explainer.isLoading || explainer.isBusy;
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: Padding(
          padding: const .fromLTRB(16, 8, 16, 8),
          child: Row(
            crossAxisAlignment: .end,
            children: [
              Expanded(
                child: TextField(
                  controller: _question,
                  readOnly: isWaiting,
                  minLines: 1,
                  maxLines: maxLines,
                  textCapitalization: .sentences,
                  decoration: InputDecoration(
                    hintText: isFirst
                        ? 'Why does the integral start at 0?'
                        : 'Ask a follow-up question',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ListenableBuilder(
                listenable: _question,
                builder: (context, _) => FilledButton(
                  onPressed:
                      isWaiting ||
                          (!isFirst && _question.text.trim().isEmpty)
                      ? null
                      : () => _ask(_question.text),
                  child: Text(isFirst ? 'Explain' : 'Ask'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    explainer.removeListener(_onExplainerChanged);
    _question.dispose();
    super.dispose();
  }
}
