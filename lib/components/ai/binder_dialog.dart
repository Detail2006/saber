import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/data/ai/note_organizer.dart';
import 'package:saber/data/prefs.dart';

/// Sets up the semester's binder and the classes in it.
class BinderDialog extends StatefulWidget {
  const new({super.key});

  static Future<void> show(BuildContext context) => showDialog<void>(
    context: context,
    builder: (context) => const BinderDialog(),
  );

  @override
  State<BinderDialog> createState() => _BinderDialogState();
}

class _BinderDialogState extends State<BinderDialog> {
  late final _binder = TextEditingController(text: stows.binderName.value);
  late final _classes = TextEditingController(text: stows.classList.value);
  late var _autoOrganize = stows.autoOrganize.value;

  Future<void> _save() async {
    stows.binderName.value = NoteOrganizer.cleanFolderName(_binder.text);
    stows.classList.value = _classes.text.trim();
    stows.autoOrganize.value = _autoOrganize;
    await NoteOrganizer.createFolders();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AdaptiveAlertDialog(
      title: const Text('Binder and classes'),
      content: SingleChildScrollView(
        child: Material(
          type: .transparency,
          child: Column(
            mainAxisSize: .min,
            spacing: 16,
            children: [
              TextField(
                controller: _binder,
                decoration: const InputDecoration(
                  labelText: 'Binder',
                  hintText: 'Spring 2027',
                ),
              ),
              TextField(
                controller: _classes,
                minLines: 4,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'Classes, one per line',
                  hintText: 'ECEN 314: Signals and Systems',
                  helperText: 'What comes after the colon helps the AI choose.',
                  helperMaxLines: 2,
                  alignLabelWithHint: true,
                ),
              ),
              SwitchListTile(
                contentPadding: .zero,
                title: const Text('File new notes by class'),
                subtitle: const Text(
                  'When you close a note that is not in a folder, its first '
                  'page is sent to a local TAMU model to find its class.',
                ),
                value: _autoOrganize,
                onChanged: (value) => setState(() => _autoOrganize = value),
              ),
            ],
          ),
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        CupertinoDialogAction(
          onPressed: _save,
          child: Text(MaterialLocalizations.of(context).saveButtonLabel),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _binder.dispose();
    _classes.dispose();
    super.dispose();
  }
}
