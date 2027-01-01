import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

enum DrawingTool { freehand, line, rectangle, circle, plotPoint, eraser }

enum CanvasInputMode { draw, handwriteText, handwriteMath }

class Stroke {
  final List<DrawingPoint> points;
  final Color color;
  final double strokeWidth;
  final DrawingTool tool;

  Stroke({
    required this.points,
    this.color = Colors.black,
    this.strokeWidth = 3,
    this.tool = DrawingTool.freehand,
  });
}

class DrawingPoint {
  final Offset point;
  final double? pressure;

  DrawingPoint({required this.point, this.pressure});
}

class UndoableStroke {
  final Stroke stroke;

  const UndoableStroke({required this.stroke});
}
