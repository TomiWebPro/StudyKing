import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/pdf_fonts.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/dashboard/data/adapters/badge_adapter.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/features/practice/data/adapters/mastery_state_adapter.dart';
import 'package:studyking/features/practice/data/adapters/question_mastery_state_adapter.dart';
import 'package:studyking/features/questions/data/adapters/question_adapter.dart';
import 'package:studyking/features/questions/data/adapters/question_evaluation_adapter.dart';
import 'package:studyking/features/questions/data/models/question_evaluation_model.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/data/adapters/subject_adapter.dart';
import 'package:studyking/features/subjects/data/adapters/topic_dependency_adapter.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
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
  Future<void> init() async {}

  @override
  Result<String> getStudentId() => result ?? Result.success('u1');
}

class _FakeAttemptRepository extends AttemptRepository {
  _FakeAttemptRepository({this.failInit = false});

  final bool failInit;

  @override
  Future<Result<void>> init() async =>
      failInit ? Result.failure('init failed') : Result.success(null);
}

class _FakeQuestionRepository extends QuestionRepository {
  _FakeQuestionRepository({this.throwOnInit = false});

  final bool throwOnInit;

  @override
  Future<void> init() async {
    if (throwOnInit) throw Exception('question init failed');
  }
}

Widget _buildTestApp(
  _FakeSessionRepository repository, {
  TestNavigatorObserver? navigatorObserver,
  String? studentId = 'u1',
  StudentIdService? studentIdService,
  AttemptRepository? attemptRepository,
  QuestionRepository? questionRepository,
  MasteryGraphService? masteryGraphService,
}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
    home: SessionHistoryScreen(
      sessionRepository: repository,
      fixedStudentId: studentId,
      studentIdService: studentIdService,
      attemptRepository: attemptRepository,
      questionRepository: questionRepository,
      masteryGraphService: masteryGraphService,
    ),
  );
}

Future<void> _seedSubjects() async {
  if (!Hive.isAdapterRegistered(11)) {
    Hive.registerAdapter(SubjectAdapter());
  }
  if (!Hive.isBoxOpen(HiveBoxNames.subjects)) {
    await Hive.openBox<Subject>(HiveBoxNames.subjects);
  }
  final box = Hive.box<Subject>(HiveBoxNames.subjects);
  for (final id in const ['math', 'science', 'physics']) {
    if (box.get(id) == null) {
      await box.put(
        id,
        Subject(
          id: id,
          name: id,
          topicIds: const [],
          color: '#2196F3',
          createdAt: DateTime.now(),
        ),
      );
    }
  }
  // A production-shaped subject whose generated id differs from its
  // display name (#1958).
  if (box.get('subject_1729') == null) {
    await box.put(
      'subject_1729',
      Subject(
        id: 'subject_1729',
        name: 'Mathematics',
        topicIds: const [],
        color: '#4CAF50',
        createdAt: DateTime.now(),
      ),
    );
  }
}

/// The comprehensive export flow constructs real repositories that
/// open Hive boxes. Under `testWidgets`, `Hive.openBox` for a
/// not-yet-open box never completes, so every box the flow needs
/// must be opened (with the correct type) before any `pumpWidget`.
Future<void> _seedComprehensiveExportBoxes() async {
  if (!Hive.isAdapterRegistered(2)) {
    Hive.registerAdapter(QuestionAdapter());
  }
  if (!Hive.isAdapterRegistered(8)) {
    Hive.registerAdapter(BadgeModelAdapter());
  }
  if (!Hive.isAdapterRegistered(14)) {
    Hive.registerAdapter(QuestionEvaluationAdapter());
  }
  if (!Hive.isAdapterRegistered(16)) {
    Hive.registerAdapter(MasteryStateAdapter());
  }
  if (!Hive.isAdapterRegistered(17)) {
    Hive.registerAdapter(TopicDependencyAdapter());
  }
  if (!Hive.isAdapterRegistered(18)) {
    Hive.registerAdapter(QuestionMasteryStateAdapter());
  }
  if (!Hive.isAdapterRegistered(24)) {
    Hive.registerAdapter(StudentAttemptAdapter());
  }

  if (!Hive.isBoxOpen(HiveBoxNames.attempts)) {
    await Hive.openBox<StudentAttempt>(HiveBoxNames.attempts);
  }
  if (!Hive.isBoxOpen(HiveBoxNames.questions)) {
    await Hive.openBox<Question>(HiveBoxNames.questions);
  }
  if (!Hive.isBoxOpen(HiveBoxNames.masteryStates)) {
    await Hive.openBox<MasteryState>(HiveBoxNames.masteryStates);
  }
  if (!Hive.isBoxOpen(HiveBoxNames.questionMasteryStates)) {
    await Hive.openBox<QuestionMasteryState>(HiveBoxNames.questionMasteryStates);
  }
  if (!Hive.isBoxOpen(HiveBoxNames.topicDependencies)) {
    await Hive.openBox<TopicDependency>(HiveBoxNames.topicDependencies);
  }
  if (!Hive.isBoxOpen(HiveBoxNames.questionEvaluations)) {
    await Hive.openBox<QuestionEvaluation>(HiveBoxNames.questionEvaluations);
  }
  if (!Hive.isBoxOpen(HiveBoxNames.badges)) {
    await Hive.openBox<BadgeModel>(HiveBoxNames.badges);
  }
  if (!Hive.isBoxOpen(HiveBoxNames.studentId)) {
    await Hive.openBox(HiveBoxNames.studentId);
  }
}

void main() {
  setUpAll(() async {
    await _seedSubjects();
    await _seedComprehensiveExportBoxes();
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
    });
  });

  group('SessionHistoryScreen - Load errors', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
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
      expect(find.widgetWithText(TextButton, 'Dismiss All Missed'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Dismiss All Missed'));
      await tester.pumpAndSettle();

      // Confirm the dismissal dialog (ElevatedButton "Cancel").
      await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel'));
      await tester.pumpAndSettle();

      // Repository.save returned Result.failure: the session must still be
      // flagged stale (no silent dismissal) and the error must be surfaced.
      expect(find.byKey(const Key('s1')), findsOneWidget);
      expect(find.text('Not completed'), findsOneWidget);
      expect(find.text('Something went wrong'), findsOneWidget);
    });

    testWidgets('successful save clears the stale banner', (tester) async {
      final repo = _FakeSessionRepository(seed: [staleSession()]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Not completed'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Dismiss All Missed'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel'));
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
      expect(find.widgetWithText(TextButton, 'Dismiss All Missed'), findsNothing);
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
      expect(find.widgetWithText(TextButton, 'Dismiss All Missed'), findsNothing);
    });
  });

  group('SessionHistoryScreen - Subject filter edge cases', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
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
  });

  group('SessionHistoryScreen - Date filter edge cases', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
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

    // #833 regression: the comprehensive export must wire the session
    // repository (and mastery service) into the tracker like the
    // Dashboard does, or session time and counts silently disappear.
    testWidgets('comprehensive export includes session time and counts (#833)', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 's1', studentId: 'u1', subjectId: 'math',
          startTime: now, actualDurationMs: 1800000, // 30 minutes
          type: SessionType.tutoring,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      _fakeSharePlatform.sharedFileContents.clear();
      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full Progress JSON'));
      await tester.pumpAndSettle();

      final exported =
          jsonDecode(_fakeSharePlatform.sharedFileContents.last) as Map<String, dynamic>;
      final stats = exported['overallStats'] as Map<String, dynamic>;

      // Same values dashboardStudyProgressTrackerProvider reports for the
      // same data: 30 minutes of session time, one tutoring session.
      expect(stats['sessionCount'], 1);
      expect(stats['tutorSessionCount'], 1);
      expect(stats['focusSessionCount'], 0);
      expect((stats['totalStudyTimeHours'] as num).toDouble(), 0.5);
    });
  });

  group('SessionHistoryScreen - Navigation', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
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

        await tester.tap(find.widgetWithText(TextButton, 'Dismiss All Missed'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel'));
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
    });

    testWidgets('error state text follows locale switch', (tester) async {
      final repo = _FakeSessionRepository(throwOnLoad: true);
      final harnessKey = GlobalKey<LocaleSwitchHarnessState>();
      await tester.pumpWidget(LocaleSwitchHarness(
        key: harnessKey,
        child: SessionHistoryScreen(sessionRepository: repo, fixedStudentId: 'u1'),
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

    testWidgets('throwing question repository init aborts the export with an error snackbar',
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
