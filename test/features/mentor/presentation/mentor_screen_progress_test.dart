import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/shared_providers.dart' show databaseProvider;
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/providers/app_providers.dart' show settingsProvider, SettingsController;
import 'package:studyking/core/providers/llm_providers.dart' show llmServiceProvider;
import 'package:studyking/core/providers/llm_agent_providers.dart' show llmAgentProvider, longTermMemoryProvider;
import 'package:studyking/features/practice/providers/practice_providers.dart' show masteryGraphServiceProvider;
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart' show plannerServiceProvider;
import 'package:studyking/features/mentor/providers/mentor_providers.dart' show mentorEngagementNudgeRepoProvider, mentorSessionRepositoryProvider, mentorProgressTrackerProvider;
import 'package:studyking/features/mentor/presentation/mentor_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/routes/app_router.dart';
import '../../../helpers/navigator_observer_helper.dart';
import 'mentor_screen_test_helpers.dart';

/// Topic repository whose lookup throws, driving `_showProgressReport`'s
/// outer catch (pre-dialog work) rather than the Result.failure path (#1055).
class ThrowingTopicRepository extends TopicRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Topic?>> get(String key) async {
    throw Exception('Simulated topic lookup failure');
  }
}

/// Progress tracker whose overall-stats read stays pending until the test
/// releases it, so a second Progress Report tap lands mid-load (#2372).
class BlockingProgressTracker extends FakeProgressTracker {
  final Completer<void> _statsGate = Completer<void>();
  int overallStatsCalls = 0;

  void releaseStats() {
    if (!_statsGate.isCompleted) _statsGate.complete();
  }

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId, {DateTime? weekStart}) async {
    overallStatsCalls++;
    await _statsGate.future;
    return super.getOverallStats(studentId);
  }
}

void main() {
  group('MentorScreen - Progress Report', () {
    testWidgets('shows progress report dialog', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.text('Progress Report'), findsWidgets);
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('progress report shows accuracy section', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.text('Accuracy'), findsWidgets);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('progress report shows stat rows', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.textContaining('12'), findsWidgets);
    });

    testWidgets('progress report shows weak topics', (tester) async {
      final masteryGraph = FakeMasteryGraphService();
      final now = DateTime.now();
      masteryGraph.setWeakTopics([
        MasteryState(
          studentId: 'test', topicId: 'algebra',
          accuracy: 0.35, lastAttempt: now, lastUpdated: now,
        ),
        MasteryState(
          studentId: 'test', topicId: 'geometry',
          accuracy: 0.25, lastAttempt: now, lastUpdated: now,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            llmServiceProvider.overrideWithValue(FakeLlmService()),
            settingsProvider.overrideWith((ref) => SettingsController(FakeSettingsRepo())),
            plannerServiceProvider.overrideWithValue(FakePlannerService()),
            mentorEngagementNudgeRepoProvider.overrideWithValue(FakeNudgeRepo()),
            mentorSessionRepositoryProvider.overrideWithValue(FakeSessionRepo()),
            masteryGraphServiceProvider.overrideWithValue(masteryGraph),
            mentorProgressTrackerProvider.overrideWithValue(FakeProgressTracker()),
            databaseProvider.overrideWithValue(fakeMentorDatabaseService()),
            topicRepositoryProvider.overrideWithValue(FakeTopicRepo()),
            llmAgentProvider.overrideWith((ref, studentId) => null),
            longTermMemoryProvider.overrideWithValue(FakeLongTermMemory()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const MentorScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.text('Weak Areas'), findsOneWidget);
      expect(find.text('algebra'), findsOneWidget);
      expect(find.text('geometry'), findsOneWidget);

      for (final (label, content) in [
        ('Accuracy', find.byType(LinearProgressIndicator)),
        ('Weak Areas', find.widgetWithText(ListTile, 'algebra')),
      ]) {
        final row = find.descendant(
          of: find.widgetWithText(SectionHeader, label),
          matching: find.byType(Row),
        );
        final gap =
            tester.getTopLeft(content).dy - tester.getBottomLeft(row).dy;
        expect(gap, closeTo(8, 0.01), reason: label);
      }
    });

    testWidgets('progress report shows badges', (tester) async {
      final progressTracker = FakeProgressTracker();
      progressTracker.setBadges([
        {'name': 'First Steps', 'description': 'Completed first session', 'id': 'first_steps', 'unlockedAt': DateTime.now().toIso8601String()},
        {'name': 'Consistency', 'description': '7-day streak', 'id': 'consistency', 'unlockedAt': DateTime.now().toIso8601String()},
      ]);

      await tester.pumpWidget(buildMentorTestApp(progressTracker: progressTracker));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.text('Badges'), findsOneWidget);
      expect(find.text('First Steps'), findsOneWidget);
      expect(find.text('Consistency'), findsOneWidget);
      expect(find.byType(Chip), findsNWidgets(2));
    });

    testWidgets('progress report shows recommendations', (tester) async {
      final progressTracker = FakeProgressTracker();
      progressTracker.setRecommendations([
        {'type': 'review', 'priority': 'high', 'message': 'Focus on reviewing algebra concepts.'},
        {'type': 'practice', 'priority': 'medium', 'message': 'Try more practice questions.'},
      ]);

      await tester.pumpWidget(buildMentorTestApp(progressTracker: progressTracker));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.text('Recommendations'), findsOneWidget);
      expect(find.text('Focus on reviewing algebra concepts.'), findsWidgets);
      expect(find.text('Try more practice questions.'), findsWidgets);
    });

    testWidgets('progress report shows error snackbar on failure', (tester) async {
      final progressTracker = FakeProgressTracker();
      progressTracker.setRecommendations([
        {
          'type': 'review',
          'priority': 'high',
          'message': 'Focus on reviewing fundamentals',
        },
      ]);
      progressTracker.setThrowOnReport(true);

      await tester.pumpWidget(buildMentorTestApp(progressTracker: progressTracker));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.text('An error occurred. Please try again.'), findsOneWidget);
    });

    testWidgets(
        'failure before the dialog opens leaves the mentor screen on the stack',
        (tester) async {
      final observer = TestNavigatorObserver();
      final now = DateTime.now();
      final masteryGraph = FakeMasteryGraphService();
      masteryGraph.setWeakTopics([
        MasteryState(
          studentId: 'test', topicId: 'algebra',
          accuracy: 0.35, lastAttempt: now, lastUpdated: now,
        ),
      ]);
      final topicRepo = _ThrowingTopicRepo()..shouldThrow = true;

      await tester.pumpWidget(
        _buildProgressTestApp(
          masteryGraph: masteryGraph,
          topicRepository: topicRepo,
          navigatorObserver: observer,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      // The error handler must not pop the mentor route when no dialog is open.
      expect(find.byType(MentorScreen), findsOneWidget);
      expect(observer.poppedRoutes, isEmpty);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('failure after the dialog was closed does not pop the mentor',
        (tester) async {
      final observer = TestNavigatorObserver();
      final now = DateTime.now();
      final masteryGraph = FakeMasteryGraphService();
      masteryGraph.setWeakTopics([
        MasteryState(
          studentId: 'test', topicId: 'algebra',
          accuracy: 0.35, lastAttempt: now, lastUpdated: now,
        ),
      ]);
      final topicRepo = _ThrowingTopicRepo();

      await tester.pumpWidget(
        _buildProgressTestApp(
          masteryGraph: masteryGraph,
          topicRepository: topicRepo,
          navigatorObserver: observer,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      observer.reset();

      topicRepo.shouldThrow = true;
      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      // Previously this popped whatever was on top (the mentor route).
      expect(find.byType(MentorScreen), findsOneWidget);
      expect(observer.poppedRoutes, isEmpty);
    });

    testWidgets('a failure after the dialog closed never pops the mentor route',
        (tester) async {
      final observer = TestNavigatorObserver();
      final now = DateTime.now();
      final masteryGraph = FakeMasteryGraphService();
      masteryGraph.setWeakTopics([
        MasteryState(
          studentId: 'test', topicId: 'algebra',
          accuracy: 0.35, lastAttempt: now, lastUpdated: now,
        ),
      ]);
      final topicRepo = _ThrowingTopicRepo();

      await tester.pumpWidget(
        _buildProgressTestApp(
          masteryGraph: masteryGraph,
          topicRepository: topicRepo,
          navigatorObserver: observer,
        ),
      );
      await tester.pumpAndSettle();

      // First request succeeds and opens the dialog.
      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      observer.reset();

      // A later request fails while the tracked route is stale (inactive):
      // the old handler popped blindly and closed the mentor screen (#2507).
      topicRepo.shouldThrow = true;
      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.byType(MentorScreen), findsOneWidget);
      expect(observer.poppedRoutes, isEmpty);

      // The stale tracked route was cleared, so the next success still opens
      // its own dialog and it is not removed by the earlier failure.
      topicRepo.shouldThrow = false;
      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets(
        'failed progress-report load keeps MentorScreen and does not pop '
        'the route (#1055)', (tester) async {
      final observer = TestNavigatorObserver();
      final masteryGraph = FakeMasteryGraphService();
      final now = DateTime.now();
      masteryGraph.setWeakTopics([
        MasteryState(
          studentId: 'test',
          topicId: 'algebra',
          accuracy: 0.35,
          lastAttempt: now,
          lastUpdated: now,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            llmServiceProvider.overrideWithValue(FakeLlmService()),
            settingsProvider.overrideWith(
              (ref) => SettingsController(FakeSettingsRepo()),
            ),
            plannerServiceProvider.overrideWithValue(FakePlannerService()),
            mentorEngagementNudgeRepoProvider
                .overrideWithValue(FakeNudgeRepo()),
            mentorSessionRepositoryProvider
                .overrideWithValue(FakeSessionRepo()),
            masteryGraphServiceProvider.overrideWithValue(masteryGraph),
            mentorProgressTrackerProvider
                .overrideWithValue(FakeProgressTracker()),
            databaseProvider.overrideWithValue(fakeMentorDatabaseService()),
            topicRepositoryProvider
                .overrideWithValue(ThrowingTopicRepository()),
            llmAgentProvider.overrideWith((ref, studentId) => null),
            longTermMemoryProvider.overrideWithValue(FakeLongTermMemory()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            navigatorObservers: [observer],
            home: const MentorScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      observer.reset();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      // The pre-dialog topic lookup throws into the outer catch: the error
      // handler must only show the snackbar, never pop MentorScreen.
      expect(find.byType(MentorScreen), findsOneWidget);
      expect(observer.poppedRoutes, isEmpty);
      expect(
        find.text('Unable to generate progress report. Please try again later.'),
        findsOneWidget,
      );
    });

    testWidgets('progress report dialog can be closed', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('progress report accuracy bar shows correct value', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      final progressBar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progressBar.value, closeTo(0.85, 0.01));
    });

    testWidgets('progress report with low accuracy', (tester) async {
      final progressTracker = FakeProgressTracker();
      progressTracker.setOverallStats({
        'totalAttempts': 100, 'correctAttempts': 30,
        'accuracy': 30, 'topicsStudied': 5,
        'weeklyActivity': 3, 'totalStudyTimeHours': 5.0,
      });

      await tester.pumpWidget(buildMentorTestApp(progressTracker: progressTracker));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      final progressBar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progressBar.value, closeTo(0.30, 0.01));
    });

    testWidgets('progress report with medium accuracy', (tester) async {
      final progressTracker = FakeProgressTracker();
      progressTracker.setOverallStats({
        'totalAttempts': 100, 'correctAttempts': 50,
        'accuracy': 50, 'topicsStudied': 5,
        'weeklyActivity': 3, 'totalStudyTimeHours': 5.0,
      });

      await tester.pumpWidget(buildMentorTestApp(progressTracker: progressTracker));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      final progressBar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progressBar.value, closeTo(0.50, 0.01));
    });

    testWidgets('weak topic navigates to practice session', (tester) async {
      final navigatorRoutes = <String>[];
      final masteryGraph = FakeMasteryGraphService();
      final now = DateTime.now();
      masteryGraph.setWeakTopics([
        MasteryState(
          studentId: 'test', topicId: 'algebra',
          accuracy: 0.35, lastAttempt: now, lastUpdated: now,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            llmServiceProvider.overrideWithValue(FakeLlmService()),
            settingsProvider.overrideWith(
              (ref) => SettingsController(FakeSettingsRepo()),
            ),
            plannerServiceProvider.overrideWithValue(FakePlannerService()),
            mentorEngagementNudgeRepoProvider.overrideWithValue(FakeNudgeRepo()),
            mentorSessionRepositoryProvider.overrideWithValue(FakeSessionRepo()),
            masteryGraphServiceProvider.overrideWithValue(masteryGraph),
            mentorProgressTrackerProvider.overrideWithValue(FakeProgressTracker()),
            databaseProvider.overrideWithValue(fakeMentorDatabaseService()),
            topicRepositoryProvider.overrideWithValue(FakeTopicRepo()),
            llmAgentProvider.overrideWith((ref, studentId) => null),
            longTermMemoryProvider.overrideWithValue(FakeLongTermMemory()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const MentorScreen(),
            onGenerateRoute: (settings) {
              if (settings.name == AppRoutes.practiceSession) {
                navigatorRoutes.add(settings.name!);
              }
              return MaterialPageRoute(
                builder: (_) => const SizedBox.shrink(),
                settings: settings,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('algebra'));
      await tester.pumpAndSettle();

      expect(navigatorRoutes, contains(AppRoutes.practiceSession));
    });

    testWidgets('progress report hides empty sections', (tester) async {
      final masteryGraph = FakeMasteryGraphService();
      masteryGraph.setWeakTopics([]);
      final progressTracker = FakeProgressTracker();
      progressTracker.setBadges([]);
      progressTracker.setRecommendations([]);

      await tester.pumpWidget(buildMentorTestApp(
        masteryGraph: masteryGraph,
        progressTracker: progressTracker,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.text('Weak Areas'), findsNothing);
      expect(find.text('Badges'), findsNothing);
      expect(find.text('Recommendations'), findsNothing);
    });

    testWidgets('report section headings are exposed once at h2', (tester) async {
      final handle = tester.ensureSemantics();
      final masteryGraph = FakeMasteryGraphService();
      final now = DateTime.now();
      masteryGraph.setWeakTopics([
        MasteryState(studentId: 'test', topicId: 'algebra', accuracy: 0.35, lastAttempt: now, lastUpdated: now),
      ]);
      final progressTracker = FakeProgressTracker();
      progressTracker.setBadges([
        {'name': 'First Steps', 'description': 'Completed first session', 'id': 'first_steps', 'unlockedAt': now.toIso8601String()},
      ]);
      progressTracker.setRecommendations([
        {'type': 'review', 'priority': 'high', 'message': 'Review algebra.'},
      ]);

      await tester.pumpWidget(buildMentorTestApp(masteryGraph: masteryGraph, progressTracker: progressTracker));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      final headings = <(int, String)>[];
      void visit(SemanticsNode node) {
        final data = node.getSemanticsData();
        if (data.headingLevel > 0) headings.add((data.headingLevel, data.label));
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);

      for (final label in ['Accuracy', 'Weak Areas', 'Badges', 'Recommendations']) {
        final matches = headings.where((h) => h.$2 == label).toList();
        expect(matches, hasLength(1), reason: '$label heading exposed exactly once');
        expect(matches.single.$1, 2, reason: '$label is a top-level report section');
      }
      handle.dispose();
    });

    testWidgets('progress report accuracy displays correct format for low accuracy', (tester) async {
      final progressTracker = FakeProgressTracker();
      progressTracker.setOverallStats({
        'totalAttempts': 10, 'correctAttempts': 1,
        'accuracy': 10, 'topicsStudied': 2,
        'weeklyActivity': 1, 'totalStudyTimeHours': 2.0,
      });

      await tester.pumpWidget(buildMentorTestApp(progressTracker: progressTracker));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.text('Accuracy'), findsWidgets);
      final progressBar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progressBar.value, closeTo(0.10, 0.01));
    });

    testWidgets('progress report weak topic tap navigates correctly', (tester) async {
      final navigatorRoutes = <String>[];
      final masteryGraph = FakeMasteryGraphService();
      final now = DateTime.now();
      masteryGraph.setWeakTopics([
        MasteryState(
          studentId: 'test', topicId: 'physics',
          accuracy: 0.30, lastAttempt: now, lastUpdated: now,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            llmServiceProvider.overrideWithValue(FakeLlmService()),
            settingsProvider.overrideWith(
              (ref) => SettingsController(FakeSettingsRepo()),
            ),
            plannerServiceProvider.overrideWithValue(FakePlannerService()),
            mentorEngagementNudgeRepoProvider.overrideWithValue(FakeNudgeRepo()),
            mentorSessionRepositoryProvider.overrideWithValue(FakeSessionRepo()),
            masteryGraphServiceProvider.overrideWithValue(masteryGraph),
            mentorProgressTrackerProvider.overrideWithValue(FakeProgressTracker()),
            databaseProvider.overrideWithValue(fakeMentorDatabaseService()),
            topicRepositoryProvider.overrideWithValue(FakeTopicRepo()),
            llmAgentProvider.overrideWith((ref, studentId) => null),
            longTermMemoryProvider.overrideWithValue(FakeLongTermMemory()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const MentorScreen(),
            onGenerateRoute: (settings) {
              if (settings.name == AppRoutes.practiceSession) {
                navigatorRoutes.add(settings.name!);
              }
              return MaterialPageRoute(
                builder: (_) => const SizedBox.shrink(),
                settings: settings,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('physics'));
      await tester.pumpAndSettle();

      expect(navigatorRoutes, contains(AppRoutes.practiceSession));
    });

    testWidgets('progress report hides badges section when empty', (tester) async {
      final progressTracker = FakeProgressTracker();
      progressTracker.setBadges([]);
      progressTracker.setOverallStats({
        'totalAttempts': 50, 'correctAttempts': 35,
        'accuracy': 70, 'topicsStudied': 8,
        'weeklyActivity': 15, 'totalStudyTimeHours': 30.0,
      });

      await tester.pumpWidget(buildMentorTestApp(progressTracker: progressTracker));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.text('Badges'), findsNothing);
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('progress report handles single weak topic', (tester) async {
      final masteryGraph = FakeMasteryGraphService();
      final now = DateTime.now();
      masteryGraph.setWeakTopics([
        MasteryState(
          studentId: 'test', topicId: 'calculus',
          accuracy: 0.20, lastAttempt: now, lastUpdated: now,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            llmServiceProvider.overrideWithValue(FakeLlmService()),
            settingsProvider.overrideWith((ref) => SettingsController(FakeSettingsRepo())),
            plannerServiceProvider.overrideWithValue(FakePlannerService()),
            mentorEngagementNudgeRepoProvider.overrideWithValue(FakeNudgeRepo()),
            mentorSessionRepositoryProvider.overrideWithValue(FakeSessionRepo()),
            masteryGraphServiceProvider.overrideWithValue(masteryGraph),
            mentorProgressTrackerProvider.overrideWithValue(FakeProgressTracker()),
            databaseProvider.overrideWithValue(fakeMentorDatabaseService()),
            topicRepositoryProvider.overrideWithValue(FakeTopicRepo()),
            llmAgentProvider.overrideWith((ref, studentId) => null),
            longTermMemoryProvider.overrideWithValue(FakeLongTermMemory()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const MentorScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.text('calculus'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsWidgets);
    });

    testWidgets('progress report stat rows display correct information', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.timer_outlined), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byIcon(Icons.trending_up),
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.byIcon(Icons.book_outlined), findsOneWidget);
    });

    testWidgets('progress report with all sections empty', (tester) async {
      final masteryGraph = FakeMasteryGraphService();
      masteryGraph.setWeakTopics([]);
      final progressTracker = FakeProgressTracker();
      progressTracker.setBadges([]);
      progressTracker.setRecommendations([]);
      progressTracker.setOverallStats({
        'totalAttempts': 0, 'correctAttempts': 0,
        'accuracy': 0, 'topicsStudied': 0,
        'weeklyActivity': 0, 'totalStudyTimeHours': 0.0,
      });

      await tester.pumpWidget(buildMentorTestApp(
        masteryGraph: masteryGraph,
        progressTracker: progressTracker,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Progress Report'), findsWidgets);
      expect(find.text('Accuracy'), findsWidgets);
      expect(find.text('Weak Areas'), findsNothing);
      expect(find.text('Badges'), findsNothing);
      expect(find.text('Recommendations'), findsNothing);
    });

    testWidgets('progress report shows Unknown for topic with null data', (tester) async {
      final masteryGraph = FakeMasteryGraphService();
      final now = DateTime.now();
      masteryGraph.setWeakTopics([
        MasteryState(
          studentId: 'test', topicId: 'null-topic',
          accuracy: 0.35, lastAttempt: now, lastUpdated: now,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            llmServiceProvider.overrideWithValue(FakeLlmService()),
            settingsProvider.overrideWith(
              (ref) => SettingsController(FakeSettingsRepo()),
            ),
            plannerServiceProvider.overrideWithValue(FakePlannerService()),
            mentorEngagementNudgeRepoProvider.overrideWithValue(FakeNudgeRepo()),
            mentorSessionRepositoryProvider.overrideWithValue(FakeSessionRepo()),
            masteryGraphServiceProvider.overrideWithValue(masteryGraph),
            mentorProgressTrackerProvider.overrideWithValue(FakeProgressTracker()),
            databaseProvider.overrideWithValue(fakeMentorDatabaseService()),
            topicRepositoryProvider.overrideWithValue(FakeTopicRepoNullData()),
            llmAgentProvider.overrideWith((ref, studentId) => null),
            longTermMemoryProvider.overrideWithValue(FakeLongTermMemory()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const MentorScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.text('Unknown'), findsOneWidget);
    });

    testWidgets('double-tap while report loads opens exactly one dialog', (tester) async {
      final progressTracker = BlockingProgressTracker();

      await tester.pumpWidget(buildMentorTestApp(progressTracker: progressTracker));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pump();

      // Second tap while the first load is still in flight: no-op.
      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pump();

      progressTracker.releaseStats();
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(progressTracker.overallStatsCalls, 1);

      // Closing the dialog releases the guard for the next user action.
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(progressTracker.overallStatsCalls, 2);
    });

    testWidgets('progress report with recommendations enabled and disabled', (tester) async {
      final progressTracker = FakeProgressTracker();
      progressTracker.setRecommendations([
        {'type': 'review', 'priority': 'high', 'message': 'Review algebra'},
      ]);

      await tester.pumpWidget(buildMentorTestApp(progressTracker: progressTracker));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      expect(find.text('Recommendations'), findsOneWidget);
      expect(find.text('Review algebra'), findsWidgets);
    });
  });
}

/// Topic repository whose lookups can be made to throw, so the progress
/// report's outer error handler is exercised (a `Result.failure` would just
/// render "Unknown" instead).
class _ThrowingTopicRepo extends TopicRepository {
  bool shouldThrow = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Topic?>> get(String key) async {
    if (shouldThrow) throw Exception('topic lookup failed');
    return Result.success(null);
  }
}

/// Mentor app wired like [buildMentorTestApp] but with the topic repository
/// overridden directly: [topicRepositoryProvider] constructs its own
/// repository and ignores the one inside the database service.
Widget _buildProgressTestApp({
  required FakeMasteryGraphService masteryGraph,
  required TopicRepository topicRepository,
  TestNavigatorObserver? navigatorObserver,
}) {
  return ProviderScope(
    overrides: [
      llmServiceProvider.overrideWithValue(FakeLlmService()),
      settingsProvider.overrideWith(
        (ref) => SettingsController(FakeSettingsRepo()),
      ),
      plannerServiceProvider.overrideWithValue(FakePlannerService()),
      mentorEngagementNudgeRepoProvider.overrideWithValue(FakeNudgeRepo()),
      mentorSessionRepositoryProvider.overrideWithValue(FakeSessionRepo()),
      masteryGraphServiceProvider.overrideWithValue(masteryGraph),
      mentorProgressTrackerProvider.overrideWithValue(FakeProgressTracker()),
      databaseProvider.overrideWithValue(fakeMentorDatabaseService()),
      topicRepositoryProvider.overrideWithValue(topicRepository),
      llmAgentProvider.overrideWith((ref, studentId) => null),
      longTermMemoryProvider.overrideWithValue(FakeLongTermMemory()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: const MentorScreen(),
    ),
  );
}
