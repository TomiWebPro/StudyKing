import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_dial.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';
import 'package:studyking/core/widgets/r99/r99_rain.dart';

/// What stands on the plinth. The room, the window and the camera never
/// change, so moving between tabs only changes the thing that is lit.
enum R99Plate {
  /// Books stacked into a house, one window still lit.
  home('the last lit window'),

  /// A card catalogue whose drawers are stairs to a small lit door.
  subjects('the card catalogue'),

  /// A pencil that is a lighthouse, with its shavings for a sea.
  practice('the lighthouse'),

  /// A desk lamp bent over an open book.
  mentor('the reading lamp'),

  /// An hourglass with a house on the fallen sand.
  focus('the hourglass');

  const R99Plate(this.caption);

  /// Printed under the figure in the second voice. An ornament, like the
  /// caption of an engraving; the page itself is named by its own title.
  final String caption;

  String asset(Brightness brightness) =>
      'assets/r99/${name}_${brightness == Brightness.dark ? 'night' : 'day'}.jpg';
}

/// How a page uses the room.
enum R99Page {
  /// The room is the page; words stand on its walls.
  cover,

  /// The page is read: a sheet covers the room except for a strip with the
  /// figure, or all of it where there is no space for one.
  sheet,
}

/// The study room behind the main tabs.
///
/// The plates are path-traced by the program in `tool/r99_plates`. Two things
/// in them are alive: the tower outside tells the real time, and the rain in
/// the window rises instead of falling.
class R99Room extends StatefulWidget {
  const R99Room({
    super.key,
    required this.style,
    required this.plate,
    this.page = R99Page.cover,
    this.railWidth = 0,
    this.clock = DateTime.now,
  });

  final R99Style style;
  final R99Plate plate;
  final R99Page page;

  /// Width of the navigation beside the page.
  final double railWidth;
  final DateTime Function() clock;

  static const double _ratio = 16 / 9;

  /// Whether the room fills the screen. Otherwise it is a band at the top and
  /// the text stands below it.
  static bool fills(Size size) =>
      size.width >= 960 && size.width >= size.height * 1.12;

  /// Width of the strip that shows the figure beside a page of [size], the
  /// navigation left out. Zero when there is no room for one.
  static double asideIn(Size size, double railWidth) =>
      size.width < 1240 || size.height < 560
      ? 0
      : (size.width * 0.27).clamp(320.0, 460.0);

  /// Where the whole plate lies for a canvas of [size]; parts of it may be
  /// outside.
  static Rect frameIn(
    Size size, {
    R99Page page = R99Page.cover,
    double railWidth = 0,
  }) {
    final aside = asideIn(size, railWidth);
    if (page == R99Page.sheet && aside > 0) {
      // The camera turns until the plinth stands in the strip.
      final height = math.max(size.height, 720.0);
      final width = height * _ratio;
      return Rect.fromLTWH(
        railWidth + aside * 0.5 - width * 0.492,
        size.height - height,
        width,
        height,
      );
    }
    if (fills(size)) {
      final width = math.max(size.width, size.height * _ratio);
      final height = width / _ratio;
      return Rect.fromLTWH(
        // Crop more from the right: the text needs the wall on the left.
        (size.width - width) * 0.62,
        (size.height - height) * 0.5,
        width,
        height,
      );
    }
    final height = math.max(
      math.min(size.height * 0.56, size.width * 1.28),
      size.width / _ratio,
    );
    final width = height * _ratio;
    // The object and the window share the middle of the band.
    final left = (size.width / 2 - width * 0.585).clamp(
      size.width - width,
      0.0,
    );
    return Rect.fromLTWH(left, 0, width, height);
  }

  @override
  State<R99Room> createState() => _R99RoomState();
}

class _R99RoomState extends State<R99Room> {
  static const _turn = Duration(milliseconds: 560);

  /// The first plate is on screen, so there is a window for the rain.
  bool _hung = false;

  /// The camera is on its way. A resized window is followed at once.
  bool _turning = false;

  @override
  void didUpdateWidget(R99Room oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page) _turning = true;
  }

  @override
  Widget build(BuildContext context) {
    final R99Room(:style, :plate, :page, :railWidth, :clock) = widget;
    final still = MediaQuery.disableAnimationsOf(context);
    final cover = page == R99Page.cover;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            final frame = R99Room.frameIn(
              size,
              page: page,
              railWidth: railWidth,
            );
            final aside = R99Room.asideIn(size, railWidth);
            return ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: style.background),
                  TweenAnimationBuilder<Rect?>(
                    tween: RectTween(end: frame),
                    duration: still || !_turning ? Duration.zero : _turn,
                    curve: Curves.easeInOutCubic,
                    onEnd: () => _turning = false,
                    builder: (context, rect, child) => Stack(
                      children: [
                        Positioned.fromRect(rect: rect ?? frame, child: child!),
                      ],
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _plate(still),
                        // Beside a sheet the window is out of the picture.
                        TickerMode(
                          enabled: cover || aside == 0,
                          child: _arrive(
                            _hung && (cover || aside == 0),
                            still,
                            R99Window(style: style, clock: clock),
                          ),
                        ),
                      ],
                    ),
                  ),
                  _arrive(
                    cover,
                    still,
                    RepaintBoundary(
                      child: CustomPaint(
                        painter: _ScrimPainter(
                          style: style,
                          frame: R99Room.frameIn(size),
                          fills: R99Room.fills(size),
                        ),
                      ),
                    ),
                  ),
                  _arrive(
                    !cover,
                    still,
                    RepaintBoundary(
                      child: CustomPaint(
                        painter: _SheetVeilPainter(
                          ground: style.background,
                          from: aside == 0 ? null : railWidth + aside,
                          rail: railWidth,
                          dark: style.isDark,
                        ),
                      ),
                    ),
                  ),
                  if (aside > 0)
                    Positioned(
                      left: railWidth,
                      top: 24,
                      width: aside,
                      child: AnimatedSwitcher(
                        duration: still ? Duration.zero : R99Motion.hover,
                        layoutBuilder: (current, previous) => Stack(
                          alignment: AlignmentDirectional.topStart,
                          children: [...previous, ?current],
                        ),
                        child: cover
                            ? const SizedBox.shrink()
                            : _Caption(
                                key: ValueKey(plate),
                                style: style,
                                plate: plate,
                              ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _plate(bool still) => AnimatedSwitcher(
    duration: still ? Duration.zero : _turn,
    switchInCurve: Curves.easeOut,
    // The last plate stays whole underneath until the new one covers it;
    // fading both would dip to black.
    switchOutCurve: const Threshold(0),
    layoutBuilder: (current, previous) =>
        Stack(fit: StackFit.expand, children: [...previous, ?current]),
    child: Image.asset(
      widget.plate.asset(widget.style.brightness),
      key: ValueKey((widget.plate, widget.style.brightness)),
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
      frameBuilder: (context, child, frame, sync) {
        if (frame != null && !_hung) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _hung = true);
          });
        }
        return _arrive(frame != null, still, child);
      },
    ),
  );

  Widget _arrive(bool here, bool still, Widget child) => AnimatedOpacity(
    opacity: here ? 1 : 0,
    duration: still ? Duration.zero : R99Motion.enter,
    curve: Curves.easeOut,
    child: child,
  );
}

/// The number of the figure and its caption, over the strip.
class _Caption extends StatelessWidget {
  const _Caption({super.key, required this.style, required this.plate});

  final R99Style style;
  final R99Plate plate;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(start: 26),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Text(
              '0${plate.index + 1}',
              textScaler: TextScaler.noScaling,
              style: R99Type.style(
                size: 76,
                color: style.titleTop,
                height: 0.95,
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: R99StarMark(color: style.star, size: 17),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          plate.caption,
          textScaler: TextScaler.noScaling,
          style: R99Type.voice(style.camel, size: 21),
        ),
      ],
    ),
  );
}

/// The sheet a page is read on. It has no edge: the light of the strip runs
/// out into it. Without a strip it lies over the whole room, thinner at the
/// top, where the figure still shows through behind the title.
class _SheetVeilPainter extends CustomPainter {
  const _SheetVeilPainter({
    required this.ground,
    required this.from,
    required this.rail,
    required this.dark,
  });

  final Color ground;
  final double? from;
  final double rail;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final edge = from;
    if (edge == null) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              ground.withValues(alpha: dark ? 0.62 : 0.7),
              ground.withValues(alpha: dark ? 0.86 : 0.88),
              // Whole before the band of a phone ends, or its edge shows.
              ground,
            ],
            stops: const [0, 0.22, 0.5],
          ).createShader(rect),
      );
      return;
    }
    double at(double x) => (x / size.width).clamp(0.0, 1.0);
    canvas
      ..drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            colors: [
              ground.withValues(alpha: 0),
              ground.withValues(alpha: 0.78),
              ground,
              ground,
            ],
            stops: [at(edge - 150), at(edge - 48), at(edge + 6), 1],
          ).createShader(rect),
      )
      // The rail and the caption stand on the wall.
      ..drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            colors: [
              ground.withValues(alpha: dark ? 0.6 : 0.66),
              ground.withValues(alpha: 0),
            ],
            stops: [at(rail * 0.55), at(rail + 150)],
          ).createShader(rect),
      );
  }

  @override
  bool shouldRepaint(_SheetVeilPainter oldDelegate) =>
      oldDelegate.ground != ground ||
      oldDelegate.from != from ||
      oldDelegate.rail != rail ||
      oldDelegate.dark != dark;
}

/// Tells pushed pages that a sheet already lies between them and the room,
/// so they do not bring a wall of their own.
///
/// It stays in the tree with [active] off, or every tab would lose its state
/// on the way from a sheet to a cover.
class R99OnSheet extends InheritedWidget {
  const R99OnSheet({super.key, required this.active, required super.child});

  final bool active;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<R99OnSheet>()?.active ?? false;

  @override
  bool updateShouldNotify(R99OnSheet oldWidget) => oldWidget.active != active;
}

/// Parts of the plate, as fractions of its width and height. The renderer
/// prints them; see `tool/r99_plates/README.md`.
abstract final class _Anchor {
  static const clock = Offset(0.72398, 0.28919);
  static const clockRadius = 0.0103;

  static const left = 0.6042, right = 0.7710, bottom = 0.4676;
  static const spring = 0.2267, top = 0.0759;
  static const mullion = (0.6850, 0.6908);
  static const bars = [(0.2218, 0.2300), (0.3080, 0.3143), (0.3960, 0.4022)];
}

/// The living part of the plate: rain between the glazing bars and the hands
/// of the tower clock.
class R99Window extends StatefulWidget {
  const R99Window({super.key, required this.style, required this.clock});

  final R99Style style;
  final DateTime Function() clock;

  @override
  State<R99Window> createState() => _R99WindowState();
}

class _R99WindowState extends State<R99Window> {
  late DateTime _now = widget.clock();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _wakeNextMinute();
  }

  void _wakeNextMinute() => _timer = Timer(
    Duration(minutes: 1) -
        Duration(seconds: _now.second, milliseconds: _now.millisecond),
    () {
      setState(() => _now = widget.clock());
      _wakeNextMinute();
    },
  );

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ClipPath(
        clipper: const _PaneClipper(),
        child: Align(
          alignment: Alignment.topLeft,
          child: LayoutBuilder(
            builder: (context, constraints) => Padding(
              padding: EdgeInsets.only(
                left: constraints.maxWidth * _Anchor.left,
                top: constraints.maxHeight * _Anchor.top,
                right: constraints.maxWidth * (1 - _Anchor.right),
                bottom: constraints.maxHeight * (1 - _Anchor.bottom),
              ),
              child: R99Rain(
                color: widget.style.rain.withValues(
                  alpha: widget.style.isDark ? 1 : 0.85,
                ),
                density: 0.5,
                scale: 0.45,
                rising: true,
              ),
            ),
          ),
        ),
      ),
      CustomPaint(
        painter: _HandsPainter(
          time: DialTime.of(_now),
          ink: widget.style.isDark
              ? const Color(0xFF1B1713)
              : const Color(0xFF4A463F),
        ),
      ),
    ],
  );
}

/// The glass of the arched window without its bars.
class _PaneClipper extends CustomClipper<Path> {
  const _PaneClipper();

  @override
  Path getClip(Size size) {
    double x(double v) => v * size.width;
    double y(double v) => v * size.height;
    final glass = Path()
      ..moveTo(x(_Anchor.left), y(_Anchor.bottom))
      ..lineTo(x(_Anchor.left), y(_Anchor.spring))
      ..arcToPoint(
        Offset(x(_Anchor.right), y(_Anchor.spring)),
        radius: Radius.elliptical(
          x(_Anchor.right - _Anchor.left) / 2,
          y(_Anchor.spring - _Anchor.top),
        ),
      )
      ..lineTo(x(_Anchor.right), y(_Anchor.bottom))
      ..close();
    final bars = Path()
      ..addRect(
        Rect.fromLTRB(x(_Anchor.mullion.$1), 0, x(_Anchor.mullion.$2), y(1)),
      );
    for (final (from, to) in _Anchor.bars) {
      bars.addRect(Rect.fromLTRB(0, y(from), size.width, y(to)));
    }
    return Path.combine(PathOperation.difference, glass, bars);
  }

  @override
  bool shouldReclip(_PaneClipper oldClipper) => false;
}

class _HandsPainter extends CustomPainter {
  const _HandsPainter({required this.time, required this.ink});

  final DialTime time;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(
      _Anchor.clock.dx * size.width,
      _Anchor.clock.dy * size.height,
    );
    final radius = _Anchor.clockRadius * size.width;
    final paint = Paint()..color = ink;
    paintDialHand(
      canvas,
      center,
      time.hour,
      length: radius * 0.52,
      width: math.max(1.6, radius * 0.2),
      paint: paint,
    );
    paintDialHand(
      canvas,
      center,
      time.minute,
      length: radius * 0.84,
      width: math.max(1.2, radius * 0.13),
      paint: paint,
    );
  }

  @override
  bool shouldRepaint(_HandsPainter oldDelegate) =>
      oldDelegate.time != time || oldDelegate.ink != ink;
}

/// Lets the ground come up where text stands: the wall on the left and the
/// floor at the bottom, or everything below the band.
class _ScrimPainter extends CustomPainter {
  const _ScrimPainter({
    required this.style,
    required this.frame,
    required this.fills,
  });

  final R99Style style;
  final Rect frame;
  final bool fills;

  @override
  void paint(Canvas canvas, Size size) {
    final ground = style.background;
    void wash(Rect rect, Alignment from, Alignment to, List<double> alphas) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: from,
            end: to,
            colors: [
              for (final alpha in alphas) ground.withValues(alpha: alpha),
            ],
          ).createShader(rect),
      );
    }

    final dark = style.isDark;
    if (fills) {
      wash(
        Rect.fromLTWH(0, 0, size.width * 0.5, size.height),
        Alignment.centerLeft,
        Alignment.centerRight,
        dark ? const [0.62, 0.42, 0] : const [0.74, 0.5, 0],
      );
      final foot = size.height * 0.3;
      wash(
        Rect.fromLTWH(0, size.height - foot, size.width, foot),
        Alignment.bottomCenter,
        Alignment.topCenter,
        dark ? const [0.8, 0.4, 0] : const [0.82, 0.45, 0],
      );
      return;
    }
    final foot = frame.height * 0.46;
    wash(
      Rect.fromLTWH(0, frame.bottom - foot, size.width, foot + 1),
      Alignment.bottomCenter,
      Alignment.topCenter,
      const [1, 0.72, 0],
    );
    wash(
      Rect.fromLTWH(0, 0, size.width, frame.height * 0.34),
      Alignment.topCenter,
      Alignment.bottomCenter,
      dark ? const [0.6, 0.35, 0] : const [0.7, 0.45, 0],
    );
  }

  @override
  bool shouldRepaint(_ScrimPainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.frame != frame ||
      oldDelegate.fills != fills;
}
