import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/questions/presentation/painters/drawing_painter.dart';
import 'package:studyking/features/questions/presentation/painters/grid_painter.dart';
import 'package:studyking/features/questions/presentation/widgets/graph_drawing_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

final _l10n = AppLocalizationsEn();

/// Minimal picker fake: returns fixed image bytes through the real
/// `FilePicker.pickFiles` facade so the widget's own code is exercised.
class _FakeImageFilePickerPlatform extends FilePickerPlatform {
  _FakeImageFilePickerPlatform(this.bytes);

  final Uint8List? bytes;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
    bool cancelUploadOnWindowBlur = true,
  }) async {
    if (bytes == null) return null;
    return FilePickerResult([
      PlatformFile(name: 'work.png', bytes: bytes, size: bytes!.length),
    ]);
  }
}

Widget buildWidget({
  String? instruction,
  ValueChanged<Uint8List>? onDrawingComplete,
  ValueChanged<String>? onAlternativeAnswer,
  bool isSubmitted = false,
  Future<Uint8List?> Function()? captureOverride,
  ThemeData? theme,
  String? initialDrawing,
}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    theme: theme,
    home: Scaffold(
      body: SingleChildScrollView(
        child: GraphDrawingWidget(
          instruction: instruction,
          onDrawingComplete: onDrawingComplete ?? ((_) {}),
          onAlternativeAnswer: onAlternativeAnswer,
          captureOverride: captureOverride,
          initialDrawing: initialDrawing,
          isSubmitted: isSubmitted,
        ),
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

class _LabelCanvas extends TestRecordingCanvas {
  final heights = <double>[];

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) {
    heights.add(paragraph.height);
  }
}

void main() {
  testWidgets('axis labels grow when the system text scale changes', (tester) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    GridPainter? previous;
    final heights = <double>[];
    for (final scale in [1.0, 2.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpWidget(buildWidget(isSubmitted: true));
      final paint = tester.widget<CustomPaint>(find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is GridPainter,
      ));
      final grid = paint.painter! as GridPainter;
      if (previous != null) expect(grid.shouldRepaint(previous), isTrue);
      final canvas = _LabelCanvas();
      grid.paint(canvas, const Size(300, 300));
      heights.add(canvas.heights.first);
      previous = grid;
    }
    expect(heights.last, greaterThan(heights.first));
  });

  group('GraphDrawingWidget submitted state', () {
    testWidgets('locks drawing gestures after submit', (tester) async {
      await tester.pumpWidget(buildWidget(isSubmitted: true));

      final gesture = await tester.startGesture(const Offset(100, 100));
      await gesture.moveBy(const Offset(50, 50));
      await gesture.up();
      await tester.pump();

      // The pan was ignored: no stroke was added.
      expect(find.text(_l10n.drawYourGraphHere), findsOneWidget);
      expect(find.text(_l10n.canvasIsEmpty), findsOneWidget);
    });

    testWidgets('disables save and hides tools after submit', (tester) async {
      await tester.pumpWidget(buildWidget(
        isSubmitted: true,
        initialDrawing: '[[{"x":10,"y":20}]]',
      ));

      final saveButton = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, _l10n.saveDrawing),
      );
      expect(saveButton.onPressed, isNull);
      expect(find.byIcon(Icons.brush), findsNothing);
    });

    testWidgets('renders a persisted PNG answer read-only', (tester) async {
      // A 1x1 transparent PNG, the format _handleSave persists.
      const pngBase64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

      await tester.pumpWidget(buildWidget(
        isSubmitted: true,
        initialDrawing: pngBase64,
      ));

      expect(tester.takeException(), isNull);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('restores a submitted stroke answer', (tester) async {
      await tester.pumpWidget(buildWidget(
        isSubmitted: true,
        initialDrawing: '[[{"x":10,"y":20},{"x":30,"y":40}]]',
      ));

      expect(find.text(_l10n.drawYourGraphHere), findsNothing);
      expect(find.text(_l10n.strokesCountPoints(1, 2)), findsOneWidget);
    });

    testWidgets('ignores a non-PNG non-JSON payload without throwing',
        (tester) async {
      await tester.pumpWidget(buildWidget(initialDrawing: 'not a drawing'));

      expect(tester.takeException(), isNull);
      expect(find.byType(Image), findsNothing);
      expect(find.text(_l10n.drawYourGraphHere), findsOneWidget);
    });
  });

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

    group('non-pointer answer path (#3738)', () {
      testWidgets('offers no alternatives when no callback is provided',
          (tester) async {
        await tester.pumpWidget(buildWidget());

        expect(find.byType(TextField), findsNothing);
        expect(find.text(_l10n.uploadPhotoOfWork), findsNothing);
      });

      testWidgets('renders the description field and photo button',
          (tester) async {
        await tester.pumpWidget(buildWidget(onAlternativeAnswer: (_) {}));

        expect(find.byType(TextField), findsOneWidget);
        expect(find.text(_l10n.uploadPhotoOfWork), findsOneWidget);
        expect(
          find.widgetWithText(OutlinedButton, _l10n.uploadPhotoOfWork),
          findsOneWidget,
        );
      });

      testWidgets('typing a description reports the text', (tester) async {
        String? reported;
        await tester.pumpWidget(
          buildWidget(onAlternativeAnswer: (answer) => reported = answer),
        );

        await tester.enterText(find.byType(TextField), 'a line rising left to right');
        await tester.pump();

        expect(reported, 'a line rising left to right');
      });

      testWidgets('picking a photo reports base64 image bytes', (tester) async {
        final previous = FilePickerPlatform.instance;
        final bytes = Uint8List.fromList([1, 2, 3, 4]);
        FilePickerPlatform.instance = _FakeImageFilePickerPlatform(bytes);
        addTearDown(() => FilePickerPlatform.instance = previous);

        String? reported;
        await tester.pumpWidget(
          buildWidget(onAlternativeAnswer: (answer) => reported = answer),
        );

        final button = find.widgetWithText(
          OutlinedButton,
          _l10n.uploadPhotoOfWork,
        );
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();

        expect(reported, base64Encode(bytes));
      });

      testWidgets('a cancelled pick reports nothing', (tester) async {
        final previous = FilePickerPlatform.instance;
        FilePickerPlatform.instance = _FakeImageFilePickerPlatform(null);
        addTearDown(() => FilePickerPlatform.instance = previous);

        String? reported;
        await tester.pumpWidget(
          buildWidget(onAlternativeAnswer: (answer) => reported = answer),
        );

        final button = find.widgetWithText(
          OutlinedButton,
          _l10n.uploadPhotoOfWork,
        );
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();

        expect(reported, isNull);
      });

      testWidgets('submitted answers disable both alternatives',
          (tester) async {
        await tester.pumpWidget(
          buildWidget(onAlternativeAnswer: (_) {}, isSubmitted: true),
        );

        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.enabled, isFalse);
        final button = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, _l10n.uploadPhotoOfWork),
        );
        expect(button.onPressed, isNull);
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
    group('line tool stroke persists (#1207)', () {
      testWidgets('line tool keeps its stroke after pan end', (tester) async {
        await tester.pumpWidget(buildWidget());
        await tester.tap(find.byIcon(Icons.show_chart));
        await tester.pump();

        final rect = tester.getRect(
          find.byWidgetPredicate((w) => w is CustomPaint && w.painter is DrawingPainter),
        );
        final gesture = await tester.startGesture(rect.topLeft + const Offset(20, 20));
        await gesture.moveBy(const Offset(60, 30));
        await gesture.up();
        await tester.pump();

        expect(find.text(_l10n.drawYourGraphHere), findsNothing);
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

  });
}
