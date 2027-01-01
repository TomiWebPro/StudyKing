import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_mode_card.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_mode_grid.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildTestApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blue),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  group('PracticeModeGrid', () {
    testWidgets('renders four practice mode cards', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {},
          hasSubjects: true,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Quick Practice'), findsOneWidget);
      expect(find.text('Spaced Repetition'), findsOneWidget);
      expect(find.text('Topic Focus'), findsOneWidget);
      expect(find.text('Weak Areas'), findsOneWidget);
    });

    testWidgets('spaced repetition is disabled when no due counts', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {},
          hasSubjects: true,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('No reviews scheduled.'), findsOneWidget);
    });

    testWidgets('shows due count when there are due reviews', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {'s1': 5},
          hasSubjects: true,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('5 due'), findsOneWidget);
    });

    testWidgets('weak areas disabled when no subjects', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {},
          hasSubjects: false,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Weak Areas'), findsOneWidget);
    });

    testWidgets('shows loading placeholder, not coming soon, while isLoadingDueCounts',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: true,
          dueCounts: {},
          hasSubjects: true,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Loading...'), findsOneWidget);
      expect(find.text('Coming soon'), findsNothing);
      expect(find.text('No reviews scheduled.'), findsNothing);
    });

    testWidgets('does not show the disabled dialog while due counts load',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: true,
          dueCounts: {},
          hasSubjects: true,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Spaced Repetition'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('No reviews scheduled.'), findsNothing);
    });

    testWidgets('uses equal-height rows', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {},
          hasSubjects: true,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(IntrinsicHeight), findsWidgets);
    });

    testWidgets('calls onQuickPractice when Quick Practice tapped', (tester) async {
      bool called = false;
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {},
          hasSubjects: true,
          totalQuestionCount: 10,
          onQuickPractice: () => called = true,
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Quick Practice'));
      await tester.pumpAndSettle();

      expect(called, isTrue);
    });

    testWidgets('calls onSpacedRepetition when due and tapped', (tester) async {
      bool called = false;
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {'s1': 3},
          hasSubjects: true,
          onQuickPractice: () {},
          onSpacedRepetition: () => called = true,
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Spaced Repetition'));
      await tester.pumpAndSettle();

      expect(called, isTrue);
    });

    testWidgets('calls onTopicFocus when tapped', (tester) async {
      bool called = false;
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {},
          hasSubjects: true,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () => called = true,
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Topic Focus'));
      await tester.pumpAndSettle();

      expect(called, isTrue);
    });

    testWidgets('calls onWeakAreas when subjects exist and tapped', (tester) async {
      bool called = false;
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {},
          hasSubjects: true,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () => called = true,
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Weak Areas'));
      await tester.pumpAndSettle();

      expect(called, isTrue);
    });

    testWidgets('says the due count once, in the subtitle (#4284)', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {'s1': 7},
          hasSubjects: true,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('7'), findsNothing);
      expect(find.text('7 due'), findsOneWidget);
    });

    testWidgets('spaced repetition callback not called when no due counts', (tester) async {
      bool called = false;
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {},
          hasSubjects: true,
          onQuickPractice: () {},
          onSpacedRepetition: () => called = true,
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Spaced Repetition'));
      await tester.pumpAndSettle();

      expect(called, isFalse);
    });

    testWidgets('weak areas card is disabled when no subjects', (tester) async {
      bool called = false;
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {},
          hasSubjects: false,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () => called = true,
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Weak Areas'));
      await tester.pumpAndSettle();

      expect(called, isFalse);
    });

    testWidgets('shows new user banner when isNewUser is true', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {},
          hasSubjects: true,
          isNewUser: true,
          totalQuestionCount: 10,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.lightbulb_outline), findsOneWidget);
    });

    testWidgets('shows upload materials subtitle when totalQuestionCount is 0', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {},
          hasSubjects: true,
          totalQuestionCount: 0,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Upload materials to create questions'), findsOneWidget);
    });

    testWidgets('shows questions count subtitle when totalQuestionCount < 10', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {},
          hasSubjects: true,
          totalQuestionCount: 5,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Questions: 5'), findsOneWidget);
    });

    testWidgets('shows up-to-cap subtitle when totalQuestionCount >= 10', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {},
          hasSubjects: true,
          totalQuestionCount: 15,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Up to 15 questions, prioritised for you'), findsOneWidget);
      expect(find.text('10 random questions'), findsNothing);
    });

    testWidgets('caps the subtitle at the session question cap for large banks', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {},
          hasSubjects: true,
          totalQuestionCount: 100,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Up to 20 questions, prioritised for you'), findsOneWidget);
      expect(find.text('10 random questions'), findsNothing);
    });

    testWidgets('shows disabled dialog for quick practice when no questions', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: {},
          hasSubjects: true,
          totalQuestionCount: 0,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Quick Practice'));
      await tester.pumpAndSettle();

      expect(find.text('Upload Materials'), findsOneWidget);
    });
  });

  testWidgets('the last card of a short row keeps the column width (#4299)', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 1400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_buildTestApp(
      PracticeModeGrid(
        isLoadingDueCounts: false,
        dueCounts: const {},
        hasSubjects: true,
        onQuickPractice: () {},
        onSpacedRepetition: () {},
        onTopicFocus: () {},
        onWeakAreas: () {},
        onMyQuestions: () {},
      ),
    ));
    await tester.pumpAndSettle();

    final cards = find.byType(PracticeModeCard);
    expect(cards, findsNWidgets(5));
    expect(tester.getSize(cards.at(4)).width, tester.getSize(cards.at(0)).width);
  });
}
