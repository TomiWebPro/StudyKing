import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'settings_screen_test_helpers.dart';

void main() {
  setUp(() {
    fakeRepo.settings = SettingsBox();
  });

  group('SettingsScreen - Token Usage Summary', () {
    Finder inDialog(Finder finder) => find.descendant(
          of: find.byType(AlertDialog),
          matching: finder,
        );

    testWidgets('never labels recorded spend as Unknown', (tester) async {
      final perFeature = {
        'mentor': 1000,
        'evaluation': 2000,
        'pdf_ingestion': 3000,
        'flashcard_generation': 4000,
        'concept_map_generation': 5000,
        'planner_advisor_plan_generation': 6000,
        'transcription': 7000,
        'general': 8000,
      };
      await pumpWithSettings(
        tester,
        usageMeter: FakeLlmUsageMeter(
          totalTokens: perFeature.values.fold(0, (a, b) => a + b),
          perFeature: perFeature,
        ),
      );

      await scrollToWidget(tester, find.text('Total Tokens'));
      await tester.tap(find.text('Total Tokens'));
      await tester.pumpAndSettle();

      expect(inDialog(find.text('Token Usage Summary')), findsOneWidget);
      expect(inDialog(find.text('Unknown')), findsNothing);
      // Mapped ids keep friendly labels.
      expect(inDialog(find.text('Mentor')), findsOneWidget);
      expect(inDialog(find.text('Flashcards')), findsOneWidget);
      expect(inDialog(find.text('General')), findsOneWidget);
      expect(inDialog(find.text('Ingestion')), findsOneWidget);
      expect(inDialog(find.text('PDF → Knowledge base')), findsOneWidget);
      // Unmapped ids stay identifiable via their raw id.
      expect(inDialog(find.text('evaluation')), findsOneWidget);
      expect(inDialog(find.text('concept_map_generation')), findsOneWidget);
      expect(inDialog(find.text('planner_advisor_plan_generation')), findsOneWidget);
    });

    testWidgets('a future feature id renders as its raw id, not Unknown',
        (tester) async {
      await pumpWithSettings(
        tester,
        usageMeter: FakeLlmUsageMeter(
          totalTokens: 1000,
          perFeature: const {'brand_new_feature': 1000},
        ),
      );

      await scrollToWidget(tester, find.text('Total Tokens'));
      await tester.tap(find.text('Total Tokens'));
      await tester.pumpAndSettle();

      expect(inDialog(find.text('brand_new_feature')), findsOneWidget);
      expect(inDialog(find.text('Unknown')), findsNothing);
    });

    // Issue #3435: the per-feature Row is unbounded, so a long feature id at
    // 2.0x overflowed and clipped the token count. The label must wrap inside
    // Expanded while the count stays visible.
    testWidgets('per-feature rows fit a 375dp phone at 2x text',
        (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpWithSettings(
        tester,
        usageMeter: FakeLlmUsageMeter(
          totalTokens: 6000,
          perFeature: const {'planner_advisor_plan_generation': 6000},
        ),
      );
      tester.view.physicalSize = const Size(375, 3500);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pump();

      await scrollToWidget(tester, find.text('Total Tokens'));
      await tester.tap(find.text('Total Tokens'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(inDialog(find.text('planner_advisor_plan_generation')),
          findsOneWidget);
      final value = inDialog(find.text('6,000 tokens'));
      expect(value, findsOneWidget,
          reason: 'the token count must stay visible next to the wrapped label');
      final dialogRect = tester.getRect(find.byType(AlertDialog));
      final valueRect = tester.getRect(value);
      expect(valueRect.right, lessThanOrEqualTo(dialogRect.right),
          reason: 'the token count must not be clipped outside the dialog');
      expect(valueRect.width, greaterThan(0));
    });
  });
}
