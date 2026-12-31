import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/note.dart';
import '../../state/vault_controller.dart';
import '../editor_pane.dart';
import '../folder_picker.dart';
import '../tabler_icons.dart';

// Full-screen pages the phone home screen pushes. Each has a back arrow in
// its app bar, and the system back gesture returns to the notes too.

/// Push any view (hot tasks, dashboard, table…) as its own page.
Future<void> pushMobilePage(
  BuildContext context, {
  required String title,
  required Widget body,
  Key? key,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (context) => Scaffold(
      key: key,
      appBar: AppBar(title: Text(title)),
      body: SafeArea(top: false, child: body),
    ),
  ),
);

/// Open [note] in the editor on its own page.
Future<void> openNoteScreen(BuildContext context, Note note) {
  context.read<VaultController>().select(note);
  return Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const MobileNoteScreen()));
}

/// The editor for the selected note, with a back arrow to the list.
class MobileNoteScreen extends StatelessWidget {
  const MobileNoteScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<VaultController>();
    return PopScope(
      // Write the last keystrokes now rather than after the typing pause.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) unawaited(controller.flushPendingSave());
      },
      child: Scaffold(
        key: const Key('mobile-note-screen'),
        // The editor brings its own bar; without a note there is only "back".
        appBar: controller.current == null ? AppBar() : null,
        body: const SafeArea(top: false, child: EditorPane(asPage: true)),
      ),
    );
  }
}

/// Keep-style quick capture: a title and the text, saved on the way back.
/// Nothing typed — nothing created. The page stays open until the note is on
/// disk: a failed write must not take the text with it.
class QuickNoteScreen extends StatefulWidget {
  const QuickNoteScreen({super.key, this.project});

  /// Folder offered for the note (the one the list is filtered to).
  final String? project;

  @override
  State<QuickNoteScreen> createState() => _QuickNoteScreenState();
}

class _QuickNoteScreenState extends State<QuickNoteScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  bool _saving = false;
  late String _folder = widget.project ?? '';

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  /// Longest title taken from the first line of the text.
  static const _maxDerivedTitle = 60;

  /// Saves the note, then leaves the page; on failure asks what to do.
  Future<void> _saveAndClose(VaultController controller) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _save(controller);
    } catch (e) {
      // Any failure at all (disk, Android folder access, timeout) keeps the
      // text on screen.
      if (!mounted) return;
      setState(() => _saving = false);
      if (!await _confirmDiscard(e)) return;
    }
    // pop(), unlike maybePop(), is not held back by the PopScope below.
    if (mounted) Navigator.of(context).pop();
  }

  /// True when the user gives the unsaved text up.
  Future<bool> _confirmDiscard(Object error) async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const Key('quick-save-failed'),
        title: Text(tr('Save failed')),
        content: SingleChildScrollView(
          child: Text(
            tr('Could not create the note: {error}', {'error': error}),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Discard note')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Keep editing')),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  Future<void> _save(VaultController controller) async {
    final text = _body.text.trimRight();
    var title = _title.text.trim();
    if (title.isEmpty && text.trim().isEmpty) return;
    if (title.isEmpty) {
      final first = text.trimLeft().split('\n').first.trim();
      title = first.length > _maxDerivedTitle
          ? first.substring(0, _maxDerivedTitle).trim()
          : first;
    }
    final folder = _folder.isEmpty ? null : _folder;
    // Settle the final title first so the heading matches the file name.
    final unique = controller.uniqueNoteTitle(title, subfolder: folder);
    await controller.createNote(
      unique,
      subfolder: folder,
      body: text.isEmpty ? null : '# $unique\n\n$text\n',
    );
  }

  Future<void> _chooseFolder() async {
    final folder = await pickFolder(
      context,
      title: tr('Folder for the note'),
      current: _folder,
    );
    if (folder != null && mounted) setState(() => _folder = folder);
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.read<VaultController>();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_saveAndClose(controller));
      },
      child: Scaffold(
        key: const Key('quick-note-screen'),
        appBar: AppBar(
          title: Text(tr('New note')),
          actions: [
            IconButton(
              key: const Key('quick-done'),
              tooltip: tr('Save'),
              icon: const Icon(TablerIcons.check),
              onPressed: _saving ? null : () => _saveAndClose(controller),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: ActionChip(
                    key: const Key('quick-folder'),
                    avatar: const Icon(TablerIcons.folder, size: 18),
                    label: Text(
                      '${tr('Folder')}: ${folderLabel(_folder)}',
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: _saving ? null : _chooseFolder,
                  ),
                ),
                TextField(
                  key: const Key('quick-title'),
                  controller: _title,
                  readOnly: _saving,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: InputDecoration(
                    hintText: tr('Title'),
                    border: InputBorder.none,
                  ),
                ),
                Expanded(
                  child: TextField(
                    key: const Key('quick-body'),
                    controller: _body,
                    readOnly: _saving,
                    autofocus: true,
                    expands: true,
                    maxLines: null,
                    textAlignVertical: TextAlignVertical.top,
                    textCapitalization: TextCapitalization.sentences,
                    keyboardType: TextInputType.multiline,
                    decoration: InputDecoration(
                      hintText: tr('Note'),
                      border: InputBorder.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
