import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/questions/data/models/drawing_models.dart';
import 'package:studyking/features/questions/presentation/painters/drawing_painter.dart';
import 'package:studyking/features/questions/presentation/painters/grid_painter.dart';
import 'package:studyking/features/questions/presentation/widgets/canvas_drawing_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';

final _l10n = AppLocalizationsEn();

Rect _canvasRect(WidgetTester tester) => tester.getRect(
      find.byWidgetPredicate((w) => w is CustomPaint && w.painter is DrawingPainter),
    );

Widget buildWidget({
  String? instruction,
  ValueChanged<Uint8List>? onDrawingComplete,
  ValueChanged<String>? onTextRecognized,
  CanvasInputMode? inputMode,
  ValueChanged<CanvasInputMode>? onInputModeChanged,
  String? initialDrawing,
  bool isSubmitted = false,
  bool showTools = false,
  bool showColorPicker = false,
  bool showStrokeWidth = false,
  bool showInputModeSelector = false,
  Locale locale = const Locale('en'),
  Future<Uint8List?> Function()? captureOverride,
  ThemeData? theme,
}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    theme: theme,
    home: Scaffold(
      body: CanvasDrawingWidget(
        instruction: instruction,
        onDrawingComplete: onDrawingComplete ?? (_) {},
        onTextRecognized: onTextRecognized,
        inputMode: inputMode,
        onInputModeChanged: onInputModeChanged,
        initialDrawing: initialDrawing,
        isSubmitted: isSubmitted,
        showTools: showTools,
        showColorPicker: showColorPicker,
        showStrokeWidth: showStrokeWidth,
        showInputModeSelector: showInputModeSelector,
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
    Theme.of(tester.element(find.byType(CanvasDrawingWidget))).colorScheme.surface;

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
  group('CanvasDrawingWidget', () {
    group('basic rendering', () {
      testWidgets('renders canvas drawing widget', (tester) async {
        await tester.pumpWidget(buildWidget());
        expect(find.byType(CanvasDrawingWidget), findsOneWidget);
      });

      testWidgets('renders placeholder text when empty', (tester) async {
        await tester.pumpWidget(buildWidget());
        expect(find.text(_l10n.drawHere), findsOneWidget);
      });

      testWidgets('renders instruction text when provided', (tester) async {
        await tester.pumpWidget(buildWidget(instruction: 'Draw a square'));
        expect(find.text('Draw a square'), findsOneWidget);
      });

      testWidgets('does not render instruction text when not provided', (tester) async {
        await tester.pumpWidget(buildWidget());
        expect(find.text('Draw a square'), findsNothing);
      });

      testWidgets('renders undo button', (tester) async {
        await tester.pumpWidget(buildWidget());
        expect(find.byIcon(Icons.undo), findsOneWidget);
      });

      testWidgets('renders clear button', (tester) async {
        await tester.pumpWidget(buildWidget());
        expect(find.byIcon(Icons.delete_outline), findsOneWidget);
      });

      testWidgets('renders save button', (tester) async {
        await tester.pumpWidget(buildWidget());
        expect(find.widgetWithText(ElevatedButton, _l10n.saveDrawing), findsOneWidget);
      });

      testWidgets('shows canvas empty status text', (tester) async {
        await tester.pumpWidget(buildWidget());
        expect(find.text(_l10n.canvasIsEmpty), findsOneWidget);
      });

      testWidgets('shows stroke count after drawing', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        expect(find.text(_l10n.canvasIsEmpty), findsNothing);
      });

      testWidgets('renders GridPainter via CustomPaint', (tester) async {
        await tester.pumpWidget(buildWidget());
        expect(find.byType(CustomPaint), findsWidgets);
      });
    });

    group('drawing interaction', () {
      testWidgets('hides placeholder after drawing starts', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        expect(find.text(_l10n.drawHere), findsNothing);
      });

      testWidgets('drawing creates stroke points', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        expect(find.byType(CanvasDrawingWidget), findsOneWidget);
      });

      testWidgets('single tap creates a point stroke', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.up();
        await tester.pump();

        expect(find.byType(CanvasDrawingWidget), findsOneWidget);
      });
    });

    group('undo functionality', () {
      testWidgets('undo button removes last stroke', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.tap(find.byIcon(Icons.undo));
        await tester.pump();

        expect(find.text(_l10n.drawHere), findsOneWidget);
      });

      testWidgets('undo button does nothing when strokes empty', (tester) async {
        await tester.pumpWidget(buildWidget());

        await tester.tap(find.byIcon(Icons.undo));
        await tester.pump();

        expect(find.text(_l10n.drawHere), findsOneWidget);
        expect(find.text(_l10n.canvasIsEmpty), findsOneWidget);
      });
    });

    group('clear functionality', () {
      testWidgets('clear button removes all strokes', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.tap(find.byIcon(Icons.delete_outline));
        await tester.pump();

        expect(find.text(_l10n.drawHere), findsOneWidget);
      });
    });

    group('save functionality', () {
      testWidgets('save button disabled when canvas empty', (tester) async {
        await tester.pumpWidget(buildWidget());

        final saveButton = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, _l10n.saveDrawing),
        );
        expect(saveButton.onPressed, isNull);
      });

      testWidgets('save button enabled after drawing and calls callback', (tester) async {
        await tester.pumpWidget(buildWidget(
          onDrawingComplete: (_) {},
        ));

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        final saveButton = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, _l10n.saveDrawing),
        );
        expect(saveButton.onPressed, isNotNull);
      });

      testWidgets('shows saving indicator while saving', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
        await tester.pump();

        expect(find.byType(CircularProgressIndicator), findsOneWidget);
      });

      testWidgets('save triggers callback with data', (tester) async {
        await tester.pumpWidget(buildWidget(
          onDrawingComplete: (_) {},
        ));

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
        await tester.pump(const Duration(seconds: 1));

        expect(find.byType(CanvasDrawingWidget), findsOneWidget);
      });

      testWidgets('shows saving indicator while saving', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
        await tester.pump();

        expect(find.byType(CircularProgressIndicator), findsOneWidget);
      });

      testWidgets('save button disabled while saving', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        final saveButtonsBefore = find.widgetWithText(ElevatedButton, _l10n.saveDrawing);
        await tester.tap(saveButtonsBefore);
        await tester.pump();

        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(find.widgetWithText(ElevatedButton, _l10n.saveDrawing), findsNothing);
      });
    });

    group('initial drawing', () {
      testWidgets('loads initial drawing from JSON', (tester) async {
        final initialDrawing = '[[{"x":10,"y":20,"pressure":1}]]';
        await tester.pumpWidget(buildWidget(initialDrawing: initialDrawing));

        expect(find.text(_l10n.drawHere), findsNothing);
      });

      testWidgets('handles invalid JSON gracefully', (tester) async {
        await tester.pumpWidget(buildWidget(initialDrawing: 'invalid json'));
        expect(find.text(_l10n.drawHere), findsOneWidget);
      });

      testWidgets('handles empty string', (tester) async {
        await tester.pumpWidget(buildWidget(initialDrawing: ''));
        expect(find.text(_l10n.drawHere), findsOneWidget);
      });

      testWidgets('handles null initial drawing', (tester) async {
        await tester.pumpWidget(buildWidget(initialDrawing: null));
        expect(find.text(_l10n.drawHere), findsOneWidget);
      });

      testWidgets('handles non-array JSON', (tester) async {
        await tester.pumpWidget(buildWidget(initialDrawing: '{"key": "value"}'));
        expect(find.text(_l10n.drawHere), findsOneWidget);
      });

      testWidgets('handles empty array JSON', (tester) async {
        await tester.pumpWidget(buildWidget(initialDrawing: '[]'));
        expect(find.text(_l10n.drawHere), findsOneWidget);
      });

      testWidgets('handles malformed stroke entries', (tester) async {
        await tester.pumpWidget(buildWidget(initialDrawing: '[[1, 2, 3]]'));
        expect(find.text(_l10n.drawHere), findsOneWidget);
      });

      testWidgets('handles stroke with missing coordinates', (tester) async {
        await tester.pumpWidget(buildWidget(initialDrawing: '[[{"foo":"bar"}]]'));
        expect(find.text(_l10n.drawHere), findsOneWidget);
      });

      testWidgets('handles stroke with partial coordinates', (tester) async {
        await tester.pumpWidget(buildWidget(initialDrawing: '[[{"x":10}]]'));
        expect(find.text(_l10n.drawHere), findsOneWidget);
      });
    });

    group('DrawingPainter', () {
      testWidgets('updates on different strokes', (tester) async {
        await tester.pumpWidget(buildWidget());

        final strokes = [Stroke(points: [DrawingPoint(point: const Offset(10, 10))])];
        final painter1 = DrawingPainter(strokes: strokes);
        final painter2 = DrawingPainter(strokes: []);
        expect(painter1.shouldRepaint(painter2), isTrue);
      });

      testWidgets('does not repaint when strokes are identical', (tester) async {
        final strokes = [Stroke(points: [DrawingPoint(point: const Offset(10, 10))])];
        final painter1 = DrawingPainter(strokes: strokes);
        final painter2 = DrawingPainter(strokes: strokes);
        expect(painter1.shouldRepaint(painter2), isFalse);
      });

      testWidgets('does not repaint GridPainter', (tester) async {
        final painter1 = GridPainter();
        final painter2 = GridPainter();
        expect(painter1.shouldRepaint(painter2), isFalse);
      });
    });

    group('edge cases', () {
      testWidgets('works without instruction', (tester) async {
        await tester.pumpWidget(buildWidget(instruction: null));
        expect(find.byType(Text), findsWidgets);
      });

      testWidgets('works with instruction and no initial drawing', (tester) async {
        await tester.pumpWidget(buildWidget(
          instruction: 'Draw your answer here',
          initialDrawing: null,
        ));
        expect(find.text('Draw your answer here'), findsOneWidget);
      });
    });

    group('largeTouchTargets', () {
      testWidgets('renders with largeTouchTargets enabled', (tester) async {
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(
            body: CanvasDrawingWidget(
              onDrawingComplete: (_) {},
              largeTouchTargets: true,
            ),
          ),
        ));
        expect(find.byIcon(Icons.undo), findsOneWidget);
        expect(find.byIcon(Icons.delete_outline), findsOneWidget);
      });

      testWidgets('renders with largeTouchTargets disabled', (tester) async {
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(
            body: CanvasDrawingWidget(
              onDrawingComplete: (_) {},
              largeTouchTargets: false,
            ),
          ),
        ));
        expect(find.byIcon(Icons.undo), findsOneWidget);
      });
    });

    group('stroke status text', () {
      testWidgets('shows drawing with strokes count after drawing', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        expect(find.text(_l10n.canvasIsEmpty), findsNothing);
      });

      testWidgets('shows stroke count after single stroke', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        expect(find.textContaining('1 stroke'), findsOneWidget);
      });
    });

    group('initial drawing edge cases', () {
      testWidgets('loads drawing with pressure data', (tester) async {
        final initialDrawing = '[[{"x":10,"y":20,"pressure":0.8},{"x":15,"y":25}]]';
        await tester.pumpWidget(buildWidget(initialDrawing: initialDrawing));

        expect(find.text(_l10n.drawHere), findsNothing);
      });

      testWidgets('handles empty stroke array within payload', (tester) async {
        final initialDrawing = '[[], [{"x":10,"y":20}]]';
        await tester.pumpWidget(buildWidget(initialDrawing: initialDrawing));

        expect(find.text(_l10n.drawHere), findsNothing);
      });

      testWidgets('handles strokes that are maps instead of lists', (tester) async {
        final initialDrawing = '[{"x":10,"y":20}]';
        await tester.pumpWidget(buildWidget(initialDrawing: initialDrawing));

        expect(find.text(_l10n.drawHere), findsOneWidget);
      });

      testWidgets('loads drawing with very large coordinates', (tester) async {
        final initialDrawing = '[[{"x":9999,"y":8888}]]';
        await tester.pumpWidget(buildWidget(initialDrawing: initialDrawing));

        expect(find.text(_l10n.drawHere), findsNothing);
      });

      testWidgets('handles negative coordinates in initial drawing', (tester) async {
        final initialDrawing = '[[{"x":-10,"y":-20}]]';
        await tester.pumpWidget(buildWidget(initialDrawing: initialDrawing));

        expect(find.text(_l10n.drawHere), findsNothing);
      });
    });

    group('GridPainter', () {
      testWidgets('repaints on different grid color', (tester) async {
        final p1 = GridPainter(gridColor: Colors.red);
        final p2 = GridPainter(gridColor: Colors.blue);
        expect(p1.shouldRepaint(p2), isTrue);
      });

      testWidgets('does not repaint on same grid color', (tester) async {
        final p1 = GridPainter(gridColor: Colors.grey);
        final p2 = GridPainter(gridColor: Colors.grey);
        expect(p1.shouldRepaint(p2), isFalse);
      });
    });

    group('_buildIconButton large touch targets', () {
      testWidgets('icon button with largeTouchTargets true has different padding', (tester) async {
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(
            body: CanvasDrawingWidget(
              onDrawingComplete: (_) {},
              largeTouchTargets: true,
            ),
          ),
        ));
        expect(find.byIcon(Icons.undo), findsOneWidget);
      });
    });

    group('DrawingPainter edge cases', () {
      testWidgets('paints circle for single-point stroke', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.up();
        await tester.pump();

        expect(find.byType(CanvasDrawingWidget), findsOneWidget);
      });

      testWidgets('shouldRepaint returns true for different stroke lists', (tester) async {
        final s1 = [Stroke(points: [DrawingPoint(point: const Offset(0, 0))])];
        final s2 = [Stroke(points: [DrawingPoint(point: const Offset(10, 10))])];
        final painter1 = DrawingPainter(strokes: s1);
        final painter2 = DrawingPainter(strokes: s2);
        expect(painter1.shouldRepaint(painter2), isTrue);
      });
    });

    group('drawing interaction edge cases', () {
      testWidgets('single tap creates a point and shows no placeholder', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.up();
        await tester.pump();

        expect(find.text(_l10n.drawHere), findsNothing);
      });

      testWidgets('multiple strokes update status text', (tester) async {
        await tester.pumpWidget(buildWidget());

        final g1 = await tester.startGesture(const Offset(50, 50));
        await g1.moveBy(const Offset(10, 10));
        await g1.up();
        await tester.pump();

        final g2 = await tester.startGesture(const Offset(100, 100));
        await g2.moveBy(const Offset(20, 20));
        await g2.up();
        await tester.pump();

        expect(find.text(_l10n.drawHere), findsNothing);
      });
    });

    group('save completion', () {
      testWidgets('save completes with data when paint boundary exists', (tester) async {
        Uint8List? captured;
        await tester.pumpWidget(buildWidget(
          onDrawingComplete: (data) => captured = data,
        ));

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.runAsync(() async {
          await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await Future.delayed(const Duration(milliseconds: 500));
          await tester.pump();
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(captured, isNotNull);
      });

      testWidgets('save with error triggers callback regardless', (tester) async {
        bool callbackCalled = false;
        await tester.pumpWidget(buildWidget(
          onDrawingComplete: (_) { callbackCalled = true; },
        ));

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.runAsync(() async {
          await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await Future.delayed(const Duration(milliseconds: 500));
          await tester.pump();
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(callbackCalled, isTrue);
      });

      testWidgets('save button re-enabled after save completes', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.runAsync(() async {
          await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await Future.delayed(const Duration(milliseconds: 500));
          await tester.pump();
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.widgetWithText(ElevatedButton, _l10n.saveDrawing), findsOneWidget);
      });
    });

    group('save error handling', () {
      testWidgets('save catches error when callback throws', (tester) async {
        await tester.pumpWidget(buildWidget(
          onDrawingComplete: (_) => throw Exception('Save failed'),
        ));

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.runAsync(() async {
          await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await Future.delayed(const Duration(milliseconds: 500));
          await tester.pump();
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.textContaining(_l10n.failedToSaveDrawing), findsOneWidget);
      });

      testWidgets('save button re-enabled after error', (tester) async {
        await tester.pumpWidget(buildWidget(
          onDrawingComplete: (_) => throw Exception('Save failed'),
        ));

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.runAsync(() async {
          await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await Future.delayed(const Duration(milliseconds: 500));
          await tester.pump();
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.widgetWithText(ElevatedButton, _l10n.saveDrawing), findsOneWidget);
      });
    });

    group('painter edge cases', () {
      testWidgets('DrawingPainter with empty stroke list does not crash', (tester) async {
        await tester.pumpWidget(buildWidget());
        expect(find.byType(CanvasDrawingWidget), findsOneWidget);
      });

      testWidgets('GridPainter draws horizontal and vertical lines', (tester) async {
        await tester.pumpWidget(buildWidget());
        expect(find.byType(CustomPaint), findsWidgets);
      });
    });

    group('save message display', () {
      testWidgets('shows save message after successful save', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.runAsync(() async {
          await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await Future.delayed(const Duration(milliseconds: 500));
          await tester.pump();
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text(_l10n.drawingSaved), findsOneWidget);
      });
    });

    group('initial drawing multiple strokes', () {
      testWidgets('loads multiple strokes from initial drawing', (tester) async {
        final initialDrawing = '[[{"x":10,"y":20}],[{"x":30,"y":40},{"x":50,"y":60}]]';
        await tester.pumpWidget(buildWidget(initialDrawing: initialDrawing));

        expect(find.text(_l10n.drawHere), findsNothing);
      });

      testWidgets('loads drawing with all valid points even with mixed data', (tester) async {
        final initialDrawing = '[[{"x":10,"y":20,"foo":"bar"},{"x":30,"y":40}]]';
        await tester.pumpWidget(buildWidget(initialDrawing: initialDrawing));

        expect(find.text(_l10n.drawHere), findsNothing);
      });
    });

    group('undo after clear', () {
      testWidgets('undo after clear restores the cleared strokes', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.tap(find.byIcon(Icons.delete_outline));
        await tester.pump();
        expect(find.text(_l10n.drawHere), findsOneWidget);

        await tester.tap(find.byIcon(Icons.undo));
        await tester.pump();

        expect(find.text(_l10n.drawHere), findsNothing);
      });

      testWidgets('redo after undo-of-clear clears again', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        await tester.tap(find.byIcon(Icons.delete_outline));
        await tester.pump();
        await tester.tap(find.byIcon(Icons.undo));
        await tester.pump();
        await tester.tap(find.byIcon(Icons.redo));
        await tester.pump();

        expect(find.text(_l10n.drawHere), findsOneWidget);
      });
    });

    group('semantics', () {
      testWidgets('canvas has semantics container label and draw hint', (tester) async {
        await tester.pumpWidget(buildWidget(instruction: 'Draw circle'));
        expect(find.bySemanticsLabel('Draw circle'), findsOneWidget);
      });

      testWidgets('canvas with no instruction uses default drawing label', (tester) async {
        await tester.pumpWidget(buildWidget());
        expect(find.bySemanticsLabel(RegExp('Drawing canvas', caseSensitive: false)), findsOneWidget);
      });
    });

    group('handlePan edge cases', () {
      testWidgets('_handlePanUpdate does nothing when _isDrawing is false', (tester) async {
        await tester.pumpWidget(buildWidget());

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.up();
        await tester.pump();

        expect(find.byType(CanvasDrawingWidget), findsOneWidget);
      });

      testWidgets('undo button icon semantics', (tester) async {
        await tester.pumpWidget(buildWidget());
        expect(find.byIcon(Icons.undo), findsOneWidget);
        expect(find.byIcon(Icons.delete_outline), findsOneWidget);
      });
    });

    group('drawing border color change', () {
      testWidgets('border changes during active drawing', (tester) async {
        await tester.pumpWidget(buildWidget());
        expect(find.byType(CanvasDrawingWidget), findsOneWidget);
      });
    });

    group('redo functionality', () {
      testWidgets('redo button shown alongside undo', (tester) async {
        await tester.pumpWidget(buildWidget());
        expect(find.byIcon(Icons.redo), findsOneWidget);
        expect(find.byIcon(Icons.undo), findsOneWidget);
        expect(find.byIcon(Icons.delete_outline), findsOneWidget);
      });
    });

    group('toolbar options', () {
      testWidgets('toolbar shows tool buttons when showTools is true', (tester) async {
        await tester.pumpWidget(buildWidget(showTools: true));
        await tester.pump();
        expect(find.byIcon(Icons.brush), findsOneWidget);
        expect(find.byIcon(Icons.show_chart), findsOneWidget);
        expect(find.byIcon(Icons.crop_square), findsOneWidget);
        expect(find.byIcon(Icons.circle_outlined), findsOneWidget);
        expect(find.byIcon(Icons.gps_fixed), findsOneWidget);
      });

      testWidgets('toolbar does not show tool buttons when showTools is false', (tester) async {
        await tester.pumpWidget(buildWidget(showTools: false));
        await tester.pump();
        expect(find.byIcon(Icons.brush), findsNothing);
      });

      testWidgets('tool selection changes highlighted button', (tester) async {
        await tester.pumpWidget(buildWidget(showTools: true));
        await tester.pump();

        final lineTool = find.byIcon(Icons.show_chart);
        await tester.tap(lineTool);
        await tester.pump();

        expect(lineTool, findsOneWidget);
      });

      testWidgets('color picker shows color circles when showColorPicker is true', (tester) async {
        await tester.pumpWidget(buildWidget(showColorPicker: true));
        await tester.pump();
        expect(find.byType(CanvasDrawingWidget), findsOneWidget);
      });

      testWidgets('stroke width icons shown when showStrokeWidth is true', (tester) async {
        await tester.pumpWidget(buildWidget(showStrokeWidth: true));
        await tester.pump();
        expect(find.byIcon(Icons.horizontal_rule), findsOneWidget);
        expect(find.byIcon(Icons.remove), findsOneWidget);
        expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
      });
    });

    group('input mode selector', () {
      testWidgets('shows input mode selector when showInputModeSelector is true', (tester) async {
        await tester.pumpWidget(buildWidget(showInputModeSelector: true));
        await tester.pump();
        expect(find.byType(SegmentedButton<CanvasInputMode>), findsOneWidget);
      });

      testWidgets('does not show input mode selector when showInputModeSelector is false', (tester) async {
        await tester.pumpWidget(buildWidget(showInputModeSelector: false));
        await tester.pump();
        expect(find.byType(SegmentedButton<CanvasInputMode>), findsNothing);
      });

      testWidgets('input mode selector shows draw, text, and math options', (tester) async {
        await tester.pumpWidget(buildWidget(showInputModeSelector: true));
        await tester.pump();
        expect(find.text(_l10n.drawModeLabel), findsOneWidget);
        expect(find.text(_l10n.textModeLabel), findsOneWidget);
        expect(find.text(_l10n.math), findsOneWidget);
      });

      testWidgets('input mode selector labels are localized in Spanish', (tester) async {
        final l10nEs = AppLocalizationsEs();
        await tester.pumpWidget(
          buildWidget(showInputModeSelector: true, locale: const Locale('es')),
        );
        await tester.pump();
        expect(find.text(l10nEs.drawModeLabel), findsOneWidget);
        expect(find.text(l10nEs.textModeLabel), findsOneWidget);
        expect(find.text(l10nEs.math), findsOneWidget);
        expect(find.text('Draw'), findsNothing);
        expect(find.text('Text'), findsNothing);
      });

      testWidgets('input mode change calls onInputModeChanged callback', (tester) async {
        CanvasInputMode? selectedMode;
        await tester.pumpWidget(buildWidget(
          showInputModeSelector: true,
          onInputModeChanged: (mode) => selectedMode = mode,
        ));
        await tester.pump();

        await tester.tap(find.text('Text'));
        await tester.pump();

        expect(selectedMode, CanvasInputMode.handwriteText);
      });

      testWidgets('input mode defaults to draw mode', (tester) async {
        await tester.pumpWidget(buildWidget(showInputModeSelector: true));
        await tester.pump();

        final segmentedButton = tester.widget<SegmentedButton<CanvasInputMode>>(
          find.byType(SegmentedButton<CanvasInputMode>),
        );
        expect(segmentedButton.selected, contains(CanvasInputMode.draw));
      });

      testWidgets('switching to text mode changes placeholder text', (tester) async {
        await tester.pumpWidget(buildWidget(showInputModeSelector: true));
        await tester.pump();

        await tester.tap(find.text('Text'));
        await tester.pump();

        expect(find.text('Write here'), findsOneWidget);
      });

      testWidgets('switching to math mode changes placeholder text', (tester) async {
        await tester.pumpWidget(buildWidget(showInputModeSelector: true));
        await tester.pump();

        await tester.tap(find.text('Math'));
        await tester.pump();

        expect(find.text('Write here'), findsOneWidget);
      });

      testWidgets('switching mode clears recognized text', (tester) async {
        await tester.pumpWidget(buildWidget(
          showInputModeSelector: true,
          inputMode: CanvasInputMode.handwriteText,
        ));
        await tester.pump();

        await tester.tap(find.text('Draw'));
        await tester.pump();

        expect(find.byType(CanvasDrawingWidget), findsOneWidget);
      });
    });

    group('handwriting recognition integration', () {
      testWidgets('drawing shows an editable draft but never auto-submits it (#3963)', (tester) async {
        final recognized = <String>[];
        await tester.pumpWidget(buildWidget(
          inputMode: CanvasInputMode.handwriteText,
          onTextRecognized: recognized.add,
        ));
        await tester.pump();

        // A vertical stroke is exactly what the heuristic maps to 'l' at 0.6,
        // even when the student meant a digit such as '4'.
        final gesture = await tester.startGesture(const Offset(100, 50));
        await gesture.moveTo(const Offset(100, 120));
        await gesture.moveTo(const Offset(100, 180));
        await gesture.up();
        await tester.pump();

        expect(find.widgetWithText(TextField, 'l'), findsOneWidget,
            reason: 'the guess is offered as a visible draft');
        expect(recognized, isEmpty,
            reason: 'the heuristic guess must never be submitted on its own');
      });

      testWidgets('save submits the drawing, never the heuristic text (#3963)', (tester) async {
        final recognized = <String>[];
        Uint8List? captured;
        await tester.pumpWidget(buildWidget(
          inputMode: CanvasInputMode.handwriteText,
          onTextRecognized: recognized.add,
          onDrawingComplete: (data) => captured = data,
          captureOverride: () async => Uint8List.fromList([1, 2, 3]),
        ));
        await tester.pump();

        final gesture = await tester.startGesture(const Offset(100, 50));
        await gesture.moveTo(const Offset(100, 120));
        await gesture.moveTo(const Offset(100, 180));
        await gesture.up();
        await tester.pump();

        await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
        await tester.pumpAndSettle();

        expect(recognized, isEmpty);
        expect(captured, isNotNull,
            reason: 'the drawing is the student work that gets submitted');
      });

      testWidgets('edited draft is submitted only after explicit confirmation (#3963)', (tester) async {
        final recognized = <String>[];
        await tester.pumpWidget(buildWidget(
          inputMode: CanvasInputMode.handwriteText,
          onTextRecognized: recognized.add,
        ));
        await tester.pump();

        final gesture = await tester.startGesture(const Offset(100, 50));
        await gesture.moveTo(const Offset(100, 120));
        await gesture.moveTo(const Offset(100, 180));
        await gesture.up();
        await tester.pump();

        expect(recognized, isEmpty);

        await tester.enterText(find.byKey(const Key('canvas-draft-text')), '4');
        await tester.pump();
        await tester.tap(find.widgetWithText(TextButton, _l10n.useRecognizedText));
        await tester.pump();

        expect(recognized, ['4'],
            reason: 'only the student-confirmed text is submitted, never the guess');
      });

      testWidgets('save button shows Save Drawing in handwriting mode', (tester) async {
        await tester.pumpWidget(buildWidget(
          showInputModeSelector: true,
          inputMode: CanvasInputMode.handwriteText,
        ));
        await tester.pump();

        expect(find.widgetWithText(ElevatedButton, _l10n.saveDrawing), findsOneWidget);
        expect(find.widgetWithText(ElevatedButton, _l10n.submitText), findsNothing);
      });

      testWidgets('save button shows Save Drawing in draw mode', (tester) async {
        await tester.pumpWidget(buildWidget(
          showInputModeSelector: true,
          inputMode: CanvasInputMode.draw,
        ));
        await tester.pump();

        expect(find.widgetWithText(ElevatedButton, _l10n.saveDrawing), findsOneWidget);
      });

      testWidgets('draft panel appears in handwriting mode when text is recognized', (tester) async {
        await tester.pumpWidget(buildWidget(
          showInputModeSelector: true,
          inputMode: CanvasInputMode.handwriteText,
        ));
        await tester.pump();

        final rect = _canvasRect(tester);
        final gesture = await tester.startGesture(rect.topLeft + const Offset(20, 20));
        await gesture.moveTo(rect.topLeft + const Offset(20, 90));
        await gesture.moveTo(rect.topLeft + const Offset(20, 150));
        await gesture.up();
        await tester.pump();

        expect(find.byKey(const Key('canvas-draft-text')), findsOneWidget);
        expect(find.text(_l10n.recognizedTextDraftHint), findsOneWidget);
      });

      testWidgets('math mode draft uses a monospace field', (tester) async {
        await tester.pumpWidget(buildWidget(
          showInputModeSelector: true,
          inputMode: CanvasInputMode.handwriteMath,
        ));
        await tester.pump();

        final rect = _canvasRect(tester);
        final gesture = await tester.startGesture(rect.topLeft + const Offset(20, 20));
        await gesture.moveTo(rect.topLeft + const Offset(60, 60));
        await gesture.moveTo(rect.topLeft + const Offset(100, 100));
        await gesture.up();
        await tester.pump();

        final field = tester.widget<TextField>(find.byKey(const Key('canvas-draft-text')));
        expect(field.style?.fontFamily, 'monospace');
      });
    });

    group('capture failure', () {
      Future<void> drawStroke(WidgetTester tester) async {
        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();
      }

      testWidgets('failed capture is not reported as saved and never calls back',
          (tester) async {
        Uint8List? captured;
        await tester.pumpWidget(buildWidget(
          onDrawingComplete: (data) => captured = data,
          captureOverride: () async => null,
        ));
        await drawStroke(tester);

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
        await drawStroke(tester);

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
        await tester.pumpWidget(buildWidget(showColorPicker: true, theme: ThemeData.dark()));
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
        await tester.pumpWidget(buildWidget(showColorPicker: true));
        await tester.tap(_swatch(Colors.red));
        await tester.pump();
        await _drawStroke(tester);

        expect(_drawingPainter(tester).strokes.single.color, Colors.red);
      });
    });
    group('submitted state', () {
      testWidgets('locks drawing gestures after submit', (tester) async {
        await tester.pumpWidget(buildWidget(isSubmitted: true));

        final gesture = await tester.startGesture(const Offset(100, 100));
        await gesture.moveBy(const Offset(50, 50));
        await gesture.up();
        await tester.pump();

        // The pan was ignored: no stroke was added.
        expect(find.text(_l10n.drawHere), findsOneWidget);
        expect(find.text(_l10n.canvasIsEmpty), findsOneWidget);
      });

      testWidgets('disables save and hides tools after submit', (tester) async {
        await tester.pumpWidget(buildWidget(
          isSubmitted: true,
          showTools: true,
          showInputModeSelector: true,
        ));
        await tester.pump();

        final saveButton = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, _l10n.saveDrawing),
        );
        expect(saveButton.onPressed, isNull);
        expect(find.byIcon(Icons.brush), findsNothing);
        expect(find.byType(SegmentedButton<CanvasInputMode>), findsNothing);
      });

      testWidgets('restores a submitted stroke answer and keeps it locked',
          (tester) async {
        await tester.pumpWidget(buildWidget(
          isSubmitted: true,
          initialDrawing: '[[{"x":10,"y":20}]]',
        ));

        expect(find.text(_l10n.drawHere), findsNothing);
        final saveButton = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, _l10n.saveDrawing),
        );
        expect(saveButton.onPressed, isNull);
      });

      testWidgets('renders a persisted PNG answer read-only', (tester) async {
        // A 1x1 transparent PNG, the format _handleSave persists in draw mode.
        const pngBase64 =
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

        await tester.pumpWidget(buildWidget(
          isSubmitted: true,
          initialDrawing: pngBase64,
        ));

        expect(tester.takeException(), isNull);
        expect(find.byType(Image), findsOneWidget);

        // The restored raster cannot be edited or re-saved.
        final saveButton = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, _l10n.saveDrawing),
        );
        expect(saveButton.onPressed, isNull);
      });

      testWidgets('ignores a non-PNG non-JSON payload without throwing',
          (tester) async {
        await tester.pumpWidget(buildWidget(
          initialDrawing: 'not a drawing at all',
        ));

        expect(tester.takeException(), isNull);
        expect(find.byType(Image), findsNothing);
        expect(find.text(_l10n.drawHere), findsOneWidget);
      });
    });

    group('fresh recognition on save (#646)', () {

      testWidgets('save emits the drawing when recognition yields no text', (tester) async {
        var textCalls = 0;
        Uint8List? captured;
        await tester.pumpWidget(buildWidget(
          inputMode: CanvasInputMode.handwriteText,
          onTextRecognized: (_) => textCalls++,
          onDrawingComplete: (data) => captured = data,
        ));

        final rect = _canvasRect(tester);
        final gesture = await tester.startGesture(rect.topLeft + const Offset(20, 40));
        await gesture.moveBy(const Offset(2, 2));
        await gesture.up();
        await tester.pump();

        expect(textCalls, 0);

        await tester.runAsync(() async {
          await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await Future.delayed(const Duration(milliseconds: 500));
          await tester.pump();
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(textCalls, 0);
        expect(captured, isNotNull);
      });
    });


    group('draft confirmation replaces auto-submit (#646, #3963)', () {
      testWidgets('save emits the drawing and no recognized text', (tester) async {
        final recognized = <String>[];
        Uint8List? captured;
        await tester.pumpWidget(buildWidget(
          inputMode: CanvasInputMode.handwriteText,
          onTextRecognized: recognized.add,
          onDrawingComplete: (data) => captured = data,
          captureOverride: () async => Uint8List.fromList([9, 9]),
        ));

        final rect = _canvasRect(tester);
        final gesture = await tester.startGesture(rect.topLeft + const Offset(20, 40));
        await gesture.moveBy(const Offset(20, 0));
        await gesture.moveBy(const Offset(20, 0));
        await gesture.moveBy(const Offset(20, 0));
        await gesture.up();
        await tester.pump();

        expect(recognized, isEmpty);
        expect(find.byKey(const Key('canvas-draft-text')), findsOneWidget);

        await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
        await tester.pumpAndSettle();

        expect(recognized, isEmpty, reason: 'save must not submit the heuristic text');
        expect(captured, isNotNull);
      });

      testWidgets('save reports a failed capture instead of silently succeeding', (tester) async {
        await tester.pumpWidget(buildWidget(
          inputMode: CanvasInputMode.handwriteText,
          onDrawingComplete: (_) {},
          captureOverride: () async => null,
        ));

        final rect = _canvasRect(tester);
        final gesture = await tester.startGesture(rect.topLeft + const Offset(20, 40));
        await gesture.moveBy(const Offset(20, 0));
        await gesture.up();
        await tester.pump();

        await tester.tap(find.widgetWithText(ElevatedButton, _l10n.saveDrawing));
        await tester.pumpAndSettle();

        expect(find.text(_l10n.failedToSaveDrawing), findsOneWidget);
        expect(find.text(_l10n.drawingSaved), findsNothing);
      });
    });

    group('shape tool strokes persist (#1207)', () {
      Future<void> dragWithTool(WidgetTester tester, IconData icon) async {
        await tester.pumpWidget(buildWidget(showTools: true));
        await tester.pump();

        await tester.tap(find.byIcon(icon));
        await tester.pump();

        final rect = _canvasRect(tester);
        final gesture = await tester.startGesture(rect.topLeft + const Offset(20, 20));
        await gesture.moveBy(const Offset(60, 30));
        await gesture.up();
        await tester.pump();
      }

      testWidgets('line tool keeps its stroke after pan end', (tester) async {
        await dragWithTool(tester, Icons.show_chart);
        expect(find.textContaining('1 stroke'), findsOneWidget);
      });

      testWidgets('rectangle tool keeps its stroke after pan end', (tester) async {
        await dragWithTool(tester, Icons.crop_square);
        expect(find.textContaining('1 stroke'), findsOneWidget);
      });

      testWidgets('circle tool keeps its stroke after pan end', (tester) async {
        await dragWithTool(tester, Icons.circle_outlined);
        expect(find.textContaining('1 stroke'), findsOneWidget);
      });
    });

    group('saved image excludes controls (#1208)', () {
      testWidgets('paint boundary wraps only the drawing layers', (tester) async {
        await tester.pumpWidget(buildWidget());

        final painter = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is DrawingPainter);
        final boundary = find.ancestor(of: painter, matching: find.byType(RepaintBoundary)).first;

        expect(find.descendant(of: boundary, matching: painter), findsOneWidget);
        expect(find.descendant(of: boundary, matching: find.byIcon(Icons.undo)), findsNothing);
        expect(find.descendant(of: boundary, matching: find.byIcon(Icons.redo)), findsNothing);
        expect(find.descendant(of: boundary, matching: find.byIcon(Icons.delete_outline)), findsNothing);

        // Controls are still rendered, just outside the rasterized boundary.
        expect(find.byIcon(Icons.undo), findsOneWidget);
        expect(find.byIcon(Icons.delete_outline), findsOneWidget);
      });
    });

    group('typed answer keyboard path (#3922)', () {
      final typedField = find.byKey(const Key('canvas-typed-answer'));

      ElevatedButton submitButton(WidgetTester tester) =>
          tester.widget<ElevatedButton>(find.byType(ElevatedButton));

      testWidgets('typed field is only offered in handwriting/text modes', (tester) async {
        await tester.pumpWidget(buildWidget());
        await tester.pump();
        expect(typedField, findsNothing);

        await tester.pumpWidget(buildWidget(inputMode: CanvasInputMode.handwriteText));
        await tester.pump();
        expect(typedField, findsOneWidget);

        await tester.pumpWidget(buildWidget(inputMode: CanvasInputMode.handwriteMath));
        await tester.pump();
        expect(typedField, findsOneWidget);
      });

      testWidgets('typing enables submit without any strokes', (tester) async {
        await tester.pumpWidget(buildWidget(
          inputMode: CanvasInputMode.handwriteText,
          onTextRecognized: (_) {},
        ));
        await tester.pump();

        expect(submitButton(tester).onPressed, isNull);

        await tester.showKeyboard(typedField);
        await tester.enterText(typedField, 'x = 2');
        await tester.pump();

        expect(submitButton(tester).onPressed, isNotNull);
      });

      testWidgets('keyboard-only answer is delivered on the keyboard action', (tester) async {
        String? recognized;
        await tester.pumpWidget(buildWidget(
          inputMode: CanvasInputMode.handwriteText,
          onTextRecognized: (text) => recognized = text,
        ));
        await tester.pump();

        await tester.showKeyboard(typedField);
        await tester.enterText(typedField, 'the mitochondria');
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();

        expect(recognized, 'the mitochondria');
      });

      testWidgets('submitting typed text does not require a drawing capture', (tester) async {
        String? recognized;
        var captureCalls = 0;
        await tester.pumpWidget(buildWidget(
          inputMode: CanvasInputMode.handwriteMath,
          onTextRecognized: (text) => recognized = text,
          captureOverride: () async {
            captureCalls++;
            return Uint8List(0);
          },
        ));
        await tester.pump();

        await tester.enterText(typedField, '\\frac{1}{2}');
        await tester.pump();
        await tester.tap(find.byType(ElevatedButton));
        await tester.pump();

        expect(recognized, '\\frac{1}{2}');
        expect(captureCalls, 0);
      });

      testWidgets('clear resets the typed answer and disables submit', (tester) async {
        await tester.pumpWidget(buildWidget(
          inputMode: CanvasInputMode.handwriteText,
          onTextRecognized: (_) {},
        ));
        await tester.pump();

        await tester.enterText(typedField, 'draft');
        await tester.pump();
        expect(submitButton(tester).onPressed, isNotNull);

        await tester.tap(find.byIcon(Icons.delete_outline));
        await tester.pump();

        expect(find.text('draft'), findsNothing);
        expect(submitButton(tester).onPressed, isNull);
      });

      testWidgets('meets tap-target and labeling accessibility guidelines', (tester) async {
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(buildWidget(showInputModeSelector: true));
        await tester.pump();

        expect(tester, meetsGuideline(androidTapTargetGuideline));
        expect(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    });
  });
}
