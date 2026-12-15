import 'dart:math';

import 'package:blobnot/ui/graph_layout.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const bounds = Size(420, 520);
  const center = Offset(210, 260);

  double settle(List<GraphBody> bodies, List<(int, int)> edges, {int n = 900}) {
    var energy = 0.0;
    for (var i = 0; i < n; i++) {
      energy = GraphLayout.step(bodies, edges, center: center, bounds: bounds);
      for (final b in bodies) {
        expect(b.vel.distance, lessThanOrEqualTo(GraphLayout.maxSpeed + 1e-6));
      }
    }
    return energy;
  }

  double nearest(List<GraphBody> bodies) {
    var best = double.infinity;
    for (var i = 0; i < bodies.length; i++) {
      for (var j = i + 1; j < bodies.length; j++) {
        best = min(best, (bodies[i].pos - bodies[j].pos).distance);
      }
    }
    return best;
  }

  test('a pile of nodes on one spot spreads out and stays in view', () {
    final bodies = [for (var i = 0; i < 80; i++) GraphBody()..pos = center];
    final edges = [for (var i = 1; i < 80; i++) (0, i)];
    final energy = settle(bodies, edges);
    for (final b in bodies) {
      expect(b.pos.dx, inInclusiveRange(GraphLayout.margin, bounds.width));
      expect(b.pos.dy, inInclusiveRange(GraphLayout.margin, bounds.height));
    }
    expect(nearest(bodies), greaterThan(6));
    expect(energy, lessThan(5));
  });

  test('the spiral start never piles nodes up', () {
    final bodies = [
      for (var i = 0; i < 200; i++)
        GraphBody()..pos = GraphLayout.spiralStart(i, center, bounds),
    ];
    expect(nearest(bodies), greaterThan(3));
    for (final b in bodies) {
      expect((b.pos - center).distance, lessThan(bounds.shortestSide / 2));
    }
  });

  test('two nodes exactly on top of each other do not explode', () {
    final bodies = [GraphBody()..pos = center, GraphBody()..pos = center];
    final first = GraphLayout.step(
      bodies,
      const [],
      center: center,
      bounds: bounds,
    );
    expect(
      first,
      lessThanOrEqualTo(2 * GraphLayout.maxSpeed * GraphLayout.maxSpeed),
    );
    expect((bodies[0].pos - bodies[1].pos).distance, greaterThan(0));
  });

  test('a node being dragged and a pinned one stay where they are', () {
    final bodies = [
      GraphBody()..pos = const Offset(100, 100),
      GraphBody()
        ..pos = const Offset(120, 100)
        ..pinned = true,
      GraphBody()..pos = const Offset(140, 100),
    ];
    for (var i = 0; i < 50; i++) {
      GraphLayout.step(
        bodies,
        const [(0, 1), (1, 2)],
        center: center,
        bounds: bounds,
        dragging: 0,
      );
    }
    expect(bodies[0].pos, const Offset(100, 100));
    expect(bodies[1].pos, const Offset(120, 100));
    expect(bodies[2].pos, isNot(const Offset(140, 100)));
  });

  test('a view too small for the margin keeps the middle', () {
    final bodies = [GraphBody()..pos = const Offset(5, 5)];
    GraphLayout.step(
      bodies,
      const [],
      center: const Offset(20, 20),
      bounds: const Size(40, 40),
    );
    expect(bodies.single.pos, const Offset(20, 20));
  });
}
