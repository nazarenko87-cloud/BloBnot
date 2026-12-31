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
            icon: Icon(reading ? TablerIcons.pencil : TablerIcons.eye),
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
      icon: const Icon(TablerIcons.dotsVertical),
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
          pinned ? TablerIcons.pinFilled : TablerIcons.pin,
          pinned ? tr('Unpin') : tr('Pin'),
        ),
        item('find', TablerIcons.search, tr('Find in note')),
        item('rename', TablerIcons.edit, tr('Rename')),
        item('move', TablerIcons.folderSymlink, tr('Move to folder…')),
        item('glyph', TablerIcons.moodSmile, tr('Set glyph…')),
        const PopupMenuDivider(),
        item('html', TablerIcons.code, tr('Export HTML')),
        item('pdf', TablerIcons.fileTypePdf, tr('Export PDF')),
        item('ai', TablerIcons.robot, tr('Copy AI context')),
        item('path', TablerIcons.copy, tr('Copy the file path')),
        const PopupMenuDivider(),
        item('archive', TablerIcons.archive, tr('Archive')),
        item('delete', TablerIcons.trash, tr('Delete')),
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
