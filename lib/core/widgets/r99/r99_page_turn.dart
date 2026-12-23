import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_conductor.dart';
import 'package:studyking/core/widgets/r99/r99_cover.dart';
import 'package:studyking/core/widgets/r99/r99_dusk.dart';

/// Lets a page that replaces another one turn in like a leaf of a book, after
/// the other has been turned away. Two pages are never on screen together.
///
/// What is in [child] keeps its place in the tree. It asks [pageOf] which page
/// to show, because the old one stays until it has left.
class R99PageTurn extends StatefulWidget {
  const R99PageTurn({
    super.key,
    required this.page,
    required this.child,
    this.cover,
    this.aside = 0,
  });

  /// Changes with the page. A higher one is turned in from the right, a lower
  /// one from the left. Null turns the effect off.
  final int? page;
  final Widget child;

  /// The page that lies on the open room. The camera moves on the way to it
  /// and from it, and the page waits until there is ground to read it on.
  final int? cover;

  /// Where the pages other than [cover] begin, and with them their hinge.
  final double aside;

  /// How long a page takes to go and to come.
  static const Duration out = Duration(milliseconds: 140),
      turn = Duration(milliseconds: 460);

  /// From the beat to the next page. On the way back the figure has to clear
  /// the place of the title first.
  static const Duration leaving = Duration(milliseconds: 380),
      returning = Duration(milliseconds: 480);

  /// The page on screen, or null where none is turned.
  static int? pageOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_OnScreen>()?.page;

  @override
  State<R99PageTurn> createState() => _R99PageTurnState();
}

class _R99PageTurnState extends State<R99PageTurn>
    with TickerProviderStateMixin {
  late int? _shown = widget.page;

  /// Runs from the beat to the next page; the old one is gone early in it.
  late final AnimationController _out =
      AnimationController(vsync: this, duration: R99PageTurn.out)
        ..addStatusListener((status) {
          if (status.isCompleted) _arrive();
        });

  late final AnimationController _in = AnimationController(
    vsync: this,
    duration: R99PageTurn.turn,
    value: 1,
  );

  late final Animation<double> _opacity = _Opacity(
    first: _in.drive(
      CurveTween(curve: const Interval(0, 0.5, curve: Curves.easeOut)),
    ),
    next: _out.drive(_Gone(this)),
  );

  late final Listenable _leaves = Listenable.merge([_in, _out]);

  /// Part of [_out] after which the old page is gone.
  double _gone = 1;
  bool _forward = true;
  bool _opened = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_opened) return;
    _opened = true;
    if (widget.page == null ||
        !R99Conductor.leads(context) ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    // The room is lit before there is anything to read in it.
    _in.value = 0;
    R99Conductor.wait(context, () {
      if (mounted) _in.forward();
    });
  }

  @override
  void didUpdateWidget(R99PageTurn oldWidget) {
    super.didUpdateWidget(oldWidget);
    final from = oldWidget.page, to = widget.page;
    if (to == from) return;
    if (from == null || to == null || MediaQuery.disableAnimationsOf(context)) {
      _shown = to;
      _out.value = 0;
      _in.value = 1;
      return;
    }
    R99Conductor.wait(context, _go);
  }

  void _go() {
    final from = _shown, to = widget.page;
    if (!mounted || from == null || to == null) return;
    if (to == from) {
      // It is wanted again before it has left.
      if (_out.value > 0) {
        _out.value = math.min(_out.value, _gone);
        _out.animateBack(0, duration: R99PageTurn.out);
      }
      _in.forward();
      return;
    }
    if (_out.status == AnimationStatus.forward) return;
    if (_out.value == 0) {
      final wait = from == widget.cover
          ? R99PageTurn.leaving
          : to == widget.cover
          ? R99PageTurn.returning
          : R99PageTurn.out;
      _out.duration = wait;
      _gone = R99PageTurn.out.inMicroseconds / wait.inMicroseconds;
      setState(() => _forward = to > from);
    }
    _in.stop();
    _out.forward();
  }

  void _arrive() {
    final from = _shown, to = widget.page;
    if (from == null || to == null) return;
    setState(() {
      _forward = to > from;
      _shown = to;
    });
    _in.value = 0;
    _out.value = 0;
    _in.forward();
  }

  @override
  void dispose() {
    _in.dispose();
    _out.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final aside = _forward && _shown != widget.cover ? widget.aside : 0.0;
    return FadeTransition(
      opacity: _opacity,
      child: AnimatedBuilder(
        animation: _leaves,
        builder: (context, child) {
          final leaves = _out.value / _gone;
          return Transform(
            alignment: _forward ? Alignment.centerLeft : Alignment.centerRight,
            origin: Offset(aside, 0),
            transform: leaves > 0
                ? r99Leaf(
                    1 - Curves.easeOut.transform(math.min(1, leaves)),
                    forward: !_forward,
                    angle: 0.2,
                  )
                : r99Leaf(
                    R99Motion.enterCurve.transform(_in.value),
                    forward: _forward,
                  ),
            child: child,
          );
        },
        child: _OnScreen(page: _shown, child: widget.child),
      ),
    );
  }
}

class _OnScreen extends InheritedWidget {
  const _OnScreen({required this.page, required super.child});

  final int? page;

  @override
  bool updateShouldNotify(_OnScreen oldWidget) => oldWidget.page != page;
}

class _Gone extends Animatable<double> {
  _Gone(this.turn);

  final _R99PageTurnState turn;

  @override
  double transform(double t) =>
      Curves.easeOut.transform(math.min(1, t / turn._gone));
}

/// How much is there of a page that comes and goes.
class _Opacity extends CompoundAnimation<double> {
  _Opacity({required super.first, required super.next});

  @override
  double get value => first.value * (1 - next.value);
}

/// A leaf held at one edge that comes to lie flat as [t] goes to one.
Matrix4 r99Leaf(double t, {bool forward = true, double angle = 0.42}) {
  final open = (1 - t) * (forward ? 1 : -1);
  if (open == 0) return Matrix4.identity();
  return Matrix4.identity()
    ..setEntry(3, 2, 0.0007)
    ..rotateY(-angle * open);
}

/// Where the pages lie in the room: [aside] from the navigation and [band]
/// from the top, so that the figure stays free.
class R99Plan extends InheritedWidget {
  const R99Plan({
    super.key,
    this.active = true,
    required this.aside,
    required this.band,
    required super.child,
  });

  /// Off where there is no room. It stays in the tree, or every tab would lose
  /// its state when the interface changes.
  final bool active;
  final double aside, band;

  static R99Plan? maybeOf(BuildContext context) {
    final plan = context.dependOnInheritedWidgetOfExactType<R99Plan>();
    return plan != null && plan.active ? plan : null;
  }

  @override
  bool updateShouldNotify(R99Plan oldWidget) =>
      oldWidget.active != active ||
      oldWidget.aside != aside ||
      oldWidget.band != band;
}

/// Gives a page its place in the [R99Plan]. Every tab keeps its own, so none
/// of them is laid out again when another one is opened.
class R99Place extends StatelessWidget {
  const R99Place({super.key, required this.cover, required this.child});

  /// Whether the page lies on the open room, and not on a sheet.
  final bool cover;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final active = R99Plan.maybeOf(context) != null;
    return R99Aside(
      active: active && !cover,
      child: R99CoverTab(
        active: cover,
        child: R99Dusk(active: active, child: child),
      ),
    );
  }
}

/// Lays a page on the sheet, beside the figure or below it. It stays in the
/// tree while it is not [active], and then does nothing.
class R99Aside extends StatelessWidget {
  const R99Aside({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final plan = active ? R99Plan.maybeOf(context) : null;
    final aside = plan?.aside ?? 0, band = plan?.band ?? 0;
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(start: aside, top: band),
      child: MediaQuery(
        data: aside == 0 && band == 0
            ? media
            : media
                  .copyWith(
                    size: Size(
                      math.max(0, media.size.width - aside),
                      math.max(0, media.size.height - band),
                    ),
                  )
                  .removePadding(removeTop: band > 0),
        child: R99OnSheet(
          active: plan != null || R99OnSheet.of(context),
          child: child,
        ),
      ),
    );
  }
}

/// Tells pushed pages that a sheet already lies between them and the room,
/// so they do not bring a wall of their own.
class R99OnSheet extends InheritedWidget {
  const R99OnSheet({super.key, required this.active, required super.child});

  final bool active;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<R99OnSheet>()?.active ?? false;

  @override
  bool updateShouldNotify(R99OnSheet oldWidget) => oldWidget.active != active;
}
