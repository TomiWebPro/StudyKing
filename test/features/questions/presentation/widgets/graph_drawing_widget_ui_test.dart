import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/questions/presentation/widgets/graph_drawing_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

final _l10n = AppLocalizationsEn();

Widget _buildWidget({String? initialDrawing, bool isSubmitted = false}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: Scaffold(
      body: GraphDrawingWidget(
        instruction: 'Draw the graph',
        onDrawingComplete: (_) {},
        initialDrawing: initialDrawing,
        isSubmitted: isSubmitted,
      ),
    ),
  );
}

void main() {
  group('GraphDrawingWidget submitted state', () {
    testWidgets('locks drawing gestures after submit', (tester) async {
      await tester.pumpWidget(_buildWidget(isSubmitted: true));

      final gesture = await tester.startGesture(const Offset(100, 100));
      await gesture.moveBy(const Offset(50, 50));
      await gesture.up();
      await tester.pump();

      // The pan was ignored: no stroke was added.
      expect(find.text(_l10n.drawYourGraphHere), findsOneWidget);
      expect(find.text(_l10n.canvasIsEmpty), findsOneWidget);
    });

    testWidgets('disables save and hides tools after submit', (tester) async {
      await tester.pumpWidget(_buildWidget(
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

      await tester.pumpWidget(_buildWidget(
        isSubmitted: true,
        initialDrawing: pngBase64,
      ));

      expect(tester.takeException(), isNull);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('restores a submitted stroke answer', (tester) async {
      await tester.pumpWidget(_buildWidget(
        isSubmitted: true,
        initialDrawing: '[[{"x":10,"y":20},{"x":30,"y":40}]]',
      ));

      expect(find.text(_l10n.drawYourGraphHere), findsNothing);
      expect(find.text(_l10n.strokesCountPoints(1, 2)), findsOneWidget);
    });

    testWidgets('ignores a non-PNG non-JSON payload without throwing',
        (tester) async {
      await tester.pumpWidget(_buildWidget(initialDrawing: 'not a drawing'));

      expect(tester.takeException(), isNull);
      expect(find.byType(Image), findsNothing);
      expect(find.text(_l10n.drawYourGraphHere), findsOneWidget);
    });
  });
}
