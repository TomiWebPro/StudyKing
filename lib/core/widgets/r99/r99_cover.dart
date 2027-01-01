import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/scheduler.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';

/// Connects the tab that lies on the open room with the room behind it.
///
/// A page opened on that tab is read like any other one, so the camera turns
/// to the figure as long as it is there. And when the tab is scrolled, the
/// room goes dark behind the text.
class R99Cover extends StatefulWidget {
  const R99Cover({super.key, required this.builder});

  /// Builds the shell. `entered` says whether a page lies over the cover.
  final Widget Function(BuildContext context, bool entered) builder;

  static R99CoverState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_Scope>()?.state;

  /// The same, but only for what is inside the tab of the cover.
  static R99CoverState? tabOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<R99CoverTab>()?.active == true
      ? maybeOf(context)
      : null;

  @override
  State<R99Cover> createState() => R99CoverState();
}

class R99CoverState extends State<R99Cover> {
  /// How far the tab is scrolled over the room.
  final ValueNotifier<double> sunk = ValueNotifier(0);

  /// How the thing in the room stands, and from where it is seen, so that a
  /// line can be drawn to it.
  final ValueNotifier<({Offset gaze, double turn})> pose = ValueNotifier((
    gaze: Offset.zero,
    turn: 0,
  ));

  /// Where the room of 2077 stands, or null before it is there.
  final ValueNotifier<N77Stand?> stand = ValueNotifier(null);

  /// Where the sheet in it can end, or null if the page needs all of it.
  final ValueNotifier<double?> foot = ValueNotifier(null);

  late final _Pages _pages = _Pages(_update);
  bool _entered = false;

  /// To be given to the navigator of the tab.
  NavigatorObserver get observer => _pages;

  /// Whether [route] lies over the cover, or the way to it.
  bool holds(Route<dynamic>? route) => _pages.open.contains(route);

  /// Whether [route] is the page next to the cover.
  bool isNext(Route<dynamic>? route) => _pages.open.firstOrNull == route;

  /// Whether nothing lies over the cover.
  bool get isBare => _pages.open.isEmpty;

  void _update() {
    if (!mounted || isBare != _entered) return;
    // A navigator may change its pages while it is built.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _update());
      return;
    }
    setState(() => _entered = !isBare);
  }

  @override
  void dispose() {
    sunk.dispose();
    pose.dispose();
    stand.dispose();
    foot.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Scope(
    state: this,
    child: Builder(builder: (context) => widget.builder(context, _entered)),
  );
}

class _Scope extends InheritedWidget {
  const _Scope({required this.state, required super.child});

  final R99CoverState state;

  @override
  bool updateShouldNotify(_Scope oldWidget) => oldWidget.state != state;
}

/// Marks what is inside the tab of the cover.
class R99CoverTab extends InheritedWidget {
  const R99CoverTab({super.key, required this.active, required super.child});

  final bool active;

  @override
  bool updateShouldNotify(R99CoverTab oldWidget) => oldWidget.active != active;
}

/// Keeps the pages above the first one, from the lowest to the highest.
class _Pages extends NavigatorObserver {
  _Pages(this.changed);

  final VoidCallback changed;
  final List<Route<dynamic>> open = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PageRoute || previousRoute == null) return;
    open.add(route);
    changed();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final place = oldRoute == null ? -1 : open.indexOf(oldRoute);
    if (place < 0) return;
    if (newRoute is PageRoute) {
      open[place] = newRoute;
    } else {
      open.removeAt(place);
    }
    changed();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _close(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _close(route);

  void _close(Route<dynamic> route) {
    if (open.remove(route)) changed();
  }
}
