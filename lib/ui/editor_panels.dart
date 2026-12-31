part of 'editor_pane.dart';

/// The note's fields, shown above the preview as a compact two-column card.
class _PropertiesCard extends StatelessWidget {
  const _PropertiesCard({required this.properties});

  final Map<String, String> properties;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurface.withValues(alpha: 0.55);
    return Container(
      key: const Key('properties-card'),
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final e in properties.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 120,
                    child: Text(
                      e.key,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: muted, fontSize: 13),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      e.value.isEmpty ? '—' : e.value,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A bounded, clickable preview of an attached image (dropped, attached, or
/// pasted from the clipboard) — tapping it opens [_ImageViewerDialog] with
/// the full-size picture.
class _AttachmentThumbnail extends StatelessWidget {
  const _AttachmentThumbnail({required this.file, required this.alt});

  final File file;
  final String alt;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => showDialog<void>(
          context: context,
          barrierColor: Colors.black87,
          builder: (context) => _ImageViewerDialog(file: file, alt: alt),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 260, maxHeight: 200),
            decoration: BoxDecoration(
              border: Border.all(color: Theme.of(context).dividerColor),
            ),
            child: Image.file(
              file,
              // Decoded at about the size shown: a photo from a phone takes
              // some 50 MB of memory whole.
              cacheWidth: 800,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) => Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(TablerIcons.photoOff, size: 18),
                    const SizedBox(width: 6),
                    Text(alt, style: const TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-size image view opened by tapping an [_AttachmentThumbnail]. Pinch
/// or scroll to zoom, tap the backdrop or the close button to dismiss.
class _ImageViewerDialog extends StatelessWidget {
  const _ImageViewerDialog({required this.file, required this.alt});

  final File file;
  final String alt;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Stack(
        alignment: Alignment.center,
        children: [
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: InteractiveViewer(
              child: Image.file(
                file,
                errorBuilder: (context, error, stack) =>
                    Text(alt, style: const TextStyle(color: Colors.white)),
              ),
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: IconButton.filledTonal(
              icon: const Icon(TablerIcons.x),
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _BacklinksPanel extends StatelessWidget {
  const _BacklinksPanel({required this.note});

  final Note note;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<VaultController>();
    final backlinks = controller.backlinksTo(note.title);
    if (backlinks.isEmpty) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Divider(height: 1),
        ExpansionTile(
          dense: true,
          trailing: const _ExpandChevron(),
          title: Text(
            tr('Backlinks ({count})', {'count': backlinks.length}),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          children: [
            for (final n in backlinks)
              ListTile(
                dense: true,
                leading: const Icon(TablerIcons.arrowLeft, size: 16),
                title: Text(n.title),
                onTap: () => controller.select(n),
              ),
          ],
        ),
      ],
    );
  }
}

class _AttachmentCard extends StatelessWidget {
  const _AttachmentCard({
    required this.name,
    required this.store,
    required this.onDelete,
  });

  final String name;
  final AttachmentStore store;
  final VoidCallback onDelete;

  static const _imageExts = {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'};

  IconData get _typeIcon {
    final ext = name.contains('.')
        ? name.substring(name.lastIndexOf('.')).toLowerCase()
        : '';
    if (_imageExts.contains(ext)) return TablerIcons.photo;
    if (ext == '.pdf') return TablerIcons.fileTypePdf;
    if ({'.mp3', '.wav', '.ogg'}.contains(ext)) return TablerIcons.music;
    if ({'.mp4', '.mkv', '.avi'}.contains(ext)) return TablerIcons.movie;
    if ({'.zip', '.rar', '.7z'}.contains(ext)) return TablerIcons.fileZip;
    return TablerIcons.file;
  }

  Future<void> _download(BuildContext context) async {
    final location = await getSaveLocation(suggestedName: name);
    if (location == null) return; // user cancelled the picker
    final path = await store.saveAs(name, location.path);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Saved: {path}', {'path': path}))),
      );
    }
  }

  Future<String> _sizeLabel() async {
    try {
      final bytes = await File(store.pathOf(name)).length();
      if (bytes < 1024) return '$bytes B';
      if (bytes < 1024 * 1024) {
        return '${(bytes / 1024).toStringAsFixed(2)} KB';
      }
      return '${(bytes / 1024 / 1024).toStringAsFixed(2)} MB';
    } on IOException {
      return tr('the file is missing');
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Material(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => store.open(name),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: accent.withValues(alpha: 0.25)),
            ),
            child: Row(
              children: [
                Icon(_typeIcon, size: 22, color: accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      FutureBuilder<String>(
                        future: _sizeLabel(),
                        builder: (context, snap) => Text(
                          snap.data ?? '…',
                          style: TextStyle(
                            fontSize: 10,
                            color: Colors.grey.shade500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(TablerIcons.paperclip, size: 18, color: accent),
                PopupMenuButton<String>(
                  tooltip: tr('Attachment menu'),
                  icon: const Icon(TablerIcons.dots, size: 18),
                  onSelected: (v) => switch (v) {
                    'open' => store.open(name),
                    'download' => _download(context),
                    'delete' => onDelete(),
                    _ => null,
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(value: 'open', child: Text(tr('Open'))),
                    PopupMenuItem(
                      value: 'download',
                      child: Text(tr('Download')),
                    ),
                    PopupMenuItem(value: 'delete', child: Text(tr('Delete'))),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AttachmentsPanel extends StatelessWidget {
  const _AttachmentsPanel({
    required this.note,
    required this.onAttach,
    required this.onDeleted,
  });

  final Note note;
  final VoidCallback onAttach;

  /// Called after a file is physically deleted, with its name, so the
  /// caller can strip its markdown link from the live editor text.
  final void Function(String name) onDeleted;

  /// Names found in each note's text, looked for once.
  static final _names = Expando<List<String>>();

  @override
  Widget build(BuildContext context) {
    final names = _names[note] ??= AttachmentStore.referencedIn(note.body);
    if (names.isEmpty) return const SizedBox.shrink();
    final controller = context.read<VaultController>();
    final store = AttachmentStore(controller.vaultRoot!);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Divider(height: 1),
        ExpansionTile(
          dense: true,
          trailing: const _ExpandChevron(),
          title: Text(
            tr('Attachments ({count})', {'count': names.length}),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          children: [
            for (final name in names)
              _AttachmentCard(
                name: name,
                store: store,
                onDelete: () => _confirmDelete(context, store, name),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(
                  icon: const Icon(TablerIcons.paperclip, size: 18),
                  label: Text(tr('Attach file')),
                  onPressed: onAttach,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    AttachmentStore store,
    String name,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Delete "{name}"?', {'name': name})),
        content: Text(
          tr(
            'The file will be removed from the attachments folder and its '
            'link removed from the note.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Delete')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await store.delete(name);
    onDeleted(name);
  }
}

/// What a secret note shows until its text is asked for.
class _SecretCover extends StatelessWidget {
  const _SecretCover({required this.onShow});

  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.6);
    return Center(
      key: const Key('secret-cover'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(TablerIcons.lock, size: 32, color: muted),
          const SizedBox(height: 8),
          Text(tr('This note is secret'), style: TextStyle(color: muted)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('secret-show'),
            icon: const Icon(TablerIcons.eye, size: 18),
            label: Text(tr('Show')),
            onPressed: onShow,
          ),
        ],
      ),
    );
  }
}

/// Under the text: words, when the note last changed, its tags. A narrow
/// card keeps the word count and the button.
class _NoteFooter extends StatelessWidget {
  const _NoteFooter({required this.note, required this.onAddTag});

  final Note note;
  final VoidCallback onAddTag;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted =
        theme.extension<ShellStyle>()?.muted ??
        theme.colorScheme.onSurface.withValues(alpha: 0.6);
    final style = TextStyle(fontSize: 12, color: muted);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 520;
        final words = tr('{count} words', {'count': note.wordCount});
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  wide
                      ? '$words  ·  ${tr('Last change: {date}', {'date': noteStampLabel(note.modified, DateTime.now())})}'
                      : words,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
              if (wide)
                for (final t in note.tags.take(4))
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Text(
                      '#$t',
                      style: style.copyWith(color: theme.colorScheme.primary),
                    ),
                  ),
              if (box.maxWidth >= 260)
                TextButton(
                  key: const Key('footer-add-tag'),
                  style: TextButton.styleFrom(
                    textStyle: const TextStyle(fontSize: 12),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onAddTag,
                  child: Text(tr('+ Add tag')),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The save state beside the title: an icon, and words where there is room.
class _SaveStatus extends StatelessWidget {
  const _SaveStatus({required this.status, required this.words});

  /// Its own signal: the first letter typed changes this icon, and nothing
  /// else in the window has to be drawn again for it.
  final ValueListenable<SaveStatus> status;
  final bool words;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: status,
    builder: (context, now, _) => _icon(context, now),
  );

  Widget _icon(BuildContext context, SaveStatus now) {
    final (:dirty, :error) = now;
    final scheme = Theme.of(context).colorScheme;
    final (label, tip, icon, color) = error != null
        ? (
            tr('Save failed'),
            '$error\n${tr('Retrying…')}',
            TablerIcons.alertCircle,
            scheme.error,
          )
        : dirty
        ? (
            tr('Saving…'),
            tr('Saving…'),
            TablerIcons.refresh,
            scheme.onSurfaceVariant,
          )
        : (
            tr('Saved'),
            tr('Saved'),
            TablerIcons.circleCheckFilled,
            scheme.primary,
          );
    return Tooltip(
      message: tip,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          if (words) ...[
            const SizedBox(width: 3),
            Text(label, style: TextStyle(fontSize: 12, color: color)),
          ],
        ],
      ),
    );
  }
}

/// The open and closed arrow of an [ExpansionTile], in the app's own icons.
class _ExpandChevron extends StatelessWidget {
  const _ExpandChevron();

  @override
  Widget build(BuildContext context) => Icon(
    ExpansibleController.of(context).isExpanded
        ? TablerIcons.chevronUp
        : TablerIcons.chevronDown,
    size: 20,
  );
}
