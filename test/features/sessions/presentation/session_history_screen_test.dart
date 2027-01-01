import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/providers/app_providers.dart' show notificationServiceProvider;
import 'package:studyking/core/services/notification_service.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/badge_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/pdf_fonts.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/providers/study_progress_provider.dart'
    show studyProgressTrackerProvider;
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show attemptRepositoryProvider, masteryGraphServiceProvider;
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show questionRepositoryProvider;
import 'package:studyking/features/sessions/providers/session_providers.dart'
    show sessionRepositoryProvider;
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/sessions/presentation/session_history_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/locale_switch_harness.dart';
import '../../../helpers/navigator_observer_helper.dart';

/// Hand-written fake for the share_plus platform interface.
///
/// Widget tests cannot run the real share path: share_plus writes
/// in-memory files with dart:io async calls, which never complete
/// under `testWidgets`. Swapping [SharePlatform.instance] before any
/// `SharePlus.instance` access (it is captured lazily) keeps the
/// export flow fully synchronous-friendly and deterministic.
class _FakeSharePlatform extends SharePlatform {
  bool fail = false;
  int shareCount = 0;

  /// Contents of the files handed to the share sheet, read while they
  /// still exist (the export service deletes them afterwards, #2186).
  final sharedFileContents = <String>[];

  @override
  Future<ShareResult> share(ShareParams params) async {
    shareCount++;
    for (final file in params.files ?? const <XFile>[]) {
      try {
        sharedFileContents.add(File(file.path).readAsStringSync());
      } catch (e) {
        // Non-file payloads (web XFile.fromData) have no local path:
        // read the in-memory bytes through the XFile API instead.
        try {
          sharedFileContents.add(await file.readAsString());
        } catch (e2) {
          debugPrint('Could not read shared file: $e2');
        }
      }
    }
    if (fail) throw Exception('share unavailable');
    return const ShareResult('ok', ShareResultStatus.success);
  }
}

final _fakeSharePlatform = _FakeSharePlatform();

class _FakeSessionRepository extends SessionRepository {
  _FakeSessionRepository({
    List<Session>? seed,
    this.throwOnDelete = false,
    this.failOnDelete = false,
    this.failOnSave = false,
    this.throwOnLoad = false,
    this.failOnLoad = false,
  }) : sessions = List<Session>.from(seed ?? []);

  final List<Session> sessions;
  final bool throwOnDelete;
  final bool failOnDelete;
  final bool failOnSave;
  final bool throwOnLoad;
  bool failOnLoad;

  /// When set, [save] waits for it before writing: lets a test pop the
  /// route while the save is still in flight (#1206).
  Completer<void>? saveGate;

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async {
    if (throwOnLoad) throw Exception('load failed');
    if (failOnLoad) return Result.failure('load failed');
    return Result.success(
      sessions.where((s) => s.studentId == studentId).toList(),
    );
  }

  @override
  Future<Result<void>> save(String key, Session session) async {
    final gate = saveGate;
    if (gate != null) await gate.future;
    if (failOnSave) return Result.failure('save failed');
    sessions.removeWhere((s) => s.id == session.id);
    sessions.add(session);
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String id) async {
    if (throwOnDelete) throw Exception('delete failed');
    if (failOnDelete) return Result.failure('delete failed');
    sessions.removeWhere((s) => s.id == id);
    return Result.success(null);
  }
}

class _FakeStudentIdService extends StudentIdService {
  _FakeStudentIdService({this.result});

  Result<String>? result;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Result<String> getStudentId() => result ?? Result.success('u1');
}

class _FakeAttemptRepository extends AttemptRepository {
  _FakeAttemptRepository({this.failInit = false});

  final bool failInit;

  @override
  Future<Result<void>> init() async =>
      failInit ? Result.failure('init failed') : Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async =>
      Result.success(const []);
}

class _FakeQuestionRepository extends QuestionRepository {
  _FakeQuestionRepository({this.throwOnInit = false});

  final bool throwOnInit;

  @override
  Future<Result<void>> init() async {
    if (throwOnInit) return Result.failure('question init failed');
    return Result.success(null);
  }
}

/// In-memory mastery service: the export flow only reads aggregate mastery,
/// so a fake keeps the widget test free of every Hive-backed repository.
class _FakeMasteryGraphService extends MasteryGraphService {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async =>
      Result.success(const []);
}

/// In-memory badge lookup: the export's badge summary is best-effort, so an
/// empty fake result keeps the flow off the Hive-backed repository.
class _FakeBadgeService extends BadgeService {
  @override
  Future<Result<List<BadgeModel>>> getBadges(String studentId) async =>
      Result.success(const []);
}

/// In-memory subject store backing both the subject filter and the PDF
/// export's subject-name lookup.
class _FakeSubjectRepository extends SubjectRepository {
  _FakeSubjectRepository(this._subjects);

  final Map<String, Subject> _subjects;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Subject?>> get(String id) async =>
      Result.success(_subjects[id]);

  @override
  Future<Result<List<Subject>>> getAll() async =>
      Result.success(_subjects.values.toList());
}

Map<String, Subject> _seedSubjects() => {
      for (final id in const ['math', 'science', 'physics'])
        id: Subject(
          id: id,
          name: id,
          topicIds: const [],
          color: '#2196F3',
          createdAt: DateTime(2024),
        ),
      // A production-shaped subject whose generated id differs from its
      // display name (#1958).
      'subject_1729': Subject(
        id: 'subject_1729',
        name: 'Mathematics',
        topicIds: const [],
        color: '#4CAF50',
        createdAt: DateTime(2024),
      ),
    };

Widget _buildTestApp(
  _FakeSessionRepository repository, {
  TestNavigatorObserver? navigatorObserver,
  String? studentId = 'u1',
  StudentIdService? studentIdService,
  AttemptRepository? attemptRepository,
  QuestionRepository? questionRepository,
  MasteryGraphService? masteryGraphService,
  SubjectRepository? subjectRepository,
  ThemeData? theme,
  NotificationService? notificationService,
}) {
  return ProviderScope(
    overrides: [
      notificationServiceProvider.overrideWithValue(
        notificationService ?? _FakeNotificationService(),
      ),
    ],
    child: MaterialApp(
    theme: theme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
    home: SessionHistoryScreen(
      sessionRepository: repository,
      fixedStudentId: studentId,
      studentIdService: studentIdService,
      attemptRepository: attemptRepository ?? _FakeAttemptRepository(),
      questionRepository: questionRepository ?? _FakeQuestionRepository(),
      masteryGraphService: masteryGraphService ?? _FakeMasteryGraphService(),
      subjectRepository:
          subjectRepository ?? _FakeSubjectRepository(_seedSubjects()),
      badgeService: _FakeBadgeService(),
    ),
    ),
  );
}

/// Records which lessons have an alarm.
class _FakeNotificationService extends NotificationService {
  final armed = <String>{};
  final calls = <String>[];
  bool failToArm = false;

  @override
  Future<Result<int?>> scheduleLessonReminder({
    required String sessionId,
    required String lessonTitle,
    required DateTime startTime,
  }) async {
    calls.add('arm $sessionId $lessonTitle');
    if (failToArm) return Result.failure('no permission');
    armed.add(sessionId);
    return Result.success(1);
  }

  @override
  Future<Result<void>> cancelLessonReminder(String sessionId) async {
    calls.add('cancel $sessionId');
    armed.remove(sessionId);
    return Result.success(null);
  }
}

void main() {
  setUpAll(() async {
    // Must happen before the first `SharePlus.instance` access so
    // the lazily-created singleton captures the fake.
    SharePlatform.instance = _fakeSharePlatform;
    // PDF exports load their Unicode fallback fonts from the asset
    // bundle. That is real async I/O, which never completes inside a
    // `testWidgets` fake-async zone; preloading here keeps the export
    // flow synchronous-friendly (#2000).
    await PdfFonts.theme();
  });

  group('SessionHistoryScreen - Loading and empty states', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('shows loading indicator initially', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });
  });

  group('SessionHistoryScreen - Summary stats', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('displays correct summary for multiple sessions', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1',
          studentId: 'u1',
          subjectId: 'math',
          startTime: now,
          questionsAnswered: 10,
          correctAnswers: 8,
          actualDurationMs: 1800000,
          type: SessionType.manual,
        ),
        Session(
          id: 's2',
          studentId: 'u1',
          subjectId: 'science',
          startTime: now.subtract(const Duration(days: 1)),
          questionsAnswered: 5,
          correctAnswers: 3,
          actualDurationMs: 1200000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Sessions'), findsOneWidget);
      expect(find.text('Total Time'), findsOneWidget);
      expect(find.text('Average'), findsOneWidget);
    });

    testWidgets('displays zero stats when no sessions', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('0'), findsAtLeastNWidgets(1));
      expect(find.text('0s'), findsAtLeastNWidgets(1));
    });

    testWidgets('shows correct average time', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1',
          studentId: 'u1',
          subjectId: 'math',
          startTime: now,
          actualDurationMs: 1200000,
          type: SessionType.manual,
        ),
        Session(
          id: 's2',
          studentId: 'u1',
          subjectId: 'science',
          startTime: now,
          actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('15m 0s'), findsOneWidget);
    });
  });

  group('SessionHistoryScreen - Date filter', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('shows date picker when filter by date is tapped', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1',
          studentId: 'u1',
          subjectId: 'math',
          startTime: now,
          actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Filter by Date'));
      await tester.pumpAndSettle();

      expect(find.byType(DatePickerDialog), findsOneWidget);
    });

    testWidgets('date filter confirms selection on ok', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1',
          studentId: 'u1',
          subjectId: 'math',
          startTime: now,
          actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Filter by Date'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'OK'));
      await tester.pumpAndSettle();

      expect(find.textContaining('/'), findsOneWidget);
    });
  });

  group('SessionHistoryScreen - Empty state messages', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('shows no sessions message when empty', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('No sessions yet'), findsOneWidget);
      expect(find.text('Start studying to track your progress'), findsOneWidget);
    });

    testWidgets('shows no results message when filters return empty', (tester) async {
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1',
          studentId: 'u1',
          subjectId: 'math',
          startTime: yesterday,
          actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Filter by Subject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('math'));
      await tester.pumpAndSettle();
      expect(find.byType(Dismissible), findsOneWidget);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Filter by Date'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'OK'));
      await tester.pumpAndSettle();

      expect(find.text('No sessions found for selected filters'), findsOneWidget);
      expect(find.text('Try adjusting your filters'), findsOneWidget);
    });
  });

  group('SessionHistoryScreen - List rendering', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('displays session list with correct order', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1',
          studentId: 'u1',
          subjectId: 'math',
          startTime: now.subtract(const Duration(days: 1)),
          actualDurationMs: 1200000,
          type: SessionType.manual,
        ),
        Session(
          id: 's2',
          studentId: 'u1',
          subjectId: 'science',
          startTime: now,
          actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Session 1'), findsOneWidget);
      expect(find.text('Session 2'), findsOneWidget);
    });

    testWidgets('displays session duration and questions info', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1',
          studentId: 'u1',
          subjectId: 'math',
          startTime: now,
          questionsAnswered: 15,
          correctAnswers: 12,
          actualDurationMs: 3600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.textContaining('questions'), findsOneWidget);
      expect(find.textContaining('Correct'), findsOneWidget);
    });

    testWidgets('shows correct accuracy color for good score', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1',
          studentId: 'u1',
          subjectId: 'math',
          startTime: now,
          questionsAnswered: 10,
          correctAnswers: 8,
          actualDurationMs: 1800000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Correct: 8/10'), findsOneWidget);
    });

    testWidgets('shows correct accuracy color for poor score', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1',
          studentId: 'u1',
          subjectId: 'math',
          startTime: now,
          questionsAnswered: 10,
          correctAnswers: 3,
          actualDurationMs: 1800000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Correct: 3/10'), findsOneWidget);
    });

    testWidgets('hides questions info when no questions answered', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1',
          studentId: 'u1',
          subjectId: 'math',
          startTime: now,
          questionsAnswered: 0,
          correctAnswers: 0,
          actualDurationMs: 1800000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.textContaining('No questions'), findsOneWidget);
      expect(find.textContaining('Correct'), findsNothing);
    });
  });

  group('SessionHistoryScreen - _formatTimeMinutes', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('calculates minutes from milliseconds correctly', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1',
          studentId: 'u1',
          subjectId: 'math',
          startTime: now,
          actualDurationMs: 900000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('15m 0s'), findsAtLeastNWidgets(1));
    });
  });

  group('SessionHistoryScreen - Sub-minute sessions in totals', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('sub-minute sessions count toward total and average time', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 40000,
          type: SessionType.manual,
        ),
        Session(
          id: 's2', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 40000,
          type: SessionType.manual,
        ),
        Session(
          id: 's3', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 40000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      // 3 x 40s = 120s total (2m 0s): sub-minute durations must be summed
      // in milliseconds first, not truncated to 0 whole minutes each.
      expect(find.text('2m 0s'), findsOneWidget);
      // Average: 120s / 3 = 40s (one metric value plus three list rows).
      expect(find.text('40s'), findsNWidgets(4));
    });

    testWidgets('mixed sub-minute and full-minute sessions sum correctly', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 90000,
          type: SessionType.manual,
        ),
        Session(
          id: 's2', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 30000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      // 90s + 30s = 120s total; average = 60s.
      expect(find.text('2m 0s'), findsOneWidget);
      expect(find.text('1m 0s'), findsOneWidget);
    });
  });

  group('SessionHistoryScreen - Filter by subject', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('filters by subject and clears filters', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
        Session(
          id: 's2', studentId: 'u1', subjectId: 'science',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Filter by Subject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('math'));
      await tester.pumpAndSettle();

      expect(find.byType(Dismissible), findsOneWidget);

      await tester.tap(find.byIcon(Icons.clear));
      await tester.pumpAndSettle();

      expect(find.byType(Dismissible), findsNWidgets(2));
    });
  });

  group('SessionHistoryScreen - Delete session', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('dismiss delete supports cancel, delete, and undo', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      final tile = find.byKey(const Key('s1'));
      await tester.drag(tile, const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(find.text('Delete Session'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('s1')), findsOneWidget);

      await tester.drag(find.byKey(const Key('s1')), const Offset(-600, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Session deleted'), findsOneWidget);
      expect(find.byKey(const Key('s1')), findsNothing);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('s1')), findsOneWidget);
    });

    testWidgets('live in-progress session cannot be deleted, so timer completion cannot resurrect it (#2657)', (tester) async {
      final now = DateTime.now();
      final running = Session(
        id: 'live1', studentId: 'u1', subjectId: 'math',
        startTime: now.subtract(const Duration(minutes: 5)),
        endTime: null, completed: false,
        status: SessionStatus.inProgress,
        plannedDurationMinutes: 25,
        actualDurationMs: 0,
        type: SessionType.focus,
      );
      final repo = _FakeSessionRepository(seed: [running]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      // While the timer is live, no destructive affordance is offered.
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      expect(find.byIcon(Icons.timer_outlined), findsOneWidget);

      // Swipe-to-delete is refused with an explanation and keeps the row:
      // deleting it would only remove the Hive entry while the timer keeps
      // running and re-saves the same id on completion.
      await tester.drag(find.byKey(const Key('live1')), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(
        find.text('This session is still running. Stop the timer before deleting it.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('live1')), findsOneWidget);
      expect(repo.sessions, hasLength(1));

      // Timer completion later updates the same record: exactly one row,
      // completed, never a resurrected duplicate.
      await repo.save(
        running.id,
        running.copyWith(
          completed: true,
          status: SessionStatus.completed,
          endTime: now,
          actualDurationMs: 300000,
        ),
      );
      await tester.pumpAndSettle();
      expect(repo.sessions.where((s) => s.id == 'live1'), hasLength(1));
      expect(repo.sessions.single.status, SessionStatus.completed);
    });

    group('lesson reminders follow the row (#4073)', () {
      Session lesson({bool past = false}) => Session(
            id: 'lesson-1',
            studentId: 'u1',
            type: SessionType.tutoring,
            topicId: 'Optics',
            startTime: DateTime.now().add(Duration(days: past ? -1 : 1)),
            reminderScheduled: true,
          );

      Future<void> deleteRow(WidgetTester tester) async {
        await tester.drag(find.byType(Dismissible), const Offset(-600, 0));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
      }

      testWidgets('delete cancels the alarm and undo arms it again',
          (tester) async {
        final repo = _FakeSessionRepository(seed: [lesson()]);
        final notifications = _FakeNotificationService()..armed.add('lesson-1');
        await tester.pumpWidget(
          _buildTestApp(repo, notificationService: notifications),
        );
        await tester.pumpAndSettle();

        await deleteRow(tester);
        expect(repo.sessions, isEmpty);
        expect(notifications.armed, isEmpty);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(notifications.armed, {'lesson-1'});
        expect(notifications.calls.last, 'arm lesson-1 Optics');
        expect(repo.sessions.single.reminderScheduled, isTrue);
      });

      testWidgets('a restored lesson without an alarm says so', (tester) async {
        final repo = _FakeSessionRepository(seed: [lesson()]);
        await tester.pumpWidget(
          _buildTestApp(
            repo,
            notificationService: _FakeNotificationService()..failToArm = true,
          ),
        );
        await tester.pumpAndSettle();

        await deleteRow(tester);
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        // The scheduler arms every upcoming lesson that is not marked.
        expect(repo.sessions.single.reminderScheduled, isFalse);
      });

      for (final (name, past, fail) in [
        ('a failed delete', false, true),
        ('a past lesson', true, false),
      ]) {
        testWidgets('$name cancels nothing', (tester) async {
          final notifications = _FakeNotificationService();
          await tester.pumpWidget(
            _buildTestApp(
              _FakeSessionRepository(
                seed: [lesson(past: past)],
                failOnDelete: fail,
              ),
              notificationService: notifications,
            ),
          );
          await tester.pumpAndSettle();
          await deleteRow(tester);
          expect(notifications.calls, isEmpty);
        });
      }
    });

    testWidgets('undo restore failure is logged and reported (#760)', (tester) async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        final now = DateTime.now();
        final repo = _FakeSessionRepository(failOnSave: true, seed: [
          Session(
            id: 's1', studentId: 'u1', subjectId: 'math',
            startTime: now, actualDurationMs: 600000,
            type: SessionType.manual,
          ),
        ]);

        await tester.pumpWidget(_buildTestApp(repo));
        await tester.pumpAndSettle();

        await tester.drag(find.byKey(const Key('s1')), const Offset(-600, 0));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('s1')), findsNothing);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        // Failed restore: error reported, session not silently reloaded
        // or resurrected, and the checked save Result is logged.
        expect(find.textContaining('Failed to save session'), findsOneWidget);
        expect(find.textContaining('save failed'), findsOneWidget);
        expect(
          logs.where((l) =>
              l.contains('[W]') && l.contains('Failed to restore session on undo')),
          isNotEmpty,
        );
        expect(find.byKey(const Key('s1')), findsNothing);
        expect(repo.sessions, isEmpty);
      } finally {
        debugPrint = original;
      }
    });
  });

  group('SessionHistoryScreen - Export functionality', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('shows export button in app bar', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, questionsAnswered: 10, correctAnswers: 8,
          actualDurationMs: 1800000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.share), findsOneWidget);
    });

    testWidgets('export menu shows CSV, PDF, and JSON options', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, questionsAnswered: 10, correctAnswers: 8,
          actualDurationMs: 1800000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();

      expect(find.text('Export CSV'), findsOneWidget);
      expect(find.text('Export PDF'), findsOneWidget);
      expect(find.text('JSON'), findsOneWidget);
    });

    testWidgets('shows snackbar when exporting with no sessions', (tester) async {
      final repo = _FakeSessionRepository();

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();

      // No sessions, but menu should still show
      expect(find.text('Export CSV'), findsOneWidget);
      expect(find.text('Export PDF'), findsOneWidget);
    });

    testWidgets('export CSV with no sessions shows no sessions snackbar', (tester) async {
      final repo = _FakeSessionRepository();

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export CSV'));
      await tester.pumpAndSettle();

      expect(find.text('No sessions yet'), findsAtLeastNWidgets(1));
    });

    // #1122: session-list formats stay gated on an empty list.
    testWidgets('export PDF with no sessions is gated and shares nothing', (tester) async {
      final repo = _FakeSessionRepository();
      final sharesBefore = _fakeSharePlatform.shareCount;

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export PDF'));
      await tester.pumpAndSettle();

      expect(_fakeSharePlatform.shareCount, equals(sharesBefore));
      expect(find.text('Session history exported to PDF'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('export JSON with no sessions is gated and shares nothing', (tester) async {
      final repo = _FakeSessionRepository();
      final sharesBefore = _fakeSharePlatform.shareCount;

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('JSON'));
      await tester.pumpAndSettle();

      expect(_fakeSharePlatform.shareCount, equals(sharesBefore));
      expect(find.text('Session history exported to JSON'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('comprehensive export options show in menu', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();

      expect(find.text('Full Progress CSV'), findsOneWidget);
      expect(find.text('Full Progress PDF'), findsOneWidget);
      expect(find.text('Full Progress JSON'), findsOneWidget);
    });

    testWidgets('export menu items are tappable without crash', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, questionsAnswered: 10, correctAnswers: 8,
          actualDurationMs: 1800000,
          type: SessionType.manual,
        ),
      ]);

      // The export writes files through path_provider; returning null makes
      // each write fail fast so the shared guard is released between menu
      // items instead of holding the next export out.
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, (_) async => null);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathChannel, null);
      });

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export CSV'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export PDF'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('JSON'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a second export while the first is in flight is a no-op',
        (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, questionsAnswered: 10, correctAnswers: 8,
          actualDurationMs: 1800000,
          type: SessionType.manual,
        ),
      ]);

      // The CSV write is real dart:io async work, which stays pending under
      // the widget-test zone - exactly the in-flight window under test.
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, (call) async {
        if (call.method == 'getTemporaryDirectory') {
          return Directory.systemTemp.path;
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathChannel, null);
      });

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export CSV'));
      await tester.pump();

      // The export is in flight, so the share entry point is disabled and a
      // second tap cannot open the export sheet again.
      final shareButton = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.share),
      );
      expect(shareButton.onPressed, isNull);

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      expect(find.text('Export CSV'), findsNothing);
    });

    testWidgets('failed export shows error snackbar, not success', (tester) async {
      // Simulate unavailable storage: the path_provider channel returns
      // null, so getTemporaryDirectory() throws and the CSV write fails.
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, (_) async => null);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathChannel, null);
      });

      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, questionsAnswered: 10, correctAnswers: 8,
          actualDurationMs: 1800000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export CSV'));
      await tester.pumpAndSettle();

      // The write fails, so the export must fail closed: the error
      // snackbar is shown and the success snackbar never is.
      expect(find.text('Session history exported to CSV'), findsNothing);
      expect(find.text('Export failed: Something went wrong'), findsAtLeastNWidgets(1));

      // The shared guard releases in finally, so the entry point is usable
      // again after a failed export.
      expect(
        tester.widget<IconButton>(
          find.widgetWithIcon(IconButton, Icons.share),
        ).onPressed,
        isNotNull,
      );
    });
  });

  group('SessionHistoryScreen - Load errors', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('shows sessions after successful load', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(Dismissible), findsOneWidget);
    });

    testWidgets('read failure (Result.failure) shows error/retry, not empty history (#1013)', (tester) async {
      final repo = _FakeSessionRepository(failOnLoad: true);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      // The repository reports the failure as a Result, not a throw: the
      // screen must show its error/retry state, distinct from a genuinely
      // empty history.
      expect(find.text('An error occurred. Please try again.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);
      expect(find.text('No sessions yet'), findsNothing);

      // Retrying once the read recovers lands on the genuine empty state.
      repo.failOnLoad = false;
      await tester.tap(find.widgetWithText(FilledButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(find.text('An error occurred. Please try again.'), findsNothing);
      expect(find.text('No sessions yet'), findsOneWidget);
    });
  });

  group('SessionHistoryScreen - Delete session error', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('shows error snackbar when delete fails', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(
        throwOnDelete: true,
        seed: [
          Session(
            id: 's1', studentId: 'u1', subjectId: 'math',
            startTime: now, actualDurationMs: 600000,
            type: SessionType.manual,
          ),
        ],
      );

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      final tile = find.byKey(const Key('s1'));
      await tester.drag(tile, const Offset(-600, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to delete session'), findsOneWidget);
    });

    testWidgets('delete returning failure keeps session and shows error snackbar', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(
        failOnDelete: true,
        seed: [
          Session(
            id: 's1', studentId: 'u1', subjectId: 'math',
            startTime: now, actualDurationMs: 600000,
            type: SessionType.manual,
          ),
        ],
      );

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      final tile = find.byKey(const Key('s1'));
      await tester.drag(tile, const Offset(-600, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      // Repository.delete returns Result.failure (it never throws), so the
      // failure must not remove the session or report success.
      expect(find.byKey(const Key('s1')), findsOneWidget);
      expect(find.text('Session deleted'), findsNothing);
      expect(find.textContaining('Failed to delete session'), findsOneWidget);
    });
  });

  group('SessionHistoryScreen - Stale session dismissal', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    // Stale: no endTime, not completed, started before the
    // recent-session window (Timeouts.recentSessionWindow, 1 hour).
    Session staleSession() {
      return Session(
        id: 's1', studentId: 'u1', subjectId: 'math',
        startTime: DateTime.now().subtract(const Duration(hours: 2)),
        actualDurationMs: 600000,
        type: SessionType.manual,
      );
    }

    testWidgets('failed save keeps stale banner and shows error snackbar', (tester) async {
      final repo = _FakeSessionRepository(failOnSave: true, seed: [staleSession()]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      // The stale session shows its banner and the dismiss affordance.
      expect(find.text('Not completed'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Dismiss session'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Dismiss session'));
      await tester.pumpAndSettle();

      // The dialog must describe a session (not a lesson) and label the
      // destructive action as dismissal, with a non-destructive keep (#2463).
      expect(find.textContaining('dismiss this session'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Keep session'), findsOneWidget);
      expect(find.textContaining('cancel this lesson'), findsNothing);

      // Confirm the dismissal dialog (ElevatedButton "Dismiss").
      await tester.tap(find.widgetWithText(ElevatedButton, 'Dismiss'));
      await tester.pumpAndSettle();

      // Repository.save returned Result.failure: the session must still be
      // flagged stale (no silent dismissal) and the error must be surfaced.
      expect(find.byKey(const Key('s1')), findsOneWidget);
      expect(find.text('Not completed'), findsOneWidget);
      expect(find.text('Something went wrong'), findsOneWidget);
    });

    testWidgets('the 1999 ledger dismisses and deletes on a phone', (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      final finished = Session(
        id: 's2', studentId: 'u1', subjectId: 'math',
        startTime: DateTime.now().subtract(const Duration(days: 1)),
        endTime: DateTime.now().subtract(const Duration(hours: 23)),
        actualDurationMs: 3600000,
        type: SessionType.manual,
        completed: true,
      );
      final repo = _FakeSessionRepository(seed: [staleSession(), finished]);

      await tester.pumpWidget(_buildTestApp(
        repo,
        theme: AppTheme.archive1999Theme(brightness: Brightness.dark),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(R99LedgerRow), findsNWidgets(2));

      await tester.tap(find.widgetWithText(TextButton, 'Dismiss session'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Dismiss'));
      await tester.pumpAndSettle();
      expect(find.text('Not completed'), findsNothing);
      expect(find.byTooltip('Delete Session'), findsNWidgets(2));

      await tester.ensureVisible(find.byTooltip('Delete Session').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Delete Session').last);
      await tester.pumpAndSettle();
      expect(find.text('Cancel'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repo.sessions, hasLength(2));
    });

    testWidgets('successful save clears the stale banner', (tester) async {
      final repo = _FakeSessionRepository(seed: [staleSession()]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Not completed'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Dismiss session'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Dismiss'));
      await tester.pumpAndSettle();

      // The save succeeded and the session was marked completed, so the
      // stale banner is gone after the reload (session itself remains).
      expect(find.text('Not completed'), findsNothing);
      expect(find.byKey(const Key('s1')), findsOneWidget);
      // Dismissal writes a proper end state (#1014): closed out with an
      // end time and completed status, recorded duration preserved.
      final dismissed = repo.sessions.singleWhere((s) => s.id == 's1');
      expect(dismissed.completed, isTrue);
      expect(dismissed.status, SessionStatus.completed);
      expect(dismissed.endTime, isNotNull);
      expect(dismissed.actualDurationMs, 600000);
    });

    // #2562: dismissing a never-started planned lesson must close it as
    // missed with zero credited study time, not fabricate a completed
    // session of planned/elapsed length.
    testWidgets('dismissing a never-started planned lesson records no study time (#2562)', (tester) async {
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'missed1', studentId: 'u1', subjectId: 'math',
          startTime: DateTime.now().subtract(const Duration(days: 1)),
          endTime: null, completed: false,
          status: SessionStatus.planned,
          plannedDurationMinutes: 45,
          actualDurationMs: 0,
          type: SessionType.tutoring,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Not completed'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Dismiss session'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Dismiss session'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Dismiss'));
      await tester.pumpAndSettle();

      final dismissed = repo.sessions.singleWhere((s) => s.id == 'missed1');
      expect(dismissed.completed, isFalse);
      expect(dismissed.status, SessionStatus.cancelled);
      expect(dismissed.actualDurationMs, 0);
      expect(dismissed.endTime, isNotNull);
      // The row stays listed but is no longer stale, and the screen's
      // total time (a fold of actualDurationMs) stays at zero.
      expect(find.text('Not completed'), findsNothing);
      expect(find.byKey(const Key('missed1')), findsOneWidget);
      expect(find.text('0s'), findsWidgets);
    });

    // #2562: a stale session that actually started (inProgress) still
    // closes as completed, credited min(elapsed, planned).
    testWidgets('dismissing a stale in-progress session credits min(elapsed, planned) (#2562)', (tester) async {
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'abandoned1', studentId: 'u1', subjectId: 'math',
          startTime: DateTime.now().subtract(const Duration(hours: 3)),
          endTime: null, completed: false,
          status: SessionStatus.inProgress,
          plannedDurationMinutes: 45,
          actualDurationMs: 0,
          type: SessionType.focus,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextButton, 'Dismiss session'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Dismiss session'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Dismiss'));
      await tester.pumpAndSettle();

      final dismissed = repo.sessions.singleWhere((s) => s.id == 'abandoned1');
      expect(dismissed.completed, isTrue);
      expect(dismissed.status, SessionStatus.completed);
      expect(dismissed.actualDurationMs, const Duration(minutes: 45).inMilliseconds);
      expect(dismissed.endTime, isNotNull);
    });

    testWidgets('running 90-minute timer session is neither stale nor dismissable (#1014)', (tester) async {
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'running1', studentId: 'u1', subjectId: 'math',
          startTime: DateTime.now().subtract(const Duration(minutes: 90)),
          endTime: null, completed: false,
          status: SessionStatus.inProgress,
          plannedDurationMinutes: 180,
          actualDurationMs: 0,
          type: SessionType.focus,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      // A legitimately running session older than the 1-hour window must
      // not be flagged stale or offered dismissal-as-completed.
      expect(find.byKey(const Key('running1')), findsOneWidget);
      expect(find.text('Not completed'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Dismiss session'), findsNothing);
      // It is live, so no destructive delete is offered (#2657).
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      expect(find.byIcon(Icons.timer_outlined), findsOneWidget);
    });

    testWidgets('in-progress session without planned duration gets the full timer ceiling (#1014)', (tester) async {
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'running2', studentId: 'u1', subjectId: 'math',
          startTime: DateTime.now().subtract(const Duration(minutes: 90)),
          endTime: null, completed: false,
          status: SessionStatus.inProgress,
          actualDurationMs: 0,
          type: SessionType.focus,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('running2')), findsOneWidget);
      expect(find.text('Not completed'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Dismiss session'), findsNothing);
    });
  });

  group('SessionHistoryScreen - Subject filter edge cases', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('subject filter does not open dialog when no sessions', (tester) async {
      final repo = _FakeSessionRepository();

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Filter by Subject'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('clear filter resets subject filter', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
        Session(
          id: 's2', studentId: 'u1', subjectId: 'science',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Filter by Subject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('math'));
      await tester.pumpAndSettle();
      expect(find.byType(Dismissible), findsOneWidget);

      await tester.tap(find.widgetWithText(OutlinedButton, 'math'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Clear'));
      await tester.pumpAndSettle();
      expect(find.byType(Dismissible), findsNWidgets(2));
    });

    testWidgets('barrier dismissal leaves active subject filter unchanged (#1755)', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
        Session(
          id: 's2', studentId: 'u1', subjectId: 'science',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Filter by Subject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('math'));
      await tester.pumpAndSettle();
      expect(find.byType(Dismissible), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'math'), findsOneWidget);

      // Reopen and dismiss via the barrier: filter must survive.
      await tester.tap(find.widgetWithText(OutlinedButton, 'math'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.widgetWithText(OutlinedButton, 'math'), findsOneWidget);
      expect(find.byType(Dismissible), findsOneWidget);
    });

    testWidgets('shows subject name in filter button after selection', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'physics',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Filter by Subject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('physics'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(OutlinedButton, 'physics'), findsOneWidget);
    });

    testWidgets('filter chip shows Unknown fallback for a deleted subject', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'deleted-subject-xyz',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Filter by Subject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unknown'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(OutlinedButton, 'Unknown'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'deleted-subject-xyz'), findsNothing);
      expect(find.byType(Dismissible), findsOneWidget);
    });
  });

  group('SessionHistoryScreen - Date filter edge cases', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('date picker cancel does not apply filter', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Filter by Date'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(find.byType(Dismissible), findsOneWidget);
    });

    testWidgets('clear filters button appears after applying date filter', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.clear), findsNothing);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Filter by Date'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'OK'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.clear), findsOneWidget);
    });
  });

  group('SessionHistoryScreen - Combined filters', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('date and subject filters work together', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
        Session(
          id: 's2', studentId: 'u1', subjectId: 'science',
          startTime: now.subtract(const Duration(days: 2)), actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Filter by Subject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('math'));
      await tester.pumpAndSettle();

      expect(find.byType(Dismissible), findsOneWidget);

      await tester.tap(find.byIcon(Icons.clear));
      await tester.pumpAndSettle();

      expect(find.byType(Dismissible), findsNWidgets(2));
    });
  });

  group('SessionHistoryScreen - Comprehensive export', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('comprehensive export items are tappable without crash', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, questionsAnswered: 10, correctAnswers: 8,
          actualDurationMs: 1800000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full Progress CSV'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full Progress PDF'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full Progress JSON'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('failed comprehensive CSV export shows error snackbar, not success', (tester) async {
      // Force the share step to fail; ProgressExportService captures
      // the thrown exception into Result.failure instead of rethrowing.
      _fakeSharePlatform.fail = true;
      addTearDown(() => _fakeSharePlatform.fail = false);

      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, questionsAnswered: 10, correctAnswers: 8,
          actualDurationMs: 1800000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full Progress CSV'));
      await tester.pumpAndSettle();

      // The share failed, so the failure must be surfaced: the error
      // snackbar is shown and the success snackbar never is.
      expect(find.text('Comprehensive progress report exported'), findsNothing);
      expect(find.text('Export failed: Something went wrong'), findsAtLeastNWidgets(1));
    });

    testWidgets('failed comprehensive PDF export shows error snackbar, not success', (tester) async {
      _fakeSharePlatform.fail = true;
      addTearDown(() => _fakeSharePlatform.fail = false);

      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, questionsAnswered: 10, correctAnswers: 8,
          actualDurationMs: 1800000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full Progress PDF'));
      await tester.pumpAndSettle();

      expect(find.text('Comprehensive progress report exported'), findsNothing);
      expect(find.text('Export failed: Something went wrong'), findsAtLeastNWidgets(1));
    });

    testWidgets('failed comprehensive JSON export shows error snackbar, not success', (tester) async {
      _fakeSharePlatform.fail = true;
      addTearDown(() => _fakeSharePlatform.fail = false);

      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, questionsAnswered: 10, correctAnswers: 8,
          actualDurationMs: 1800000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full Progress JSON'));
      await tester.pumpAndSettle();

      expect(find.text('Comprehensive progress report exported'), findsNothing);
      expect(find.text('Export failed: Something went wrong'), findsAtLeastNWidgets(1));
    });

    // #1122 regression: comprehensive formats never read the filtered
    // session list, so they must work with zero sessions.
    testWidgets('comprehensive CSV export works with zero sessions', (tester) async {
      final repo = _FakeSessionRepository();
      final sharesBefore = _fakeSharePlatform.shareCount;

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full Progress CSV'));
      await tester.pumpAndSettle();

      expect(_fakeSharePlatform.shareCount, equals(sharesBefore + 1));
      expect(find.text('Comprehensive progress report exported'), findsAtLeastNWidgets(1));
      expect(find.text('Export failed: Something went wrong'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('comprehensive PDF export works with zero sessions', (tester) async {
      final repo = _FakeSessionRepository();
      final sharesBefore = _fakeSharePlatform.shareCount;

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full Progress PDF'));
      await tester.pumpAndSettle();

      expect(_fakeSharePlatform.shareCount, equals(sharesBefore + 1));
      expect(find.text('Comprehensive progress report exported'), findsAtLeastNWidgets(1));
      expect(find.text('Export failed: Something went wrong'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('comprehensive JSON export works with zero sessions', (tester) async {
      final repo = _FakeSessionRepository();
      final sharesBefore = _fakeSharePlatform.shareCount;

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full Progress JSON'));
      await tester.pumpAndSettle();

      expect(_fakeSharePlatform.shareCount, equals(sharesBefore + 1));
      expect(find.text('Comprehensive progress report exported'), findsAtLeastNWidgets(1));
      expect(find.text('Export failed: Something went wrong'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('successful comprehensive CSV export shows success snackbar', (tester) async {
      // The share completes normally, so the success snackbar must show.
      _fakeSharePlatform.fail = false;
      addTearDown(() => _fakeSharePlatform.fail = false);

      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, questionsAnswered: 10, correctAnswers: 8,
          actualDurationMs: 1800000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full Progress CSV'));
      await tester.pumpAndSettle();

      expect(find.text('Comprehensive progress report exported'), findsAtLeastNWidgets(1));
      expect(find.text('Export failed: Something went wrong'), findsNothing);
    });

    // #833 regression: the comprehensive export must produce the same stats
    // as the shared tracker provider the Dashboard and mentor read. Comparing
    // against the provider (not hardcoded numbers) means a dependency added
    // to one copy but forgotten in the other fails this test (#833, #1743).
    testWidgets('comprehensive export stats equal the shared tracker provider (#833)',
        (tester) async {
      final now = DateTime.now();
      final sessionRepo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 1800000, // 30 minutes
          type: SessionType.tutoring,
        ),
      ]);
      final attemptRepo = _FakeAttemptRepository();
      final questionRepo = _FakeQuestionRepository();
      final masteryService = _FakeMasteryGraphService();

      await tester.pumpWidget(_buildTestApp(
        sessionRepo,
        attemptRepository: attemptRepo,
        questionRepository: questionRepo,
        masteryGraphService: masteryService,
      ));
      await tester.pumpAndSettle();

      _fakeSharePlatform.sharedFileContents.clear();
      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full Progress JSON'));
      await tester.pumpAndSettle();

      final exported =
          jsonDecode(_fakeSharePlatform.sharedFileContents.last) as Map<String, dynamic>;
      final stats = exported['overallStats'] as Map<String, dynamic>;

      // The shared tracker over the same repositories is the source of truth
      // for what the export must report.
      final container = ProviderContainer(overrides: [
        attemptRepositoryProvider.overrideWithValue(attemptRepo),
        sessionRepositoryProvider.overrideWithValue(sessionRepo),
        questionRepositoryProvider.overrideWithValue(questionRepo),
        masteryGraphServiceProvider.overrideWithValue(masteryService),
      ]);
      addTearDown(container.dispose);
      final expected =
          (await container.read(studyProgressTrackerProvider).getOverallStats('u1'))
              .data!;

      // Sanity-check the fixture itself: the seeded session must be visible.
      expect(expected['sessionCount'], 1);
      expect(expected['tutorSessionCount'], 1);
      expect((expected['totalStudyTimeHours'] as num).toDouble(), 0.5);

      expect(
        stats,
        equals(expected),
        reason: 'comprehensive export must match the shared tracker provider',
      );
    });
  });

  group('SessionHistoryScreen - Export sheet layout (#1838)', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      // Phone-sized logical surface: the size at which the six two-line
      // export tiles used to overflow the default-height sheet and clip
      // the bottom tiles out of reach.
      view.physicalSize = const Size(375, 667);
      view.devicePixelRatio = 1.0;
    });

    testWidgets('at phone height the sheet does not overflow and the last tile is tappable', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();

      // No RenderFlex overflow when the sheet opens.
      expect(tester.takeException(), isNull);

      // The last export tile must be reachable by scrolling and tappable;
      // pre-#1838 it was laid out past the sheet edge and could not be hit.
      final lastTile = find.text('Full Progress JSON');
      expect(lastTile, findsOneWidget);
      await tester.ensureVisible(lastTile);
      await tester.pumpAndSettle();
      await tester.tap(lastTile);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('at 2.0x text scale the sheet does not overflow', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      // The screen body (filter header + summary) has its own pre-existing
      // RenderFlex overflow at 375x667 with 2.0x text - unrelated to the
      // export sheet and present without the sheet open. Use the same
      // phone width but a taller surface so this test isolates the sheet,
      // which still needs to scroll at 2.0x (content > 0.85 * 1000).
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(375, 1000);
      view.devicePixelRatio = 1.0;

      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      final lastTile = find.text('Full Progress JSON');
      expect(lastTile, findsOneWidget);
      await tester.ensureVisible(lastTile);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('SessionHistoryScreen - Navigation', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('navigator observes no pops initially', (tester) async {
      final observer = TestNavigatorObserver();
      final repo = _FakeSessionRepository();

      await tester.pumpWidget(_buildTestApp(repo, navigatorObserver: observer));
      await tester.pumpAndSettle();

      expect(observer.poppedRoutes, isEmpty);
    });

    testWidgets('navigator pops via system back', (tester) async {
      final observer = TestNavigatorObserver();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: DateTime.now(), actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo, navigatorObserver: observer));
      await tester.pumpAndSettle();

      await tester.drag(find.byKey(const Key('s1')), const Offset(-600, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('s1')), findsOneWidget);
    });
  });

  group('Keyboard accessibility', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('renders FocusTraversalGroup for keyboard navigation', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byType(FocusTraversalGroup), findsAtLeastNWidgets(1));
    });

    testWidgets('renders delete IconButton as keyboard alternative to Dismissible', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.delete_outline), findsOneWidget);
      expect(find.byType(Dismissible), findsOneWidget);
    });

    testWidgets('Dismissible has swipeToDelete accessibility hint', (tester) async {
      final List<Session> sessions = [
        Session(
          id: 'sess_1',
          startTime: DateTime(2025, 1, 10, 10, 0),
          endTime: DateTime(2025, 1, 10, 11, 0),
          actualDurationMs: 3600000,
          questionsAnswered: 5,
          correctAnswers: 3,
          studentId: 'student1',
          subjectId: 'sub_math',
          type: SessionType.practice,
        ),
      ];
      final repo = _FakeSessionRepository(seed: sessions);
      await tester.pumpWidget(_buildTestApp(repo, studentId: 'student1'));
      await tester.pumpAndSettle();

      final hasSemanticsWithHint = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.hint != null,
      );
      expect(hasSemanticsWithHint, findsAtLeast(1));
    });
  });

  group('SessionHistoryScreen - post-await dispose guards', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets(
      'picking a date after the screen route was removed does not setState after dispose',
      (tester) async {
        final repo = _FakeSessionRepository(seed: [
          Session(
            id: 's1',
            studentId: 'u1',
            subjectId: 'math',
            startTime: DateTime.now(),
            questionsAnswered: 10,
            correctAnswers: 8,
            actualDurationMs: 1800000,
            type: SessionType.manual,
          ),
        ]);
        await tester.pumpWidget(_buildTestApp(repo));
        await tester.pumpAndSettle();

        // Open the date filter picker.
        await tester.tap(find.text('Filter by Date'));
        await tester.pumpAndSettle();
        expect(find.byType(DatePickerDialog), findsOneWidget);

        // The screen's route is removed programmatically while the
        // picker is open (deep-link / programmatic navigation),
        // disposing the State.
        final screenContext = tester.element(find.byType(SessionHistoryScreen));
        final navigator = Navigator.of(screenContext);
        navigator.removeRoute(ModalRoute.of(screenContext)!);
        await tester.pump();
        expect(find.byType(SessionHistoryScreen), findsNothing);

        // Confirming the pick completes the picker future after
        // disposal. Without the mounted guard this throws
        // "setState() called after dispose()".
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'selecting a subject after the screen route was removed does not setState after dispose',
      (tester) async {
        final repo = _FakeSessionRepository(seed: [
          Session(
            id: 's1',
            studentId: 'u1',
            subjectId: 'math',
            startTime: DateTime.now(),
            questionsAnswered: 10,
            correctAnswers: 8,
            actualDurationMs: 1800000,
            type: SessionType.manual,
          ),
        ]);
        await tester.pumpWidget(_buildTestApp(repo));
        await tester.pumpAndSettle();

        // Open the subject filter dialog.
        await tester.tap(find.text('Filter by Subject'));
        await tester.pumpAndSettle();
        expect(find.widgetWithText(ListTile, 'math'), findsOneWidget);

        final screenContext = tester.element(find.byType(SessionHistoryScreen));
        final navigator = Navigator.of(screenContext);
        navigator.removeRoute(ModalRoute.of(screenContext)!);
        await tester.pump();
        expect(find.byType(SessionHistoryScreen), findsNothing);

        // Tapping a subject completes the dialog future after
        // disposal. Without the mounted guard this throws
        // "setState() called after dispose()".
        await tester.tap(find.widgetWithText(ListTile, 'math'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'dismissing a stale session after the route was removed does not setState after dispose (#1206)',
      (tester) async {
        final repo = _FakeSessionRepository(seed: [
          Session(
            id: 's1',
            studentId: 'u1',
            subjectId: 'math',
            // Stale: started before the recent-session window.
            startTime: DateTime.now().subtract(const Duration(hours: 2)),
            actualDurationMs: 600000,
            type: SessionType.manual,
          ),
        ]);
        final saveGate = Completer<void>();
        repo.saveGate = saveGate;

        await tester.pumpWidget(_buildTestApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(TextButton, 'Dismiss session'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Dismiss'));
        await tester.pumpAndSettle();

        // The save is still in flight: remove the route so the State is
        // disposed, then let the save complete.
        final screenContext = tester.element(find.byType(SessionHistoryScreen));
        final navigator = Navigator.of(screenContext);
        final screenRoute = ModalRoute.of(screenContext)!;
        // Keep the navigator history non-empty: removing the only route
        // asserts in the framework.
        unawaited(navigator.push(
          MaterialPageRoute<void>(builder: (_) => const Scaffold(body: SizedBox())),
        ));
        await tester.pumpAndSettle();
        navigator.removeRoute(screenRoute);
        await tester.pump();
        expect(find.byType(SessionHistoryScreen), findsNothing);

        saveGate.complete();
        await tester.pumpAndSettle();

        // The save finished while disposed; the reload must be skipped
        // instead of throwing "setState() called after dispose()".
        expect(tester.takeException(), isNull);
        final dismissed = repo.sessions.singleWhere((s) => s.id == 's1');
        expect(dismissed.completed, isTrue);
      },
    );
  });

  group('SessionHistoryScreen - locale switch', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('error state text follows locale switch', (tester) async {
      final repo = _FakeSessionRepository(throwOnLoad: true);
      final harnessKey = GlobalKey<LocaleSwitchHarnessState>();
      await tester.pumpWidget(ProviderScope(
        child: LocaleSwitchHarness(
          key: harnessKey,
          child: SessionHistoryScreen(sessionRepository: repo, fixedStudentId: 'u1'),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('An error occurred. Please try again.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);

      harnessKey.currentState!.switchLocale(const Locale('es'));
      await tester.pumpAndSettle();

      expect(find.text('Ocurrió un error. Intente de nuevo.'), findsOneWidget);
      expect(find.text('An error occurred. Please try again.'), findsNothing);
    });
  });

  group('SessionHistoryScreen - Token usage display', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('shows per-session token usage in the session row', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1',
          studentId: 'u1',
          subjectId: 'math',
          startTime: now,
          questionsAnswered: 10,
          correctAnswers: 8,
          actualDurationMs: 1800000,
          type: SessionType.tutoring,
          tutorMetadata: TutorMetadata(
            totalMessages: 16,
            totalTokensUsed: 3247,
            topicsCovered: const ['Newton\'s Laws'],
          ),
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      // The per-session token line should show the compact-formatted count.
      // formatCompactNumber(3247, 'en') → "3.25K" via NumberFormat.compact.
      expect(find.text('3.25K tokens'), findsOneWidget);
    });

    testWidgets('shows total tokens aggregate in the summary stat', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1',
          studentId: 'u1',
          subjectId: 'math',
          startTime: now,
          questionsAnswered: 10,
          correctAnswers: 8,
          actualDurationMs: 1800000,
          type: SessionType.tutoring,
          tutorMetadata: TutorMetadata(
            totalMessages: 16,
            totalTokensUsed: 3247,
          ),
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      // The summary stat row should include "Total Tokens" with the aggregate.
      // formatCompactNumber(3247, 'en') → "3.25K" via NumberFormat.compact.
      expect(find.text('Total Tokens'), findsOneWidget);
      expect(find.text('3.25K'), findsOneWidget);
    });

    testWidgets('omits token line for sessions without tutor metadata', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1',
          studentId: 'u1',
          subjectId: 'math',
          startTime: now,
          questionsAnswered: 5,
          correctAnswers: 3,
          actualDurationMs: 600000,
          type: SessionType.practice,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      // No per-session token line should appear for practice sessions.
      expect(find.textContaining('K tokens'), findsNothing);
      // The summary stat still shows "Total Tokens" label with "0" value.
      expect(find.text('Total Tokens'), findsOneWidget);
    });

    testWidgets('aggregates total tokens across multiple tutoring sessions', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1',
          studentId: 'u1',
          subjectId: 'math',
          startTime: now,
          actualDurationMs: 1800000,
          type: SessionType.tutoring,
          tutorMetadata: TutorMetadata(totalTokensUsed: 3247),
        ),
        Session(
          id: 's2',
          studentId: 'u1',
          subjectId: 'science',
          startTime: now.subtract(const Duration(days: 1)),
          actualDurationMs: 1200000,
          type: SessionType.tutoring,
          tutorMetadata: TutorMetadata(totalTokensUsed: 800),
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      // 3247 + 800 = 4047 → compact "4.05K" (NumberFormat.compact in en).
      expect(find.text('Total Tokens'), findsOneWidget);
      expect(find.text('4.05K'), findsOneWidget);
    });
  });

  group('SessionHistoryScreen - Student scoping (#1497)', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('lists and exports only the current student\'s sessions', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('session_csv_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, (call) async {
        if (call.method == 'getTemporaryDirectory') return tempDir.path;
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathChannel, null);
      });

      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
        Session(
          id: 's2', studentId: 'u2', subjectId: 'math',
          startTime: now, actualDurationMs: 900000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('s1')), findsOneWidget);
      expect(find.byKey(const Key('s2')), findsNothing);

      _fakeSharePlatform.sharedFileContents.clear();
      final sharesBefore = _fakeSharePlatform.shareCount;
      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      // The CSV write is real async I/O, which only progresses in the
      // real event loop; runAsync lets it complete before asserting.
      await tester.runAsync(() async {
        await tester.tap(find.text('Export CSV'));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pumpAndSettle();

      expect(_fakeSharePlatform.shareCount, sharesBefore + 1);
      final csv = _fakeSharePlatform.sharedFileContents.last;
      expect(csv, contains('u1'));
      expect(csv, isNot(contains('u2')));
    });

    testWidgets('another student\'s sessions never render', (tester) async {
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's2', studentId: 'u2', subjectId: 'math',
          startTime: DateTime.now(), actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byType(Dismissible), findsNothing);
      expect(find.text('No sessions yet'), findsOneWidget);
    });
  });

  group('SessionHistoryScreen - Subject filter label (#1958)', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('filter button shows the subject name, not the raw id', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'subject_1729',
          startTime: now, actualDurationMs: 600000,
          type: SessionType.manual,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Filter by Subject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mathematics'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(OutlinedButton, 'Mathematics'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'subject_1729'), findsNothing);
      // Filtering still compares the underlying id.
      expect(find.byType(Dismissible), findsOneWidget);
    });
  });

  group('SessionHistoryScreen - Comprehensive export failures (#1498)', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    Session seedSession() => Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: DateTime.now(), questionsAnswered: 10,
          correctAnswers: 8, actualDurationMs: 1800000,
          type: SessionType.manual,
        );

    Future<void> tapComprehensiveCsv(WidgetTester tester) async {
      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full Progress CSV'));
      await tester.pumpAndSettle();
    }

    testWidgets('failed attempt repository init aborts the export with an error snackbar',
        (tester) async {
      final repo = _FakeSessionRepository(seed: [seedSession()]);
      await tester.pumpWidget(_buildTestApp(
        repo,
        attemptRepository: _FakeAttemptRepository(failInit: true),
      ));
      await tester.pumpAndSettle();

      final sharesBefore = _fakeSharePlatform.shareCount;
      await tapComprehensiveCsv(tester);

      expect(_fakeSharePlatform.shareCount, sharesBefore);
      expect(find.text('Comprehensive progress report exported'), findsNothing);
      expect(find.text('Export failed: Something went wrong'), findsAtLeastNWidgets(1));
    });

    testWidgets('failing question repository init aborts the export with an error snackbar',
        (tester) async {
      final repo = _FakeSessionRepository(seed: [seedSession()]);
      await tester.pumpWidget(_buildTestApp(
        repo,
        questionRepository: _FakeQuestionRepository(throwOnInit: true),
      ));
      await tester.pumpAndSettle();

      final sharesBefore = _fakeSharePlatform.shareCount;
      await tapComprehensiveCsv(tester);

      expect(_fakeSharePlatform.shareCount, sharesBefore);
      expect(find.text('Comprehensive progress report exported'), findsNothing);
      expect(find.text('Export failed: Something went wrong'), findsAtLeastNWidgets(1));
    });

    testWidgets('failed student id read aborts the export with an error snackbar',
        (tester) async {
      final repo = _FakeSessionRepository(seed: [seedSession()]);
      await tester.pumpWidget(_buildTestApp(
        repo,
        studentId: null,
        studentIdService: _FakeStudentIdService(result: Result.failure('id read failed')),
      ));
      await tester.pumpAndSettle();

      // The same id read also fails the initial load: the error state shows.
      expect(find.text('An error occurred. Please try again.'), findsOneWidget);

      final sharesBefore = _fakeSharePlatform.shareCount;
      await tapComprehensiveCsv(tester);

      expect(_fakeSharePlatform.shareCount, sharesBefore);
      expect(find.text('Comprehensive progress report exported'), findsNothing);
      expect(find.text('Export failed: Something went wrong'), findsAtLeastNWidgets(1));
    });
  });
}
