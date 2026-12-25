import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/core/widgets/r99/r99_spring.dart';

/// What the hand and the ground do to the object on the plinth.
///
/// A finger on a tab presses it down. It is let go when it begins to change,
/// rises a little and drops onto the plinth at the end, which takes the blow.
/// All of it is small: these are things of wood, paper and brass.
class R99Give extends ChangeNotifier {
  R99Give(TickerProvider vsync) {
    _ticker = vsync.createTicker(_tick);
  }

  /// Wood and paper: they give way at once and are soon quiet.
  static const _body = R99Swing(0.27, 0.5), _lean = R99Swing(0.18, 0.78);

  /// What hangs on a joint comes later and swings longer.
  static const _limb = R99Swing(0.4, 0.34), _limbLean = R99Swing(0.36, 0.5);
  static const double _limbLate = 0.05;

  /// How long a blow takes from the ground to the top.
  static const double _climb = 0.035;

  /// When nothing is seen of a push any more, in seconds.
  static const double _over = 1.1;

  /// How far a finger presses, and how far things rise on their way. A blow
  /// is 1.
  static const double _pressed = 0.7, _risen = -0.5;

  late final Ticker _ticker;
  final List<_Push> _pushes = [];
  double _now = 0, _before = 0, _held = 0;
  double _landed = double.negativeInfinity, _force = 0;

  /// What is pushing now, once all springs are quiet.
  double _lasting = 0;

  bool get isQuiet => _pushes.isEmpty && _lasting == 0;

  /// Seconds since the last landing.
  double get sinceLanding => _now - _landed;

  /// How hard that was.
  double get force => _force;

  /// How far it is pressed together at [height], from 0 at the ground to 1 at
  /// the top. Less than 0 when it is stretched.
  double body([double height = 0]) =>
      _sum(_lean, _body, _climb * height.clamp(0.0, 1.0));

  /// The same for what hangs on a joint.
  double get limb => _sum(_limbLean, _limb, _limbLate);

  double _sum(R99Swing lean, R99Swing blow, double late) {
    var sum = _lasting;
    for (final push in _pushes) {
      final t = _now - push.at - late;
      sum += push.size * (push.stays ? lean.step(t) : blow.kick(t));
    }
    return sum;
  }

  void _hold(double size) {
    if (size == _held) return;
    _push(size - _held, stays: true);
    _held = size;
  }

  void press() => _hold(_pressed);

  void rise() => _hold(_risen);

  /// Lets go of it, whatever held it.
  void rest() => _hold(0);

  /// The ground takes the blow.
  void land([double force = 1]) {
    rest();
    _push(force, stays: false);
    _landed = _now;
    _force = force;
  }

  void _push(double size, {required bool stays}) {
    _pushes.add(_Push(_now, size, stays: stays));
    if (!_ticker.isActive) {
      _before = _now;
      _ticker.start();
    }
    notifyListeners();
  }

  void _tick(Duration elapsed) {
    _now = _before + elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    _pushes.removeWhere((push) {
      if (_now - push.at < _over) return false;
      if (push.stays) _lasting += push.size;
      return true;
    });
    if (_pushes.isEmpty) {
      // What was added up need not be exactly what is left.
      _lasting = _held;
      _ticker.stop();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

class _Push {
  const _Push(this.at, this.size, {required this.stays});

  final double at, size;

  /// Whether it goes on, like a hand, or is over at once, like a blow.
  final bool stays;
}

/// How one object takes a push: a stack of books is pressed together, the lamp
/// nods and the hourglass rocks. Lengths are pixels of the plate.
@immutable
class R99Build {
  const R99Build({
    required this.base,
    required this.top,
    required this.ground,
    required this.feet,
    this.squash = 0,
    this.rock = 0,
    this.nod = 0,
    this.overhang = const [],
  });

  static R99Build of(R99Plate plate) => switch (plate) {
    R99Plate.home => const R99Build(
      base: 655,
      top: 382,
      ground: 668,
      feet: (806, 1080),
      squash: 0.034,
    ),
    R99Plate.subjects => const R99Build(
      base: 665,
      top: 325,
      ground: 670,
      feet: (800, 1086),
      squash: 0.026,
      // The lowest drawer is open and stands out over the plinth.
      overhang: [
        Offset(724, 662),
        Offset(984, 698),
        Offset(1044, 664),
        Offset(1100, 618),
      ],
    ),
    R99Plate.practice => const R99Build(
      base: 640,
      top: 218,
      ground: 652,
      feet: (842, 1052),
      squash: 0.024,
    ),
    R99Plate.mentor => const R99Build(
      base: 640,
      top: 330,
      ground: 632,
      feet: (1002, 1086),
      nod: 0.045,
    ),
    R99Plate.focus => const R99Build(
      base: 655,
      top: 286,
      ground: 656,
      feet: (846, 1042),
      squash: 0.011,
      rock: 0.017,
    ),
  };

  /// Up to where it is held by the ground, and where it ends.
  final double base, top;

  /// Where it touches the plinth: how low, and from where to where.
  final double ground;
  final (double, double) feet;

  /// The lower edge of an object that hides the place where it stands, from
  /// left to right. Shadow and dust are behind it.
  final List<Offset> overhang;

  /// By how much of its height a blow presses it together.
  final double squash;

  /// By how much it leans, and the shade of the lamp dips, in radians.
  final double rock, nod;

  /// The middle of the plinth, and the joint of the lamp.
  static const double _middle = 943;
  static const Offset _joint = Offset(1080, 464);

  static double _smooth(double from, double to, double x) {
    final t = ((x - from) / (to - from)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  /// Where [point] of the plate goes. Only the object moves, with its shadow
  /// and a hand's breadth of the wall; the plinth and the window do not.
  Offset move(Offset point, R99Give give) {
    final Offset(dx: x, dy: y) = point;
    if (y >= base) return Offset.zero;
    final near =
        _smooth(690, 740, x) *
        (1 - _smooth(1106, 1142, x)) *
        _smooth(top - 110, top - 10, y);
    if (near == 0) return Offset.zero;
    final height = (base - y) / (base - top);
    final pressed = give.body(height) * squash;
    // It is broader where it is not held by the ground.
    final free = math.min(1.0, height * 5);
    var right = pressed * 0.5 * (x - _middle) * free;
    var down = pressed * (base - y);
    if (rock != 0) {
      final angle = give.limb * rock;
      right += angle * (base - y);
      down += angle * (x - _middle) * free;
    }
    if (nod != 0) {
      final angle = give.limb * nod * (1 - _smooth(446, 486, y));
      right += angle * (y - _joint.dy);
      down += angle * (_joint.dx - x);
    }
    return Offset(right, down) * near;
  }
}
