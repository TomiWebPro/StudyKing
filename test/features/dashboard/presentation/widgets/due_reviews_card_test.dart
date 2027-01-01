import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/due_reviews_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/navigator_observer_helper.dart';

Widget _buildTestApp(DueReviewsCard card, {TestNavigatorObserver? navigatorObserver}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
    home: Scaffold(body: card),
  );
}

void main() {
  group('DueReviewsCard', () {
    testWidgets('shows total due count', (tester) async {
      final data = DueReviewsData(
        totalDue: 12,
        subjectBreakdown: [
          SubjectDueCount(subjectId: 's1', subjectName: 'Math', dueCount: 7),
          SubjectDueCount(subjectId: 's2', subjectName: 'Physics', dueCount: 5),
        ],
      );

      await tester.pumpWidget(_buildTestApp(DueReviewsCard(data: data)));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().contains('Due for Review'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows subject breakdown', (tester) async {
      final data = DueReviewsData(
        totalDue: 7,
        subjectBreakdown: [
          SubjectDueCount(subjectId: 's1', subjectName: 'Mathematics', dueCount: 5),
          SubjectDueCount(subjectId: 's2', subjectName: 'Physics', dueCount: 2),
        ],
      );

      await tester.pumpWidget(_buildTestApp(DueReviewsCard(data: data)));
      await tester.pumpAndSettle();

      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('Physics'), findsOneWidget);
    });

    testWidgets('limits breakdown to 5 subjects', (tester) async {
      final subjects = List.generate(
        7,
        (i) => SubjectDueCount(
          subjectId: 's$i',
          subjectName: 'Subject $i',
          dueCount: i + 1,
        ),
      );
      final data = DueReviewsData(totalDue: 28, subjectBreakdown: subjects);

      await tester.pumpWidget(_buildTestApp(DueReviewsCard(data: data)));
      await tester.pumpAndSettle();

      expect(find.text('Subject 0'), findsOneWidget);
      expect(find.text('Subject 4'), findsOneWidget);
      expect(find.text('Subject 5'), findsNothing);
      expect(find.text('Subject 6'), findsNothing);
    });

    testWidgets('excludes subjects with zero due count', (tester) async {
      final data = DueReviewsData(
        totalDue: 3,
        subjectBreakdown: [
          SubjectDueCount(subjectId: 's1', subjectName: 'Math', dueCount: 3),
          SubjectDueCount(subjectId: 's2', subjectName: 'Physics', dueCount: 0),
        ],
      );

      await tester.pumpWidget(_buildTestApp(DueReviewsCard(data: data)));
      await tester.pumpAndSettle();

      expect(find.text('Math'), findsOneWidget);
      expect(find.text('Physics'), findsNothing);
    });

    testWidgets('shows empty breakdown when no subjects have due', (tester) async {
      final data = DueReviewsData(
        totalDue: 0,
        subjectBreakdown: [
          SubjectDueCount(subjectId: 's1', subjectName: 'Math', dueCount: 0),
        ],
      );

      await tester.pumpWidget(_buildTestApp(DueReviewsCard(data: data)));
      await tester.pumpAndSettle();

      expect(find.text('Math'), findsNothing);
    });

    testWidgets('shows due count number in rich text', (tester) async {
      final data = DueReviewsData(
        totalDue: 15,
        subjectBreakdown: [
          SubjectDueCount(subjectId: 's1', subjectName: 'Math', dueCount: 15),
        ],
      );

      await tester.pumpWidget(_buildTestApp(DueReviewsCard(data: data)));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().contains('15'),
        ),
        findsWidgets,
      );
    });

    testWidgets('shows large due count', (tester) async {
      final data = DueReviewsData(
        totalDue: 999,
        subjectBreakdown: [
          SubjectDueCount(subjectId: 's1', subjectName: 'Math', dueCount: 500),
          SubjectDueCount(subjectId: 's2', subjectName: 'Physics', dueCount: 499),
        ],
      );

      await tester.pumpWidget(_buildTestApp(DueReviewsCard(data: data)));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().contains('999'),
        ),
        findsOneWidget,
      );
      expect(find.text('500 due'), findsWidgets);
      expect(find.text('499 due'), findsWidgets);
    });

    testWidgets('shows subject due count numbers', (tester) async {
      final data = DueReviewsData(
        totalDue: 25,
        subjectBreakdown: [
          SubjectDueCount(subjectId: 's1', subjectName: 'Mathematics', dueCount: 25),
        ],
      );

      await tester.pumpWidget(_buildTestApp(DueReviewsCard(data: data)));
      await tester.pumpAndSettle();

      expect(find.text('25 due'), findsOneWidget);
    });

    testWidgets('shows empty breakdown when no subjectBreakdown list', (tester) async {
      final data = DueReviewsData(
        totalDue: 5,
        subjectBreakdown: [],
      );

      await tester.pumpWidget(_buildTestApp(DueReviewsCard(data: data)));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().contains('5'),
        ),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().contains('Due for Review'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows zero due count with subjects', (tester) async {
      final data = DueReviewsData(
        totalDue: 0,
        subjectBreakdown: [
          SubjectDueCount(subjectId: 's1', subjectName: 'Math', dueCount: 0),
        ],
      );

      await tester.pumpWidget(_buildTestApp(DueReviewsCard(data: data)));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().contains('0'),
        ),
        findsOneWidget,
      );
      expect(find.text('Math'), findsNothing);
    });
  });
}
