import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/questions/data/models/drawing_models.dart';

void main() {
  group('Stroke', () {
    test('creates with required points', () {
      final stroke = Stroke(points: []);
      expect(stroke.points, isEmpty);
    });

    test('creates with default color and stroke width', () {
      final stroke = Stroke(points: []);
      expect(stroke.color, Colors.black);
      expect(stroke.strokeWidth, 3);
    });

    test('creates with custom color', () {
      final stroke = Stroke(points: [], color: Colors.red);
      expect(stroke.color, Colors.red);
    });

    test('creates with custom stroke width', () {
      final stroke = Stroke(points: [], strokeWidth: 5.0);
      expect(stroke.strokeWidth, 5.0);
    });

    test('creates with single point', () {
      final stroke = Stroke(
        points: [DrawingPoint(point: const Offset(10, 20))],
      );
      expect(stroke.points.length, 1);
      expect(stroke.points.first.point.dx, 10);
      expect(stroke.points.first.point.dy, 20);
    });

    test('creates with multiple points', () {
      final stroke = Stroke(
        points: [
          DrawingPoint(point: const Offset(10, 20)),
          DrawingPoint(point: const Offset(30, 40)),
        ],
      );
      expect(stroke.points.length, 2);
    });

    test('creates with both custom color and stroke width', () {
      final stroke = Stroke(
        points: [DrawingPoint(point: Offset.zero)],
        color: Colors.green,
        strokeWidth: 2.0,
      );
      expect(stroke.color, Colors.green);
      expect(stroke.strokeWidth, 2.0);
    });

    test('creates with default tool', () {
      final stroke = Stroke(points: []);
      expect(stroke.tool, DrawingTool.freehand);
    });

    test('creates with custom tool', () {
      final stroke = Stroke(points: [], tool: DrawingTool.line);
      expect(stroke.tool, DrawingTool.line);
    });

    test('a single plotted point keeps its plotPoint tool and position', () {
      final stroke = Stroke(
        points: [DrawingPoint(point: const Offset(50, 50))],
        tool: DrawingTool.plotPoint,
      );
      expect(stroke.tool, DrawingTool.plotPoint);
      expect(stroke.points.single.point, const Offset(50, 50));
    });
  });

  group('DrawingPoint', () {
    test('creates with required point', () {
      final point = DrawingPoint(point: const Offset(10, 20));
      expect(point.point, const Offset(10, 20));
      expect(point.pressure, isNull);
    });

    test('creates with pressure', () {
      final point = DrawingPoint(point: const Offset(10, 20), pressure: 0.5);
      expect(point.point, const Offset(10, 20));
      expect(point.pressure, 0.5);
    });

    test('creates with zero offset', () {
      final point = DrawingPoint(point: Offset.zero, pressure: 1.0);
      expect(point.point, Offset.zero);
      expect(point.pressure, 1.0);
    });

    test('creates with negative coordinates', () {
      final point = DrawingPoint(point: const Offset(-10, -20));
      expect(point.point.dx, -10);
      expect(point.point.dy, -20);
      expect(point.pressure, isNull);
    });

    test('creates with null pressure', () {
      final point = DrawingPoint(point: const Offset(5, 10));
      expect(point.point.dx, 5);
      expect(point.point.dy, 10);
      expect(point.pressure, isNull);
    });

    test('creates with fractional pressure', () {
      final point = DrawingPoint(point: const Offset(0, 0), pressure: 0.75);
      expect(point.pressure, 0.75);
    });
  });

  group('DrawingTool', () {
    test('has all expected enum values', () {
      expect(DrawingTool.values.length, 6);
      expect(DrawingTool.values, containsAll([
        DrawingTool.freehand,
        DrawingTool.line,
        DrawingTool.rectangle,
        DrawingTool.circle,
        DrawingTool.plotPoint,
        DrawingTool.eraser,
      ]));
    });

    test('freehand is default', () {
      expect(DrawingTool.values.first, DrawingTool.freehand);
    });
  });

  group('CanvasInputMode enum', () {
    test('has three values', () {
      expect(CanvasInputMode.values.length, 3);
    });

    test('contains draw mode', () {
      expect(CanvasInputMode.draw, isNotNull);
    });

    test('contains handwriteText mode', () {
      expect(CanvasInputMode.handwriteText, isNotNull);
    });

    test('contains handwriteMath mode', () {
      expect(CanvasInputMode.handwriteMath, isNotNull);
    });
  });
}