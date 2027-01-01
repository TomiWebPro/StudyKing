import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/widgets/n77/n77_room.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/n77/n77_wipe.dart';
import 'package:studyking/core/widgets/r99/r99_backdrop.dart';
import 'package:studyking/core/widgets/r99/r99_cover.dart';
import 'package:studyking/core/widgets/r99/r99_page_turn.dart';

/// Puts a wall behind a pushed page, so the room and whatever is lit in it
/// stay with the tab below. The first page of a navigator shares that room, and
/// pages on a sheet share the sheet.
///
/// The child keeps its place in the tree either way: a route can become the
/// first one while it is open, when the pages under it are removed.
Widget _grounded(
  BuildContext context,
  PageRoute<Object?> route,
  Widget child, {
  bool overlaps = false,
}) {
  final style = R99Style.maybeOf(context), city = N77Style.maybeOf(context);
  // On the cover the page brings its sheet along, and the camera turns.
  final beside =
      !overlaps &&
      R99Plan.maybeOf(context) != null &&
      (R99Cover.tabOf(context)?.holds(route) ?? false);
  final bare = route.isFirst || (!overlaps && R99OnSheet.of(context));
  final grounded = !beside && (!bare || route.fullscreenDialog);
  return Stack(
    fit: StackFit.expand,
    children: [
      if (grounded && style != null) R99Ground(style: style),
      if (grounded && city != null) N77Ground(style: city),
      R99Aside(key: const ValueKey('r99-page'), active: beside, child: child),
    ],
  );
}

/// Turns a pushed page in like the next leaf of a book, and back on a pop.
///
/// Pages of the 1999 interface have no background of their own, so the
/// leaving page must be gone before the entering one appears; a regular
/// slide or zoom would show both sets of text on top of each other.
///
/// With [wipes] an edge of light does it instead, as in the 2077 interface.
class R99PageTransitionsBuilder extends PageTransitionsBuilder {
  const R99PageTransitionsBuilder({this.wipes = false});

  final bool wipes;

  // Both curves also run in reverse on a pop, where the same windows keep the
  // two pages apart: the upper one is gone before the lower one returns.
  static const Curve _enter = Interval(0.32, 1, curve: R99Motion.enterCurve);
  static const Curve _leave = Interval(0, 0.3, curve: Curves.easeOut);
  static const Curve _cut = Threshold(0.01);

  /// Between the cover and a page on it the camera moves, as it does between
  /// two tabs, and the pages keep the times of `R99PageTurn`: 140 ms to go,
  /// the next one after 380 ms, and after 480 ms on the way back.
  static const Duration entering = Duration(milliseconds: 840),
      returning = Duration(milliseconds: 940);

  /// In the 2077 interface the page lies on the sheet, which takes this long,
  /// and one edge goes over two pages that lie on it.
  static const Duration wipeEntering = Duration(milliseconds: 640);
  static const Curve _wipe = Curves.easeInOutCubic,
      _wipeOffRoom = Interval(0, 200 / 640, curve: Curves.easeIn),
      _wipeOffRoomBack = Interval(0, 420 / 640, curve: Curves.easeInCubic);
  static const Curve _enterRoom = Interval(
        380 / 840,
        1,
        curve: R99Motion.enterCurve,
      ),
      _enterRoomBack = Interval(800 / 940, 1, curve: Curves.easeIn),
      _leaveRoom = Interval(0, 140 / 840, curve: Curves.easeOut),
      _leaveRoomBack = Interval(0, 460 / 940, curve: Curves.easeInCubic);

  /// How long the first page over the cover takes to come and to go.
  Duration get entersIn => wipes ? wipeEntering : entering;
  Duration get returnsIn => wipes ? wipeEntering : returning;

  /// Whether the next page pushed on [context] is the first one over the
  /// cover.
  static bool leavesCover(BuildContext context) =>
      R99Plan.maybeOf(context) != null &&
      (R99Cover.tabOf(context)?.isBare ?? false);

  @override
  Duration get transitionDuration => Duration(milliseconds: wipes ? 380 : 460);

  @override
  Duration get reverseTransitionDuration =>
      Duration(milliseconds: wipes ? 280 : 300);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final still = MediaQuery.disableAnimationsOf(context);
    final plan = R99Plan.maybeOf(context);
    final cover = plan == null ? null : R99Cover.tabOf(context);
    final next = cover != null && cover.isNext(route);
    return _leaving(
      context,
      route,
      secondaryAnimation,
      _Leaf(
        turn: animation,
        curve: still
            ? _cut
            : next
            ? _enterRoom
            : wipes
            ? _wipe
            : _enter,
        back: !next || still ? null : _enterRoomBack,
        rides: next && wipes,
        angle: still ? 0 : 0.34,
        hinge: cover != null && cover.holds(route) ? plan!.aside : 0,
        child: _grounded(context, route, child),
      ),
    );
  }

  /// For a page of another kind of route under one of these. In the regular
  /// interface it stays where it is.
  static Widget? leaveBelow(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    bool allowSnapshotting,
    Widget? child,
  ) => child == null || !hasRoomBehind(context)
      ? child
      : _leaving(context, ModalRoute.of(context), secondaryAnimation, child);

  /// Turns a page away on the same hinge the next one comes in on.
  static Widget _leaving(
    BuildContext context,
    Route<Object?>? route,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final still = MediaQuery.disableAnimationsOf(context);
    final plan = R99Plan.maybeOf(context);
    final cover = plan == null ? null : R99Cover.tabOf(context);
    final isCover = cover != null && !cover.holds(route);
    final wipes = N77Style.maybeOf(context) != null;
    return _Leaf(
      turn: secondaryAnimation,
      curve: still
          ? _cut
          : isCover
          ? (wipes ? _wipeOffRoom : _leaveRoom)
          : wipes
          ? _wipe
          : _leave,
      back: !isCover || still
          ? null
          : wipes
          ? _wipeOffRoomBack
          : _leaveRoomBack,
      angle: still ? 0 : 0.2,
      hinge: cover != null && !isCover ? plan!.aside : 0,
      away: true,
      rides: isCover && wipes,
      child: child,
    );
  }
}

/// A page on its hinge, moved by the animation of a route.
class _Leaf extends StatefulWidget {
  const _Leaf({
    required this.turn,
    required this.curve,
    this.back,
    this.away = false,
    this.rides = false,
    this.hinge = 0,
    required this.angle,
    required this.child,
  });

  final Animation<double> turn;
  final Curve curve;

  /// For the way back, if that has a pace of its own. A page that is called
  /// back halfway keeps its first pace, so that it does not jump.
  final Curve? back;

  /// Whether the page goes while [turn] runs forward, instead of coming.
  final bool away;

  /// Whether this is one of the two pages between which a sheet slides in: the
  /// one on it, or the one on the wall.
  final bool rides;

  /// Where the page is held, from its left edge.
  final double hinge;
  final double angle;
  final Widget child;

  @override
  State<_Leaf> createState() => _LeafState();
}

class _LeafState extends State<_Leaf> {
  late CurvedAnimation _open = _follow();

  CurvedAnimation _follow() => CurvedAnimation(
    parent: widget.turn,
    curve: widget.curve,
    reverseCurve: widget.back,
  );

  @override
  void didUpdateWidget(_Leaf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.turn == widget.turn &&
        oldWidget.curve == widget.curve &&
        oldWidget.back == widget.back) {
      return;
    }
    _open.dispose();
    _open = _follow();
  }

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final city = N77Style.maybeOf(context);
    return FadeTransition(
      opacity: city != null
          ? kAlwaysCompleteAnimation
          : widget.away
          ? ReverseAnimation(_open)
          : _open,
      child: AnimatedBuilder(
        animation: _open,
        builder: (context, child) => Transform(
          alignment: Alignment.centerLeft,
          origin: Offset(widget.hinge, 0),
          transform: city != null
              ? Matrix4.identity()
              : r99Leaf(
                  widget.away ? 1 - _open.value : _open.value,
                  forward: !widget.away,
                  angle: widget.angle,
                ),
          child: N77Ride(
            stand: city == null ? null : R99Cover.maybeOf(context)?.stand,
            active: widget.rides,
            wall: widget.away,
            child: N77Wipe(
              // Only one of two pages has the light on its edge.
              style: widget.away && !widget.rides ? null : city,
              t: city == null || widget.rides && !widget.away
                  ? (widget.away ? 0 : 1)
                  : _open.value,
              // The words on the wall go before the sheet that comes.
              forward: !(widget.rides && widget.away) ||
                  widget.turn.status == AnimationStatus.reverse,
              away: widget.away,
              from: widget.hinge,
              end: widget.hinge > 0 && !(widget.rides && widget.away)
                  ? R99Cover.maybeOf(context)?.stand.value?.end
                  : null,
              slide: widget.rides ? 0 : N77Wipe.shift,
              child: child!,
            ),
          ),
        ),
        child: widget.child,
      ),
    );
  }
}

/// Keeps the edge-swipe back gesture on iOS. That slide moves two pages at
/// once, so each pushed page is grounded.
class R99CupertinoPageTransitionsBuilder extends PageTransitionsBuilder {
  const R99CupertinoPageTransitionsBuilder();

  static const _slide = CupertinoPageTransitionsBuilder();

  @override
  Duration get transitionDuration => _slide.transitionDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _slide.buildTransitions(
    route,
    context,
    animation,
    secondaryAnimation,
    _grounded(context, route, child, overlaps: true),
  );
}
