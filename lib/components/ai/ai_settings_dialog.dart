import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/components/theming/adaptive_text_field.dart';
import 'package:saber/data/prefs.dart';

/// Lets the user enter their API key and choose which models to use.
class AiSettingsDialog extends StatefulWidget {
  const new({super.key});

  /// Returns true if the settings were saved.
  static Future<bool> show(BuildContext context) async {
    await stows.aiApiKey.waitUntilRead();
    if (!context.mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (context) => const AiSettingsDialog(),
        ) ??
        false;
  }

  @override
  State<AiSettingsDialog> createState() => _AiSettingsDialogState();
}

class _AiSettingsDialogState extends State<AiSettingsDialog> {
  late final _apiKey = TextEditingController(text: stows.aiApiKey.value);
  late final _baseUrl = TextEditingController(text: stows.aiBaseUrl.value);
  late final _model = TextEditingController(text: stows.aiModel.value);
  late final _backupModel = TextEditingController(
    text: stows.aiBackupModel.value,
  );

  void _save() {
    stows.aiApiKey.value = _apiKey.text.trim();
    stows.aiBaseUrl.value = _baseUrl.text.trim();
    stows.aiModel.value = _model.text.trim();
    stows.aiBackupModel.value = _backupModel.text.trim();
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return AdaptiveAlertDialog(
      title: const Text('AI notes'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            const Text(
              'Your key is kept in encrypted storage on this device. '
              'Pages you read are sent to the server below.',
            ),
            AdaptiveTextField(
              controller: _apiKey,
              placeholder: 'API key',
              isPassword: true,
              focusOrder: const NumericFocusOrder(1),
            ),
            AdaptiveTextField(
              controller: _baseUrl,
              placeholder: 'Server address',
              keyboardType: .url,
              focusOrder: const NumericFocusOrder(2),
            ),
            AdaptiveTextField(
              controller: _model,
              placeholder: 'Model',
              focusOrder: const NumericFocusOrder(3),
            ),
            AdaptiveTextField(
              controller: _backupModel,
              placeholder: 'Backup model',
              focusOrder: const NumericFocusOrder(4),
            ),
          ],
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(false),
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
    _apiKey.dispose();
    _baseUrl.dispose();
    _model.dispose();
    _backupModel.dispose();
    super.dispose();
  }
}
