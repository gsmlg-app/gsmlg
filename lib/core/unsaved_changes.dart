import 'package:app_locale/app_locale.dart';
import 'package:flutter/material.dart';

enum _UnsavedChoice { save, discard, cancel }

Future<bool> confirmUnsavedChanges(
  BuildContext context, {
  required Future<bool> Function() save,
  VoidCallback? discard,
  String? name,
}) async {
  final l10n = context.l10n;
  final choice = await showDialog<_UnsavedChoice>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.editorConfirmTitle),
      content: Text(
        name == null
            ? l10n.editorConfirmMessage
            : '$name\n\n${l10n.editorConfirmMessage}',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, _UnsavedChoice.cancel),
          child: Text(l10n.editorCancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _UnsavedChoice.discard),
          child: Text(l10n.editorDiscard),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _UnsavedChoice.save),
          child: Text(l10n.editorSave),
        ),
      ],
    ),
  );
  if (!context.mounted) return false;
  if (choice == _UnsavedChoice.save) return save();
  if (choice == _UnsavedChoice.discard) {
    discard?.call();
    return true;
  }
  return false;
}
