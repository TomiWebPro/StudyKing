import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/models/student_profile_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/student_profile_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/mentor/services/mentor_context_builder.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakeSessionRepo extends SessionRepository {
  @override
  Future<Result<List<Session>>> getAll() async => Result.success(<Session>[]);
  @override
  Future<Result<List<Session>>> getByDate(DateTime date) async =>
      Result.success(<Session>[]);
  @override
  Future<Result<int>> getTodayDurationMs() async => Result.success(0);
  @override
  Future<Result<Map<String, int>>> getTodayDurationBySubject() async =>
      Result.success(<String, int>{});
}

class _FakeMastery extends MasteryGraphService {
  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId,
          {String? subjectId}) async =>
      Result.success(<MasteryState>[]);
  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(
          String studentId,
          {double threshold = 0.5}) async =>
      Result.success(<QuestionMasteryState>[]);
}

class _FakePlanner extends PlannerService {
  _FakePlanner() : super(fixedStudentId: 'test-student');

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async =>
      Result.success(null);
  @override
  Future<Result<List<RoadmapModel>>> loadRoadmaps() async =>
      Result.success(<RoadmapModel>[]);
  @override
  Future<Result<List<PendingActionModel>>> loadPendingActions() async =>
      Result.success(<PendingActionModel>[]);
  @override
  Future<Result<List<Session>>> getScheduledLessons() async =>
      Result.success(<Session>[]);
  @override
  Future<Result<List<Session>>> getMissedLessons() async =>
      Result.success(<Session>[]);
}

class _FakeTracker extends StudyProgressTracker {
  _FakeTracker()
      : super(
          attemptRepo: AttemptRepository(),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(
      String studentId) async {
    return Result.success(<String, dynamic>{
      'totalAttempts': 4,
      'correctAttempts': 3,
      'accuracy': 75,
      'totalStudyTimeHours': 1.0,
      'weeklyActivity': 2,
      'topicsStudied': 1,
    });
  }
}

class _FakeSourceRepo extends SourceRepository {
  @override
  Future<Result<List<Source>>> getByStudent(String studentId) async =>
      Result.success(<Source>[]);
}

class _FakeQuestionRepo extends QuestionRepository {
  @override
  Future<Result<Question?>> get(String key) async =>
      Result.success(null);
}

class _FakeStudentProfileRepo extends StudentProfileRepository {
  StudentProfileModel? stored;
  bool fail = false;
  bool throwOnGet = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<StudentProfileModel?>> getProfile(String studentId) async {
    if (throwOnGet) throw StateError('simulated profile read explosion');
    if (fail) return Result.failure('simulated profile read failure');
    return Result.success(stored);
  }
}

MentorContextBuilder build({
  StudentProfileRepository? profileRepo,
}) {
  return MentorContextBuilder(
    progressTracker: _FakeTracker(),
    masteryService: _FakeMastery(),
    plannerService: _FakePlanner(),
    sessionRepository: _FakeSessionRepo(),
    sourceRepository: _FakeSourceRepo(),
    questionRepository: _FakeQuestionRepo(),
    localeName: 'en',
    studentProfileRepository: profileRepo,
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
  });

  group('MentorContextBuilder student profile', () {
    test('injects structured profile block when present (behavioral)', () async {
      final repo = _FakeStudentProfileRepo()
        ..stored = StudentProfileModel(
          studentId: 'test-student',
          goals: ['learn Organic Chemistry in 180 days'],
          preferredMethods: ['visual'],
          workloadLimitMinutesPerDay: 120,
          commitments: ['football Tue 18:00'],
          fatigueLevel: 'high',
        );
      final builder = build(profileRepo: repo);
      final result = await builder.buildContextPrompt();
      expect(result.isSuccess, isTrue);
      expect(result.data, contains('Student profile'));
      expect(result.data, contains('learn Organic Chemistry in 180 days'));
      expect(result.data, contains('visual'));
      expect(result.data, contains('120 min/day'));
      expect(result.data, contains('football Tue 18:00'));
    });

    test('omits profile block when repository is null', () async {
      final builder = build();
      final result = await builder.buildContextPrompt();
      expect(result.isSuccess, isTrue);
      expect(result.data, isNot(contains('Student profile (evolving')));
    });

    test('omits profile block when profile is empty', () async {
      final repo = _FakeStudentProfileRepo()
        ..stored = StudentProfileModel.empty('test-student');
      final builder = build(profileRepo: repo);
      final result = await builder.buildContextPrompt();
      expect(result.isSuccess, isTrue);
      expect(result.data, isNot(contains('Student profile (evolving')));
    });

    test('degrades gracefully when profile read fails', () async {
      final repo = _FakeStudentProfileRepo()..fail = true;
      final builder = build(profileRepo: repo);
      final result = await builder.buildContextPrompt();
      expect(result.isSuccess, isTrue);
      expect(result.data, isNot(contains('Student profile (evolving')));
    });

    test('degrades gracefully when profile read throws (behavioral)', () async {
      final repo = _FakeStudentProfileRepo()..throwOnGet = true;
      final builder = build(profileRepo: repo);
      final result = await builder.buildContextPrompt();
      expect(result.isSuccess, isTrue);
      expect(result.data, isNot(contains('Student profile (evolving')));
    });
  });
}
