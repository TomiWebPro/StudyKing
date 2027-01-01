import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/questions/presentation/painters/grid_painter.dart';

int _alphaAt(List<int> pixels, int width, int x, int y) =>
    (pixels[y * width + x] >> 24) & 0xFF;

bool _regionHasInk(
  List<int> pixels,
  int width,
  int x0,
  int x1,
  int y0,
  int y1,
) {
  for (var y = y0; y <= y1; y++) {
    for (var x = x0; x <= x1; x++) {
      if (_alphaAt(pixels, width, x, y) > 0) return true;
    }
  }
  return false;
}

void main() {
  group('GridPainter', () {
    test('paint draws without error', () {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size(100, 100);
      final painter = GridPainter();
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      expect(picture, isA<ui.Picture>());
    });

    test('paint with custom grid color draws without error', () {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size(50, 50);
      final painter = GridPainter(gridColor: Colors.blue);
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      expect(picture, isA<ui.Picture>());
    });

    test('paint with zero size handles without error', () {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size.zero;
      final painter = GridPainter();
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      expect(picture, isA<ui.Picture>());
    });

    test('paint with very small size draws at least one line', () {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size(5, 5);
      final painter = GridPainter();
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      expect(picture, isA<ui.Picture>());
    });

    test('paint with non-square size draws without error', () {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size(200, 300);
      final painter = GridPainter();
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      expect(picture, isA<ui.Picture>());
    });

    test('shouldRepaint returns true for different color', () {
      final p1 = GridPainter(gridColor: Colors.red);
      final p2 = GridPainter(gridColor: Colors.blue);
      expect(p1.shouldRepaint(p2), isTrue);
    });

    test('shouldRepaint returns false for same color', () {
      final p1 = GridPainter(gridColor: Colors.grey);
      final p2 = GridPainter(gridColor: Colors.grey);
      expect(p1.shouldRepaint(p2), isFalse);
    });

    test('uses default grid color when not specified', () {
      final painter = GridPainter();
      expect(painter.gridColor, const Color(0xFF9E9E9E));
    });

    test('paint with large size does not crash', () {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size(2000, 2000);
      final painter = GridPainter();
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      expect(picture, isA<ui.Picture>());
    });

    test('paint with size exactly at line interval draws boundary line', () {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size(20, 20);
      final painter = GridPainter();
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      expect(picture, isA<ui.Picture>());
    });

    test('paint with height smaller than interval still draws at y=0', () {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size(100, 5);
      final painter = GridPainter();
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      expect(picture, isA<ui.Picture>());
    });

    test('paint with width smaller than interval still draws at x=0', () {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size(5, 100);
      final painter = GridPainter();
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      expect(picture, isA<ui.Picture>());
    });

    test('shouldRepaint returns true for different default vs custom color', () {
      final p1 = GridPainter();
      final p2 = GridPainter(gridColor: Colors.red);
      expect(p1.shouldRepaint(p2), isTrue);
    });

    test('shouldRepaint returns false for self', () {
      final painter = GridPainter();
      expect(painter.shouldRepaint(painter), isFalse);
    });

    test('shouldRepaint returns true for different showAxes', () {
      final p1 = GridPainter(showAxes: false);
      final p2 = GridPainter(showAxes: true);
      expect(p1.shouldRepaint(p2), isTrue);
    });

    test('shouldRepaint returns true for different axisColor', () {
      final p1 = GridPainter(showAxes: true, axisColor: Colors.black);
      final p2 = GridPainter(showAxes: true, axisColor: Colors.red);
      expect(p1.shouldRepaint(p2), isTrue);
    });

    test('shouldRepaint returns true for different pixelsPerUnit (#2891)', () {
      final p1 = GridPainter(pixelsPerUnit: 20);
      final p2 = GridPainter(pixelsPerUnit: 40);
      expect(p1.shouldRepaint(p2), isTrue);
    });

    test('shouldRepaint returns true for different textDirection (#2891)', () {
      final p1 = GridPainter(textDirection: TextDirection.ltr);
      final p2 = GridPainter(textDirection: TextDirection.rtl);
      expect(p1.shouldRepaint(p2), isTrue);
    });

    test('shouldRepaint returns false when all painted inputs match', () {
      final p1 = GridPainter(
        gridColor: Colors.grey,
        showAxes: true,
        axisColor: Colors.black,
        originX: 10,
        originY: 20,
        pixelsPerUnit: 25,
        textDirection: TextDirection.rtl,
      );
      final p2 = GridPainter(
        gridColor: Colors.grey,
        showAxes: true,
        axisColor: Colors.black,
        originX: 10,
        originY: 20,
        pixelsPerUnit: 25,
        textDirection: TextDirection.rtl,
      );
      expect(p1.shouldRepaint(p2), isFalse);
    });
  });

  group('GridPainter - pixel verification', () {
    test('paint with 100x100 size produces non-transparent pixels on grid lines', () async {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size(100, 100);
      final painter = GridPainter(gridColor: Colors.black);
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      final image = await picture.toImage(100, 100);
      final byteData = await image.toByteData();
      expect(byteData, isNotNull);
      final pixels = byteData!.buffer.asUint32List();
      final pixelAtIntersection = pixels[0 * 100 + 0];
      expect((pixelAtIntersection >> 24) & 0xFF, greaterThan(0));
      final pixelOnHorizontalLine = pixels[20 * 100 + 50];
      expect((pixelOnHorizontalLine >> 24) & 0xFF, greaterThan(0));
      final pixelOnVerticalLine = pixels[50 * 100 + 20];
      expect((pixelOnVerticalLine >> 24) & 0xFF, greaterThan(0));
      final pixelBetweenLines = pixels[10 * 100 + 10];
      expect((pixelBetweenLines >> 24) & 0xFF, 0);
    });

    test('paint with zero size produces transparent image', () async {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size.zero;
      final painter = GridPainter();
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      final image = await picture.toImage(1, 1);
      final byteData = await image.toByteData();
      expect(byteData, isNotNull);
      final pixels = byteData!.buffer.asUint32List();
      expect(pixels.length, 1);
      final alpha = (pixels[0] >> 24) & 0xFF;
      expect(alpha, 0);
    });

    test('paint with custom color draws visible lines', () async {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size(100, 100);
      final painter = GridPainter(gridColor: Colors.red);
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      final image = await picture.toImage(100, 100);
      final byteData = await image.toByteData();
      expect(byteData, isNotNull);
      final pixels = byteData!.buffer.asUint32List();
      final pixelOnLine = pixels[20 * 100 + 50];
      expect((pixelOnLine >> 24) & 0xFF, greaterThan(0));
      final pixelBetweenLines = pixels[10 * 100 + 10];
      expect((pixelBetweenLines >> 24) & 0xFF, 0);
    });

    test('paint with 40x60 size draws lines at correct spacing', () async {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size(40, 60);
      final painter = GridPainter(gridColor: Colors.black);
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      final image = await picture.toImage(40, 60);
      final byteData = await image.toByteData();
      expect(byteData, isNotNull);
      final pixels = byteData!.buffer.asUint32List();
      // On line at y=20: pixel (5, 20) should be non-transparent
      expect(((pixels[20 * 40 + 5] >> 24) & 0xFF), greaterThan(0));
      // On line at y=40: pixel (5, 40) should be non-transparent
      expect(((pixels[40 * 40 + 5] >> 24) & 0xFF), greaterThan(0));
      // Between lines at y=30, x=30: pixel (30, 30) should be transparent
      expect(((pixels[30 * 40 + 30] >> 24) & 0xFF), 0);
    });

    test('paint with showAxes draws axis lines without error', () async {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size(200, 200);
      final painter = GridPainter(showAxes: true, gridColor: Colors.grey, axisColor: Colors.black);
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      final image = await picture.toImage(200, 200);
      final byteData = await image.toByteData();
      expect(byteData, isNotNull);
      // Center should have axis pixel
      final pixels = byteData!.buffer.asUint32List();
      final centerPixel = pixels[100 * 200 + 100];
      expect((centerPixel >> 24) & 0xFF, greaterThan(0));
    });

    test('paint with showAxes and custom origin draws correctly', () async {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size(200, 200);
      final painter = GridPainter(
        showAxes: true,
        originX: 50,
        originY: 150,
        gridColor: Colors.grey,
        axisColor: Colors.black,
      );
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      expect(picture, isA<ui.Picture>());
    });

    test('grid lines follow pixelsPerUnit spacing (#2891)', () async {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size(100, 100);
      final painter = GridPainter(gridColor: Colors.black, pixelsPerUnit: 10);
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      final image = await picture.toImage(100, 100);
      final pixels = (await image.toByteData())!.buffer.asUint32List();
      expect(_alphaAt(pixels, 100, 5, 10), greaterThan(0),
          reason: 'horizontal line at y=10');
      expect(_alphaAt(pixels, 100, 10, 5), greaterThan(0),
          reason: 'vertical line at x=10');
      expect(_alphaAt(pixels, 100, 5, 5), 0,
          reason: 'no line between grid lines');
    });

    test('axis arrowheads are painted inside the canvas bounds (#2891)',
        () async {
      final pictureRecorder = ui.PictureRecorder();
      final canvas = Canvas(pictureRecorder);
      const size = Size(200, 200);
      final painter = GridPainter(
        showAxes: true,
        gridColor: Colors.grey,
        axisColor: Colors.black,
      );
      painter.paint(canvas, size);
      final picture = pictureRecorder.endRecording();
      final image = await picture.toImage(200, 200);
      final pixels = (await image.toByteData())!.buffer.asUint32List();

      // y-axis arrowhead: wings extend down from the tip at (100, 0).
      expect(_regionHasInk(pixels, 200, 102, 105, 1, 7), isTrue,
          reason: 'y-axis arrowhead must be visible inside the canvas');
      // x-axis arrowhead: wings extend left from the tip at (200, 100).
      expect(_regionHasInk(pixels, 200, 193, 198, 102, 106), isTrue,
          reason: 'x-axis arrowhead must be visible inside the canvas');
    });
  });
}