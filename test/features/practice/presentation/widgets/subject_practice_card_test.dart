import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/features/practice/presentation/widgets/subject_practice_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildTestApp(Widget child, {Locale? locale}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  group('SubjectPracticeCard', () {
    testWidgets('stored color and icon survive localization', (tester) async {
      for (final (language, name) in [('en', 'Physics'), ('es', 'Física')]) {
        await tester.pumpWidget(_buildTestApp(
          SubjectPracticeCard(
            subject: Subject(
              id: 'physics',
              name: name,
              color: '#4CAF50',
              iconName: 'Icons.science',
            ),
            onTap: () {},
          ),
          locale: Locale(language),
        ));
        await tester.pumpAndSettle();
        final icon = tester.widget<Icon>(find.byIcon(Icons.science));
        expect(icon.color, const Color(0xFF4CAF50));
        expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      }
    });

    testWidgets('renders subject name', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectPracticeCard(
          subject: Subject(id: 's1', name: 'Mathematics', code: 'MATH101'),
          onTap: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Mathematics'), findsOneWidget);
    });

    testWidgets('renders subject code', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectPracticeCard(
          subject: Subject(id: 's1', name: 'Mathematics', code: 'MATH101'),
          onTap: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('MATH101'), findsOneWidget);
    });

    testWidgets('uses a directional navigation chevron', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectPracticeCard(
          subject: Subject(id: 's1', name: 'Mathematics'),
          onTap: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    });

    testWidgets('calls onTap when tapped', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(_buildTestApp(
        SubjectPracticeCard(
          subject: Subject(id: 's1', name: 'Mathematics'),
          onTap: () => tapped = true,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mathematics'));
      await tester.pumpAndSettle();

      expect(tapped, isTrue);
    });

    testWidgets('renders card layout', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectPracticeCard(
          subject: Subject(id: 's1', name: 'Physics'),
          onTap: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(Card), findsOneWidget);
      expect(find.byIcon(Icons.school), findsOneWidget);
    });

    testWidgets('renders practice available text for subject without code', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectPracticeCard(
          subject: Subject(id: 's1', name: 'Mathematics'),
          onTap: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Practice available'), findsOneWidget);
      expect(find.byIcon(Icons.quiz_outlined), findsOneWidget);
    });

    testWidgets('renders subject with code showing code', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectPracticeCard(
          subject: Subject(id: 's1', name: 'Mathematics', code: 'MATH101'),
          onTap: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('MATH101'), findsOneWidget);
      expect(find.text('Practice available'), findsOneWidget);
    });

    testWidgets('renders InkWell tap target', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectPracticeCard(
          subject: Subject(id: 's1', name: 'Mathematics'),
          onTap: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(InkWell), findsOneWidget);
    });
  });
}
