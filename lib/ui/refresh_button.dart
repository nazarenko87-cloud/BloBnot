import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/tr.dart';
import '../state/vault_controller.dart';
import 'tabler_icons.dart';

/// Re-reads the vault from disk without restarting the app — picks up notes
/// changed outside BloBnot (another PC through the synced folder, or an AI
/// editing files directly) — and says how it went.
Future<void> refreshVault(BuildContext context) async {
  final controller = context.read<VaultController>();
  final messenger = ScaffoldMessenger.of(context);
  await controller.reload();
  final error = controller.openError;
  messenger.showSnackBar(
    SnackBar(
      content: Text(error ?? tr('Notes refreshed')),
      duration: Duration(seconds: error == null ? 1 : 5),
    ),
  );
}

/// The refresh in plain sight. It spins and takes no second press while the
/// files are being read.
class RefreshButton extends StatefulWidget {
  const RefreshButton({
    super.key,
    this.labelled = false,
    this.size = 19,
    this.style,
  });

  /// An outlined button with its name, for a bar with room for it.
  final bool labelled;
  final double size;
  final ButtonStyle? style;

  @override
  State<RefreshButton> createState() => _RefreshButtonState();
}

class _RefreshButtonState extends State<RefreshButton> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await refreshVault(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy =
        context.select<VaultController, bool>((c) => c.refreshing) || _busy;
    final icon = busy
        ? SizedBox.square(
            dimension: widget.size - 3,
            child: const CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(TablerIcons.refresh, size: widget.size);
    final tip = '${tr('Refresh from disk')} (Ctrl+R)';
    if (!widget.labelled) {
      return IconButton(
        tooltip: tip,
        style: widget.style,
        icon: icon,
        onPressed: busy ? null : _run,
      );
    }
    return Tooltip(
      message: tip,
      child: OutlinedButton.icon(
        style: widget.style,
        icon: icon,
        label: Text(tr('Refresh')),
        onPressed: busy ? null : _run,
      ),
    );
  }
}
