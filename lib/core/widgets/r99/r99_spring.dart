import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';

/// A spring for things that are pushed again while they still move.
///
/// Its answers are known for every moment, so the answers to several pushes
/// can simply be added up, and nothing jumps when another one comes.
class R99Swing {
  /// [response] is the length of a free swing in seconds. With a [damping] of
  /// 1 it never swings over, and the less there is, the more it does.
  const R99Swing(double response, this.damping)
    : assert(response > 0 && damping > 0 && damping < 1),
      _pace = 2 * math.pi / response;

  final double damping;
  final double _pace;

  double get _swing => _pace * math.sqrt(1 - damping * damping);

  /// The way from 0 to 1, [t] seconds after it was let go.
  double step(double t) {
    if (t <= 0) return 0;
    final fade = math.exp(-damping * _pace * t), turn = _swing * t;
    return 1 -
        fade * (math.cos(turn) + damping * _pace / _swing * math.sin(turn));
  }

  /// The answer to a blow, [t] seconds after it. It gives way by 1 at most.
  double kick(double t) {
    if (t <= 0) return 0;
    double at(double t) =>
        math.exp(-damping * _pace * t) * math.sin(_swing * t);
    return at(t) / at(math.acos(damping) / _swing);
  }
}

/// The way of a small thing on a spring, as a curve over [seconds]. It goes a
/// little too far and comes back.
class R99SpringCurve extends Curve {
  const R99SpringCurve(this.swing, this.seconds);

  final R99Swing swing;
  final double seconds;

  @override
  double transformInternal(double t) => swing.step(t * seconds);
}

/// The way of something that is pulled by a spring and stops where it hits.
///
/// Up to there it is the spring: off with a tug, and slower the nearer it
/// comes, but still on the move when it arrives.
class R99Arrival extends Simulation {
  R99Arrival(
    SpringDescription spring,
    double from,
    this.goal, [
    double speed = 0,
  ]) : _way = SpringSimulation(spring, from, goal, speed),
       _side = goal >= from ? 1 : -1;

  final double goal;
  final SpringSimulation _way;
  final double _side;

  @override
  double x(double time) => isDone(time) ? goal : _way.x(time);

  @override
  double dx(double time) => _way.dx(time);

  @override
  bool isDone(double time) =>
      time > 0 && (_way.x(time) - goal) * _side >= 0 || _way.isDone(time);
}
