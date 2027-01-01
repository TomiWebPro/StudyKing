import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import '../../../../helpers/visual_goldens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/text_dimming.dart';

Widget _buildTestApp(Widget child, {NavigatorObserver? observer}) {
  return ProviderScope(
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blue),
      navigatorObservers: [if (observer != null) observer],
      routes: {
        AppRoutes.subjectSelection: (_) =>
            const Scaffold(body: Text('subject-creation')),
      },
      home: Scaffold(body: child),
    ),
  );
}

class _RouteRecorder extends NavigatorObserver {
  final List<String?> pushed = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route.settings.name);
    super.didPush(route, previousRoute);
  }
}

void main() {
  testWidgets("large text keeps the first action wide at 375 (#4310)", (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _buildTestApp(
        const SingleChildScrollView(
          child: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(2)),
            child: EmptyDashboardChecklist(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = lookupAppLocalizations(const Locale("en"));
    expect(
      tester.getSize(find.text(l10n.addSubjectDesc)).width,
      greaterThan(230),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'next step shares the desktop title row without offsetting details',
    (tester) async {
      await tester.runAsync(loadScreenshotFonts);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final locale in visualLocales) {
        final l10n = lookupAppLocalizations(locale);
        for (final width in [375.0, 1200.0, 1440.0]) {
          tester.view.physicalSize = Size(width, 900);
          await tester.pumpWidget(
            ProviderScope(
              child: visualApp(
                const SingleChildScrollView(child: EmptyDashboardChecklist()),
                locale,
                ThemeMode.light,
                1,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text(l10n.nextStep), findsOneWidget);
          if (width > 375) {
            for (final (left, right) in [
              (l10n.addSubject, l10n.uploadMaterial),
              (l10n.addSubjectDesc, l10n.uploadMaterialDesc),
              (l10n.takePracticeQuizDesc, l10n.scheduleAiTutorDesc),
            ]) {
              expect(
                tester.getTopLeft(find.text(left)).dy,
                closeTo(tester.getTopLeft(find.text(right)).dy, 1),
              );
            }
          }
        }
      }
    },
  );

  group('EmptyDashboardChecklist', () {
    testWidgets('renders getting started title', (tester) async {
      await tester.pumpWidget(_buildTestApp(const EmptyDashboardChecklist()));
      await tester.pumpAndSettle();

      expect(find.text('Getting Started'), findsOneWidget);
    });

    testWidgets('renders getting started description', (tester) async {
      await tester.pumpWidget(_buildTestApp(const EmptyDashboardChecklist()));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Complete these steps to get the most out of StudyKing',
        ),
        findsOneWidget,
      );
    });

    testWidgets('renders all 4 checklist items', (tester) async {
      await tester.pumpWidget(_buildTestApp(const EmptyDashboardChecklist()));
      await tester.pumpAndSettle();

      expect(find.text('Add Subject'), findsOneWidget);
      expect(find.text('Upload Study Material'), findsOneWidget);
      expect(find.text('Start Practicing'), findsOneWidget);
      expect(find.text('Schedule an AI Tutor Session'), findsOneWidget);
    });

    testWidgets('renders all 4 checklist descriptions', (tester) async {
      await tester.pumpWidget(_buildTestApp(const EmptyDashboardChecklist()));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Create your first subject to organize your study material',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Upload PDFs, notes, and question banks to get started',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Test your knowledge with adaptive practice questions',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Get personalized one-on-one tutoring with AI',
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows rocket launch icon', (tester) async {
      await tester.pumpWidget(_buildTestApp(const EmptyDashboardChecklist()));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.rocket_launch), findsOneWidget);
    });

    testWidgets('shows checklist item icons', (tester) async {
      await tester.pumpWidget(_buildTestApp(const EmptyDashboardChecklist()));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.library_add), findsOneWidget);
      expect(find.byIcon(Icons.upload_file), findsOneWidget);
      expect(find.byIcon(Icons.quiz_outlined), findsOneWidget);
      expect(find.byIcon(Icons.smart_toy), findsOneWidget);
    });

    testWidgets('renders Card container', (tester) async {
      await tester.pumpWidget(_buildTestApp(const EmptyDashboardChecklist()));
      await tester.pumpAndSettle();

      expect(find.byType(Card), findsOneWidget);
    });

    testWidgets('renders ChecklistItem with correct icon and text',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(const EmptyDashboardChecklist()));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.library_add), findsOneWidget);
      expect(find.text('Add Subject'), findsOneWidget);
    });

    testWidgets('only pending checklist steps are actionable', (tester) async {
      final progress = ChecklistProgress(hasSubjects: true);
      await tester.pumpWidget(
        _buildTestApp(EmptyDashboardChecklist(progress: progress)),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.text('Add Subject')),
        isSemantics(isButton: false, hasTapAction: false),
      );
      expect(
        tester.getSemantics(find.text('Upload Study Material')),
        isSemantics(isButton: true, hasTapAction: true),
      );
    });

    testWidgets('shows progress badge when some items completed', (tester) async {
      final progress = ChecklistProgress(
        hasSubjects: true,
        hasSources: true,
      );
      await tester.pumpWidget(_buildTestApp(EmptyDashboardChecklist(progress: progress)));
      await tester.pumpAndSettle();

      expect(find.text('2 / 4'), findsOneWidget);
    });

    testWidgets('does not celebrate when already complete at mount', (tester) async {
      // Restart guard: a completed checklist at first build shows the plain
      // (fully checked) card, never the celebration.
      final progress = ChecklistProgress(
        hasSubjects: true,
        hasSources: true,
        hasPracticeSessions: true,
        hasScheduledLessons: true,
      );
      await tester.pumpWidget(_buildTestApp(EmptyDashboardChecklist(progress: progress)));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.celebration), findsNothing);
      expect(find.text('Great job setting up!'), findsNothing);
      expect(find.text('Getting Started'), findsOneWidget);
    });

    testWidgets('celebrates when the checklist transitions to complete', (tester) async {
      await tester.pumpWidget(_buildTestApp(const EmptyDashboardChecklist()));
      await tester.pumpAndSettle();

      await tester.pumpWidget(_buildTestApp(const EmptyDashboardChecklist(
        progress: ChecklistProgress(
          hasSubjects: true,
          hasSources: true,
          hasPracticeSessions: true,
          hasScheduledLessons: true,
        ),
      )));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.celebration), findsOneWidget);
      expect(find.text('Great job setting up!'), findsOneWidget);
      expect(find.text('Suggested next actions'), findsOneWidget);
    });

    testWidgets('Get Started dismisses the celebration and notifies the host',
        (tester) async {
      var dismissed = 0;
      await tester.pumpWidget(_buildTestApp(const EmptyDashboardChecklist()));
      await tester.pumpAndSettle();

      await tester.pumpWidget(_buildTestApp(EmptyDashboardChecklist(
        progress: ChecklistProgress(
          hasSubjects: true,
          hasSources: true,
          hasPracticeSessions: true,
          hasScheduledLessons: true,
        ),
        onCelebrationDismissed: () => dismissed++,
      )));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.celebration), findsOneWidget);

      await tester.tap(find.text('Get Started'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.celebration), findsNothing);
      expect(dismissed, 1);
    });

    testWidgets('first incomplete item is highlighted', (tester) async {
      final progress = ChecklistProgress(
        hasSubjects: true,
      );
      await tester.pumpWidget(_buildTestApp(EmptyDashboardChecklist(progress: progress)));
      await tester.pumpAndSettle();

      expect(find.text('Next Step'), findsOneWidget);
    });

    for (final (sources, questions, hint) in const [
      (false, false, 'Upload Study Material'),
      (true, false, 'No questions yet. Create some first.'),
      (true, true, null),
    ]) {
      testWidgets('practice names what is missing: $sources, $questions', (tester) async {
        await tester.pumpWidget(_buildTestApp(EmptyDashboardChecklist(
          progress: ChecklistProgress(
            hasSubjects: true,
            hasSources: sources,
            hasQuestions: questions,
          ),
        )));
        await tester.pumpAndSettle();

        final info = find.byIcon(Icons.info_outline);
        // Without material the step before is the next one, with its own hint.
        if (hint == null) {
          expect(info, findsNothing);
        } else {
          expect(info, findsOneWidget);
          expect(find.text(hint), findsOneWidget);
        }
      });
    }

    testWidgets('does not show completed count when all empty', (tester) async {
      await tester.pumpWidget(_buildTestApp(const EmptyDashboardChecklist()));
      await tester.pumpAndSettle();

      expect(find.text('0 / 4'), findsNothing);
    });

    testWidgets('completed items keep their text at AA contrast instead of dimming it',
        (tester) async {
      final progress = ChecklistProgress(
        hasSubjects: true,
        hasSources: true,
        hasPracticeSessions: true,
        hasScheduledLessons: true,
      );
      await tester.pumpWidget(
        _buildTestApp(EmptyDashboardChecklist(progress: progress)),
      );
      await tester.pumpAndSettle();

      expectNoDimmedText(tester);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });

    testWidgets('step 1 opens subject creation', (tester) async {
      final observer = _RouteRecorder();
      await tester.pumpWidget(
        _buildTestApp(const EmptyDashboardChecklist(), observer: observer),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add Subject'));
      await tester.pumpAndSettle();

      expect(observer.pushed, contains(AppRoutes.subjectSelection));
    });

    testWidgets('step 3 switches the shell to the practice tab', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp(const EmptyDashboardChecklist()));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(EmptyDashboardChecklist)),
      );
      expect(container.read(shellTabRequestProvider), isNull);

      await tester.tap(find.text('Start Practicing'));
      await tester.pumpAndSettle();

      expect(container.read(shellTabRequestProvider)?.tab, ShellTab.practice);
    });
  });
}
