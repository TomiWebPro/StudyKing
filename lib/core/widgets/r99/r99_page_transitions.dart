import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_backdrop.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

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
  final style = R99Style.maybeOf(context);
  final bare = route.isFirst || (!overlaps && R99OnSheet.of(context));
  return Stack(
    fit: StackFit.expand,
    children: [
      if (style != null && (!bare || route.fullscreenDialog))
        R99Ground(style: style),
      KeyedSubtree(key: const ValueKey('r99-page'), child: child),
    ],
  );
}

/// Fade-through page change for transparent pages.
///
/// Pages of the 1999 interface have no background of their own, so the
/// leaving page must be gone before the entering one appears; a regular
/// slide or zoom would show both sets of text on top of each other.
class R99PageTransitionsBuilder extends PageTransitionsBuilder {
  const R99PageTransitionsBuilder();

  // Both curves also run in reverse on a pop, where the same windows keep the
  // two pages apart: the upper one is gone before the lower one returns.
  static final _enter = CurveTween(
    curve: const Interval(0.32, 1, curve: R99Motion.enterCurve),
  );
  static final _leave = CurveTween(
    curve: const Interval(0, 0.3, curve: Curves.easeOut),
  );
  static final _cut = CurveTween(curve: const Threshold(0.01));

  @override
  Duration get transitionDuration => const Duration(milliseconds: 460);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 300);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final still = MediaQuery.disableAnimationsOf(context);
    final enter = animation.drive(still ? _cut : _enter);
    final leave = secondaryAnimation.drive(still ? _cut : _leave);
    return FadeTransition(
      opacity: ReverseAnimation(leave),
      child: FadeTransition(
        opacity: enter,
        child: AnimatedBuilder(
          animation: enter,
          builder: (context, child) => Transform.translate(
            offset: Offset(0, still ? 0 : 18 * (1 - enter.value)),
            child: child,
          ),
          child: _grounded(context, route, child),
        ),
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
