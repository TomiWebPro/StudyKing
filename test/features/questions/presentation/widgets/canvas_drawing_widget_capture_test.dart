import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/questions/presentation/painters/drawing_painter.dart';
import 'package:studyking/features/questions/presentation/widgets/canvas_drawing_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

final _l10n = AppLocalizationsEn();

const _surface = Color(0xFFFFFFFF);
const _gridBlue = Color(0xFF1565C0);

ThemeData _theme({required Color gridColor}) {
  final scheme = ColorScheme.fromSeed(seedColor: _gridBlue).copyWith(
    surface: _surface,
    outlineVariant: gridColor,
    onSurfaceVariant: const Color(0xFF101010),
  );
  return ThemeData(colorScheme: scheme);
}

Widget _buildWidget({
  required ThemeData theme,
  required ValueChanged<Uint8List> onDrawingComplete,
  bool showTools = false,
}) {
  return MaterialApp(
    theme: theme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: Scaffold(
      body: CanvasDrawingWidget(
        onDrawingComplete: onDrawingComplete,
        showTools: showTools,
      ),
    ),
  );
}

/// The CustomPaint that renders the student's strokes. It fills the capture
/// boundary, so its render box maps canvas coordinates to saved-image pixels.
final Finder _strokePainter = find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is DrawingPainter,
);

Future<void> _tapSaveAndWait(WidgetTester tester) async {
  // RepaintBoundary.toImage rasterizes on the real event loop, outside the
  // fake clock, so the save flow has to run inside runAsync.
  await tester.runAsync(() async {
    await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await Future.delayed(const Duration(milliseconds: 500));
    await tester.pump();
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

class _DecodedPng {
  final int width;
  final int height;
  final ByteData rgba;

  const _DecodedPng(this.width, this.height, this.rgba);

  Color pixelAt(int x, int y) {
    final offset = (y * width + x) * 4;
    return Color.fromARGB(
      rgba.getUint8(offset + 3),
      rgba.getUint8(offset),
      rgba.getUint8(offset + 1),
      rgba.getUint8(offset + 2),
    );
  }
}

Future<_DecodedPng> _decodePng(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final image = frame.image;
  try {
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    return _DecodedPng(image.width, image.height, rgba!);
  } finally {
    image.dispose();
    codec.dispose();
  }
}

void main() {
  group('CanvasDrawingWidget capture pixels', () {
    testWidgets('saved PNG excludes the editor buttons and has an opaque background',
        (tester) async {
      Uint8List? captured;
      await tester.pumpWidget(_buildWidget(
        // A grid the same colour as the surface keeps the corner region a flat
        // background, so any chrome pixel there is unambiguous.
        theme: _theme(gridColor: _surface),
        onDrawingComplete: (data) => captured = data,
      ));

      final paintBox = tester.renderObject<RenderBox>(_strokePainter);
      final gesture = await tester.startGesture(paintBox.localToGlobal(const Offset(60, 140)));
      await gesture.moveBy(const Offset(60, 0));
      await gesture.up();
      await tester.pump();

      await _tapSaveAndWait(tester);
      expect(captured, isNotNull);

      await tester.runAsync(() async {
        final png = await _decodePng(captured!);
        final scale = png.width / paintBox.size.width;

        // The region the undo/redo/clear buttons occupy in the live widget.
        final cornerLeft = (paintBox.size.width - 190) * scale;
        final cornerBottom = 70 * scale;
        final chromePixels = <String>[];
        for (var y = 0; y < cornerBottom.round(); y++) {
          for (var x = cornerLeft.round(); x < png.width; x++) {
            if (png.pixelAt(x, y) != _surface && chromePixels.length < 5) {
              chromePixels.add('($x, $y) = ${png.pixelAt(x, y)}');
            }
          }
        }
        expect(
          chromePixels,
          isEmpty,
          reason: 'button chrome leaked into the saved drawing at $chromePixels',
        );

        var transparentPixels = 0;
        for (var y = 0; y < png.height; y++) {
          for (var x = 0; x < png.width; x++) {
            if (png.pixelAt(x, y).a < 1.0) transparentPixels++;
          }
        }
        expect(
          transparentPixels,
          0,
          reason: 'the saved drawing must have an explicit opaque background',
        );
      });
    });

    testWidgets('an eraser stroke leaves the background and grid, not a colour patch',
        (tester) async {
      Uint8List? captured;
      await tester.pumpWidget(_buildWidget(
        theme: _theme(gridColor: _gridBlue),
        onDrawingComplete: (data) => captured = data,
        showTools: true,
      ));

      final paintBox = tester.renderObject<RenderBox>(_strokePainter);

      final ink = await tester.startGesture(paintBox.localToGlobal(const Offset(80, 100)));
      await ink.moveBy(const Offset(220, 0));
      await ink.up();
      await tester.pump();

      await tester.tap(find.byIcon(Icons.auto_fix_high));
      await tester.pump();

      final erase = await tester.startGesture(paintBox.localToGlobal(const Offset(60, 100)));
      await erase.moveBy(const Offset(260, 0));
      await erase.up();
      await tester.pump();

      await _tapSaveAndWait(tester);
      expect(captured, isNotNull);

      await tester.runAsync(() async {
        final png = await _decodePng(captured!);
        final scale = png.width / paintBox.size.width;

        var bluePixels = 0;
        var darkPixels = 0;
        for (var y = (94 * scale).round(); y < (106 * scale).round(); y++) {
          for (var x = (70 * scale).round(); x < (300 * scale).round(); x++) {
            final color = png.pixelAt(x, y);
            if (color.r < 0.4 && color.g < 0.4 && color.b < 0.4) darkPixels++;
            if (color.b > 0.5 && color.b > color.r + 0.25) bluePixels++;
          }
        }
        expect(
          darkPixels,
          0,
          reason: 'the eraser must remove the ink instead of covering it',
        );
        expect(
          bluePixels,
          greaterThan(0),
          reason: 'the grid under the erased stroke must show through',
        );
      });
    });
  });
}
