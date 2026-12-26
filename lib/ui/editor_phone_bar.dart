part of 'editor_pane.dart';

/// The one bar over a note that fills a phone's screen: back, title, saved
/// or not, read / write, reminder, and everything else in a single menu.
extension _PhoneBar on _EditorPaneState {
  Widget _phoneBar(
    BuildContext context,
    VaultController controller,
    Note note,
  ) {
    final reading = _mode == ViewMode.preview;
    return SizedBox(
      height: kToolbarHeight + MediaQuery.paddingOf(context).top,
      child: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            Flexible(
              child: Text(
                note.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
            _SaveStatus(status: controller.saveStatus, words: false),
          ],
        ),
        actions: [
          IconButton(
            key: const Key('phone-mode'),
            tooltip: reading ? tr('Edit (Ctrl+E)') : tr('Read (Ctrl+E)'),
            icon: Icon(
              reading ? Icons.edit_outlined : Icons.visibility_outlined,
            ),
            onPressed: toggleReading,
          ),
          _reminderMenu(context, controller, note, iconSize: 24),
          _phoneMenu(context, controller, note),
        ],
      ),
    );
  }

  Widget _phoneMenu(
    BuildContext context,
    VaultController controller,
    Note note,
  ) {
    final pinned = controller.isPinned(note.title);
    PopupMenuItem<String> item(String value, IconData icon, String label) =>
        _EditorPaneState._menuItem(value, icon, label);
    return PopupMenuButton<String>(
      key: const Key('note-menu'),
      tooltip: tr('More'),
      onSelected: (v) => _onPhoneMenu(context, controller, note, v),
      itemBuilder: (context) => [
        PopupMenuItem(
          enabled: false,
          height: 36,
          child: Text(
            tr('{n} words · {m} min', {
              'n': note.wordCount,
              'm': note.readMinutes,
            }),
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        item(
          'pin',
          pinned ? Icons.push_pin : Icons.push_pin_outlined,
          pinned ? tr('Unpin') : tr('Pin'),
        ),
        item('find', Icons.search, tr('Find in note')),
        item('rename', Icons.edit_note, tr('Rename')),
        item('move', Icons.drive_file_move_outlined, tr('Move to folder…')),
        item('glyph', Icons.emoji_emotions_outlined, tr('Set glyph…')),
        const PopupMenuDivider(),
        item('html', Icons.code, tr('Export HTML')),
        item('pdf', Icons.picture_as_pdf_outlined, tr('Export PDF')),
        item('ai', Icons.smart_toy_outlined, tr('Copy AI context')),
        item('path', Icons.copy, tr('Copy the file path')),
        const PopupMenuDivider(),
        item('archive', Icons.archive_outlined, tr('Archive')),
        item('delete', Icons.delete_outline, tr('Delete')),
      ],
    );
  }

  Future<void> _onPhoneMenu(
    BuildContext context,
    VaultController controller,
    Note note,
    String action,
  ) async {
    switch (action) {
      case 'pin':
        await controller.togglePin(note.title);
      case 'find':
        _openFind();
      case 'rename':
        await renameNoteWithDialog(context, note);
      case 'move':
        await moveNoteWithDialog(context, note);
      case 'glyph':
        await showGlyphPicker(context, note);
      case 'html':
        await _export(context, note, ExportService.toHtml);
      case 'pdf':
        await _export(context, note, ExportService.toPdf);
      case 'ai':
        await _copyAiContext(context, note);
      case 'path':
        await _copyPath(context, note);
      case 'archive':
        unawaited(archiveNote(context, note));
        Navigator.of(context).pop();
      case 'delete':
        final navigator = Navigator.of(context);
        final before = controller.notes.length;
        await deleteNote(context, note);
        if (controller.notes.length < before) navigator.pop();
    }
  }

  Future<void> _copyPath(BuildContext context, Note note) async {
    await Clipboard.setData(ClipboardData(text: note.path));
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(tr('Path copied'))));
  }
}
