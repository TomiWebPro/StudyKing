import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_rain.dart';

/// The ground of the 1999 interface: two pools of light, film grain and a
/// vignette, painted once and kept in its own layer.
class R99Ground extends StatelessWidget {
  const R99Ground({super.key, required this.style});

  final R99Style style;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: R99GroundPainter(style: style),
          size: Size.infinite,
        ),
      ),
    ),
  );
}

/// [R99Ground] with rain falling over it, behind the whole app.
class R99Backdrop extends StatelessWidget {
  const R99Backdrop({super.key, required this.style});

  final R99Style style;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      R99Ground(style: style),
      // Rain on paper is a print, not weather: fewer, fainter strokes.
      R99Rain(
        color: style.rain.withValues(alpha: style.isDark ? 0.75 : 0.5),
        density: style.isDark ? 1 : 0.7,
      ),
    ],
  );
}

class R99GroundPainter extends CustomPainter {
  const R99GroundPainter({required this.style});

  final R99Style style;

  static const double _grainSize = 160;
  static ui.Image? _nightGrain;
  static ui.Image? _paperGrain;

  /// Grain is drawn once per process into a tile; generating noise while the
  /// app runs would cost a full-screen repaint of thousands of points.
  static ui.Image _grain({required bool dark}) {
    final cached = dark ? _nightGrain : _paperGrain;
    if (cached != null) return cached;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final random = math.Random(1999);
    final paint = Paint();
    for (var i = 0; i < 2600; i++) {
      final light = random.nextBool();
      paint.color = (light ? Colors.white : Colors.black).withValues(
        alpha: (dark ? 0.022 : 0.03) + random.nextDouble() * 0.04,
      );
      canvas.drawRect(
        Rect.fromLTWH(
          random.nextDouble() * _grainSize,
          random.nextDouble() * _grainSize,
          1,
          1,
        ),
        paint,
      );
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(_grainSize.toInt(), _grainSize.toInt());
    picture.dispose();
    return dark ? _nightGrain = image : _paperGrain = image;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [style.background, style.backgroundDeep],
        ).createShader(rect),
    );

    void pool(Alignment center, double radius, Color color, double alpha) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: center,
            radius: radius,
            colors: [
              color.withValues(alpha: alpha),
              color.withValues(alpha: alpha * 0.35),
              color.withValues(alpha: 0),
            ],
            stops: const [0, 0.45, 1],
          ).createShader(rect),
      );
    }

    pool(const Alignment(-0.7, -0.9), 1.15, style.glowCool, 0.62);
    pool(const Alignment(1, -0.35), 1.0, style.glowWarm, 0.46);
    pool(const Alignment(-0.2, 1.15), 0.8, style.glowWarm, 0.3);

    if (!style.isDark) {
      // Laid paper: faint horizontal fibres.
      final fibre = Paint()
        ..color = style.text.withValues(alpha: 0.028)
        ..strokeWidth = 1;
      for (double y = 0.5; y < size.height; y += 4) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), fibre);
      }
    }

    canvas
      ..drawRect(
        rect,
        Paint()
          ..shader = ImageShader(
            _grain(dark: style.isDark),
            TileMode.repeated,
            TileMode.repeated,
            Matrix4.identity().storage,
          ),
      )
      ..drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            radius: 1.05,
            colors: [
              Colors.transparent,
              (style.isDark ? Colors.black : const Color(0xFF503720))
                  .withValues(alpha: style.isDark ? 0.55 : 0.2),
            ],
            stops: const [0.5, 1],
          ).createShader(rect),
      );
  }

  @override
  bool shouldRepaint(R99GroundPainter oldDelegate) =>
      oldDelegate.style != style;
}
