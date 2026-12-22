import 'dart:math';

import 'package:flutter/painting.dart';

/// One node of the link graph as the layout sees it.
class GraphBody {
  Offset pos = Offset.zero;
  Offset vel = Offset.zero;
  bool pinned = false;
}

/// Force-directed layout, kept steady:
/// * a node is never pushed harder than [maxSpeed] per step, so two nodes
///   that start on top of each other do not fly off the screen;
/// * the push between close nodes stops growing below [minDistance];
/// * nodes stay inside the view, where their names can be read;
/// * the first positions are a spiral around the centre, never a pile.
class GraphLayout {
  static const double repulsion = 1600;
  static const double springLength = 90;
  static const double springK = 0.02;
  static const double damping = 0.85;
  static const double centerPull = 0.008;
  static const double minDistance = 14;
  static const double maxSpeed = 14;

  /// Room kept clear at the edges for a node and its name.
  static const double margin = 28;

  /// Where node [index] of [count] starts: on a golden-angle spiral around
  /// [center], within [bounds].
  static Offset spiralStart(int index, Offset center, Size bounds) {
    final reach = max(40.0, min(bounds.width, bounds.height) / 2 - margin);
    final step = reach / sqrt(max(1, 60));
    final radius = min(reach, step * sqrt(index + 1.0) * 1.6);
    final angle = index * 2.399963229728653; // the golden angle
    return center + Offset(cos(angle), sin(angle)) * radius;
  }

  /// Advances the layout by one step; returns the movement energy (zero
  /// when everything is still).
  static double step(
    List<GraphBody> bodies,
    List<(int, int)> edges, {
    required Offset center,
    required Size bounds,
    int? dragging,
  }) {
    final n = bodies.length;
    final pull = Offset(_pullFor(n, bounds.width), _pullFor(n, bounds.height));
    for (var i = 0; i < n; i++) {
      final a = bodies[i];
      if (a.pinned || dragging == i) continue;
      var force = Offset.zero;
      for (var j = 0; j < n; j++) {
        if (i == j) continue;
        var d = a.pos - bodies[j].pos;
        var dist = d.distance;
        if (dist < 0.5) {
          // Exactly on top of each other: part them along a fixed direction.
          final angle = (i - j) * 2.399963229728653;
          d = Offset(cos(angle), sin(angle));
          dist = 1;
        }
        final eff = max(dist, minDistance);
        force += d / dist * (repulsion / (eff * eff));
      }
      force += (center - a.pos).scale(pull.dx, pull.dy);
      a.vel = _limit((a.vel + force) * damping);
    }
    for (final (from, to) in edges) {
      final a = bodies[from];
      final b = bodies[to];
      final d = b.pos - a.pos;
      final dist = max(d.distance, 0.01);
      final f = d / dist * ((dist - springLength) * springK);
      if (!a.pinned && dragging != from) a.vel = _limit(a.vel + f);
      if (!b.pinned && dragging != to) b.vel = _limit(b.vel - f);
    }
    var energy = 0.0;
    for (var i = 0; i < n; i++) {
      final a = bodies[i];
      if (a.pinned || dragging == i) continue;
      final wanted = a.pos + a.vel;
      a.pos = _inside(wanted, bounds);
      // A node held by the edge of the view loses its push against it.
      a.vel = Offset(
        a.pos.dx == wanted.dx ? a.vel.dx : 0,
        a.pos.dy == wanted.dy ? a.vel.dy : 0,
      );
      energy += a.vel.distanceSquared;
    }
    return energy;
  }

  /// How hard nodes are drawn to the middle along one side of the view: many
  /// nodes in a narrow graph need more, or they line up along its edges.
  static double _pullFor(int count, double extent) {
    final reach = max(20.0, extent / 2 - margin);
    return max(centerPull, count * repulsion / (reach * reach * reach));
  }

  static Offset _limit(Offset v) =>
      v.distance > maxSpeed ? v / v.distance * maxSpeed : v;

  /// [p] kept within [bounds] less the margin; a view too small for the
  /// margin keeps the middle.
  static Offset _inside(Offset p, Size bounds) {
    double fit(double v, double extent) {
      if (extent <= margin * 2) return extent / 2;
      return v.clamp(margin, extent - margin);
    }

    return Offset(fit(p.dx, bounds.width), fit(p.dy, bounds.height));
  }
}
