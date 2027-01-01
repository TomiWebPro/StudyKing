import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/widgets/r99/r99_page_transitions.dart';

/// The route of every named page. It fades in, and in an interface with a room
/// it turns in like a leaf, or along an edge of light, and brings its own wall.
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

  static const _leaf = R99PageTransitionsBuilder(),
      _edge = R99PageTransitionsBuilder(wipes: true);

  static R99PageTransitionsBuilder _way(BuildContext? context) =>
      context != null && N77Style.maybeOf(context) != null ? _edge : _leaf;

  /// Read when the route is pushed, which sets its pace for good.
  bool get _turns {
    final context = navigator?.context;
    return context != null && hasRoomBehind(context);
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
      ? _way(navigator?.context).entersIn
      : _turns
      ? _way(navigator?.context).transitionDuration
      : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration => _fromCover
      ? _way(navigator?.context).returnsIn
      : _turns
      ? _way(navigator?.context).reverseTransitionDuration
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
  ) => !hasRoomBehind(context)
      ? super.buildTransitions(context, animation, secondaryAnimation, child)
      : _way(context).buildTransitions(
          this,
          context,
          animation,
          secondaryAnimation,
          child,
        );
}
