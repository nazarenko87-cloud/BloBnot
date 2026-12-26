import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/tr.dart';
import '../models/note.dart';
import '../state/vault_controller.dart';

// Note actions shared by the desktop note list and the phone home screen.

/// Pick an emoji glyph for a note (or clear it).
Future<void> showGlyphPicker(BuildContext context, Note note) async {
  final controller = context.read<VaultController>();
  final ctrl = TextEditingController(text: controller.glyphFor(note) ?? '');
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('Glyph for "{title}"', {'title': note.title})),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: ctrl,
            autofocus: true,
            maxLength: 4,
            decoration: InputDecoration(
              hintText: tr('Paste an emoji, e.g. 🚀'),
            ),
          ),
          Wrap(
            spacing: 6,
            children: [
              for (final e in ['📌', '🚀', '💡', '📞', '💰', '🔥', '⭐', '🧠'])
                InkWell(
                  onTap: () => Navigator.pop(context, e),
                  child: Text(e, style: const TextStyle(fontSize: 22)),
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, ''),
          child: Text(tr('Clear')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, ctrl.text.trim()),
          child: Text(tr('Save')),
        ),
      ],
    ),
  );
  if (result == null) return;
  await controller.setNoteGlyph(note.title, result.isEmpty ? null : result);
}

/// Moves a note to the archive; a snack bar tells when that failed.
Future<void> archiveNote(BuildContext context, Note note) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await context.read<VaultController>().archiveNote(note);
  } on Exception catch (e) {
    messenger?.showSnackBar(
      SnackBar(content: Text(tr('Could not archive: {error}', {'error': e}))),
    );
  }
}

/// Moves a note to the trash; a snack bar offers to take it back.
Future<void> deleteNote(BuildContext context, Note note) async {
  final controller = context.read<VaultController>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final name = await controller.deleteNote(note);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(tr('"{title}" is in the trash', {'title': note.title})),
        duration: const Duration(seconds: 6),
        action: name == null
            ? null
            : SnackBarAction(
                label: tr('Undo'),
                onPressed: () => controller.undoDelete(name),
              ),
      ),
    );
  } on Exception catch (e) {
    messenger?.showSnackBar(
      SnackBar(content: Text(tr('Could not delete: {error}', {'error': e}))),
    );
  }
}

/// Ask for a new name. Returns the trimmed text, or null when cancelled
/// or left unchanged.
Future<String?> askNewName(
  BuildContext context, {
  required String title,
  required String current,
}) async {
  final ctrl = TextEditingController(text: current)
    ..selection = TextSelection(baseOffset: 0, extentOffset: current.length);
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const Key('rename-dialog-field'),
        controller: ctrl,
        autofocus: true,
        maxLength: 120,
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, ctrl.text),
          child: Text(tr('Rename')),
        ),
      ],
    ),
  );
  final name = result?.trim();
  if (name == null || name.isEmpty || name == current) return null;
  return name;
}

/// Rename a note, reporting a failure in a snack bar.
Future<void> renameNoteWithDialog(BuildContext context, Note note) async {
  final name = await askNewName(
    context,
    title: tr('Rename note'),
    current: note.title,
  );
  if (name == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await context.read<VaultController>().renameNote(note, name);
  } on Exception catch (e) {
    messenger?.showSnackBar(
      SnackBar(content: Text(tr('Rename failed: {error}', {'error': e}))),
    );
  }
}
