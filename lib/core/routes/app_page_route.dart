import 'package:flutter/material.dart';
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_page_transitions.dart';

/// The route of every named page. It fades in, and in the 1999 interface it
/// turns in like a leaf and brings its own wall.
class AppPageRoute extends PageRouteBuilder<dynamic> {
  AppPageRoute({required Widget page, super.settings})
    : super(
        pageBuilder: (context, animation, secondaryAnimation) => page,
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            MediaQuery.disableAnimationsOf(context)
            ? child
            : FadeTransition(opacity: animation, child: child),
        transitionDuration: Timeouts.routeTransition,
        reverseTransitionDuration: Timeouts.routeTransition,
      );

  static const _leaf = R99PageTransitionsBuilder();

  /// Read when the route is pushed, which sets its pace for good.
  bool get _turns {
    final context = navigator?.context;
    return context != null && R99Style.maybeOf(context) != null;
  }

  /// Whether the camera has to turn before this page can be read.
  bool _fromCover = false;

  @override
  void install() {
    final context = navigator?.context;
    _fromCover =
        _turns &&
        context != null &&
        R99PageTransitionsBuilder.leavesCover(context);
    super.install();
  }

  @override
  Duration get transitionDuration => _fromCover
      ? R99PageTransitionsBuilder.entering
      : _turns
      ? _leaf.transitionDuration
      : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration => _fromCover
      ? R99PageTransitionsBuilder.returning
      : _turns
      ? _leaf.reverseTransitionDuration
      : super.reverseTransitionDuration;

  /// The first page of a tab is another kind of route and would stay where it
  /// is; this lets it leave as well.
  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      R99PageTransitionsBuilder.leaveBelow;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => R99Style.maybeOf(context) == null
      ? super.buildTransitions(context, animation, secondaryAnimation, child)
      : _leaf.buildTransitions(
          this,
          context,
          animation,
          secondaryAnimation,
          child,
        );
}
