import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/providers/app_providers.dart' show settingsProvider, SettingsController;
import 'package:studyking/core/providers/service_providers.dart' show studentIdServiceProvider;
import 'package:studyking/core/services/instrumentation_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/features/sessions/presentation/session_tracker_screen.dart';
import 'package:studyking/features/sessions/presentation/widgets/session_analytics.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/locale_switch_harness.dart';
import '../../../helpers/navigator_observer_helper.dart';

class _FixedClock implements Clock {
  _FixedClock(this.fixed);

  final DateTime fixed;

  @override
  DateTime now() => fixed;
}

class _FakeSessionRepository extends SessionRepository {
  _FakeSessionRepository({
    List<Session>? seed,
    super.clock,
    this.throwOnSave = false,
    this.failOnSave = false,
    this.throwOnGetAll = false,
    this.failOnGetAll = false,
  }) : sessions = List<Session>.from(seed ?? []);

  final List<Session> sessions;
  final bool throwOnSave;
  final bool failOnSave;
  final bool throwOnGetAll;
  bool failOnGetAll;

  @override
  Future<Result<List<Session>>> getAll() async {
    if (throwOnGetAll) throw Exception('load failed');
    if (failOnGetAll) return Result.failure('load failed');
    return Result.success(List<Session>.from(sessions));
  }

  @override
  Future<Result<void>> save(String key, Session session) async {
    if (throwOnSave) {
      throw Exception('save failed');
    }
    // Mirrors the real Repository.save, which catches Hive errors
    // internally and returns Result.failure instead of throwing.
    if (failOnSave) {
      return Result.failure('Hive write failed');
    }
    sessions.removeWhere((s) => s.id == session.id);
    sessions.add(session);
    return Result.success(null);
  }
}

/// Hand-written fake whose [save] future only completes when the test
/// releases [saveGate], so a test can tap End twice while the session
/// write is still in flight.
class _GatedSaveSessionRepository extends _FakeSessionRepository {
  int saveCalls = 0;
  Completer<void>? saveGate;

  @override
  Future<Result<void>> save(String key, Session session) async {
    saveCalls++;
    final gate = saveGate;
    if (gate != null) await gate.future;
    return super.save(key, session);
  }
}

class _FakeSubjectRepository extends SubjectRepository {
  _FakeSubjectRepository({List<Subject>? subjects}) : _subjects = subjects ?? [];

  final List<Subject> _subjects;

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success(List<Subject>.from(_subjects));

  @override
  Future<Result<void>> save(String key, Subject subject) async {
    _subjects.add(subject);
    return Result.success(null);
  }

  @override
  Future<Result<Subject?>> get(String id) async =>
      Result.success(_subjects.where((s) => s.id == id).firstOrNull);

  @override
  Future<Result<void>> delete(String id) async {
    _subjects.removeWhere((s) => s.id == id);
    return Result.success(null);
  }

  Future<Result<void>> clearAll() async {
    _subjects.clear();
    return Result.success(null);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _FakeStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.success('test-student');

  @override
  Future<void> init() async {}
}

/// Hand-written fakes for the post-session tracking (#1662): the screen
/// accepts these as optional injected dependencies.
class _FakePlanRepository extends PlanRepository {
  _FakePlanRepository({this.initError, this.loadError, this.plan});

  final String? initError;
  final String? loadError;
  final PersonalLearningPlan? plan;

  @override
  Future<Result<void>> init() async =>
      initError == null ? Result.success(null) : Result.failure(initError!);

  @override
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async =>
      loadError == null ? Result.success(plan) : Result.failure(loadError!);
}

class _FakeMasteryGraphService extends MasteryGraphService {
  _FakeMasteryGraphService({
    this.initError,
    this.weakTopicsError,
    this.weakTopics = const [],
  });

  final String? initError;
  final String? weakTopicsError;
  final List<MasteryState> weakTopics;

  @override
  Future<Result<void>> init() async =>
      initError == null ? Result.success(null) : Result.failure(initError!);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId,
          {String? subjectId}) async =>
      weakTopicsError == null
          ? Result.success(weakTopics)
          : Result.failure(weakTopicsError!);
}

class _FakeInstrumentationService extends InstrumentationService {
  final List<String> adherenceRecords = [];
  final List<String> trackedMastery = [];

  @override
  Future<void> init() async {}

  @override
  Future<Result<void>> recordPlanAdherence({
    required String studentId,
    required int plannedQuestions,
    required int actualQuestions,
    required int plannedMinutes,
    required int actualMinutes,
    DateTime? date,
  }) async {
    adherenceRecords.add(
        '$studentId:$plannedQuestions:$actualQuestions:$plannedMinutes:$actualMinutes');
    return Result.success(null);
  }

  @override
  Future<Result<void>> trackMasteryImprovement(
      String studentId, String topicId) async {
    trackedMastery.add('$studentId/$topicId');
    return Result.success(null);
  }
}

class _FakeSettingsRepository extends SettingsRepository {
  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(SettingsBox());

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async => Result.success(null);

  @override
  Future<Result<SettingsBox>> updateStats({int? sessionCount, int? studyTimeMs, int? questions}) async =>
      Result.success(SettingsBox());

  @override
  Future<Result<void>> saveApiKey({required String service, required String key}) async =>
      Result.success(null);
}

Widget _buildTestApp(
  _FakeSessionRepository repository, {
  TestNavigatorObserver? navigatorObserver,
  PlanRepository? planRepository,
  MasteryGraphService? masteryGraphService,
  InstrumentationService? instrumentationService,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith((ref) => SettingsController(_FakeSettingsRepository())),
      subjectRepositoryProvider.overrideWithValue(_FakeSubjectRepository()),
      studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: SessionTrackerScreen(
        sessionRepository: repository,
        fixedStudentId: 'test-student',
        planRepository: planRepository,
        masteryGraphService: masteryGraphService,
        instrumentationService: instrumentationService,
      ),
      routes: {
        '/session-history': (_) => const Scaffold(body: Center(child: Text('Session History'))),
      },
    ),
  );
}

/// Drives a background/return cycle through the binding so the tracker's
/// [WidgetsBindingObserver] receives [didChangeAppLifecycleState]. The full
/// valid transition sequence is dispatched directly (rather than via a
/// platform message) so the timers it creates stay inside the fake-async
/// zone and a leaked one fails the test at teardown.
void _backgroundAndReturn(WidgetTester tester) {
  for (final state in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    // ignore: invalid_use_of_protected_member
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void main() {
  late String hivePath;

  setUpAll(() async {
    hivePath = (await Directory.systemTemp.createTemp('tracker_test_')).path;
    Hive.init(hivePath);
  });

  tearDownAll(() async {
    await Hive.close();
    if (hivePath.isNotEmpty) {
      await Directory(hivePath).delete(recursive: true);
    }
  });

  group('SessionTrackerScreen', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
    });

    testWidgets('shows loading indicator initially', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('renders empty state after repository load', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Study Session Tracker'), findsOneWidget);
      expect(find.text('No Active Session'), findsOneWidget);
      expect(find.text('Tap start to begin tracking'), findsOneWidget);
      expect(find.text('No sessions yet'), findsOneWidget);
    });

    testWidgets('read failure (Result.failure) shows error/retry, not empty history (#1013)', (tester) async {
      final repo = _FakeSessionRepository(failOnGetAll: true);
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      // getAll() reports failures as a Result, not a throw: the tracker
      // must show its error/retry state instead of an empty history
      // with a 0 streak.
      expect(find.text('An error occurred. Please try again.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);
      expect(find.text('No sessions yet'), findsNothing);
      expect(find.text('No Active Session'), findsNothing);

      repo.failOnGetAll = false;
      await tester.tap(find.widgetWithText(FilledButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(find.text('An error occurred. Please try again.'), findsNothing);
      expect(find.text('No sessions yet'), findsOneWidget);
    });

    testWidgets('loads sessions and shows recent entries', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'a',
          studentId: 'u1',
          subjectId: 'math',
          startTime: now.subtract(const Duration(hours: 2)),
          actualDurationMs: 1800000,
        ),
        Session(
          id: 'b',
          studentId: 'u1',
          subjectId: 'science',
          startTime: now.subtract(const Duration(hours: 1)),
          actualDurationMs: 3600000,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('2 of 2'), findsOneWidget);
      expect(find.text('Session 1'), findsOneWidget);
      expect(find.text('Session 2'), findsOneWidget);
    });

    testWidgets('renders analytics and actions in default state', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('0s'), findsOneWidget);
      expect(find.text('0 days'), findsOneWidget);
      expect(find.text('Recent Sessions'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
      expect(find.text('Start your first session!'), findsOneWidget);
      expect(find.byIcon(Icons.timer_off), findsOneWidget);
      expect(find.byIcon(Icons.access_time), findsOneWidget);
    });

    testWidgets('start button begins tracking session', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      expect(find.text('Current Session'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'End'), findsOneWidget);
    });

    testWidgets('end button shows session complete dialog', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();

      expect(find.text('Session Complete'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Questions Answered'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Correct Answers'), findsOneWidget);
    });

    testWidgets('start and end session saves entered stats', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));

      expect(find.text('Current Session'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'End'), findsOneWidget);

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();

      expect(find.text('Session Complete'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Questions Answered'), '12');
      await tester.enterText(find.widgetWithText(TextField, 'Correct Answers'), '9');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(repo.sessions.length, 1);
      expect(repo.sessions.single.questionsAnswered, 12);
      expect(repo.sessions.single.correctAnswers, 9);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(SessionAnalyticsWidget), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
    });

    testWidgets('shows snackbar when save fails', (tester) async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        final repo = _FakeSessionRepository(throwOnSave: true);
        await tester.pumpWidget(_buildTestApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
        await tester.pump();
        await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Failed to save session'), findsOneWidget);
        expect(
          logs.where((l) =>
              l.contains('[W]') && l.contains('Failed to save manual session')),
          isNotEmpty,
        );
      } finally {
        debugPrint = original;
      }
    });

    testWidgets('shows snackbar when save returns failure result',
        (tester) async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        final repo = _FakeSessionRepository(failOnSave: true);
        await tester.pumpWidget(_buildTestApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
        await tester.pump();

        await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
        await tester.pumpAndSettle();

        await tester.enterText(
            find.widgetWithText(TextField, 'Questions Answered'), '5');
        await tester.enterText(
            find.widgetWithText(TextField, 'Correct Answers'), '2');
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        // Repository.save reports write failures as Result.failure (it
        // does not throw), so the error SnackBar must be driven by the
        // checked save result — not by the unreachable catch block.
        expect(find.textContaining('Failed to save session'), findsOneWidget);
        expect(find.textContaining('Hive write failed'), findsOneWidget);
        expect(
          logs.where((l) =>
              l.contains('[W]') && l.contains('Failed to save manual session')),
          isNotEmpty,
        );
        // The failed session must not be counted as persisted.
        expect(repo.sessions, isEmpty);
      } finally {
        debugPrint = original;
      }
    });

    testWidgets('view all navigates to history screen', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => SettingsController(_FakeSettingsRepository())),
          subjectRepositoryProvider.overrideWithValue(_FakeSubjectRepository()),
          studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: SessionTrackerScreen(sessionRepository: repo, fixedStudentId: 'test-student'),
          routes: {
            '/session-history': (_) => const Scaffold(body: Center(child: Text('Session History'))),
          },
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'View All'));
      await tester.pumpAndSettle();

      expect(find.text('Session History'), findsOneWidget);
    });

    testWidgets('navigator pushes session history on view all tap', (tester) async {
      final observer = TestNavigatorObserver();
      final repo = _FakeSessionRepository();

      await tester.pumpWidget(_buildTestApp(repo, navigatorObserver: observer));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'View All'));
      await tester.pumpAndSettle();

      expect(
        observer.pushedRoutes.any((r) => r.settings.name == '/session-history'),
        isTrue,
      );
    });

    testWidgets('navigator pops history on system back', (tester) async {
      final observer = TestNavigatorObserver();
      final repo = _FakeSessionRepository();

      await tester.pumpWidget(_buildTestApp(repo, navigatorObserver: observer));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'View All'));
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(observer.poppedRoutes, hasLength(1));
    });
  });

  group('SessionTrackerScreen - Streak calculation', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
    });

    testWidgets('calculates streak for consecutive days', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'a', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
        ),
        Session(
          id: 'b', studentId: 'u1', subjectId: 'science',
          startTime: now.subtract(const Duration(days: 1)), actualDurationMs: 600000,
        ),
        Session(
          id: 'c', studentId: 'u1', subjectId: 'math',
          startTime: now.subtract(const Duration(days: 2)), actualDurationMs: 600000,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('3 days'), findsOneWidget);
    });

    testWidgets('calculates streak of 1 when only today has sessions', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'a', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('1 day'), findsOneWidget);
    });

    testWidgets('calculates streak of 0 when no sessions exist', (tester) async {
      final repo = _FakeSessionRepository();

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('0 days'), findsOneWidget);
    });

    testWidgets('breaks streak when a day is skipped', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'a', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
        ),
        Session(
          id: 'b', studentId: 'u1', subjectId: 'science',
          startTime: now.subtract(const Duration(days: 2)), actualDurationMs: 600000,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('1 day'), findsOneWidget);
    });

    testWidgets('planned zero-duration session does not extend the streak',
        (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 10);
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'today', studentId: 'u1', subjectId: 'math',
          startTime: today, actualDurationMs: 600000, completed: true,
          status: SessionStatus.completed,
        ),
        // Planned/booked lesson: not completed, zero duration.
        Session(
          id: 'yesterday-planned', studentId: 'u1', subjectId: 'math',
          startTime: DateTime(today.year, today.month, today.day - 1, 10),
          actualDurationMs: 0, completed: false,
          status: SessionStatus.planned,
        ),
        Session(
          id: 'two-days-ago', studentId: 'u1', subjectId: 'science',
          startTime: DateTime(today.year, today.month, today.day - 2, 10),
          actualDurationMs: 600000, completed: true,
          status: SessionStatus.completed,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('1 day'), findsOneWidget);
    });

    testWidgets('only a planned session today yields a zero streak',
        (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 10);
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'today-planned', studentId: 'u1', subjectId: 'math',
          startTime: today, actualDurationMs: 0, completed: false,
          status: SessionStatus.planned,
        ),
        Session(
          id: 'yesterday', studentId: 'u1', subjectId: 'science',
          startTime: DateTime(today.year, today.month, today.day - 1, 10),
          actualDurationMs: 600000, completed: true,
          status: SessionStatus.completed,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('0 days'), findsOneWidget);
    });

    testWidgets('streak survives the DST spring-forward transition',
        (tester) async {
      // 2026-03-29 is the EU spring-forward day (23h long in
      // DST-observing zones). A 24h-subtraction streak anchored at
      // 00:30 on 2026-03-30 lands on the evening of 2026-03-28 and
      // skips the transition day; calendar-day stepping counts all
      // three days. The repository clock is pinned so the case is
      // deterministic in any host timezone.
      final repo = _FakeSessionRepository(
        clock: _FixedClock(DateTime(2026, 3, 30, 0, 30)),
        seed: [
          Session(
            id: 'd-2', studentId: 'u1', subjectId: 'math',
            startTime: DateTime(2026, 3, 28, 10), actualDurationMs: 600000,
            completed: true, status: SessionStatus.completed,
          ),
          Session(
            id: 'transition', studentId: 'u1', subjectId: 'math',
            startTime: DateTime(2026, 3, 29, 10), actualDurationMs: 600000,
            completed: true, status: SessionStatus.completed,
          ),
          Session(
            id: 'today', studentId: 'u1', subjectId: 'science',
            startTime: DateTime(2026, 3, 30, 0, 15), actualDurationMs: 600000,
            completed: true, status: SessionStatus.completed,
          ),
        ],
      );

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('3 days'), findsOneWidget);
    });
  });

  group('SessionTrackerScreen - End session skip', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
    });

    testWidgets('skip creates session with zero stats', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'Skip'));
      await tester.pumpAndSettle();

      expect(repo.sessions.length, 1);
      expect(repo.sessions.single.questionsAnswered, 0);
      expect(repo.sessions.single.correctAnswers, 0);
      // #759: a finished manual session must not persist with the model
      // defaults (planned / incomplete).
      expect(repo.sessions.single.completed, isTrue);
      expect(repo.sessions.single.status, SessionStatus.completed);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
    });
  });

  group('SessionTrackerScreen - Timer display', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
    });

    testWidgets('shows current session after start', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      expect(find.text('Current Session'), findsOneWidget);
      expect(find.text('No Active Session'), findsNothing);
    });
  });

  group('SessionTrackerScreen - Dispose', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
    });

    testWidgets('disposes without error', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pump();

      await tester.pumpWidget(const SizedBox());
      await tester.pump();

      expect(tester.takeException(), isNull);
    });

    testWidgets('disposes without error while tracking session', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      await tester.pumpWidget(const SizedBox());
      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });

  group('SessionTrackerScreen - Session end with plan errors', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
    });

    testWidgets('end session does not crash when plan/mastery services unavailable', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(repo.sessions.length, 1);
      await tester.pump();
      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
    });
  });

  group('SessionTrackerScreen - Invalid dialog input', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
    });

    testWidgets('shows validation error for non-numeric input', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Questions Answered'), 'abc');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(repo.sessions.length, 0);
      expect(find.text('Session Complete'), findsOneWidget);
    });

    testWidgets('valid input saves session correctly', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Questions Answered'), '5');
      await tester.enterText(find.widgetWithText(TextField, 'Correct Answers'), '3');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(repo.sessions.length, 1);
      expect(repo.sessions.single.questionsAnswered, 5);
      expect(repo.sessions.single.correctAnswers, 3);
      await tester.pump();
      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
    });
  });

  group('Keyboard accessibility', () {
    testWidgets('renders FocusTraversalGroup for keyboard navigation', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byType(FocusTraversalGroup), findsAtLeastNWidgets(1));
    });

    testWidgets('all interactive elements are reachable', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'View All'), findsOneWidget);
      expect(find.byType(SessionAnalyticsWidget), findsOneWidget);
    });
  });

  group('SessionTrackerScreen - locale switch', () {
    testWidgets('error state text follows locale switch', (tester) async {
      final repo = _FakeSessionRepository(throwOnGetAll: true);
      final harnessKey = GlobalKey<LocaleSwitchHarnessState>();
      await tester.pumpWidget(LocaleSwitchHarness(
        key: harnessKey,
        child: ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => SettingsController(_FakeSettingsRepository())),
            subjectRepositoryProvider.overrideWithValue(_FakeSubjectRepository()),
            studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
          ],
          child: SessionTrackerScreen(sessionRepository: repo, fixedStudentId: 'test-student'),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('An error occurred. Please try again.'), findsOneWidget);

      harnessKey.currentState!.switchLocale(const Locale('es'));
      await tester.pumpAndSettle();

      expect(find.text('Ocurrió un error. Intente de nuevo.'), findsOneWidget);
      expect(find.text('An error occurred. Please try again.'), findsNothing);
    });
  });

  group('SessionTrackerScreen - end session idempotency (#454)', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
    });

    testWidgets('double tap on End persists exactly one session', (tester) async {
      final repo = _GatedSaveSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();
      expect(find.text('Session Complete'), findsOneWidget);

      // Hold the save open: while it is in flight End is disabled.
      repo.saveGate = Completer<void>();
      await tester.enterText(
          find.widgetWithText(TextField, 'Questions Answered'), '5');
      await tester.enterText(
          find.widgetWithText(TextField, 'Correct Answers'), '2');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final endButton =
          tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'End'));
      expect(endButton.onPressed, isNull);

      // A second tap while saving does nothing: no new dialog, no new save.
      await tester.tap(find.widgetWithText(ElevatedButton, 'End'),
          warnIfMissed: false);
      await tester.pump();
      expect(find.text('Session Complete'), findsNothing);
      expect(repo.saveCalls, 1);

      repo.saveGate!.complete();
      await tester.pumpAndSettle();

      expect(repo.saveCalls, 1);
      expect(repo.sessions, hasLength(1));
      expect(repo.sessions.single.questionsAnswered, 5);
      expect(repo.sessions.single.correctAnswers, 2);
      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
    });

    testWidgets('dismissing the end dialog re-enables End without saving',
        (tester) async {
      final repo = _GatedSaveSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();
      expect(find.text('Session Complete'), findsOneWidget);

      // Dismiss via the modal barrier: nothing is persisted and End is
      // enabled again with tracking still active.
      await tester.tapAt(const Offset(10, 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Session Complete'), findsNothing);
      expect(repo.sessions, isEmpty);
      expect(repo.saveCalls, 0);
      expect(find.text('Current Session'), findsOneWidget);
      final endButton =
          tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'End'));
      expect(endButton.onPressed, isNotNull);

      // The re-enabled End still completes the session normally.
      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(repo.sessions, hasLength(1));
      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
    });
  });

  group('SessionTrackerScreen - timer lifecycle (#1663)', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
    });

    testWidgets('resumed timer is cancelled after saving', (tester) async {
      final repo = _FakeSessionRepository();
      // Fast fakes so the post-session tracking finishes under fake time
      // and the tracker actually returns to the idle state after Save.
      await tester.pumpWidget(_buildTestApp(
        repo,
        planRepository: _FakePlanRepository(),
        masteryGraphService: _FakeMasteryGraphService(),
        instrumentationService: _FakeInstrumentationService(),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();
      expect(find.text('Session Complete'), findsOneWidget);

      // Backgrounding and returning while the End dialog is open restarts
      // the periodic timer in didChangeAppLifecycleState.
      _backgroundAndReturn(tester);
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(repo.sessions, hasLength(1));
      expect(find.text('Current Session'), findsNothing);

      // If the resumed timer survived the save, this Start overwrites the
      // only reference to it and the test fails at teardown with
      // "A Timer is still pending even after the widget tree was disposed."
      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();
      expect(find.text('Current Session'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });

  group('SessionTrackerScreen - post-session tracking Results (#1662)', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
    });

    testWidgets('logs init and read failures instead of dropping them',
        (tester) async {
      var logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        final repo = _FakeSessionRepository();
        await tester.pumpWidget(_buildTestApp(
          repo,
          planRepository: _FakePlanRepository(
            initError: 'plan box unavailable',
            loadError: 'plan read failed',
          ),
          masteryGraphService: _FakeMasteryGraphService(
            initError: 'mastery box unavailable',
            weakTopicsError: 'mastery read failed',
          ),
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
        await tester.pump();
        await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        expect(repo.sessions, hasLength(1));
        bool logged(String text) =>
            logs.any((l) => l.contains('[W]') && l.contains(text));
        expect(logged('Failed to initialize plan repository'), isTrue);
        expect(logged('Failed to load plan for test-student'), isTrue);
        expect(logged('Failed to initialize mastery service'), isTrue);
        expect(logged('Failed to load weak topics for test-student'), isTrue);
      } finally {
        debugPrint = original;
      }
    });

    testWidgets('records adherence and mastery tracking on success',
        (tester) async {
      final now = DateTime.now();
      final instrumentation = _FakeInstrumentationService();
      final repo = _FakeSessionRepository();

      await tester.pumpWidget(_buildTestApp(
        repo,
        planRepository: _FakePlanRepository(
          plan: PersonalLearningPlan(
            studentId: 'test-student',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now,
                dayNumber: 1,
                priorityTopics: const [],
                reviewQuestionIds: const [],
                stretchGoalQuestionIds: const [],
                targetQuestions: 10,
                targetMinutes: 30,
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 10,
              totalMinutes: 30,
              newTopics: 1,
              reviewTopics: 0,
              estimatedCoverage: 0.1,
              focusAreas: const [],
            ),
            recommendations: const [],
          ),
        ),
        masteryGraphService: _FakeMasteryGraphService(
          weakTopics: [
            MasteryState(
              studentId: 'test-student',
              topicId: 'fractions',
              accuracy: 0.4,
              totalAttempts: 3,
              lastAttempt: now,
              lastUpdated: now,
            ),
          ],
        ),
        instrumentationService: instrumentation,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextField, 'Questions Answered'), '8');
      await tester.enterText(
          find.widgetWithText(TextField, 'Correct Answers'), '6');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(instrumentation.adherenceRecords, hasLength(1));
      expect(instrumentation.adherenceRecords.single,
          startsWith('test-student:10:8:30:'));
      expect(instrumentation.trackedMastery, contains('test-student/fractions'));
    });
  });
}
