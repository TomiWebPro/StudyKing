import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_backdrop.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';

/// A sheet of paper lying in the light. It is the same object by day and by
/// night, so everything on it is set in the daylight theme.
class R99Paper extends StatelessWidget {
  const R99Paper({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
    this.lift = 1,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// How far the sheet stands off the table: the reach of its shadow.
  final double lift;

  static final Map<(double, bool), ThemeData> _prints = {};

  /// The daylight theme at the text size and touch targets of [context].
  static ThemeData themeOf(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.brightness == Brightness.light) return theme;
    final size = theme.textTheme.bodyLarge?.fontSize ?? 16;
    final large =
        theme.extension<AppTouchTargetsExtension>()?.largeTouchTargets ?? false;
    return _prints[(size, large)] ??= AppTheme.archive1999Theme(
      brightness: Brightness.light,
      fontSize: size,
      largeTouchTargets: large,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final theme = themeOf(context);
    return Theme(
      data: theme,
      child: CustomPaint(
        painter: _PaperPainter(
          paper: R99Style.paperDay.paper,
          shade: dark ? 0.6 : 0.26,
          lift: lift,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: DefaultTextStyle.merge(
            style: TextStyle(color: theme.colorScheme.onSurface),
            child: IconTheme.merge(
              data: IconThemeData(color: theme.colorScheme.onSurface),
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// The head of an index card: what the card is about, over the red line.
class R99PaperHead extends StatelessWidget {
  const R99PaperHead({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 6),
          child: Row(
            spacing: 12,
            children: [
              Expanded(child: child),
              R99StarMark(color: R99Style.paperDay.star, size: 13),
            ],
          ),
        ),
      ),
      SizedBox(
        height: 1.2,
        child: ColoredBox(color: R99Style.rustOnPaper.withValues(alpha: 0.6)),
      ),
    ],
  );
}

class _PaperPainter extends CustomPainter {
  const _PaperPainter({
    required this.paper,
    required this.shade,
    required this.lift,
  });

  final Color paper;
  final double shade;
  final double lift;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas
      ..drawRect(
        rect.shift(const Offset(8, 12) * lift),
        Paint()
          ..color = const Color(0xFF0C0D0C).withValues(alpha: shade)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 14 * lift),
      )
      ..drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [paper, Color.lerp(paper, const Color(0xFFC9B48F), 0.32)!],
          ).createShader(rect),
      )
      ..drawRect(
        rect,
        Paint()..shader = R99GroundPainter.grainShader(dark: false),
      );
  }

  @override
  bool shouldRepaint(_PaperPainter oldDelegate) =>
      oldDelegate.paper != paper ||
      oldDelegate.shade != shade ||
      oldDelegate.lift != lift;
}

/// A question that has to be answered now: a band of paper across the whole
/// room, with the answers on its right.
class R99Notice extends StatelessWidget {
  const R99Notice({
    super.key,
    required this.title,
    required this.message,
    required this.actions,
  });

  final String title;
  final String message;

  /// Built on the paper, so that buttons take its colours.
  final List<Widget> Function(BuildContext context) actions;

  /// Opens the band. It is drawn out from its middle line and fades away.
  static Future<T?> show<T>(BuildContext context, {required R99Notice notice}) {
    final themes = InheritedTheme.capture(
      from: context,
      to: Navigator.of(context, rootNavigator: true).context,
    );
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor:
          DialogTheme.of(context).barrierColor ?? const Color(0xB30C0D0C),
      transitionDuration: R99Motion.hover,
      pageBuilder: (context, _, _) => themes.wrap(notice),
      transitionBuilder: (context, animation, _, child) {
        if (MediaQuery.disableAnimationsOf(context) ||
            animation.status == AnimationStatus.reverse) {
          return FadeTransition(opacity: animation, child: child);
        }
        return AnimatedBuilder(
          animation: animation,
          builder: (context, child) => ClipRect(
            clipper: _Unroll(R99Motion.enterCurve.transform(animation.value)),
            child: child,
          ),
          child: child,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = R99Paper.themeOf(context);
    const style = R99Style.paperDay;
    final band = Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      namesRoute: true,
      label: title,
      child: R99Paper(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 26),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: Builder(
              builder: (context) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Row(
                      spacing: 8,
                      children: [
                        R99StarMark(color: style.star, size: 12),
                        Text(
                          'NOTICE',
                          textScaler: TextScaler.noScaling,
                          style: R99Type.micro(style.accentText, size: 11),
                        ),
                        Expanded(
                          child: SizedBox(
                            height: 1,
                            child: ColoredBox(color: style.line),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(title, style: theme.textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  Text(message, style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 20),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: OverflowBar(
                      spacing: 12,
                      overflowSpacing: 8,
                      alignment: MainAxisAlignment.end,
                      overflowAlignment: OverflowBarAlignment.end,
                      children: actions(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return SafeArea(
      child: Center(child: SingleChildScrollView(child: band)),
    );
  }
}

class _Unroll extends CustomClipper<Rect> {
  const _Unroll(this.t);

  final double t;

  @override
  Rect getClip(Size size) {
    final half = size.height / 2 * t;
    return Rect.fromLTRB(
      0,
      size.height / 2 - half,
      size.width,
      size.height / 2 + half,
    );
  }

  @override
  bool shouldReclip(_Unroll oldClipper) => oldClipper.t != t;
}

/// Lets a page that replaces another one fade in, without giving either a
/// new place in the tree. The page before it is already gone: two unrelated
/// pages are never on screen together.
class R99FadeThrough extends StatefulWidget {
  const R99FadeThrough({super.key, required this.page, required this.child});

  /// Changes with the page. Null turns the effect off.
  final Object? page;
  final Widget child;

  @override
  State<R99FadeThrough> createState() => _R99FadeThroughState();
}

class _R99FadeThroughState extends State<R99FadeThrough>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    value: 1,
  );
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  late final Animation<Offset> _offset = Tween(
    begin: const Offset(0, 0.014),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _controller, curve: R99Motion.enterCurve));

  @override
  void didUpdateWidget(R99FadeThrough oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.page == null || widget.page == oldWidget.page) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _opacity,
    child: SlideTransition(position: _offset, child: widget.child),
  );
}
