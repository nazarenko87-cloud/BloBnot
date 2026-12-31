import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/tr.dart';
import '../models/note.dart';
import '../state/vault_controller.dart';
import 'tabler_icons.dart';

/// A folder's name for the user; '' is the vault's root.
String folderLabel(String folder) =>
    folder.isEmpty ? tr('Root folder') : folder;

/// Asks for a folder, [current] being ticked. A new one can be made on the
/// spot. Returns '' for the vault's root, null when cancelled.
Future<String?> pickFolder(
  BuildContext context, {
  required String title,
  required String current,
}) => showDialog<String>(
  context: context,
  builder: (context) {
    final controller = context.watch<VaultController>();
    return AlertDialog(
      key: const Key('folder-picker'),
      title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
      contentPadding: const EdgeInsets.symmetric(vertical: 12),
      content: SizedBox(
        width: 360,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final folder in ['', ...controller.projects])
              ListTile(
                key: Key('pick-folder-$folder'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                leading: Icon(
                  folder.isEmpty ? TablerIcons.home : TablerIcons.folder,
                ),
                title: Text(
                  folderLabel(folder),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                selected: folder == current,
                trailing: folder == current
                    ? const Icon(TablerIcons.check)
                    : null,
                onTap: () => Navigator.pop(context, folder),
              ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          key: const Key('pick-folder-new'),
          icon: const Icon(TablerIcons.folderPlus),
          label: Text(tr('New folder')),
          onPressed: () async {
            final made = await newFolderWithDialog(context);
            if (made != null && context.mounted) Navigator.pop(context, made);
          },
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel')),
        ),
      ],
    );
  },
);

/// Asks for a name and makes the folder. Returns its name, or null when
/// cancelled or when it could not be made (a snack bar tells why).
Future<String?> newFolderWithDialog(BuildContext context) async {
  final ctrl = TextEditingController();
  final name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('New folder')),
      content: TextField(
        key: const Key('new-folder-name'),
        controller: ctrl,
        autofocus: true,
        decoration: InputDecoration(hintText: tr('Folder name')),
        onSubmitted: (v) => Navigator.pop(context, v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, ctrl.text.trim()),
          child: Text(tr('Create')),
        ),
      ],
    ),
  );
  if (name == null || name.isEmpty || !context.mounted) return null;
  final messenger = ScaffoldMessenger.maybeOf(context);
  Object error = name;
  try {
    final made = await context.read<VaultController>().createProject(name);
    if (made != null) return made;
  } on Exception catch (e) {
    error = e;
  }
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        tr('Could not create the folder: {error}', {'error': error}),
      ),
    ),
  );
  return null;
}

/// Asks where [note] should go and moves it there; a snack bar tells the
/// outcome.
Future<void> moveNoteWithDialog(BuildContext context, Note note) async {
  final controller = context.read<VaultController>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final current = controller.projectOf(note);
  final folder = await pickFolder(
    context,
    title: tr('Move "{title}" to', {'title': note.title}),
    current: current,
  );
  if (folder == null || folder == current) return;
  String text;
  try {
    await controller.moveNote(note, folder);
    text = tr('Moved to "{folder}"', {'folder': folderLabel(folder)});
  } on Exception catch (e) {
    text = tr('Could not move: {error}', {'error': e});
  }
  messenger?.showSnackBar(SnackBar(content: Text(text)));
}
