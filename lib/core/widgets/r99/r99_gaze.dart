import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:studyking/core/widgets/r99/r99_tilt.dart'
    if (dart.library.js_interop) 'package:studyking/core/widgets/r99/r99_tilt_web.dart';

/// Tells how the hand turns the phone; see [phoneTurns].
typedef R99Turns = Stream<Offset>? Function(ValueGetter<bool> lies);

/// From where somebody looks into the room.
///
/// The screen is a window into it. Who turns the phone looks through that
/// window from the side, and sees behind things; on a desk the mouse does it.
/// What is held for a while becomes the new straight ahead, however the phone
/// lies in the hand.
class R99Gaze extends ChangeNotifier {
  R99Gaze(TickerProvider vsync) {
    _ticker = vsync.createTicker(_tick);
  }

  /// The turn, in radians, after which the eye does not go on.
  static const double _most = 0.42;

  /// Seconds until two thirds of a turn are forgotten.
  static const double _forgets = 5;

  /// What nobody sees of the way that is left.
  static const double _near = 0.0015;

  late final Ticker _ticker;
  Duration _last = Duration.zero;
  Offset _goal = Offset.zero, _eye = Offset.zero, _speed = Offset.zero;
  Offset _told = Offset.zero;
  bool _held = false;

  /// Where the eye is, from the middle (0, 0) to the edges of what it reaches
  /// (1 or -1), as on the screen: right and down.
  Offset get eye => _told;

  /// The phone has turned by [by], as [phoneTurns] tells it.
  void turn(Offset by) {
    _held = false;
    // The eye goes round the phone the other way.
    final goal = _goal + Offset(-by.dx, -by.dy) / _most;
    _goal = goal.distance > 1 ? goal / goal.distance : goal;
    _wake();
  }

  /// The mouse is at [at], from -1 to 1 on the screen.
  void follow(Offset at) {
    _held = true;
    double soft(double x) => math.sin(x.clamp(-1.0, 1.0) * math.pi / 2);
    _goal = Offset(soft(at.dx), soft(at.dy)) * 0.85;
    _wake();
  }

  /// Back to the middle.
  void rest() {
    _held = true;
    _goal = Offset.zero;
    _wake();
  }

  void _wake() {
    if (_ticker.isActive) return;
    _last = Duration.zero;
    unawaited(_ticker.start());
  }

  void _tick(Duration elapsed) {
    final step = math.min(
      0.05,
      (elapsed - _last).inMicroseconds / Duration.microsecondsPerSecond,
    );
    _last = elapsed;
    if (!_held) _goal *= math.exp(-step / _forgets);
    // A soft spring: a mouse is quick and has to be calmed, a hand is not.
    final pull = _held ? 60.0 : 190.0;
    final drag = 2 * math.sqrt(pull) * (_held ? 1 : 0.8);
    const parts = 4;
    for (var i = 0; i < parts; i++) {
      _speed += ((_goal - _eye) * pull - _speed * drag) * (step / parts);
      _eye += _speed * (step / parts);
    }
    final left = (_goal - _eye).distance;
    final small = _goal.distance < _near * 3;
    if (left < _near && _speed.distance < 0.01 && (_held || small)) {
      if (small) _goal = Offset.zero;
      _eye = _goal;
      _speed = Offset.zero;
      _ticker.stop();
    }
    if ((_eye - _told).distance >= _near ||
        !_ticker.isActive && _eye != _told) {
      _told = _eye;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// Moves [gaze] with the phone and with the mouse, as long as [lit] is set and
/// the app is in front.
class R99Eyes extends StatefulWidget {
  const R99Eyes({
    super.key,
    required this.gaze,
    required this.lit,
    required this.child,
    this.turns = phoneTurns,
  });

  final R99Gaze gaze;
  final bool lit;
  final Widget child;
  final R99Turns turns;

  @override
  State<R99Eyes> createState() => _R99EyesState();
}

class _R99EyesState extends State<R99Eyes> with WidgetsBindingObserver {
  StreamSubscription<Offset>? _hand;
  bool _open = false, _front = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _front =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    _follow();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(R99Eyes oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  void _follow() {
    final still = MediaQuery.disableAnimationsOf(context);
    final open =
        widget.lit && _front && !still && TickerMode.valuesOf(context).enabled;
    if (open == _open) return;
    _open = open;
    if (open) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
      _hand = widget.turns(_lies)?.listen(widget.gaze.turn);
    } else {
      _close();
      widget.gaze.rest();
    }
  }

  void _close() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    unawaited(_hand?.cancel());
    _hand = null;
  }

  bool _lies() =>
      mounted && MediaQuery.orientationOf(context) == Orientation.landscape;

  void _onPointer(PointerEvent event) {
    if (event.kind != PointerDeviceKind.mouse || !mounted) return;
    if (event is! PointerHoverEvent && event is! PointerMoveEvent) return;
    final size = MediaQuery.sizeOf(context);
    if (size.isEmpty) return;
    widget.gaze.follow(
      Offset(
        event.position.dx / size.width * 2 - 1,
        event.position.dy / size.height * 2 - 1,
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_open) _close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
