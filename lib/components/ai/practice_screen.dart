import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/page_notes.dart';
import 'package:saber/data/ai/practice_problems.dart';

/// A screen for working through a page's practice problems on paper.
///
/// If there are no [saved] problems, it makes some first.
class PracticeScreen extends StatefulWidget {
  const new({
    super.key,
    required this.notes,
    required this.pageIndex,
    required this.pageHash,
    required this.saved,
    required this.getNotePath,
    this.getClient = AiClient.fromSettings,
  });

  /// The typed notes to make problems from.
  final PageNotes notes;

  /// Where the page is now, which can be different from [PageNotes.pageIndex].
  final int pageIndex;

  /// Identifies what the page looks like now, or null if it's empty.
  final String? pageHash;

  final PracticeSet? saved;

  /// The path of the note, including its extension.
  /// This is a function because the note can be renamed while we're working.
  final String Function() getNotePath;

  final GetAiClient getClient;

  /// Shows the screen as a full-screen dialog.
  static Future<void> show(
    BuildContext context, {
    required PageNotes notes,
    required int pageIndex,
    required String? pageHash,
    required PracticeSet? saved,
    required String Function() getNotePath,
  }) async {
    await showDialog(
      context: context,
      barrierColor: Colors.black,
      builder: (context) => PracticeScreen(
        notes: notes,
        pageIndex: pageIndex,
        pageHash: pageHash,
        saved: saved,
        getNotePath: getNotePath,
      ),
    );
  }

  @override
  State<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends State<PracticeScreen> {
  static final log = Logger('PracticeScreen');

  PracticeSet? _practice;
  var _index = 0;

  /// The text of the problems whose hint or solution is showing.
  final _hintsShown = <String>{};
  final _solutionsShown = <String>{};

  /// The job that's running, if any.
  PracticeJob? _job;
  String? _error;

  @override
  void initState() {
    super.initState();
    _practice = widget.saved;
    // The screen might have been closed and opened again during a job
    final running = PracticeJobs.find(widget.notes, widget.pageIndex);
    if (running != null) {
      _follow(running);
    } else if (_practice == null) {
      _make();
    }
  }

  void _make() {
    if (_job != null) return;
    _follow(
      PracticeJobs.start(
        widget.notes,
        widget.pageIndex,
        (onStep) => PracticeProblems.make(
          getClient: widget.getClient,
          notes: widget.notes,
          pageIndex: widget.pageIndex,
          getNotePath: widget.getNotePath,
          onStep: onStep,
        ),
      ),
    );
  }

  void _checkAgain() {
    final practice = _practice;
    if (_job != null || practice == null) return;
    _follow(
      PracticeJobs.start(
        widget.notes,
        widget.pageIndex,
        (onStep) => PracticeProblems.checkAndSave(
          getClient: widget.getClient,
          practice: practice,
          getNotePath: widget.getNotePath,
          onStep: onStep,
        ),
      ),
    );
  }

  /// Shows the progress and then the result of a job.
  Future<void> _follow(PracticeJob job) async {
    setState(() {
      _job = job;
      _error = null;
    });

    PracticeSet? practice;
    String? error;
    try {
      final result = await job.result;
      practice = result.practice;
      error = result.warning;
    } on AiException catch (e) {
      error = e.message;
    } catch (e) {
      // The error itself could contain the notes, so only log its type
      log.severe('Failed to make practice problems: ${e.runtimeType}');
      error = 'Something went wrong. Try again.';
    }

    if (!mounted) return;
    setState(() {
      _job = null;
      _error = error;
      if (practice != null) _show(practice);
    });
  }

  /// Switches to [practice], staying at the same problem if it's still there.
  void _show(PracticeSet practice) {
    final current = _practice?.problems.elementAtOrNull(_index)?.problem;
    final index = practice.problems.indexWhere(
      (problem) => problem.problem == current,
    );
    _practice = practice;
    _index = index < 0 ? 0 : index;
  }

  Future<void> _confirmMake() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AdaptiveAlertDialog(
        title: const Text('Make new problems?'),
        content: const Text('They replace the problems you have now.'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep these'),
          ),
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Make new'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) _make();
  }

  /// A quiet note if the page isn't what the problems were made from.
  String? get _changedNote {
    final practice = _practice;
    if (practice == null || practice.imageHash == widget.pageHash) return null;
    if (widget.notes.imageHash == widget.pageHash)
      return 'You changed this page after these problems were made.';
    return 'You changed this page after these problems were made. '
        'Read the page again before you make new ones.';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final textTheme = TextTheme.of(context);
    final practice = _practice;
    final job = _job;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Practice problems'),
        actions: [
          if (practice != null)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Make new problems',
              onPressed: job == null ? _confirmMake : null,
            ),
        ],
      ),
      body: Column(
        crossAxisAlignment: .stretch,
        children: [
          if (job != null) ...[
            const LinearProgressIndicator(),
            Padding(
              padding: const .fromLTRB(20, 12, 20, 0),
              child: ValueListenableBuilder(
                valueListenable: job.step,
                builder: (context, step, _) => Text(step),
              ),
            ),
            Padding(
              padding: const .fromLTRB(20, 4, 20, 0),
              child: Text(
                'This can take a few minutes. You can close this and come back.',
                style: textTheme.bodySmall,
              ),
            ),
          ],
          if (_error case final error?)
            Padding(
              padding: const .fromLTRB(20, 12, 20, 0),
              child: Text(error, style: TextStyle(color: colorScheme.error)),
            ),
          if (practice != null && practice.problems.isNotEmpty) ...[
            if (_changedNote case final note?)
              Padding(
                padding: const .fromLTRB(20, 8, 20, 0),
                child: Text(note, style: textTheme.bodySmall),
              ),
            Expanded(child: _problem(context, practice)),
            _controls(practice.problems.length),
          ] else if (job == null)
            Padding(
              padding: const .all(20),
              child: Center(
                child: FilledButton(
                  onPressed: _make,
                  child: const Text('Try again'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _problem(BuildContext context, PracticeSet practice) {
    final textTheme = TextTheme.of(context);
    final problem = practice.problems[_index];
    final key = problem.problem;
    final hint = problem.hint;
    final isHintShown = _hintsShown.contains(key);
    final isSolutionShown = _solutionsShown.contains(key);

    return SelectionArea(
      child: ListView(
        // Start at the top of each problem
        key: ValueKey(key),
        padding: const .fromLTRB(20, 16, 20, 24),
        children: [
          _label(context, 'Problem ${_index + 1}'),
          const SizedBox(height: 8),
          _markdown(problem.problem, textTheme.titleMedium),
          const SizedBox(height: 16),
          _status(context, practice, problem),
          if (hint != null && isHintShown) ...[
            const Divider(height: 48),
            _label(context, 'Hint'),
            const SizedBox(height: 8),
            _markdown(hint, textTheme.bodyLarge),
          ],
          if (isSolutionShown) ...[
            const Divider(height: 48),
            _label(context, 'Solution'),
            const SizedBox(height: 8),
            _markdown(problem.solution, textTheme.bodyLarge),
            const SizedBox(height: 24),
            _label(context, 'Final answer'),
            const SizedBox(height: 8),
            _markdown(problem.answer, textTheme.titleMedium),
            if (problem.check != PracticeCheck.checked) ...[
              const SizedBox(height: 8),
              // The one at the top could be scrolled away
              _statusText(context, practice, problem),
            ],
          ] else ...[
            const SizedBox(height: 24),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (hint != null && !isHintShown)
                  OutlinedButton(
                    onPressed: () => setState(() => _hintsShown.add(key)),
                    child: const Text('Show hint'),
                  ),
                FilledButton.tonal(
                  onPressed: () => setState(() => _solutionsShown.add(key)),
                  child: const Text('Show solution'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _status(
    BuildContext context,
    PracticeSet practice,
    PracticeProblem problem,
  ) => Column(
    crossAxisAlignment: .start,
    children: [
      _statusText(context, practice, problem),
      if (problem.check == PracticeCheck.notChecked)
        TextButton(
          onPressed: _job == null ? _checkAgain : null,
          child: const Text('Check the answers'),
        ),
    ],
  );

  Widget _statusText(
    BuildContext context,
    PracticeSet practice,
    PracticeProblem problem,
  ) {
    final colorScheme = ColorScheme.of(context);
    final (icon, color, text) = switch (problem.check) {
      PracticeCheck.checked => (
        Icons.check,
        colorScheme.onSurfaceVariant,
        problem.checkedBy == practice.model
            ? 'Checked: solved twice with the same answer. '
                  'It could still be wrong.'
            : 'Checked: solved twice, by different models, with the same '
                  'answer. It could still be wrong.',
      ),
      PracticeCheck.disagree => (
        Icons.warning,
        colorScheme.error,
        "The two solutions disagree, so don't trust this answer",
      ),
      PracticeCheck.notChecked => (
        Icons.help_outline,
        colorScheme.error,
        'Not checked: this has only been solved once',
      ),
    };
    return Row(
      crossAxisAlignment: .start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextTheme.of(context).bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }

  Widget _controls(int count) => Padding(
    padding: const .all(16),
    child: Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: _index > 0 ? () => setState(() => --_index) : null,
            child: const Text('Previous'),
          ),
        ),
        Padding(
          padding: const .symmetric(horizontal: 8),
          child: Text('${_index + 1} of $count'),
        ),
        Expanded(
          child: FilledButton(
            onPressed: _index < count - 1
                ? () => setState(() => ++_index)
                : null,
            child: const Text('Next'),
          ),
        ),
      ],
    ),
  );

  Widget _label(BuildContext context, String text) => Text(
    text,
    style: TextTheme.of(
      context,
    ).labelLarge?.copyWith(color: ColorScheme.of(context).primary),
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
