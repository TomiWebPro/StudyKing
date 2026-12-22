import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_dial.dart';
import 'package:studyking/core/widgets/r99/r99_rain.dart';

/// Timeline of the rewind, as fractions of [R99Rewind.length].
abstract final class _Beat {
  static const veiled = 0.1;

  /// The veil is opaque from here on, so the interface behind it can change.
  static const covered = 0.2;
  static const rainStops = 0.27;
  static const rainTurns = 0.33;
  static const countFrom = 0.33;
  static const countTo = 0.7;
  static const settled = 0.76;
  static const open = 0.845;

  static double span(double t, double from, double to) =>
      ((t - from) / (to - from)).clamp(0.0, 1.0);
}

/// The change into the 1999 interface.
///
/// Rain falls over the old screen, stops in mid-air, and runs back into the
/// sky while the year counts down from the current one to 1999. The picture
/// then parts along a line and the new interface stands behind it.
class R99Rewind extends StatefulWidget {
  const R99Rewind({
    super.key,
    required this.now,
    required this.caption,
    required this.skipLabel,
    required this.onCovered,
    required this.onDone,
  });

  static const Duration length = Duration(milliseconds: 4900);
  static const int targetYear = 1999;

  final DateTime now;
  final String caption;
  final String skipLabel;

  /// Called once, while nothing behind the veil can be seen.
  final VoidCallback onCovered;
  final VoidCallback onDone;

  @override
  State<R99Rewind> createState() => _R99RewindState();
}

class _R99RewindState extends State<R99Rewind>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: R99Rewind.length)
        ..addListener(_advance)
        ..addStatusListener((status) {
          if (status.isCompleted) widget.onDone();
        });
  final RainField _field = RainField(seed: 99, density: 1.5);
  final _RewindType _type = _RewindType();

  bool _covered = false;
  double _last = 0;
  double _travel = 0;
  double _speed = 0;

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  /// Rain speed in screens per second; negative runs upwards.
  static double _rainSpeed(double t) {
    if (t < _Beat.rainStops) {
      final brake = Curves.easeInOut.transform(
        _Beat.span(t, 0.14, _Beat.rainStops),
      );
      return 1.9 * (1 - brake);
    }
    if (t < _Beat.rainTurns) return 0;
    if (t < _Beat.countTo) {
      return -2.6 *
          Curves.easeInCubic.transform(
            _Beat.span(t, _Beat.rainTurns, _Beat.countTo - 0.12),
          );
    }
    return -2.6 *
            (1 - Curves.easeOut.transform(_Beat.span(t, _Beat.countTo, 1))) -
        0.25;
  }

  void _advance() {
    final t = _controller.value;
    _speed = _rainSpeed(t);
    _travel += _speed * (t - _last) * R99Rewind.length.inMilliseconds / 1000;
    _last = t;
    if (!_covered && t >= _Beat.covered) {
      _covered = true;
      widget.onCovered();
    }
  }

  /// Goes straight to the parting. The interface still changes under cover.
  void _skip() {
    final t = _controller.value;
    if (t >= _Beat.open - 0.02) return;
    _last = _Beat.open - 0.02;
    _controller
      ..value = _Beat.open - 0.02
      ..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    _type.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.skipLabel,
    onTap: _skip,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: _skip,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _RewindPainter(state: this, repaint: _controller),
        ),
      ),
    ),
  );
}

/// Laid-out type, kept between frames.
class _RewindType {
  double _radius = 0;
  RomanDial? _dial;
  List<TextPainter> _digits = const [];
  TextPainter? _caption;
  String? _captionText;

  RomanDial get dial => _dial!;
  List<TextPainter> get digits => _digits;
  TextPainter get caption => _caption!;

  void layout(double radius, String caption, double maxWidth) {
    if (_radius == radius && _captionText == caption) return;
    dispose();
    _radius = radius;
    _captionText = caption;
    _dial = RomanDial(
      radius: radius,
      color: R99Style.night.text.withValues(alpha: 0.5),
    );
    _digits = [
      for (var digit = 0; digit < 10; digit++)
        TextPainter(
          text: TextSpan(
            text: '$digit',
            style: R99Type.style(
              size: radius * 0.86,
              color: R99Style.night.text,
              weight: FontWeight.w600,
              height: 1.1,
              features: R99Type.tabular,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
    ];
    _caption = TextPainter(
      text: TextSpan(
        text: caption.toUpperCase(),
        style: R99Type.kicker(R99Style.night.textMuted, size: 12),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      maxLines: 2,
    )..layout(maxWidth: maxWidth);
  }

  void dispose() {
    _dial?.dispose();
    for (final digit in _digits) {
      digit.dispose();
    }
    _caption?.dispose();
    _dial = null;
    _digits = const [];
    _caption = null;
  }
}

class _RewindPainter extends CustomPainter {
  _RewindPainter({required this.state, required Listenable repaint})
    : super(repaint: repaint);

  final _R99RewindState state;

  static const _style = R99Style.night;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = state._controller.value;
    final radius = math.min(size.width * 0.42, size.height * 0.33);
    state._type.layout(
      radius,
      state.widget.caption,
      math.max(80, size.width - 64),
    );
    final center = Offset(size.width / 2, size.height * 0.47);
    final split = center.dy + radius * 0.47;

    if (t < _Beat.open) {
      _picture(canvas, size, t, center, radius, split);
      return;
    }

    // The picture parts along its own line.
    final parting = const Cubic(
      0.7,
      0,
      0.2,
      1,
    ).transform(_Beat.span(t, _Beat.open, 1));
    final up = parting * (split + 4);
    final down = parting * (size.height - split + 4);
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, 0, size.width, split - up))
      ..translate(0, -up);
    _picture(canvas, size, t, center, radius, split);
    canvas
      ..restore()
      ..save()
      ..clipRect(Rect.fromLTRB(0, split + down, size.width, size.height))
      ..translate(0, down);
    _picture(canvas, size, t, center, radius, split);
    canvas.restore();
    final edge = Paint()
      ..color = _style.accentText
      ..strokeWidth = 2;
    canvas
      ..drawLine(Offset(0, split - up), Offset(size.width, split - up), edge)
      ..drawLine(
        Offset(0, split + down),
        Offset(size.width, split + down),
        edge,
      );
  }

  void _picture(
    Canvas canvas,
    Size size,
    double t,
    Offset center,
    double radius,
    double split,
  ) {
    final rect = Offset.zero & size;
    final veil = Curves.easeIn.transform(_Beat.span(t, 0, _Beat.veiled));
    canvas
      ..drawRect(
        rect,
        Paint()..color = _style.backgroundDeep.withValues(alpha: veil),
      )
      ..drawRect(
        rect,
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  const Color(0xFF2F4552).withValues(alpha: 0.55 * veil),
                  const Color(0xFF2F4552).withValues(alpha: 0.14 * veil),
                  const Color(0xFF2F4552).withValues(alpha: 0),
                ],
                stops: const [0, 0.5, 1],
              ).createShader(
                Rect.fromCircle(
                  center: center,
                  radius: size.longestSide * 0.62,
                ),
              ),
      );

    // Still rain shows as beads; moving rain as streaks.
    state._field.paint(
      canvas,
      size,
      color: _style.rain,
      travel: state._travel + 2,
      stretch: 0.1 + state._speed.abs() * 0.75,
    );

    final reveal = Curves.easeOut.transform(_Beat.span(t, 0.12, 0.26));
    if (reveal == 0) return;
    final layer = reveal < 1;
    if (layer) {
      canvas.saveLayer(
        rect,
        Paint()..color = Colors.white.withValues(alpha: reveal),
      );
    }
    state._type.dial.paint(canvas, center);
    // Darker behind the year, so the numerals of the dial do not compete.
    canvas.drawOval(
      Rect.fromCenter(
        center: center,
        width: radius * 2.4,
        height: radius * 1.2,
      ),
      Paint()
        ..color = _style.backgroundDeep.withValues(alpha: 0.78)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.14),
    );
    _hands(canvas, t, center, radius);
    _year(canvas, t, center, radius);
    if (layer) canvas.restore();

    final line = Curves.easeInOutCubic.transform(
      _Beat.span(t, _Beat.countTo - 0.04, _Beat.settled),
    );
    if (line > 0) {
      final half = size.width / 2 * line;
      canvas.drawLine(
        Offset(center.dx - half, split),
        Offset(center.dx + half, split),
        Paint()
          ..color = _style.accentText
          ..strokeWidth = 1.5,
      );
      final caption = state._type.caption;
      final shown = _Beat.span(t, _Beat.countTo, _Beat.settled);
      canvas.saveLayer(
        Rect.fromLTRB(0, split, size.width, size.height),
        Paint()..color = Colors.white.withValues(alpha: shown),
      );
      caption.paint(
        canvas,
        Offset(center.dx - caption.width / 2, split + 18 + 8 * (1 - shown)),
      );
      canvas.restore();
    }
  }

  static double _count(double t) => Curves.easeInOutCubic.transform(
    _Beat.span(t, _Beat.countFrom, _Beat.countTo),
  );

  /// The hands start at the real time and run back to midnight.
  double _hoursLeft(double t) {
    final now = state.widget.now;
    final start = now.hour % 12 + now.minute / 60 + now.second / 3600 + 12;
    return start * (1 - _count(t));
  }

  void _hands(Canvas canvas, double t, Offset center, double radius) {
    final hours = _hoursLeft(t);
    // Leave a trail behind a hand that covers more than a few degrees a frame.
    final before = _hoursLeft(math.max(0, t - 0.0045));
    final trail = (before - hours) > 0.02 ? 9 : 0;
    for (var i = trail; i > 0; i--) {
      final ghost = DialTime.hours(hours + (before - hours) * i / trail);
      paintDialHand(
        canvas,
        center,
        ghost.minute,
        length: radius * 0.9,
        width: radius * 0.035,
        paint: Paint()
          ..color = _style.accentText.withValues(
            alpha: 0.3 * (1 - i / (trail + 1)),
          ),
      );
    }
    final time = DialTime.hours(hours);
    paintDialHand(
      canvas,
      center,
      time.hour,
      length: radius * 0.58,
      width: radius * 0.07,
      paint: Paint()..color = _style.text.withValues(alpha: 0.7),
    );
    paintDialHand(
      canvas,
      center,
      time.minute,
      length: radius * 0.9,
      width: radius * 0.04,
      paint: Paint()..color = _style.accentText,
    );
  }

  /// Four rolling drums, geared like an odometer.
  void _year(Canvas canvas, double t, Offset center, double radius) {
    final digits = state._type.digits;
    final from = state.widget.now.year.toDouble();
    final value = from + (R99Rewind.targetYear - from) * _count(t);
    final height = digits.first.height;
    final width =
        digits.map((digit) => digit.width).reduce(math.max) + radius * 0.02;
    final left = center.dx - width * 2;
    final top = center.dy - height / 2;
    // Figures have no descenders: lower them to the middle of their line.
    final sink = height * 0.085;

    // Digits fade in and out at the top and bottom instead of being cut.
    final band = Rect.fromLTWH(
      left - radius * 0.12,
      top,
      width * 4 + radius * 0.24,
      height,
    );
    canvas.saveLayer(band, Paint());
    for (var place = 0; place < 4; place++) {
      final power = math.pow(10, place).toDouble();
      final whole = (value / power).floor();
      // A drum moves only while the one to its right passes from nine to
      // zero.
      final lower = value / power - whole;
      final roll = place == 0
          ? lower
          : math.max(0.0, (lower - (1 - 1 / power)) * power);
      final x = left + width * (3 - place);
      void digit(int number, double shift) {
        final painter = digits[number % 10];
        painter.paint(
          canvas,
          Offset(x + (width - painter.width) / 2, top + sink + shift * height),
        );
      }

      digit(whole, -roll);
      if (roll > 0) digit(whole + 1, 1 - roll);
    }
    canvas
      ..drawRect(
        band,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0x00000000),
              Color(0xFF000000),
              Color(0xFF000000),
              Color(0x00000000),
            ],
            stops: [0.0, 0.12, 0.88, 1],
          ).createShader(band),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_RewindPainter oldDelegate) => oldDelegate.state != state;
}
