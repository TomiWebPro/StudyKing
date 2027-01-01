import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_session_nav_buttons.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildTestApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets('each action has a single localized accessible name', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final width in [375.0, 1200.0]) {
      tester.view.physicalSize = Size(width, 800);
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = lookupAppLocalizations(locale);
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: PracticeSessionNavButtons(onPrevious: () {}, onNext: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final label in [l10n.previous, l10n.next]) {
          expect(tester.getSemantics(find.text(label)).label, label);
        }
      }
    }
  });

  group('PracticeSessionNavButtons', () {
    testWidgets('renders previous and next buttons', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionNavButtons(
          onPrevious: () {},
          onNext: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Previous'), findsOneWidget);
      expect(find.text('Next'), findsOneWidget);
    });

    testWidgets('shows arrow icons', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionNavButtons(
          onPrevious: () {},
          onNext: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.arrow_back), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
    });

    testWidgets('calls onPrevious when previous button tapped', (tester) async {
      bool previousCalled = false;
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionNavButtons(
          onPrevious: () => previousCalled = true,
          onNext: () {},
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Previous'));
      await tester.pumpAndSettle();

      expect(previousCalled, isTrue);
    });

    testWidgets('calls onNext when next button tapped', (tester) async {
      bool nextCalled = false;
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionNavButtons(
          onPrevious: () {},
          onNext: () => nextCalled = true,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(nextCalled, isTrue);
    });

    testWidgets('renders side by side on sm+ breakpoints', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionNavButtons(
          onPrevious: () {},
          onNext: () {},
        ),
      ));
      await tester.pumpAndSettle();

      final prev = tester.getTopLeft(find.text('Previous'));
      final next = tester.getTopLeft(find.text('Next'));
      // Same row: Y positions are close
      expect((prev.dy - next.dy).abs(), lessThan(10.0));
      // Previous is to the left of Next
      expect(prev.dx, lessThan(next.dx));
    });

    testWidgets('renders stacked on xs breakpoint', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(() => tester.view.resetPhysicalSize());
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionNavButtons(
          onPrevious: () {},
          onNext: () {},
        ),
      ));
      await tester.pumpAndSettle();

      final prev = tester.getTopLeft(find.text('Previous'));
      final next = tester.getTopLeft(find.text('Next'));
      // Same column: X positions are close
      expect((prev.dx - next.dx).abs(), lessThan(10.0));
      // Previous is above Next
      expect(prev.dy, lessThan(next.dy));
    });

    testWidgets('renders FocusTraversalOrder widgets', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionNavButtons(
          onPrevious: () {},
          onNext: () {},
        ),
      ));
      await tester.pumpAndSettle();

      // FocusTraversalOrder wraps each button
      expect(find.byType(FocusTraversalOrder), findsNWidgets(2));
    });

    testWidgets('fills Next only and outlines Previous (#4277)', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionNavButtons(
          onPrevious: () {},
          onNext: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ElevatedButton, 'Next'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Previous'), findsOneWidget);
    });

    testWidgets('previous button is disabled when onPrevious is null', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionNavButtons(
          onPrevious: null,
          onNext: () {},
        ),
      ));
      await tester.pumpAndSettle();

      final previousButton = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Previous'),
      );
      expect(previousButton.onPressed, isNull);
    });

    testWidgets('next button is disabled when onNext is null (#1355)',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionNavButtons(
          onPrevious: null,
          onNext: null,
        ),
      ));
      await tester.pumpAndSettle();

      final nextButton = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Next'),
      );
      expect(nextButton.onPressed, isNull);
    });
  });
}
