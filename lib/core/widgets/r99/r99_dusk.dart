import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

/// Lets the whole window go dark when a sheet opens over one tab.
///
/// The sheet belongs to the navigator of its tab, so its barrier ends where
/// the tab ends, with a hard edge down the middle of the room. This paints the
/// same shade over everything beside it.
class R99Dusk extends StatefulWidget {
  const R99Dusk({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  /// To be given to the navigator of the tab.
  static NavigatorObserver? observerOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Watch>()?.observer;

  @override
  State<R99Dusk> createState() => _R99DuskState();
}

class _R99DuskState extends State<R99Dusk> {
  final _Observer _observer = _Observer();

  @override
  void dispose() {
    _observer.open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Watch(
    observer: _observer,
    child: ValueListenableBuilder(
      valueListenable: _observer.open,
      builder: (context, route, child) => CustomPaint(
        foregroundPainter: widget.active && route != null
            ? _DuskPainter(route)
            : null,
        child: child,
      ),
      child: widget.child,
    ),
  );
}

class _Watch extends InheritedWidget {
  const _Watch({required this.observer, required super.child});

  final NavigatorObserver observer;

  @override
  bool updateShouldNotify(_Watch oldWidget) => oldWidget.observer != observer;
}

class _Observer extends NavigatorObserver {
  /// The route whose barrier is on screen.
  final ValueNotifier<ModalRoute<dynamic>?> open = ValueNotifier(null);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute && route.barrierColor != null) open.value = route;
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route != open.value) return;
    // The one below takes over; the last one stays until it is light again.
    if (previousRoute is PopupRoute && previousRoute.barrierColor != null) {
      open.value = previousRoute;
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route == open.value) open.value = null;
  }
}

class _DuskPainter extends CustomPainter {
  _DuskPainter(this.route) : super(repaint: route.animation);

  final ModalRoute<dynamic> route;

  @override
  void paint(Canvas canvas, Size size) {
    final color = route.barrierColor;
    final t = route.barrierCurve.transform(
      route.animation?.value.clamp(0.0, 1.0) ?? 0,
    );
    if (color == null || t == 0) return;
    final tab = Offset.zero & size;
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        // Further than any window reaches.
        ..addRect(tab.inflate(8000))
        ..addRect(tab),
      Paint()..color = color.withValues(alpha: color.a * t),
    );
  }

  @override
  bool shouldRepaint(_DuskPainter oldDelegate) => oldDelegate.route != route;

  @override
  bool hitTest(Offset position) => false;
}
