import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/scheduler.dart';

/// Lets the object, the camera and the page start on the same beat.
///
/// Each of them asks for the beat and moves when it is given. That is after
/// the frame in which the next page was built, which is a long one, and when
/// whatever must be there has come; but nobody is kept waiting for long.
class R99Conductor extends StatefulWidget {
  const R99Conductor({super.key, required this.child});

  final Widget child;

  /// The longest wait between a tap and the first movement.
  static const Duration patience = Duration(milliseconds: 150);

  /// The longest wait for the light in the room when the app starts.
  static const Duration opening = Duration(milliseconds: 900);

  static _R99ConductorState? _of(BuildContext context) =>
      context.findAncestorStateOfType<_R99ConductorState>();

  static bool leads(BuildContext context) => _of(context) != null;

  /// Whether a finger lies on something that may start a change, or null if
  /// nobody conducts.
  static ValueNotifier<bool>? touchOf(BuildContext context) =>
      _of(context)?._touch;

  /// Calls [go] on the next beat, or after this frame if nobody conducts.
  static void wait(BuildContext context, VoidCallback go) {
    final conductor = _of(context);
    if (conductor == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => go());
    } else {
      conductor._wait(go);
    }
  }

  /// Holds the next beat until [ready] is done, for [most] at the longest.
  static void hold(
    BuildContext context,
    Future<void> ready, {
    Duration most = patience,
  }) => _of(context)?._hold(ready, most);

  @override
  State<R99Conductor> createState() => _R99ConductorState();
}

class _R99ConductorState extends State<R99Conductor>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final List<VoidCallback> _waiting = [];
  final ValueNotifier<bool> _touch = ValueNotifier(false);
  Duration _most = Duration.zero;
  int _holds = 0;
  bool _held = false;

  void _wait(VoidCallback go) {
    _waiting.add(go);
    if (!_ticker.isActive) unawaited(_ticker.start());
  }

  void _hold(Future<void> ready, Duration most) {
    final hold = ++_holds;
    _held = true;
    _most = most;
    unawaited(
      ready.whenComplete(() {
        if (hold == _holds) _held = false;
      }),
    );
  }

  void _tick(Duration elapsed) {
    if (_held && elapsed < _most) return;
    _held = false;
    _ticker.stop();
    final waiting = [..._waiting];
    _waiting.clear();
    for (final go in waiting) {
      go();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _touch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Tells the room that a finger lies on [child]. An answer to a tap that waits
/// for the finger to leave again comes late.
class R99Touch extends StatelessWidget {
  const R99Touch({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    void tell(bool touched) => R99Conductor.touchOf(context)?.value = touched;
    return Listener(
      onPointerDown: (_) => tell(true),
      onPointerUp: (_) => tell(false),
      onPointerCancel: (_) => tell(false),
      child: child,
    );
  }
}
