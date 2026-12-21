import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/questions/data/models/drawing_models.dart';
import 'package:studyking/features/questions/presentation/widgets/canvas_drawing_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';
import '../../../../helpers/locale_switch_harness.dart';

Widget buildLocalizedCanvasWidget({
  required Locale locale,
  CanvasInputMode? inputMode,
  ValueChanged<Uint8List>? onDrawingComplete,
}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: Scaffold(
      body: CanvasDrawingWidget(
        onDrawingComplete: onDrawingComplete ?? (_) {},
        inputMode: inputMode,
      ),
    ),
  );
}

Future<void> drawDiagonalStroke(WidgetTester tester) async {
  final gesture = await tester.startGesture(const Offset(100, 100));
  await gesture.moveBy(const Offset(20, 20));
  await gesture.moveBy(const Offset(20, 20));
  await gesture.moveBy(const Offset(10, 10));
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  const enLocale = Locale('en');
  const esLocale = Locale('es');
  final enL10n = AppLocalizationsEn();
  final esL10n = AppLocalizationsEs();

  group('CanvasDrawingWidget localization', () {
    testWidgets('draw mode placeholder is localized in es', (tester) async {
      await tester.pumpWidget(buildLocalizedCanvasWidget(locale: esLocale));
      await tester.pumpAndSettle();

      expect(find.text(esL10n.drawHere), findsOneWidget);
      expect(find.text('Draw here...'), findsNothing);
    });

    testWidgets('handwriting mode placeholder is localized in es', (tester) async {
      await tester.pumpWidget(
        buildLocalizedCanvasWidget(
          locale: esLocale,
          inputMode: CanvasInputMode.handwriteMath,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(esL10n.writeHere), findsOneWidget);
      expect(find.text('Write here'), findsNothing);
    });

    testWidgets('handwriting mode placeholder is localized in en', (tester) async {
      await tester.pumpWidget(
        buildLocalizedCanvasWidget(
          locale: enLocale,
          inputMode: CanvasInputMode.handwriteText,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(enL10n.writeHere), findsOneWidget);
    });

    testWidgets('recognition draft hint is localized in es', (tester) async {
      await tester.pumpWidget(
        buildLocalizedCanvasWidget(
          locale: esLocale,
          inputMode: CanvasInputMode.handwriteMath,
        ),
      );
      await tester.pumpAndSettle();

      await drawDiagonalStroke(tester);

      expect(find.text(esL10n.recognizedTextDraftHint), findsOneWidget);
      expect(find.text(enL10n.recognizedTextDraftHint), findsNothing);
      expect(find.text(esL10n.useRecognizedText), findsOneWidget);
      expect(find.text(enL10n.useRecognizedText), findsNothing);
    });

    testWidgets('recognition draft hint is localized in en', (tester) async {
      await tester.pumpWidget(
        buildLocalizedCanvasWidget(
          locale: enLocale,
          inputMode: CanvasInputMode.handwriteMath,
        ),
      );
      await tester.pumpAndSettle();

      await drawDiagonalStroke(tester);

      expect(find.text(enL10n.recognizedTextDraftHint), findsOneWidget);
      expect(find.text(enL10n.useRecognizedText), findsOneWidget);
    });

    testWidgets('save button label is localized in es in handwriting mode', (tester) async {
      await tester.pumpWidget(
        buildLocalizedCanvasWidget(
          locale: esLocale,
          inputMode: CanvasInputMode.handwriteText,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(esL10n.saveDrawing), findsOneWidget);
      expect(find.text('Save Drawing'), findsNothing);
    });

    testWidgets('save button label is localized in en in handwriting mode', (tester) async {
      await tester.pumpWidget(
        buildLocalizedCanvasWidget(
          locale: enLocale,
          inputMode: CanvasInputMode.handwriteText,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(enL10n.saveDrawing), findsOneWidget);
    });

    testWidgets('save drawing button label stays localized in es draw mode',
        (tester) async {
      await tester.pumpWidget(
        buildLocalizedCanvasWidget(
          locale: esLocale,
          inputMode: CanvasInputMode.draw,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(esL10n.saveDrawing), findsOneWidget);
      expect(find.text(esL10n.submitText), findsNothing);
    });

    testWidgets('save message follows locale switch', (tester) async {
      final harnessKey = GlobalKey<LocaleSwitchHarnessState>();
      await tester.pumpWidget(LocaleSwitchHarness(
        key: harnessKey,
        child: Scaffold(
          body: CanvasDrawingWidget(
            onDrawingComplete: (_) {},
            inputMode: CanvasInputMode.draw,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await drawDiagonalStroke(tester);

      final saveButton = find.widgetWithText(ElevatedButton, 'Save Drawing');
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();

      // RepaintBoundary.toImage rasterizes on the real event
      // loop, so the save flow runs outside the fake clock.
      await tester.runAsync(() async {
        await tester.tap(saveButton);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await Future.delayed(const Duration(milliseconds: 500));
        await tester.pump();
      });
      await tester.pump();

      expect(find.text('Drawing saved.'), findsOneWidget);

      harnessKey.currentState!.switchLocale(const Locale('es'));
      await tester.pumpAndSettle();

      expect(find.text('Dibujo guardado.'), findsOneWidget);
      expect(find.text('Drawing saved.'), findsNothing);
    });
  });
}
