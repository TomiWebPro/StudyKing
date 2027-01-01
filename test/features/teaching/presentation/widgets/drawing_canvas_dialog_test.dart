import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/teaching/presentation/widgets/drawing_canvas_dialog.dart';
import 'package:studyking/features/questions/presentation/widgets/canvas_drawing_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

void main() {
  final l10n = AppLocalizationsEn();

  /// Hosts the dialog and keeps the value it pops with.
  Future<void> pumpDialogHost(
    WidgetTester tester, {
    required void Function(CanvasSubmitResult?) onResult,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  final result = await showDialog<CanvasSubmitResult>(
                    context: context,
                    builder: (_) => DrawingCanvasDialog(
                      l10n: l10n,
                      largeTouchTargets: false,
                    ),
                  );
                  onResult(result);
                },
                child: const Text('open canvas'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open canvas'));
    await tester.pumpAndSettle();
  }

  /// A point inside the canvas drawing area, offset from its top-left corner.
  Offset insideCanvas(WidgetTester tester, double dx, double dy) {
    final rect = tester.getRect(
      find.byWidgetPredicate(
        (w) => w is GestureDetector && w.onPanStart != null,
      ),
    );
    return rect.topLeft + Offset(dx, dy);
  }

  Future<void> drawHorizontalStroke(WidgetTester tester, Offset start) async {
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(20, 0));
    await gesture.moveBy(const Offset(20, 0));
    await gesture.moveBy(const Offset(20, 0));
    await gesture.moveBy(const Offset(20, 0));
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets(
    'handwriting stays open until submit and returns the drawing',
    (tester) async {
      CanvasSubmitResult? result;
      await pumpDialogHost(tester, onResult: (r) => result = r);
      expect(find.byType(DrawingCanvasDialog), findsOneWidget);
      expect(find.byType(CanvasDrawingWidget), findsOneWidget);

      // Switch from the default draw mode to handwriting text mode.
      await tester.tap(find.text(l10n.textModeLabel));
      await tester.pumpAndSettle();

      await drawHorizontalStroke(tester, insideCanvas(tester, 100, 40));
      expect(
        find.byType(DrawingCanvasDialog),
        findsOneWidget,
        reason: 'first stroke must not submit the dialog',
      );

      await drawHorizontalStroke(tester, insideCanvas(tester, 100, 110));
      expect(
        find.byType(DrawingCanvasDialog),
        findsOneWidget,
        reason: 'second stroke must not submit the dialog',
      );

      await tester.ensureVisible(find.text(l10n.submitText));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text(l10n.submitText));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pumpAndSettle();

      expect(find.byType(DrawingCanvasDialog), findsNothing);
      expect(result, isNotNull);
      expect(result!.isText, isFalse);
      expect(result!.imageData, isNotEmpty);
    },
  );

  testWidgets('closing the dialog returns no submission', (tester) async {
    CanvasSubmitResult? result;
    await pumpDialogHost(tester, onResult: (r) => result = r);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(find.byType(DrawingCanvasDialog), findsNothing);
    expect(result, isNull);
  });
}
