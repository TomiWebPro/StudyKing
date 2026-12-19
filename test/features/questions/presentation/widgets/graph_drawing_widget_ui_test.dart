import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/questions/presentation/painters/drawing_painter.dart';
import 'package:studyking/features/questions/presentation/widgets/graph_drawing_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

final _l10n = AppLocalizationsEn();

Widget buildWidget({
  String? instruction,
  ValueChanged<Uint8List>? onDrawingComplete,
  Future<Uint8List?> Function()? captureOverride,
  ThemeData? theme,
}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: theme,
    home: Scaffold(
      body: GraphDrawingWidget(
        instruction: instruction,
        onDrawingComplete: onDrawingComplete ?? ((_) {}),
        captureOverride: captureOverride,
      ),
    ),
  );
}

double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

DrawingPainter _drawingPainter(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((paint) => paint.painter)
    .whereType<DrawingPainter>()
    .single;

Color _canvasSurface(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(GraphDrawingWidget))).colorScheme.surface;

List<Color> _swatchColors(WidgetTester tester) {
  final colors = <Color>[];
  for (final container in tester.widgetList<Container>(find.byType(Container))) {
    final decoration = container.decoration;
    if (decoration is BoxDecoration &&
        decoration.shape == BoxShape.circle &&
        decoration.color != null) {
      colors.add(decoration.color!);
    }
  }
  return colors;
}

Finder _swatch(Color color) => find.byWidgetPredicate((widget) =>
    widget is Container &&
    widget.decoration is BoxDecoration &&
    (widget.decoration as BoxDecoration?)?.color == color);

Future<void> _drawStroke(WidgetTester tester) async {
  final canvas = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is DrawingPainter);
  final gesture = await tester.startGesture(tester.getCenter(canvas));
  await gesture.moveBy(const Offset(50, 50));
  await gesture.up();
  await tester.pump();
}

void main() {
  group('GraphDrawingWidget', () {
    group('undo after clear', () {
      testWidgets('undo after clear restores the cleared strokes', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(200, 150));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.tap(find.byIcon(Icons.delete_outline));
        await tester.pump();
        expect(find.text(_l10n.drawYourGraphHere), findsOneWidget);

        await tester.tap(find.byIcon(Icons.undo));
        await tester.pump();

        expect(find.text(_l10n.drawYourGraphHere), findsNothing);
      });

      testWidgets('redo after undo-of-clear clears again', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(200, 150));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.tap(find.byIcon(Icons.delete_outline));
        await tester.pump();
        await tester.tap(find.byIcon(Icons.undo));
        await tester.pump();
        await tester.tap(find.byIcon(Icons.redo));
        await tester.pump();

        expect(find.text(_l10n.drawYourGraphHere), findsOneWidget);
      });
    });

    group('capture failure', () {
      testWidgets('failed capture is not reported as saved and never calls back',
          (tester) async {
        Uint8List? captured;
        await tester.pumpWidget(buildWidget(
          onDrawingComplete: (data) => captured = data,
          captureOverride: () async => null,
        ));

        final gesture = await tester.startGesture(const Offset(200, 150));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
        await tester.pumpAndSettle();

        expect(
          captured,
          isNull,
          reason: 'a failed capture must not hand a payload to the caller',
        );
        expect(find.text(_l10n.failedToSaveDrawing), findsOneWidget);
        expect(find.text(_l10n.drawingSaved), findsNothing);
      });

      testWidgets('empty capture payload is not reported as saved',
          (tester) async {
        Uint8List? captured;
        await tester.pumpWidget(buildWidget(
          onDrawingComplete: (data) => captured = data,
          captureOverride: () async => Uint8List(0),
        ));

        final gesture = await tester.startGesture(const Offset(200, 150));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
        await tester.pumpAndSettle();

        expect(captured, isNull);
        expect(find.text(_l10n.failedToSaveDrawing), findsOneWidget);
      });
    });

    group('ink visibility', () {
      testWidgets('fresh stroke stays visible on the dark canvas', (tester) async {
        await tester.pumpWidget(buildWidget(theme: ThemeData.dark()));
        await _drawStroke(tester);

        final stroke = _drawingPainter(tester).strokes.single;
        expect(
          _contrastRatio(stroke.color, _canvasSurface(tester)),
          greaterThanOrEqualTo(3.0),
        );
      });

      testWidgets('fresh stroke stays visible on the light canvas', (tester) async {
        await tester.pumpWidget(buildWidget());
        await _drawStroke(tester);

        final stroke = _drawingPainter(tester).strokes.single;
        expect(
          _contrastRatio(stroke.color, _canvasSurface(tester)),
          greaterThanOrEqualTo(3.0),
        );
      });

      testWidgets('every colour swatch stays visible in dark theme', (tester) async {
        await tester.pumpWidget(buildWidget(theme: ThemeData.dark()));
        final surface = _canvasSurface(tester);
        final swatches = _swatchColors(tester);

        expect(swatches, isNotEmpty);
        expect(swatches, isNot(contains(Colors.black)));
        for (final swatch in swatches) {
          expect(
            _contrastRatio(swatch, surface),
            greaterThanOrEqualTo(3.0),
            reason: 'swatch $swatch on $surface',
          );
        }
      });

      testWidgets('picking a swatch changes the stroke colour', (tester) async {
        await tester.pumpWidget(buildWidget());
        await tester.tap(_swatch(Colors.red));
        await tester.pump();
        await _drawStroke(tester);

        expect(_drawingPainter(tester).strokes.single.color, Colors.red);
      });
    });
  });
}
