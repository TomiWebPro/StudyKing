import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_to_image/flutter_to_image.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/stat_tile.dart';

import '../../helpers/visual_goldens.dart';

void main() {
  testWidgets('narrow practice summaries reflow into rows at large scale', (
    tester,
  ) async {
    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: const Size(375, 800),
                textScaler: TextScaler.linear(scale),
              ),
              child: SizedBox(
                width: 319,
                child: StatTile.group(const [
                  StatTile(
                    icon: Icons.today,
                    label: 'Preguntas hoy',
                    value: '2',
                  ),
                  StatTile(
                    icon: Icons.schedule,
                    label: 'Pendientes de repaso',
                    value: '3',
                  ),
                  StatTile(icon: Icons.book, label: 'Materias', value: '4'),
                ]),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final first = tester.getCenter(find.byIcon(Icons.today));
      final second = tester.getCenter(find.byIcon(Icons.schedule));
      if (scale == 1) {
        expect(first.dy, second.dy);
      } else {
        expect(first.dx, second.dx);
        expect(first.dy, lessThan(second.dy));
        expect(
          tester.getRect(find.text('Pendientes de repaso')).width,
          greaterThan(150),
        );
      }
    }
  });

  testWidgets(
    'app font size and platform scaling both affect rendered captions',
    (tester) async {
      Future<double> labelHeight(double fontSize, double scale) async {
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: AppTheme.lightTheme(fontSize: fontSize),
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: const StatTile(
                  icon: Icons.school,
                  label: 'Topics',
                  value: '3',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return tester.getSize(find.text('Topics')).height;
      }

      expect(await labelHeight(10, 1), lessThan(await labelHeight(16, 1)));
      expect(await labelHeight(16, 2), lessThan(await labelHeight(30, 2)));
    },
  );

  testWidgets('large text scales the glyph and lets the label wrap', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(2)),
            child: SizedBox(
              width: 120,
              child: StatTile(
                icon: Icons.school,
                label: 'Pendientes de repaso',
                value: '12',
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byIcon(Icons.school)), const Size.square(30));
    expect(
      tester.getSize(find.text('Pendientes de repaso')).height,
      greaterThan(tester.getSize(find.text('12')).height),
    );
  });

  testWidgets('valueScale shrinks the value text, null keeps it at full size', (
    tester,
  ) async {
    Future<Size> valueSize(double? scale) async {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: StatTile(
                icon: Icons.school,
                label: 'Questions',
                value: '25 questions',
                valueScale: scale,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.getSize(find.text('25 questions'));
    }

    final full = await valueSize(null);
    final scaled = await valueSize(0.5);
    expect(scaled.height, lessThan(full.height));
    expect(scaled.width, lessThan(full.width));
  });

  group('unit suffix', () {
    setUpAll(loadScreenshotFonts);

    Future<TextSpan> pumpTile(WidgetTester tester, {String? unit}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: StatTile(
                icon: Icons.timer,
                label: 'Study Time',
                value: '12.5',
                unit: unit,
                startAligned: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final text = tester.widget<Text>(
        find.byWidgetPredicate(
          (widget) => widget is Text && widget.textSpan != null,
        ),
      );
      return text.textSpan! as TextSpan;
    }

    testWidgets('unit paints as a smaller muted span of the same rich text', (
      tester,
    ) async {
      final span = await pumpTile(tester, unit: 'h');
      final scheme = AppTheme.lightTheme().colorScheme;
      final unitSpan = span.children!.single as TextSpan;

      expect(span.toPlainText(), '12.5h');
      expect(unitSpan.text, 'h');
      expect(unitSpan.style!.color, scheme.onSurfaceVariant);
      expect(
        unitSpan.style!.fontSize! / span.style!.fontSize!,
        lessThanOrEqualTo(0.70),
      );
    });

    testWidgets('without a unit the value stays a single span', (tester) async {
      final span = await pumpTile(tester);

      expect(span.toPlainText(), '12.5');
      expect(span.children, anyOf(isNull, isEmpty));
    });

    testWidgets('unit ink height is at most 70% of the digit ink at 2x', (
      tester,
    ) async {
      final span = await pumpTile(tester, unit: 'h');
      final unitSpan = span.children!.single as TextSpan;
      final digitSpan = TextSpan(text: span.text, style: span.style);

      final digitInk = await _inkHeight(tester, digitSpan);
      final unitInk = await _inkHeight(tester, unitSpan);

      expect(digitInk, greaterThan(0));
      expect(
        unitInk / digitInk,
        lessThanOrEqualTo(0.70),
        reason: 'unit ink $unitInk / digit ink $digitInk',
      );
    });
  });
}

/// Rasterises [span] at 2x and returns the height of its dark-pixel bounding
/// box in device pixels, i.e. the glyph ink rather than the line box.
Future<double> _inkHeight(WidgetTester tester, TextSpan span) async {
  final png = await renderWidgetToPng(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme(),
      home: Scaffold(
        body: Align(alignment: Alignment.topLeft, child: Text.rich(span)),
      ),
    ),
    size: const Size(96, 64),
    pixelRatio: 2,
  );
  var inkHeight = 0.0;
  await tester.runAsync(() async {
    final codec = await ui.instantiateImageCodec(png);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    // The scaffold background is not pure white; treat it as the reference
    // and count a pixel as ink when it visibly departs from it.
    final background = [
      bytes!.getUint8(0),
      bytes.getUint8(1),
      bytes.getUint8(2),
    ];
    var minY = image.height;
    var maxY = -1;
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final offset = (y * image.width + x) * 4;
        final alpha = bytes.getUint8(offset + 3);
        final red = bytes.getUint8(offset);
        final green = bytes.getUint8(offset + 1);
        final blue = bytes.getUint8(offset + 2);
        final delta = [
          (red - background[0]).abs(),
          (green - background[1]).abs(),
          (blue - background[2]).abs(),
        ].reduce((a, b) => a > b ? a : b);
        if (alpha > 32 && delta > 40) {
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
      }
    }
    inkHeight = maxY < minY ? 0 : (maxY - minY + 1).toDouble();
    image.dispose();
    codec.dispose();
  });
  return inkHeight;
}
