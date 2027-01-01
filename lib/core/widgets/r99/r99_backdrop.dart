import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/r99_style.dart';

/// A bare wall of the study room: plaster, one lamp out of sight and film
/// grain. Pages that are read rather than looked at stand on it. Painted once
/// and kept in its own layer.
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

/// The part of a page that slides over the room: the ground comes up over
/// its first stretch, so the room sinks into it instead of being cut off.
class R99Sheet extends StatelessWidget {
  const R99Sheet({super.key, required this.style, required this.child});

  final R99Style style;
  final Widget child;

  static const double fade = 130;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _SheetPainter(style.background), child: child);
}

/// App bar over a cover: clear while the cover is at rest, and solid ground
/// once text starts to pass under it.
class R99CoverBar extends StatelessWidget implements PreferredSizeWidget {
  const R99CoverBar({
    super.key,
    required this.ground,
    required this.offset,
    required this.child,
  });

  final Color ground;
  final ValueNotifier<double> offset;
  final PreferredSizeWidget child;

  /// The first line of the cover is this far below the bar.
  static const double _reach = 14;

  @override
  Size get preferredSize => child.preferredSize;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: offset,
    builder: (context, offset, _) {
      final theme = Theme.of(context);
      final shade = (offset / _reach).clamp(0.0, 1.0);
      return Theme(
        data: theme.copyWith(
          appBarTheme: theme.appBarTheme.copyWith(
            backgroundColor: ground.withValues(alpha: shade),
          ),
        ),
        child: child,
      );
    },
  );
}

class _SheetPainter extends CustomPainter {
  const _SheetPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final end = (R99Sheet.fade / size.height).clamp(0.0, 1.0);
    // Beside the rail the sheet runs out softly; on a phone it meets the edge
    // of the screen.
    final feather = size.width < 900 ? 0.0 : 30 / size.width;
    if (feather > 0) canvas.saveLayer(rect, Paint());
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0),
            color.withValues(alpha: 0.72),
            color.withValues(alpha: 0.955),
          ],
          stops: [0, end * 0.5, end],
        ).createShader(rect),
    );
    if (feather == 0) return;
    canvas
      ..drawRect(
        rect,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = LinearGradient(
            colors: const [Color(0x00000000), Color(0xFF000000)],
            stops: [0, feather],
          ).createShader(rect),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_SheetPainter oldDelegate) => oldDelegate.color != color;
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

  /// The same grain for things that lie in the room.
  static Shader grainShader({required bool dark}) => ImageShader(
    _grain(dark: dark),
    TileMode.repeated,
    TileMode.repeated,
    Matrix4.identity().storage,
  );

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

    if (style.isDark) {
      pool(const Alignment(0.75, -1.1), 1.1, const Color(0xFF8E5B38), 0.26);
      pool(const Alignment(-1.1, 1.1), 0.9, const Color(0xFF2F4552), 0.16);
    } else {
      pool(const Alignment(0.75, -1.1), 1.2, const Color(0xFFFFF8E8), 0.62);
      pool(const Alignment(-1.1, 1.1), 0.9, const Color(0xFFB7A78E), 0.2);
    }
    canvas
      ..drawRect(rect, Paint()..shader = grainShader(dark: style.isDark))
      ..drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            radius: 1.05,
            colors: [
              Colors.transparent,
              (style.isDark ? Colors.black : const Color(0xFF503720))
                  .withValues(alpha: style.isDark ? 0.42 : 0.14),
            ],
            stops: const [0.5, 1],
          ).createShader(rect),
      );
  }

  @override
  bool shouldRepaint(R99GroundPainter oldDelegate) =>
      oldDelegate.style != style;
}
