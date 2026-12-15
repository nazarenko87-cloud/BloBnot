import 'package:flutter/material.dart';

import 'theme.dart';

/// A slow, faint glow for reminder indicators. It was a quick pulse that also
/// swelled the icon; beside a long list of folders that read as flicker, so
/// it now breathes over a few seconds and the icon keeps its size.
class Pulse extends StatefulWidget {
  const Pulse({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    // Created eagerly: a lazy controller would be instantiated during
    // dispose() when the element is already deactivated.
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    );
    if (widget.enabled) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant Pulse old) {
    super.didUpdateWidget(old);
    if (widget.enabled && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.enabled && _controller.isAnimating) {
      _controller
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final accent = Theme.of(context).colorScheme.primary;
    // The "Lite" style asked for as little motion as the newspaper/TXT-file
    // look it imitates — swap the glow+scale animation for a plain static
    // ring so the reminder is still visible, just not moving.
    if (Theme.of(context).extension<ShellStyle>()?.reducedMotion ?? false) {
      return Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: accent, width: 1.4),
        ),
        child: widget.child,
      );
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_controller.value);
        return Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.18 + 0.22 * t),
                blurRadius: 4 + 4 * t,
                spreadRadius: 0.5 + 1 * t,
              ),
            ],
          ),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}
