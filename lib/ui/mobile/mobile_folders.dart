import 'package:flutter/material.dart';

import '../note_list.dart' show kProjectColors;
import '../tabler_icons.dart';

/// One folder of the phone's folder view: its name and number of notes; a tap
/// shows or hides the notes themselves ([child]).
class FolderSection extends StatelessWidget {
  const FolderSection({
    super.key,
    required this.name,
    required this.count,
    required this.open,
    required this.onTap,
    required this.child,
    this.icon = TablerIcons.folderFilled,
    this.color,
  });

  final String name;
  final int count;
  final bool open;
  final VoidCallback onTap;
  final Widget child;
  final IconData icon;

  /// Index into [kProjectColors] when the folder has a colour of its own.
  final int? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = this.color;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: open,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            leading: Icon(
              icon,
              color: color == null
                  ? scheme.onSurfaceVariant
                  : kProjectColors[color % kProjectColors.length],
            ),
            title: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(open ? TablerIcons.chevronUp : TablerIcons.chevronDown),
              ],
            ),
            onTap: onTap,
          ),
        ),
        if (open)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: child),
      ],
    );
  }
}
