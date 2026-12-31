import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/tr.dart';
import '../main.dart' show WindowFrame, kAppVersion;
import '../services/backup_service.dart';
import '../services/vault_picker.dart';
import '../state/vault_controller.dart';
import 'theme.dart';
import 'tabler_icons.dart';

/// Settings as a page of its own: a list of sections on the left, the
/// chosen section as cards on the right. (The name is kept from the time it
/// was a dialog.)
Future<void> showSettingsDialog(BuildContext context) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => const WindowFrame(child: _SettingsPage()),
    ),
  );
}

enum _Tab {
  look('Appearance', TablerIcons.palette),
  editor('Editor', TablerIcons.edit),
  storage('Notes storage', TablerIcons.folder),
  security('Security', TablerIcons.lock),
  about('About', TablerIcons.infoCircle);

  const _Tab(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _SettingsPage extends StatefulWidget {
  const _SettingsPage();

  @override
  State<_SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<_SettingsPage> {
  _Tab _tab = _Tab.look;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      key: const Key('settings-page'),
      body: SafeArea(
        child: Column(
          children: [
            _header(context),
            Divider(height: 1, color: scheme.outlineVariant),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final narrow = box.maxWidth < 760;
                  final content = _content(context);
                  if (narrow) {
                    return Column(
                      children: [
                        SizedBox(
                          height: 52,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            children: [
                              for (final t in _Tab.values)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    avatar: Icon(t.icon, size: 16),
                                    label: Text(tr(t.label)),
                                    selected: _tab == t,
                                    showCheckmark: false,
                                    onSelected: (_) => setState(() => _tab = t),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Expanded(child: content),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 20, 0, 20),
                        child: _nav(context),
                      ),
                      Expanded(child: content),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        children: [
          OutlinedButton.icon(
            key: const Key('settings-back'),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              side: BorderSide(color: scheme.outlineVariant),
            ),
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(TablerIcons.arrowLeft, size: 17),
            label: Text(tr('Back')),
          ),
          const SizedBox(width: 14),
          Icon(TablerIcons.settingsFilled, color: scheme.primary),
          const SizedBox(width: 10),
          Text(
            tr('Settings'),
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _nav(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 240,
      padding: const EdgeInsets.all(10),
      decoration: _cardDecoration(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final t in _Tab.values) ...[
            if (t == _Tab.about)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Divider(height: 1, color: scheme.outlineVariant),
              ),
            Material(
              color: _tab == t
                  ? scheme.primary.withValues(alpha: 0.14)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _tab = t),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        t.icon,
                        size: 20,
                        color: _tab == t ? scheme.primary : null,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          tr(t.label),
                          style: TextStyle(
                            fontWeight: _tab == t
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: _tab == t ? scheme.primary : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _content(BuildContext context) {
    final controller = context.watch<VaultController>();
    final cards = switch (_tab) {
      _Tab.look => _look(context, controller),
      _Tab.editor => _editor(context, controller),
      _Tab.storage => _storage(context, controller),
      _Tab.security => _security(context),
      _Tab.about => _about(context),
    };
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 920),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(
                tr(_tab.label),
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            ...cards,
          ],
        ),
      ),
    );
  }

  // ── Sections ──────────────────────────────────────────────────────────

  List<Widget> _look(BuildContext context, VaultController controller) {
    final s = controller.settings;
    final style = styleById(s.themeStyle);
    final phone = MediaQuery.sizeOf(context).width < kMobileBreakpoint;
    return [
      _Card(
        title: tr('Layout'),
        icon: TablerIcons.layout,
        rows: [
          // A phone has one layout of its own.
          if (!phone)
            _Row(
              icon: TablerIcons.layoutDashboard,
              title: tr('Window layout'),
              subtitle: switch (s.layout) {
                'columns' => tr(
                  'Folders, notes with their first line, the open note.',
                ),
                'horizontal' => tr(
                  'Views and search in a top bar; folders and tags, notes, '
                  'the open note.',
                ),
                _ => tr('Icon rail, notes grouped by folder, tabs on top.'),
              },
              trailing: SegmentedButton<String>(
                key: const Key('setting-layout'),
                segments: [
                  ButtonSegment(
                    value: 'columns',
                    icon: Icon(TablerIcons.columns3, size: 16),
                    label: Text(tr('Three columns')),
                  ),
                  ButtonSegment(
                    value: 'classic',
                    icon: Icon(TablerIcons.layoutSidebarRight, size: 16),
                    label: Text(tr('Classic')),
                  ),
                  ButtonSegment(
                    value: 'horizontal',
                    icon: Icon(TablerIcons.appWindow, size: 16),
                    label: Text(tr('Horizontal')),
                  ),
                ],
                selected: {s.layout},
                showSelectedIcon: false,
                onSelectionChanged: (v) => controller.setTheme(layout: v.first),
              ),
            ),
          _Row(
            icon: TablerIcons.world,
            title: tr('Language'),
            subtitle: tr(
              'Saved with the vault, so it follows it to other PCs.',
            ),
            trailing: DropdownButton<String>(
              icon: const Icon(TablerIcons.chevronDown, size: 18),
              key: const Key('setting-language'),
              value: s.language,
              underline: const SizedBox.shrink(),
              items: [
                DropdownMenuItem(
                  value: 'system',
                  child: Text(tr('As on this computer')),
                ),
                const DropdownMenuItem(value: 'en', child: Text('English')),
                const DropdownMenuItem(value: 'ru', child: Text('Русский')),
                const DropdownMenuItem(value: 'uk', child: Text('Українська')),
              ],
              onChanged: (v) => controller.setTheme(language: v),
            ),
          ),
        ],
      ),
      _Card(
        title: tr('Theme'),
        icon: TablerIcons.brush,
        rows: [
          _Row(
            icon: TablerIcons.brightnessHalf,
            title: tr('Colour mode'),
            subtitle: tr(
              'Saved with the vault, so it follows it to other PCs.',
            ),
            trailing: _modePicker(controller, asList: phone),
          ),
          _Row(
            icon: TablerIcons.colorSwatch,
            title: tr('Theme style'),
            below: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final st in kThemeStyles)
                  if (st.lightPane != null)
                    _StyleSwatch(
                      style: st,
                      selected: s.themeStyle == st.id,
                      onTap: () => controller.setTheme(style: st.id),
                    ),
              ],
            ),
          ),
          _Row(
            icon: TablerIcons.history,
            title: tr('Other styles'),
            below: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final st in kThemeStyles)
                  if (st.lightPane == null)
                    _StyleSwatch(
                      style: st,
                      selected: s.themeStyle == st.id,
                      onTap: () => controller.setTheme(style: st.id),
                    ),
              ],
            ),
          ),
          // Only the older styles take a chosen accent.
          if (style.fixedAccent == null && !style.flat)
            _Row(
              icon: TablerIcons.circle,
              title: tr('Accent colour'),
              below: Wrap(
                spacing: 8,
                children: [
                  for (var i = 0; i < kAccents.length; i++)
                    InkWell(
                      borderRadius: BorderRadius.circular(99),
                      onTap: () => controller.setTheme(accent: i),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: kAccents[i],
                          shape: BoxShape.circle,
                          border: s.accentIndex == i
                              ? Border.all(width: 3, color: Colors.white)
                              : null,
                        ),
                        child: s.accentIndex == i
                            ? const Icon(
                                TablerIcons.check,
                                size: 16,
                                color: Colors.black87,
                              )
                            : null,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    ];
  }

  /// Light or dark: side by side, or a list where the names do not fit.
  Widget _modePicker(VaultController controller, {required bool asList}) {
    final mode = controller.settings.themeMode;
    final choices = [
      ('system', TablerIcons.settingsAutomation, tr('System')),
      ('light', TablerIcons.sunFilled, tr('Light')),
      ('dark', TablerIcons.moonFilled, tr('Dark')),
    ];
    if (asList) {
      return DropdownButton<String>(
        icon: const Icon(TablerIcons.chevronDown, size: 18),
        key: const Key('setting-mode'),
        value: mode,
        underline: const SizedBox.shrink(),
        items: [
          for (final (value, _, label) in choices)
            DropdownMenuItem(value: value, child: Text(label)),
        ],
        onChanged: (v) => controller.setTheme(mode: v),
      );
    }
    return SegmentedButton<String>(
      key: const Key('setting-mode'),
      segments: [
        for (final (value, icon, label) in choices)
          ButtonSegment(
            value: value,
            icon: Icon(icon, size: 16),
            label: Text(label),
          ),
      ],
      selected: {mode},
      showSelectedIcon: false,
      onSelectionChanged: (v) => controller.setTheme(mode: v.first),
    );
  }

  List<Widget> _editor(BuildContext context, VaultController controller) {
    final s = controller.settings;
    return [
      _Card(
        title: tr('Reading and writing'),
        icon: TablerIcons.edit,
        rows: [
          _Row(
            icon: TablerIcons.eye,
            title: tr('Open notes for reading'),
            subtitle: tr(
              'A note opens in the reading view; the pencil switches to '
              'editing. A blank new note always opens for writing.',
            ),
            trailing: Switch(
              key: const Key('setting-open-reading'),
              value: s.openForReading,
              onChanged: (v) => controller.setTheme(openForReading: v),
            ),
          ),
          _Row(
            icon: TablerIcons.textSize,
            title: tr('Editor font size'),
            trailing: SizedBox(
              width: 280,
              child: Row(
                children: [
                  Expanded(
                    child: Slider(
                      value: s.editorScale.clamp(0.8, 1.6),
                      min: 0.8,
                      max: 1.6,
                      divisions: 8,
                      onChanged: (v) => controller.setTheme(editorScale: v),
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    child: Text('${(s.editorScale * 100).round()}%'),
                  ),
                ],
              ),
            ),
          ),
          _Row(
            icon: TablerIcons.sparkles,
            title: tr('Live preview'),
            subtitle: tr(
              'Formatted text while you write; Markdown marks show only on '
              'the line you are editing.',
            ),
            trailing: Switch(
              key: const Key('setting-live-preview'),
              value: s.livePreview,
              onChanged: (v) => controller.setTheme(livePreview: v),
            ),
          ),
          _Row(
            icon: TablerIcons.alignCenter,
            title: tr('Readable line width'),
            subtitle: tr(
              'Lines stop at about 100 characters, centred on wide windows.',
            ),
            trailing: Switch(
              key: const Key('setting-readable-width'),
              value: s.readableWidth,
              onChanged: (v) => controller.setTheme(readableWidth: v),
            ),
          ),
          _Row(
            icon: TablerIcons.listNumbers,
            title: tr('Line numbers'),
            trailing: Switch(
              key: const Key('setting-line-numbers'),
              value: s.lineNumbers,
              onChanged: (v) => controller.setTheme(lineNumbers: v),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _storage(BuildContext context, VaultController controller) {
    final accent = Theme.of(context).colorScheme.primary;
    return [
      _Card(
        title: tr('Notes storage'),
        icon: TablerIcons.folder,
        rows: [
          _Row(
            icon: TablerIcons.folderOpen,
            title: tr('Vault folder'),
            subtitle: tr(
              'A folder of .md files. Point it at a folder synced by '
              'Google Drive to access your notes on your phone too.',
            ),
            below: Text(
              controller.vaultRoot ?? tr('(no vault selected)'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: accent),
            ),
            trailing: FilledButton.tonalIcon(
              icon: const Icon(TablerIcons.folderOpen, size: 18),
              label: Text(tr('Choose folder…')),
              onPressed: () => _chooseFolder(context),
            ),
          ),
          _Row(
            icon: TablerIcons.archive,
            title: tr('Backup'),
            subtitle: tr('Saves the whole vault as one .zip file.'),
            trailing: ValueListenableBuilder(
              valueListenable: BackupService.progress,
              builder: (context, done, _) => FilledButton.tonalIcon(
                key: const Key('setting-backup'),
                icon: done == null
                    ? const Icon(TablerIcons.archive, size: 18)
                    : const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                label: Text(
                  done == null
                      ? tr('Backup vault (.zip)')
                      : tr('Backing up… {percent}%', {
                          'percent': (done * 100).floor(),
                        }),
                ),
                onPressed: done == null ? () => _backup(context) : null,
              ),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _security(BuildContext context) => [
    _Card(
      title: tr('Security'),
      icon: TablerIcons.lock,
      rows: [
        _Row(
          icon: TablerIcons.password,
          title: tr('Launch password'),
          subtitle: tr('Asked when the app starts. Leave empty to remove it.'),
          trailing: FilledButton.tonalIcon(
            icon: const Icon(TablerIcons.lock, size: 18),
            label: Text(tr('Password…')),
            onPressed: () => _passwordDialog(context),
          ),
        ),
      ],
    ),
  ];

  List<Widget> _about(BuildContext context) => [
    _Card(
      title: tr('About'),
      icon: TablerIcons.infoCircle,
      rows: [
        _Row(
          icon: TablerIcons.tag,
          title: 'BloBnot',
          subtitle: tr('Notes as plain Markdown files in a folder you own.'),
          trailing: Text(
            'v$kAppVersion',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  ];

  Future<void> _chooseFolder(BuildContext context) async {
    final dir = await pickVaultId();
    if (dir == null || !context.mounted) return;
    final controller = context.read<VaultController>();
    await controller.openVault(dir);
    final error = controller.openError;
    if (error != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error), duration: const Duration(seconds: 6)),
      );
    }
  }

  Future<void> _backup(BuildContext context) async {
    final root = context.read<VaultController>().vaultRoot;
    if (root == null) return;
    // The result is told even when Settings were closed meanwhile.
    final messenger = ScaffoldMessenger.of(context);
    String result;
    try {
      final path = await BackupService.backupVault(root);
      result = tr('Backup saved: {path}', {'path': path});
    } on Exception catch (e) {
      result = tr('Backup failed: {error}', {'error': e});
    }
    if (messenger.mounted) {
      messenger.showSnackBar(SnackBar(content: Text(result)));
    }
  }

  Future<void> _passwordDialog(BuildContext context) async {
    final controller = context.read<VaultController>();
    final store = controller.passwordStore;
    final has = await store.hasPassword();
    if (!context.mounted) return;

    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();

    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(has ? tr('Change password') : tr('Set password')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (has)
              TextField(
                controller: currentCtrl,
                obscureText: true,
                decoration: InputDecoration(labelText: tr('Current password')),
              ),
            TextField(
              controller: newCtrl,
              obscureText: true,
              autofocus: !has,
              decoration: InputDecoration(
                labelText: tr('New password (empty = remove)'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: Text(tr('Save')),
          ),
        ],
      ),
    );
    if (action != 'save' || !context.mounted) return;

    if (has && !await store.verify(currentCtrl.text)) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr('Wrong current password'))));
      }
      return;
    }
    if (newCtrl.text.isEmpty) {
      await store.clearPassword();
    } else {
      await store.setPassword(newCtrl.text);
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            newCtrl.text.isEmpty
                ? tr('Password removed')
                : tr('Password set — app will lock on next launch'),
          ),
        ),
      );
    }
  }
}

BoxDecoration _cardDecoration(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return BoxDecoration(
    color: scheme.surface,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: scheme.outlineVariant),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.05),
        blurRadius: 12,
        offset: const Offset(0, 3),
      ),
    ],
  );
}

/// A titled card holding rows separated by hairlines.
class _Card extends StatelessWidget {
  const _Card({required this.title, required this.icon, required this.rows});
  final String title;
  final IconData icon;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Container(
        decoration: _cardDecoration(context),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: scheme.primary),
                  const SizedBox(width: 10),
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
            ),
            for (final r in rows) ...[
              Divider(height: 1, color: scheme.outlineVariant),
              r,
            ],
          ],
        ),
      ),
    );
  }
}

/// One setting: icon, title and hint on the left, its control on the right
/// (or under the text when [below] is given or the card is narrow).
class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.below,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              subtitle!,
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ),
        if (below != null)
          Padding(padding: const EdgeInsets.only(top: 10), child: below),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: LayoutBuilder(
        builder: (context, box) {
          final stacked = trailing != null && box.maxWidth < 620;
          final lead = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(icon, size: 20, color: muted),
              ),
              const SizedBox(width: 14),
              Expanded(child: text),
            ],
          );
          if (trailing == null) return lead;
          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                lead,
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerLeft, child: trailing),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: lead),
              const SizedBox(width: 16),
              Flexible(flex: 0, child: trailing!),
            ],
          );
        },
      ),
    );
  }
}

/// One style in the picker: dark on the left, light on the right, its name
/// under it.
class _StyleSwatch extends StatelessWidget {
  const _StyleSwatch({
    required this.style,
    required this.selected,
    required this.onTap,
  });

  final ThemeStyle style;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 64,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                width: 2,
                color: selected ? accent : Colors.grey.withValues(alpha: 0.3),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            // The redesigned styles share one dark palette, so their dark
            // halves would all look alike: show the accent and the light
            // grounds instead.
            child: style.lightPane != null
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 2,
                        child: ColoredBox(color: style.fixedAccent!),
                      ),
                      Expanded(
                        flex: 2,
                        child: ColoredBox(color: style.lightPane!),
                      ),
                      Expanded(
                        flex: 3,
                        child: ColoredBox(color: style.lightSurface),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            Expanded(
                              child: Container(color: style.darkScaffold),
                            ),
                            Expanded(
                              child: Container(color: style.darkSurface),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            Expanded(
                              child: Container(color: style.lightScaffold),
                            ),
                            Expanded(
                              child: Container(color: style.lightSurface),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 3),
          Text(tr(style.label), style: const TextStyle(fontSize: 11)),
        ],
      ),
    );
  }
}
