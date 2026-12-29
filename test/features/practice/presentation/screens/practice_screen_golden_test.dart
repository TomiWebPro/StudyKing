// Golden (visual) tests for `PracticeScreen` using the `flutter_to_image`
// package — the last top-level screen needing golden coverage
// (per `docs/vision_next_term.md` §1.1: at least one golden test per
// top-level screen: dashboard, planner, teaching, mentor, practice, lessons).
//
// `PracticeScreen` is the spaced-repetition question hub: it composes a
// summary row (Questions Today / Due for Review / Subjects), an activity
// section (accuracy, weekly activity, mastery chips, recent sessions), a
// practice-mode grid, an extra-modes grid, and a scrollable subject-card list.
// Its existing widget tests (`practice_screen_test.dart`) only assert structural
// widget presence and text matches — never pixels. Agents have no pixels to
// see or optimise for overflow in the mastery-chip Wrap, stale-l10n after a
// locale switch, or dark-mode contrast in the extra-mode cards.
//
// These goldens catch exactly those regressions across locale × width × theme.
//
// See: docs/development/visual-testing.md
// See: AGENTS.md — hand-written fakes, ProviderScope overrides, no Hive I/O.

import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/metric_card.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_mode_card.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_mode_grid.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/study_progress_provider.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdServiceProvider;
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/features/practice/presentation/screens/practice_screen.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show
        attemptRepositoryProvider,
        masteryGraphServiceProvider,
        spacedRepetitionServiceProvider;
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show questionRepositoryProvider, sourceRepositoryProvider;
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import '../shared_test_helpers.dart' as practice show FakeTopicRepository;
import 'package:studyking/features/sessions/providers/session_providers.dart'
    show sessionRepositoryProvider;
import 'package:studyking/features/planner/providers/plan_repository_provider.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart'
    show subjectRepositoryProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/fakes.dart';
import '../../../../helpers/visual_goldens.dart';

/// ---------------------------------------------------------------------------
/// Helpers
/// ---------------------------------------------------------------------------

/// ---------------------------------------------------------------------------
/// Fixed data — all timestamps are anchored to a constant date so every golden
/// is deterministic (no Hive I/O, no `DateTime.now()` leakage into pixels).
/// ---------------------------------------------------------------------------

const String _kStudentId = 'test-student-1';
final DateTime _kFixedDate = DateTime(2025, 1, 1);

List<Subject> _subjects(Locale locale) => [
  Subject(
    id: '1',
    name: locale.languageCode == 'es' ? 'Matemáticas' : 'Mathematics',
    color: '#4CAF50',
    topicIds: ['topic-algebra', 'topic-geometry'],
    createdAt: _kFixedDate,
  ),
  Subject(
    id: '2',
    name: locale.languageCode == 'es' ? 'Física' : 'Physics',
    color: '#2196F3',
    topicIds: ['topic-physics'],
    createdAt: _kFixedDate,
  ),
];

final List<Question> _kQuestions = [
  Question(
    id: 'q1',
    text: 'Solve for x: 2x + 5 = 15',
    type: QuestionType.typedAnswer,
    subjectId: '1',
    topicId: 'topic-algebra',
    topic: 'Algebra',
    sourceIds: const ['notes'],
    markscheme: null,
    createdAt: _kFixedDate,
    updatedAt: _kFixedDate,
  ),
  Question(
    id: 'q2',
    text: 'What is the acceleration due to gravity?',
    type: QuestionType.typedAnswer,
    subjectId: '2',
    topicId: 'topic-physics',
    topic: 'Physics',
    markscheme: null,
    createdAt: _kFixedDate,
    updatedAt: _kFixedDate,
  ),
];

/// Due-counts keyed by subject ID — shown in the summary-row "Due for Review"
/// total and in the Spaced Repetition mode card.
const Map<String, int> _kDueCounts = {'1': 5, '2': 3};

/// Stats returned by the fake [StudyProgressTracker.getOverallStats].
final Map<String, dynamic> _kStats = {
  'totalAttempts': 100,
  'correctAttempts': 80,
  'accuracy': 80,
  'avgTimePerQuestion': 12,
  'totalStudyTimeHours': '12.5',
  'weeklyActivity': 25,
  'dailyActivity': 15,
  'topicsStudied': 5,
};

/// Mastery states with fixed dates — shown as mastery chips in the activity
/// section.  `lastAttempt` is anchored far in the past so the practice-streak
/// (which walks back from `DateTime.now()`) is deterministically 0.
final List<MasteryState> _kMastery = [
  MasteryState(
    studentId: _kStudentId,
    topicId: 'topic-algebra',
    accuracy: 0.3,
    totalAttempts: 5,
    correctAttempts: 1,
    masteryLevel: MasteryLevel.novice,
    lastAttempt: _kFixedDate,
    lastUpdated: _kFixedDate,
  ),
  MasteryState(
    studentId: _kStudentId,
    topicId: 'topic-geometry',
    accuracy: 0.6,
    totalAttempts: 10,
    correctAttempts: 6,
    masteryLevel: MasteryLevel.proficient,
    lastAttempt: _kFixedDate,
    lastUpdated: _kFixedDate,
  ),
  MasteryState(
    studentId: _kStudentId,
    topicId: 'topic-physics',
    accuracy: 0.9,
    totalAttempts: 15,
    correctAttempts: 13,
    masteryLevel: MasteryLevel.expert,
    lastAttempt: _kFixedDate,
    lastUpdated: _kFixedDate,
  ),
];

/// Completed sessions with fixed dates — shown in the "Recent Sessions" section.
/// Dates are anchored to January 2025 so `formatDate` always falls through to
/// `DateFormat.yMd` (never "Today"/"Yesterday") regardless of when the test
/// runs.
final List<Session> _kSessions = [
  Session(
    id: 's1',
    studentId: _kStudentId,
    subjectId: '1',
    startTime: _kFixedDate,
    endTime: DateTime(2025, 1, 1, 10, 30),
    completed: true,
    questionsAnswered: 10,
    correctAnswers: 8,
    createdAt: _kFixedDate,
  ),
  Session(
    id: 's2',
    studentId: _kStudentId,
    subjectId: '2',
    startTime: DateTime(2025, 1, 3, 14, 0),
    endTime: DateTime(2025, 1, 3, 14, 45),
    completed: true,
    questionsAnswered: 5,
    correctAnswers: 4,
    createdAt: DateTime(2025, 1, 3, 14, 0),
  ),
];

/// Attempts anchored to fixed past dates — `_questionsToday` counts attempts
/// whose timestamp is after the start of *today*, so with all attempts in the
/// past the count is deterministically 0.
final List<StudentAttempt> _kAttempts = [
  StudentAttempt(
    id: 'a1',
    studentId: _kStudentId,
    questionId: 'q1',
    subjectId: '1',
    isCorrect: true,
    timestamp: _kFixedDate,
  ),
  StudentAttempt(
    id: 'a2',
    studentId: _kStudentId,
    questionId: 'q2',
    subjectId: '2',
    isCorrect: false,
    timestamp: DateTime(2025, 1, 3),
  ),
];

/// ---------------------------------------------------------------------------
/// Hand-written fakes (no mockito/mocktail) — mirror the fakes proven to render
/// `PracticeScreen` in `practice_screen_test.dart`, but with populated data so
/// the golden exercises every sub-section (summary, activity, mode grid,
/// extra modes, subject cards).
/// ---------------------------------------------------------------------------

class _FakeSubjectRepository extends SubjectRepository {
  final List<Subject> _subjects;
  _FakeSubjectRepository(this._subjects);

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success(_subjects);
}

class _PracticeSources extends SourceRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Source>>> getAll() async => Result.success([
    Source(
      id: 'notes',
      title: 'Algebra revision notes',
      type: SourceType.pdf,
      subjectId: '1',
      processingStatus: 'completed',
      createdAt: _kFixedDate,
    ),
    Source(
      id: 'handout',
      title: 'Geometry handout',
      type: SourceType.pdf,
      subjectId: '1',
      processingStatus: 'completed',
      createdAt: _kFixedDate,
    ),
  ]);
}

class _FakeQuestionRepository extends QuestionRepository {
  final List<Question> _questions;
  _FakeQuestionRepository(this._questions);

  @override
  Future<Result<List<Question>>> getAll() async => Result.success(_questions);

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async =>
      Result.success(_questions);
}

class _FakeSpacedRepetitionService extends SpacedRepetitionService {
  final Map<String, int> _dueCounts;

  _FakeSpacedRepetitionService([this._dueCounts = const {}])
    : super(
        questionRepo: _FakeQuestionRepository([]),
        attemptRepo: _FakeAttemptRepository(),
      );

  @override
  Future<Result<int>> getSubjectDueCount(String subjectId) async {
    return Result.success(_dueCounts[subjectId] ?? 0);
  }

  @override
  Future<Result<List<Question>>> getPracticeQuestions(String subjectId) async {
    return Result.success(
      _kQuestions.where((q) => q.subjectId == subjectId).toList(),
    );
  }
}

class _FakeMasteryGraphService extends MasteryGraphService {
  final List<MasteryState> allMastery;

  _FakeMasteryGraphService([this.allMastery = const []]);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(
    String studentId,
  ) async {
    return Result.success(allMastery);
  }

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(
    String studentId, {
    String? subjectId,
  }) async {
    return Result.success(
      allMastery
          .where(
            (m) => [
              MasteryLevel.novice,
              MasteryLevel.browsing,
              MasteryLevel.developing,
            ].contains(m.masteryLevel),
          )
          .toList(),
    );
  }

  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(
    String studentId, {
    double threshold = 0.5,
  }) async {
    return Result.success([]);
  }
}

class _FakeStudyProgressTracker extends StudyProgressTracker {
  final Map<String, dynamic>? overallStats;

  _FakeStudyProgressTracker({this.overallStats})
    : super(
        attemptRepo: _FakeAttemptRepository(),
        l10n: lookupAppLocalizations(const Locale('en')),
      );

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId, {DateTime? weekStart}) async {
    return Result.success(
      overallStats ??
          {
            'totalAttempts': 0,
            'correctAttempts': 0,
            'accuracy': 0,
            'avgTimePerQuestion': 0,
            'totalStudyTimeHours': '0.0',
            'weeklyActivity': 0,
            'dailyActivity': 0,
            'topicsStudied': 0,
          },
    );
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getWeeklyTrend(
    int weeks, {
    String? studentId,
    DateTime? now,
  }) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getBadges(String studentId) async {
    return Result.success([]);
  }

  @override
  Future<Result<String>> exportProgressCSV(String studentId) async {
    return Result.success('progress,csv,data');
  }

  @override
  Future<Result<String>> exportSessionHistoryCSV(String studentId) async {
    return Result.success('session,csv,data');
  }
}

class _FakeSessionRepository extends SessionRepository {
  final List<Session> _sessions;

  _FakeSessionRepository([this._sessions = const []]);

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async =>
      Result.success(_sessions);
}

class _FakeStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.success(_kStudentId);

  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _FakeAttemptRepository extends AttemptRepository {
  final List<StudentAttempt> attempts;

  _FakeAttemptRepository([this.attempts = const []]);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    return Result.success(attempts);
  }
}

/// ---------------------------------------------------------------------------
/// Screen builder
/// ---------------------------------------------------------------------------

/// Builds `PracticeScreen` wrapped in `MaterialApp` + `ProviderScope` with
/// hand-written fakes (no Hive I/O) so the widget renders its populated state
/// deterministically. Each matrix cell gets a fresh tree with the correct
/// locale/theme.
///
/// `MaterialApp` provides the locale, theme, text-scale, and an `Overlay`
/// ancestor (needed by `Tooltip` / `showBottomSheet` in sub-widgets). Since
/// `MaterialApp` creates its own Theme/MediaQuery/Locale, we loop manually —
/// each matrix cell builds a fresh `MaterialApp` with the correct theme and
/// locale, avoiding `OverlayEntry` reuse errors across renders.
///
/// fixedStudentId per AGENTS.md — `_FakeStudentIdService` returns a constant ID
/// without requiring Hive box initialization.
Widget buildPracticeGolden({
  required Locale locale,
  required ThemeMode theme,
  double textScale = 1.0,
  Widget Function(Widget)? wrapTab,
  bool importedOnly = false,
}) {
  // The modal navigator must inherit the same providers as the tab.
  return ProviderScope(
    overrides: [
      subjectRepositoryProvider.overrideWithValue(
        _FakeSubjectRepository(_subjects(locale)),
      ),
      topicRepositoryProvider.overrideWithValue(practice.FakeTopicRepository()),
      sourceRepositoryProvider.overrideWithValue(_PracticeSources()),
      questionRepositoryProvider.overrideWithValue(
        _FakeQuestionRepository(importedOnly
            ? _kQuestions
                .map((q) => q.copyWith(topicId: '', model: 'study-model'))
                .toList()
            : _kQuestions),
      ),
      spacedRepetitionServiceProvider.overrideWithValue(
        _FakeSpacedRepetitionService(_kDueCounts),
      ),
      attemptRepositoryProvider.overrideWithValue(
        _FakeAttemptRepository(_kAttempts),
      ),
      masteryGraphServiceProvider.overrideWithValue(
        _FakeMasteryGraphService(_kMastery),
      ),
      sessionRepositoryProvider.overrideWithValue(
        _FakeSessionRepository(_kSessions),
      ),
      planRepositoryProvider.overrideWithValue(FakePlanRepository()),
      studyProgressTrackerProvider.overrideWithValue(
        _FakeStudyProgressTracker(overallStats: _kStats),
      ),
      studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
    ],
    child: screenGoldenApp(
      wrapTab?.call(const PracticeScreen()) ?? const PracticeScreen(),
      locale: locale,
      theme: theme,
      textScale: textScale,
    ),
  );
}

/// ---------------------------------------------------------------------------
/// Tests
/// ---------------------------------------------------------------------------

void main() {
  testWidgets('mode subtitles align across localized titles', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final locale in visualLocales) {
      for (final size in [phone, desktop]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          buildPracticeGolden(locale: locale, theme: ThemeMode.light),
        );
        await tester.pumpAndSettle();
        final rows = <double, double>{};
        for (final card in tester.widgetList<PracticeModeCard>(
          find.byType(PracticeModeCard),
        )) {
          final finder = find.byWidget(card);
          final top = tester.getTopLeft(finder).dy;
          final subtitle = find.descendant(
            of: finder,
            matching: find.text(card.subtitle),
          );
          final y = tester.getTopLeft(subtitle).dy;
          expect(y, closeTo(rows.putIfAbsent(top, () => y), 1));
        }
        expect(rows, isNotEmpty);
      }
    }
  });

  testWidgets('mode columns change gradually across tablet widths', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (width, count) in [
      (375.0, 2),
      (600.0, 3),
      (731.0, 4),
      (732.0, 4),
      (768.0, 4),
      (1200.0, 5),
    ]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(
        buildPracticeGolden(
          locale: const Locale('en'),
          theme: ThemeMode.light,
        ),
      );
      await tester.pumpAndSettle();
      final cards = find.byType(PracticeModeCard);
      final first = tester.getRect(cards.first);
      expect(first.width, greaterThanOrEqualTo(160));
      expect(
        cards.evaluate().where(
          (e) => tester.getRect(find.byWidget(e.widget)).top == first.top,
        ),
        hasLength(count),
      );
    }
  });

  testWidgets('practice mode grid has equal section spacing', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final size in [phone, desktop]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        buildPracticeGolden(
          locale: const Locale('en'),
          theme: ThemeMode.light,
        ),
      );
      await tester.pumpAndSettle();
      final grid = find.byType(PracticeModeGrid);
      final parent = tester.widget<Column>(
        find.ancestor(of: grid, matching: find.byType(Column)).first,
      );
      final index = parent.children.indexWhere(
        (child) => child is PracticeModeGrid,
      );
      final gap = size == phone ? 16 : 40;
      for (final offset in [-1, 1]) {
        expect((parent.children[index + offset] as SizedBox).height, gap);
      }
    }
  });

  testWidgets('extra modes follow available width', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final l10n = lookupAppLocalizations(const Locale('es'));
    for (final (width, columns) in [
      (375.0, 1),
      (768.0, 2),
      (1200.0, 5),
      (1920.0, 5),
    ]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(
        buildPracticeGolden(
          locale: const Locale('es'),
          theme: ThemeMode.dark,
          textScale: 2,
        ),
      );
      await tester.pumpAndSettle();
      final modes = find.byType(PracticeModeCard);
      final first = tester.getRect(modes.first);
      final expected = width == 768 ? 3 : columns;
      expect(
        modes.evaluate().where(
          (e) => tester.getRect(find.byWidget(e.widget)).top == first.top,
        ),
        hasLength(expected),
      );
      final cards =
          [
                l10n.examMode,
                l10n.sourcePractice,
                l10n.atRiskQuestions,
                l10n.reviewPendingMistakes,
                l10n.questionBankLink,
                l10n.examHistory,
              ]
              .map(
                (title) =>
                    tester.getRect(find.widgetWithText(Card, title).first),
              )
              .toList();
      expect(
        cards.where((card) => card.top == cards.first.top),
        hasLength(columns),
      );
      if (columns == 5) expect(cards.first.width, closeTo(195, 1));
    }
  });

  testWidgets('practice action clears the scrolling viewport', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final size in [phone, const Size(768, 1024), desktop]) {
      tester.view.physicalSize = size;
      for (final scale in [1.0, 2.0]) {
        await tester.pumpWidget(
          buildPracticeGolden(
            locale: const Locale('es'),
            theme: ThemeMode.dark,
            textScale: scale,
          ),
        );
        await tester.pumpAndSettle();
        final scroll = find
            .descendant(
              of: find.byType(RefreshIndicator),
              matching: find.byType(SingleChildScrollView),
            )
            .first;
        await tester.drag(scroll, const Offset(0, -6000));
        await tester.pumpAndSettle();
        expect(
          tester.getBottomLeft(scroll).dy,
          lessThanOrEqualTo(
            tester.getTopLeft(find.byType(FloatingActionButton)).dy,
          ),
        );
      }
    }
  });

  testWidgets('weekly questions and streak icons have localized units', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final locale in visualLocales) {
      final l10n = lookupAppLocalizations(locale);
      for (final size in [phone, desktop]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          buildPracticeGolden(locale: locale, theme: ThemeMode.light),
        );
        await tester.pumpAndSettle();
        final tiles = tester.widgetList<MetricCard>(find.byType(MetricCard));
        final weekly = tiles.singleWhere((tile) => tile.label == l10n.thisWeek);
        expect(weekly.value, l10n.questionsCountLabel(25));
        expect(weekly.icon, Icons.calendar_today);
        expect(
          tiles.singleWhere((tile) => tile.label == l10n.currentStreak).icon,
          Icons.local_fire_department,
        );
      }
    }
  });

  setUpAll(loadScreenshotFonts);
  visualMatrix(
    'practice_modes',
    (locale, mode, scale) => visualApp(
      SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: PracticeModeGrid(
          isLoadingDueCounts: false,
          dueCounts: _kDueCounts,
          hasSubjects: true,
          totalQuestionCount: 20,
          customQuestionCount: 3,
          isNewUser: false,
          onQuickPractice: () {},
          onSpacedRepetition: () {},
          onTopicFocus: () {},
          onWeakAreas: () {},
          onMyQuestions: () {},
        ),
      ),
      locale,
      mode,
      scale,
    ),
    sizes: const [phone, desktop],
  );
  visualMatrix(
    'practice_screen',
    (locale, mode, scale) =>
        buildPracticeGolden(locale: locale, theme: mode, textScale: scale),
  );
}
