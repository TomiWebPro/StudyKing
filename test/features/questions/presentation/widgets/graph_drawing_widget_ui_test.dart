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
}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: GraphDrawingWidget(
        instruction: instruction,
        onDrawingComplete: onDrawingComplete ?? ((_) {}),
        captureOverride: captureOverride,
      ),
    ),
  );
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

    group('undo history is bounded (#1211)', () {
      testWidgets('undo stack never exceeds the history limit', (tester) async {
        await tester.pumpWidget(buildWidget());

        final rect = tester.getRect(
          find.byWidgetPredicate((w) => w is CustomPaint && w.painter is DrawingPainter),
        );
        final start = rect.topLeft + const Offset(20, 20);
        for (var i = 0; i < GraphDrawingWidget.historyLimit + 10; i++) {
          final gesture = await tester.startGesture(start + Offset(i.toDouble(), 0));
          await gesture.moveBy(const Offset(5, 5));
          await gesture.up();
          await tester.pump();
        }

        final dynamic state = tester.state(find.byType(GraphDrawingWidget));
        expect(state.undoStackDepth, GraphDrawingWidget.historyLimit);
      });
    });
  });
}
