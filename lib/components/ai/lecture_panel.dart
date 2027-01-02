import 'dart:async';
import 'dart:convert';

import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:saber/components/ai/ai_settings_dialog.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/lecture_recorder.dart';
import 'package:saber/data/ai/page_image.dart';
import 'package:saber/data/ai/speech_models.dart';
import 'package:saber/data/ai/study_notes.dart';
import 'package:saber/data/ai/study_notes_pdf.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';

/// Records a lecture, shows what's being said, and summarizes the last few
/// minutes for someone who lost track. Afterwards, it makes study notes.
class LecturePanel extends StatefulWidget {
  const new({
    super.key,
    required this.recorder,
    required this.getTitle,
    required this.getPageCount,
    required this.getCurrentPageIndex,
    required this.getPageImage,
    required this.addHandwriting,
    required this.onClose,
  });

  final LectureRecorder recorder;

  final String Function() getTitle;
  final int Function() getPageCount;
  final int Function() getCurrentPageIndex;

  /// Returns a picture of a page, or null if it's empty.
  final Future<PageImage?> Function(int pageIndex) getPageImage;

  /// Adds the original handwritten pages to a PDF.
  final Future<void> Function(pw.Document pdf) addHandwriting;

  final VoidCallback onClose;

  @override
  State<LecturePanel> createState() => _LecturePanelState();
}

class _LecturePanelState extends State<LecturePanel> {
  static final log = Logger('LecturePanel');
  static const _catchUpDuration = Duration(minutes: 5);

  /// Whether the chosen model is downloaded, or null if we don't know yet.
  bool? _hasModel;
  var _downloadFailed = false;

  String? _summary;
  String? _summaryError;
  var _summarizing = false;

  /// The finished study notes, as Markdown.
  String? _studyNotes;
  String? _studyError;

  /// What's being done right now to make or share study notes.
  String? _studyStep;

  LectureRecorder get recorder => widget.recorder;

  @override
  void initState() {
    super.initState();
    unawaited(recorder.load());
    unawaited(_checkModel());
    unawaited(_loadStudyNotes());
    // Pick up a download that was started before the panel was closed
    if (SpeechModelStore.progress.value != null) unawaited(_download());
  }

  Future<void> _checkModel() async {
    final model = stows.speechModel.value;
    final hasModel = await SpeechModelStore.isDownloaded(model);
    if (mounted && model == stows.speechModel.value)
      setState(() => _hasModel = hasModel);
  }

  void _chooseModel(SpeechModel model) {
    setState(() {
      stows.speechModel.value = model;
      _hasModel = null;
      _downloadFailed = false;
    });
    unawaited(_checkModel());
  }

  Future<void> _download() async {
    setState(() => _downloadFailed = false);
    var worked = false;
    try {
      worked = await SpeechModelStore.download(stows.speechModel.value);
    } catch (e, st) {
      log.severe('Model download failed', e, st);
    }
    if (!mounted) return;
    setState(() {
      _downloadFailed = !worked;
      _hasModel = worked;
    });
  }

  Future<void> _catchUp() async {
    setState(() {
      _summarizing = true;
      _summaryError = null;
    });
    String? summary, error;
    final client = await AiClient.fromSettings();
    try {
      final reply = await client.catchUp(
        transcript: TranscriptStore.latest(
          recorder.entries,
          _catchUpDuration,
        ).map((entry) => entry.text).join('\n'),
        page: await widget.getPageImage(widget.getCurrentPageIndex()),
      );
      summary = reply.text;
    } on AiException catch (e) {
      error = e.message;
    } catch (e, st) {
      log.severe('Catch-up failed', e, st);
      error = 'Something went wrong. The logs in Settings have the details.';
    } finally {
      client.close();
    }
    if (!mounted) return;
    setState(() {
      _summary = summary ?? _summary;
      _summaryError = error;
      _summarizing = false;
    });
  }

  Future<void> _loadStudyNotes() async {
    final notes = await StudyNotes.load(recorder.getNotePath());
    if (mounted) setState(() => _studyNotes ??= notes);
  }

  void _setStudyStep(String step) {
    if (mounted) setState(() => _studyStep = step);
  }

  /// Runs [action] while showing [firstStep], and shows any error.
  Future<void> _runStudyAction(
    String firstStep,
    Future<void> Function() action,
  ) async {
    setState(() {
      _studyStep = firstStep;
      _studyError = null;
    });
    String? error;
    try {
      await action();
    } on AiException catch (e) {
      error = e.message;
    } catch (e, st) {
      log.severe('Study notes failed', e, st);
      error = 'Something went wrong. The logs in Settings have the details.';
    }
    if (!mounted) return;
    setState(() {
      _studyStep = null;
      _studyError = error;
    });
  }

  Future<void> _finishLecture() => _runStudyAction('Starting…', () async {
    final client = await AiClient.fromSettings();
    try {
      final notes = await StudyNotes.make(
        client: client,
        title: widget.getTitle(),
        getNotePath: recorder.getNotePath,
        pageCount: widget.getPageCount(),
        getPageImage: widget.getPageImage,
        transcript: recorder.entries,
        onStep: _setStudyStep,
      );
      if (mounted) setState(() => _studyNotes = notes);
    } finally {
      client.close();
    }
  });

  Future<void> _sharePdf() => _runStudyAction('Making the PDF…', () async {
    final pdf = await StudyNotesPdf.make(
      _studyNotes!,
      addHandwriting: widget.addHandwriting,
    );
    if (!mounted) return;
    await FileManager.exportFile(
      '${widget.getTitle()} study notes.pdf',
      pdf,
      context: context,
    );
  });

  Future<void> _shareMarkdown() => _runStudyAction('Sharing…', () async {
    final transcript = recorder.entries.map((entry) => entry.text).join('\n\n');
    await FileManager.exportFile(
      '${widget.getTitle()} study notes.md',
      utf8.encode(
        transcript.isEmpty
            ? _studyNotes!
            : '$_studyNotes\n---\n\n## Full transcript\n\n$transcript\n',
      ),
      context: context,
    );
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: ColorScheme.of(context).surfaceContainerLow,
      child: ListenableBuilder(
        listenable: Listenable.merge([recorder, SpeechModelStore.progress]),
        builder: (context, _) => Column(
          crossAxisAlignment: .stretch,
          children: [
            _header(context),
            if (_summarizing ||
                _studyStep != null ||
                recorder.state == .starting)
              const LinearProgressIndicator(),
            Expanded(child: _content(context)),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const .only(left: 16, right: 4),
      child: Row(
        children: [
          Expanded(
            child: Text('Lecture', style: TextTheme.of(context).titleMedium),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'AI settings',
            onPressed: () => AiSettingsDialog.show(context),
          ),
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }

  Widget _content(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final textTheme = TextTheme.of(context);
    final entries = recorder.entries;
    final errorStyle = TextStyle(color: colorScheme.error);

    return SelectionArea(
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const .symmetric(horizontal: 16, vertical: 8),
            sliver: SliverList.list(
              children: [
                if (recorder.state == .idle) ..._modelChoice(context),
                if (_hasModel ?? false) _recordButton(context),
                if (recorder.error case final error?)
                  Text(error, style: errorStyle),
                if (entries.isNotEmpty)
                  Padding(
                    padding: const .symmetric(vertical: 8),
                    child: FilledButton.tonalIcon(
                      icon: const Icon(Icons.fast_rewind),
                      label: const Text('Catch me up'),
                      onPressed: _summarizing ? null : _catchUp,
                    ),
                  ),
                if (recorder.state == .idle) ..._studyNotesActions(context),
                if (_summaryError case final error?)
                  Text(error, style: errorStyle),
                if (_summary case final summary?)
                  Card(
                    child: Padding(
                      padding: const .all(16),
                      child: GptMarkdown(
                        summary,
                        style: textTheme.bodyLarge,
                        useDollarSignsForLatex: true,
                        isStreaming: false,
                        autolink: false,
                        html: false,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SliverPadding(
            padding: const .fromLTRB(16, 0, 16, 32),
            // Newest first, so that you can see it without scrolling
            sliver: SliverList.builder(
              itemCount: entries.length,
              itemBuilder: (context, index) {
                final entry = entries[entries.length - 1 - index];
                final time = TimeOfDay.fromDateTime(entry.time).format(context);
                return Padding(
                  padding: const .symmetric(vertical: 4),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: '$time  ', style: textTheme.labelSmall),
                        TextSpan(text: entry.text),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _modelChoice(BuildContext context) {
    final model = stows.speechModel.value;
    final progress = SpeechModelStore.progress.value;
    return [
      SegmentedButton<SpeechModel>(
        segments: [
          for (final model in SpeechModel.values)
            ButtonSegment(value: model, label: Text(model.label)),
        ],
        selected: {model},
        onSelectionChanged: progress != null
            ? null
            : (selected) => _chooseModel(selected.single),
      ),
      const SizedBox(height: 8),
      if (_hasModel == false) ...[
        Text(
          '${model.description}. Download it once '
          '(${(model.totalSize / 1e6).round()} MB, so use Wi-Fi). '
          'After that, speech is turned into text on this device.',
        ),
        const SizedBox(height: 8),
        if (progress != null)
          LinearProgressIndicator(value: progress)
        else
          FilledButton.icon(
            icon: const Icon(Icons.download),
            label: Text('Download ${model.label}'),
            onPressed: _download,
          ),
        if (_downloadFailed)
          Text(
            'The download stopped. Check your Wi-Fi and free space, '
            'then try again.',
            style: TextStyle(color: ColorScheme.of(context).error),
          ),
      ],
    ];
  }

  List<Widget> _studyNotesActions(BuildContext context) {
    final isBusy = _studyStep != null;
    final hasNotes = _studyNotes != null;
    return [
      if (hasNotes)
        Wrap(
          spacing: 8,
          children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.picture_as_pdf),
              label: const Text('Share PDF'),
              onPressed: isBusy ? null : _sharePdf,
            ),
            OutlinedButton(
              onPressed: isBusy ? null : _shareMarkdown,
              child: const Text('Share Markdown'),
            ),
          ],
        ),
      OutlinedButton.icon(
        icon: const Icon(Icons.done_all),
        label: Text(hasNotes ? 'Finish again' : 'Finish lecture'),
        onPressed: isBusy ? null : _finishLecture,
      ),
      if (_studyStep case final step?) Text(step),
      if (_studyError case final error?)
        Text(error, style: TextStyle(color: ColorScheme.of(context).error)),
    ];
  }

  Widget _recordButton(BuildContext context) {
    final (label, icon, onPressed) = switch (recorder.state) {
      .idle => (
        'Record lecture',
        Icons.mic,
        () => recorder.start(stows.speechModel.value),
      ),
      .starting => ('Getting ready…', Icons.mic, null),
      .recording => ('Stop recording', Icons.stop, recorder.stop),
      .paused => ('Paused. Tap to resume', Icons.mic_off, recorder.resume),
      .stopping => ('Finishing the last words…', Icons.stop, null),
    };
    return FilledButton.icon(
      icon: Icon(icon),
      label: Text(label),
      onPressed: onPressed,
    );
  }
}
