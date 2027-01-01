import 'dart:math' as math;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

class GridPainter extends CustomPainter {
  final Color gridColor;
  final bool showAxes;
  final Color axisColor;
  final double originX;
  final double originY;
  final double pixelsPerUnit;

  final TextScaler textScaler;
  final String? fontFamily;
  final TextDirection textDirection;

  GridPainter({
    this.gridColor = const Color(0xFF9E9E9E),
    this.showAxes = false,
    this.axisColor = Colors.black,
    this.originX = 0,
    this.originY = 0,
    this.pixelsPerUnit = 20,
    this.textScaler = TextScaler.noScaling,
    this.fontFamily,
    this.textDirection = TextDirection.ltr,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;
    // Labels are placed with pixelsPerUnit, so the grid lines must use the
    // same spacing or the ticks and the numbers disagree.
    final step = pixelsPerUnit > 0 ? pixelsPerUnit : 20.0;
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }

    if (!showAxes) return;

    final oy = originY > 0 ? originY : size.height / 2;
    final ox = originX > 0 ? originX : size.width / 2;

    final axisPaint = Paint()
      ..color = axisColor
      ..strokeWidth = 2.0;

    canvas.drawLine(Offset(ox, 0), Offset(ox, size.height), axisPaint);
    canvas.drawLine(Offset(0, oy), Offset(size.width, oy), axisPaint);

    // Point the arrowheads inward from the canvas edges: the tip sits on the
    // axis end and the wings extend into the canvas, so they are visible
    // instead of being clipped outside the bounds.
    _drawArrow(canvas, Offset(ox, math.min(10.0, size.height)), Offset(ox, 0), axisPaint);
    _drawArrow(canvas, Offset(size.width - math.min(10.0, size.width), oy), Offset(size.width, oy), axisPaint);

    final labelStyle = TextStyle(color: axisColor, fontSize: 10, fontFamily: fontFamily);

    // Leave room for signed labels without changing the grid or tick spacing.
    final font = textScaler.scale(10);
    final stride = (font * 1.5 / step).ceil().clamp(1, 10);
    const int maxLabel = 10;
    for (int i = 1; i <= maxLabel; i++) {
      final showLabel = i % stride == 0;
      final xPos = ox + i * pixelsPerUnit;
      final yPos = oy - i * pixelsPerUnit;
      if (xPos < size.width - 5) {
        _drawTick(canvas, Offset(xPos, oy), Offset(xPos, oy + 4), gridPaint);
        if (showLabel) {
          _drawLabel(canvas, Offset(xPos, oy + 5 + font / 2), '$i', labelStyle);
        }
      }
      if (xPos > 5 && ox > 5) {
        final negXPos = ox - i * pixelsPerUnit;
        if (negXPos > 5) {
          _drawTick(canvas, Offset(negXPos, oy), Offset(negXPos, oy + 4), gridPaint);
          if (showLabel) {
            _drawLabel(canvas, Offset(negXPos, oy + 5 + font / 2), '-$i', labelStyle);
          }
        }
      }
      if (yPos > 5) {
        _drawTick(canvas, Offset(ox, yPos), Offset(ox - 4, yPos), gridPaint);
        if (showLabel) {
          _drawLabel(canvas, Offset(ox - 20, yPos), '$i', labelStyle);
        }
      }
      if (yPos < size.height - 5 && oy < size.height - 5) {
        final negYPos = oy + i * pixelsPerUnit;
        if (negYPos < size.height - 5) {
          _drawTick(canvas, Offset(ox, negYPos), Offset(ox - 4, negYPos), gridPaint);
          if (showLabel) {
            _drawLabel(canvas, Offset(ox - 6 - font, negYPos), '-$i', labelStyle);
          }
        }
      }
    }

    _drawLabel(canvas, Offset(size.width - font / 2, oy - font), 'x', labelStyle);
    _drawLabel(canvas, Offset(ox + font, font / 2), 'y', labelStyle);
  }

  void _drawArrow(Canvas canvas, Offset from, Offset to, Paint paint) {
    canvas.drawLine(from, to, paint);
    final angle = math.atan2(to.dy - from.dy, to.dx - from.dx);
    const arrowSize = 8.0;
    final arrowAngle = math.pi / 6;
    canvas.drawLine(
      to,
      Offset(to.dx - arrowSize * math.cos(angle - arrowAngle), to.dy - arrowSize * math.sin(angle - arrowAngle)),
      paint,
    );
    canvas.drawLine(
      to,
      Offset(to.dx - arrowSize * math.cos(angle + arrowAngle), to.dy - arrowSize * math.sin(angle + arrowAngle)),
      paint,
    );
  }

  void _drawTick(Canvas canvas, Offset from, Offset to, Paint paint) {
    canvas.drawLine(from, to, paint);
  }

  void _drawLabel(Canvas canvas, Offset pos, String text, TextStyle style) {
    final textPainter = TextPainter(
      text: TextSpan(text: text, style: style),
      textScaler: textScaler,
      textDirection: textDirection,
    )..layout();
    textPainter.paint(canvas, pos - Offset(textPainter.width / 2, textPainter.height / 2));
  }

  @override
  bool shouldRepaint(covariant GridPainter oldDelegate) =>
      oldDelegate.gridColor != gridColor ||
      oldDelegate.showAxes != showAxes ||
      oldDelegate.axisColor != axisColor ||
      oldDelegate.originX != originX ||
      oldDelegate.originY != originY ||
      oldDelegate.pixelsPerUnit != pixelsPerUnit ||
      oldDelegate.textScaler != textScaler ||
      oldDelegate.fontFamily != fontFamily ||
      oldDelegate.textDirection != textDirection;
}
