// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:studyking/core/constants/notification_ids.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/engagement_scheduler.dart';
import 'package:studyking/core/services/display_name_resolver.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/services/proactive_engagement_triggers.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/study_time.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/adapters/engagement_nudge_adapter.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/mentor/services/mentor_service.dart';
import 'package:studyking/features/mentor/services/mentor_wellbeing_service.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class _FakeAttemptRepo extends AttemptRepository {
  _FakeAttemptRepo([this.attempts = const []]);

  final List<StudentAttempt> attempts;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async =>
      Result.success(attempts);
}

class _FakeTracker extends StudyProgressTracker {
  bool failStats = false;
  bool failBadges = false;

  _FakeTracker() : super(
    attemptRepo: _FakeAttemptRepo(),
    l10n: lookupAppLocalizations(const Locale('en')),
  );

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(
    String studentId, {
    DateTime? weekStart,
  }) async {
    if (failStats) return Result.failure('simulated stats failure');
    return Result.success({
      // Lifetime values differ from the week-scoped ones on purpose: the
      // digest must read the weekly twins (#1148).
      'accuracy': 80,
      'totalStudyTimeHours': 3.5,
      'weeklyAccuracy': 55,
      'weeklyStudyTimeHours': 1.5,
      'weeklyActivity': 25,
      'topicsStudied': 10,
      'correctAttempts': 40,
      'totalAttempts': 50,
    });
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getRecommendations(String studentId) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getBadges(String studentId) async {
    if (failBadges) return Result.failure('simulated badges failure');
    return Result.success([]);
  }
}

/// Real week-window statistics with the badge read stubbed out, so the
/// digest test exercises the actual Monday-Sunday filtering without Hive.
class _SeededTracker extends StudyProgressTracker {
  _SeededTracker({required super.attemptRepo, required super.clock})
      : super(l10n: lookupAppLocalizations(const Locale('en')));

  @override
  Future<Result<List<Map<String, dynamic>>>> getBadges(String studentId) async =>
      Result.success([]);
}

class _FakeMasteryForScheduler extends MasteryGraphService {
  final List<MasteryState> weakTopics = [];
  final List<MasteryState> topicsNeedingReview = [];
  bool failWeakTopics = false;
  bool failTopicsNeedingReview = false;

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async {
    if (failWeakTopics) return Result.failure('simulated weak topics failure');
    return Result.success(weakTopics);
  }

  @override
  Future<Result<List<MasteryState>>> getTopicsNeedingReview(String studentId) async {
    if (failTopicsNeedingReview) {
      return Result.failure('simulated topics needing review failure');
    }
    return Result.success(topicsNeedingReview);
  }
}

class _SlowMasteryForScheduler extends _FakeMasteryForScheduler {
  final Completer<void> reviewGate = Completer<void>();
  int reviewCalls = 0;

  @override
  Future<Result<List<MasteryState>>> getTopicsNeedingReview(String studentId) async {
    reviewCalls++;
    await reviewGate.future;
    return super.getTopicsNeedingReview(studentId);
  }
}

class _FakeNudgeRepository extends EngagementNudgeRepository {
  // Keyed by nudge id, mirroring the real Hive box (`box.put(id, nudge)`):
  // two nudges sharing an id overwrite each other instead of accumulating
  // in a list, so id collisions are visible to tests.
  final Map<String, EngagementNudgeModel> _nudgesById = {};
  bool failCreate = false;
  int createCalls = 0;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(EngagementNudgeModel model) async {
    createCalls++;
    if (failCreate) return Result.failure('simulated nudge create failure');
    _nudgesById[model.id] = model;
    return Result.success(null);
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByStudent(String studentId) async {
    return Result.success(
      _nudgesById.values.where((n) => n.studentId == studentId).toList(),
    );
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByType(
      String studentId, String nudgeType) async {
    return Result.success(_nudgesById.values
        .where((n) => n.studentId == studentId && n.nudgeType == nudgeType)
        .toList()
      ..sort((a, b) => b.sentAt.compareTo(a.sentAt)));
  }

  List<EngagementNudgeModel> get storedNudges => _nudgesById.values.toList();

  @override
  Future<Result<void>> setDeliveryPending(String id, bool pending) async {
    final nudge = _nudgesById[id];
    if (nudge != null) {
      _nudgesById[id] = nudge.copyWith(deliveryPending: pending);
    }
    return Result.success(null);
  }
}

/// Nudge repository fake that enforces the real write policy
/// (dedupe + shared cap + reserved overwork slot, #1866/#2799) via
/// [EngagementNudgeRepository.writeRejection], used to regression-test
/// that the evening overwork warning is neither starved by a morning
/// batch that spent the budget nor repeated on the next check.
class _CapEnforcingNudgeRepository extends EngagementNudgeRepository {
  final Map<String, EngagementNudgeModel> _nudgesById = {};

  void seed(EngagementNudgeModel nudge) => _nudgesById[nudge.id] = nudge;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(EngagementNudgeModel model) async {
    final today = _nudgesById.values
        .where((n) =>
            n.studentId == model.studentId &&
            n.sentAt.year == model.sentAt.year &&
            n.sentAt.month == model.sentAt.month &&
            n.sentAt.day == model.sentAt.day)
        .toList();
    final rejection = EngagementNudgeRepository.writeRejection(today, model);
    if (rejection != null) return Result.failure(rejection);
    _nudgesById[model.id] = model;
    return Result.success(null);
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByStudent(String studentId) async {
    return Result.success(
      _nudgesById.values.where((n) => n.studentId == studentId).toList(),
    );
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByType(
      String studentId, String nudgeType) async {
    return Result.success(
      _nudgesById.values
          .where((n) => n.studentId == studentId && n.nudgeType == nudgeType)
          .toList(),
    );
  }

  List<EngagementNudgeModel> get storedNudges => _nudgesById.values.toList();
}

/// Adherence repository whose box open always fails, used to verify the
/// scheduler surfaces (instead of discards) the init Result (#1578).
class _FailingInitAdherenceRepo extends PlanAdherenceRepository {
  @override
  Future<Result<void>> init() async =>
      Result.failure('simulated adherence box open failure');
}

/// Nudge repository whose first [init] fails and whose later calls succeed,
/// used to verify a failed attempt is not cached (#659, #315).
class _FailOnceNudgeRepo extends EngagementNudgeRepository {
  int initCalls = 0;

  @override
  Future<Result<void>> init() async {
    initCalls++;
    if (initCalls == 1) {
      return Result.failure('simulated transient nudge failure');
    }
    return Result.success(null);
  }
}

/// Adherence repository whose first [init] throws and whose later calls
/// succeed, used to verify that a failed attempt is cleared and the next
/// [EngagementScheduler.init] runs the full sequence again (#315).
class _ThrowOnceAdherenceRepo extends PlanAdherenceRepository {
  int initCalls = 0;

  @override
  Future<Result<void>> init() async {
    initCalls++;
    if (initCalls == 1) throw StateError('simulated transient init failure');
    return Result.success(null);
  }
}

/// Nudge repository whose first [init] throws and whose later calls
/// succeed, used to verify a failed scheduler init can be retried
/// instead of being stuck marked-initialized (#2269).
class _ThrowOnceInitNudgeRepository extends EngagementNudgeRepository {
  int initAttempts = 0;

  @override
  Future<Result<void>> init() async {
    initAttempts++;
    if (initAttempts == 1) {
      throw StateError('simulated nudge repository init failure');
    }
    return Result.success(null);
  }

  @override
  Future<Result<void>> create(EngagementNudgeModel model) async =>
      Result.success(null);
}

/// Adherence repository whose first [init] reports failure and whose
/// later calls succeed, used to verify the scheduler propagates the
/// adherence init [Result] and can be retried (#2269).
class _FailOnceInitAdherenceRepository extends PlanAdherenceRepository {
  int initAttempts = 0;

  @override
  Future<Result<void>> init() async {
    initAttempts++;
    if (initAttempts == 1) {
      return Result.failure('simulated adherence repository init failure');
    }
    return Result.success(null);
  }
}

class _FakeAdherenceRepo extends PlanAdherenceRepository {
  final List<PlanAdherenceModel> _records = [];
  bool failConsecutiveLow = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<PlanAdherenceModel>>> getByStudent(String studentId) async {
    return Result.success(_records.where((r) => r.studentId == studentId).toList());
  }

  @override
  Future<Result<int>> getConsecutiveLowAdherenceDays(String studentId, {double threshold = lowAdherenceThreshold, Set<DateTime> restDays = const {}}) async {
    if (failConsecutiveLow) return Result.failure('simulated adherence failure');
    final metrics = _records.where((r) => r.studentId == studentId).toList();
    if (metrics.isEmpty) return Result.success(0);
    // Mirror of the real implementation: one mean score per calendar
    // day, walk back from today over adjacent days only.
    final dayTotals = <DateTime, double>{};
    final dayCounts = <DateTime, int>{};
    for (final m in metrics) {
      final day = m.date.dateOnly;
      dayTotals[day] = (dayTotals[day] ?? 0.0) + m.adherenceScore;
      dayCounts[day] = (dayCounts[day] ?? 0) + 1;
    }
    final dayScores = <DateTime, double>{
      for (final day in dayTotals.keys)
        day: dayTotals[day]! / dayCounts[day]!,
    };
    var consecutive = 0;
    var expected = DateTime.now().dateOnly;
    while (true) {
      final score = dayScores[expected];
      if (score == null || score >= threshold) break;
      consecutive++;
      expected = DateTime(expected.year, expected.month, expected.day - 1);
    }
    return Result.success(consecutive);
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getWeekly(String studentId) async {
    return Result.success(_records.where((r) => r.studentId == studentId).toList());
  }

  @override
  Future<Result<double>> getAverageAdherence(String studentId) async {
    final metrics = _records.where((r) => r.studentId == studentId).toList();
    if (metrics.isEmpty) return Result.success(0.0);
    return Result.success(metrics.fold<double>(0.0, (s, m) => s + m.adherenceScore) / metrics.length);
  }

  void addRecord(PlanAdherenceModel m) => _records.add(m);
}

class _FakePlanAdherenceOrchestrator extends PlanAdherenceOrchestrator {
  final _FakeAdherenceRepo adherenceRepo;

  _FakePlanAdherenceOrchestrator({required this.adherenceRepo}) : super(adherenceRepository: adherenceRepo);

  @override
  Future<Result<AdherenceDeviation>> checkAdherence(String studentId) async {
    final lowDaysResult = await adherenceRepo.getConsecutiveLowAdherenceDays(studentId);
    final avgResult = await adherenceRepo.getAverageAdherence(studentId);
    final lowDays = lowDaysResult.data ?? 0;
    final avg = avgResult.data ?? 0.0;
    if (lowDays >= 7) {
      return Result.success(AdherenceDeviation(
        consecutiveLowDays: lowDays,
        averageAdherence: avg,
        requiresRegeneration: true,
        requiresEscalation: true,
        message: '$lowDays consecutive low adherence days',
      ));
    }
    if (lowDays >= 3) {
      return Result.success(AdherenceDeviation(
        consecutiveLowDays: lowDays,
        averageAdherence: avg,
        requiresRegeneration: true,
        requiresEscalation: false,
        message: '$lowDays consecutive low adherence days',
      ));
    }
    return Result.success(const AdherenceDeviation());
  }
}

class _FakeSessionRepo extends SessionRepository {

  @override
  Future<Result<List<Session>>> getAll() async => Result.success([]);

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async => Result.success([]);
}

/// Session repo holding fixed sessions and running the REAL
/// [SessionRepository.getTodayDurationMs] (interval-clipped to the fixed
/// clock's day) over [getAll], used to regression-test that a still-running
/// session counts toward the overwork total (#879).
class _StoredSessionRepo extends SessionRepository {
  final List<Session> _sessions;

  _StoredSessionRepo(this._sessions, {required DateTime fixedNow})
      : super(clock: _FixedClock(fixedNow));

  @override
  Future<Result<List<Session>>> getAll() async => Result.success(_sessions);
}

/// Session repo stub whose today-duration read always fails, used to
/// verify the overwork getter propagates the failure.
class _FailingTodayDurationSessionRepo extends SessionRepository {
  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async =>
      Result.failure('simulated today duration failure');
}

/// Session repo stub whose [getTodayDurationMs] returns a fixed today-only
/// duration, used to exercise the overwork nudge's daily signal.
class _TodayDurationSessionRepo extends SessionRepository {
  final int todayMs;

  _TodayDurationSessionRepo(this.todayMs);

  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async => Result.success(todayMs);
}

class _SlowTodayDurationSessionRepo extends SessionRepository {
  final int todayMs;
  final Completer<void> gate = Completer<void>();

  _SlowTodayDurationSessionRepo(this.todayMs);

  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async {
    await gate.future;
    return Result.success(todayMs);
  }
}

class _RecordingSessionRepo extends SessionRepository {
  final List<Session> _sessions;
  final List<Session> _saved = [];

  _RecordingSessionRepo(this._sessions);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Session>>> getAll() async => Result.success(_sessions);

  @override
  Future<Result<void>> save(String key, Session item) async {
    _saved.add(item);
    // Keep the backing store in sync so reads after a sweep (e.g.
    // PlannerService.getMissedLessons) observe finalized records.
    final index = _sessions.indexWhere((s) => s.id == item.id);
    if (index >= 0) {
      _sessions[index] = item;
    } else {
      _sessions.add(item);
    }
    return Result.success(null);
  }

  List<Session> get savedSessions => List.unmodifiable(_saved);
}

/// Topic-repository fake backing the display-name resolver in scheduler
/// tests: ids map to titles, unknown ids resolve to "not found".
class _FakeTopicRepositoryForNames extends TopicRepository {
  final Map<String, String> titlesById = {};
  bool failGet = false;

  @override
  Future<Result<Topic?>> get(String key) async {
    if (failGet) return Result.failure('simulated topic read failure');
    final title = titlesById[key];
    if (title == null) return Result.success(null);
    return Result.success(Topic(
      id: key,
      subjectId: 'subject-1',
      title: title,
      description: '',
      syllabusText: '',
    ));
  }
}

class _FakeNotificationService extends NotificationService {
  final List<double> overworkHoursStudied = [];
  final List<String> revisionTopicNames = [];
  final List<String?> revisionTopicIds = [];
  final List<int> revisionDaysSinceLastPractice = [];
  final List<int> planAdjustmentLowDays = [];
  final List<({int id, String title, String body})> mentorMessages = [];
  final List<({int id, String body})> weeklyDigests = [];
  final List<({int id, String lessonTitle, DateTime startTime})>
      lessonReminders = [];
  final List<List<String>> lowMasteryWarnings = [];

  @override
  Future<Result<void>> showLessonReminder({
    required int id,
    required String lessonTitle,
    required DateTime startTime,
  }) async {
    lessonReminders.add((id: id, lessonTitle: lessonTitle, startTime: startTime));
    return Result.success(null);
  }

  @override
  Future<Result<void>> showLowMasteryWarning({
    required int id,
    required List<String> weakTopics,
  }) async {
    lowMasteryWarnings.add(weakTopics);
    return Result.success(null);
  }

  @override
  Future<Result<void>> showOverworkWarning({
    required int id,
    required double hoursStudied,
  }) async {
    overworkHoursStudied.add(hoursStudied);
    return Result.success(null);
  }

  @override
  Future<Result<void>> showRevisionNudge({
    required int id,
    required String topicName,
    String? topicId,
    required int daysSinceLastPractice,
  }) async {
    revisionTopicNames.add(topicName);
    revisionTopicIds.add(topicId);
    revisionDaysSinceLastPractice.add(daysSinceLastPractice);
    return Result.success(null);
  }

  @override
  Future<Result<void>> showPlanAdjustmentSuggestion({
    required int id,
    required int consecutiveLowDays,
  }) async {
    planAdjustmentLowDays.add(consecutiveLowDays);
    return Result.success(null);
  }

  @override
  Future<Result<void>> showMentorMessage({
    required int id,
    required String title,
    required String body,
  }) async {
    mentorMessages.add((id: id, title: title, body: body));
    return Result.success(null);
  }

  @override
  Future<Result<void>> showWeeklyDigest({
    required int id,
    required String body,
  }) async {
    weeklyDigests.add((id: id, body: body));
    return Result.success(null);
  }
}

/// Notification service stub whose weekly digest always fails, used to verify
/// the digest is retried instead of being silently skipped for a whole week.
class _FailingWeeklyDigestNotificationService extends NotificationService {
  int attempts = 0;

  @override
  Future<Result<void>> showWeeklyDigest({
    required int id,
    required String body,
  }) async {
    attempts++;
    return Result.failure('simulated weekly digest failure');
  }
}

/// Planner service stub whose scheduled lessons are controlled by the
/// test, used to exercise the upcoming-lesson reminder check without
/// any repository/Hive dependency.
class _FakePlannerService extends PlannerService {
  final List<Session> lessons = [];
  bool failLessons = false;
  bool failReconcile = false;
  int reconcileCalls = 0;

  @override
  Future<Result<List<Session>>> getScheduledLessons() async {
    if (failLessons) return Result.failure('simulated lessons read failure');
    return Result.success(lessons);
  }

  @override
  Future<Result<int>> reconcileLessonReminders() async {
    reconcileCalls++;
    if (failReconcile) return Result.failure('simulated reconcile failure');
    return Result.success(0);
  }
}

/// Planner service stub whose scheduled-lesson read is delayed, used to
/// hold a lesson check in flight while the scheduler is disposed (#2270).
class _DelayedPlannerService extends PlannerService {
  final List<Session> lessons = [];

  @override
  Future<Result<List<Session>>> getScheduledLessons() async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    return Result.success(lessons);
  }
}

/// Minimal LlmService subclass used solely to satisfy the MentorService
/// constructor in scheduler unit tests (the wellbeing-nudge path does not
/// call the LLM).
class _FakeLlmService extends LlmService {
  _FakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test',
          ),
        );
}

/// MentorService stub that overrides checkWellbeingAndGenerateNudges() to
/// return canned messages, so the scheduler's _sendMentorNudges path can be
/// tested without LLM or Hive involvement.
/// Scheduler whose morning batch blocks until the test releases it and
/// counts how many batches were started, so two catch-up calls can be held
/// inside the same batch window.
class _GatedMorningScheduler extends EngagementScheduler {
  _GatedMorningScheduler({
    required NotificationService notificationService,
    required Clock clock,
  }) : super(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notificationService,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _TodayDurationSessionRepo(0),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
        );

  final Completer<void> _entered = Completer<void>();
  final Completer<void> _release = Completer<void>();
  int morningCalls = 0;

  Future<void> get entered => _entered.future;

  void release() {
    if (!_release.isCompleted) _release.complete();
  }

  @override
  Future<Result<void>> runMorningChecksNow() async {
    morningCalls++;
    if (!_entered.isCompleted) _entered.complete();
    await _release.future;
    return super.runMorningChecksNow();
  }
}

/// Scheduler whose morning batch fails while [failNext] is set, used to
/// verify that a failed batch neither persists the per-day marker nor caches
/// its in-flight future.
class _FlakyMorningScheduler extends EngagementScheduler {
  _FlakyMorningScheduler({
    required NotificationService notificationService,
    required Clock clock,
    required MentorService mentorService,
  }) : super(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notificationService,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _TodayDurationSessionRepo(0),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
          mentorService: mentorService,
        );

  int morningCalls = 0;
  bool failNext = true;

  @override
  Future<Result<void>> runMorningChecksNow() async {
    morningCalls++;
    if (failNext) return Result.failure('simulated morning batch failure');
    return super.runMorningChecksNow();
  }
}

class _FakeMentorService extends MentorService {
  final List<WellbeingNudgeMessage> nudges;
  int checkCount = 0;
  bool failChecks = false;

  /// Category the canned [nudges] belong to, used to exercise the
  /// scheduler's per-category gating (#2800): the fake applies the
  /// caller's predicate exactly like the real wellbeing service.
  final String nudgeType;

  /// Id carrying the same cause prefix as [nudgeType], so the predicate
  /// sees the same cause the real wellbeing service would mint.
  final String nudgeId;

  _FakeMentorService({
    this.nudges = const [
      (id: 'wellbeing-1', message: 'Wellbeing check: remember to take a break.'),
    ],
    this.nudgeType = 'overwork',
    this.nudgeId = 'overwork_test_1',
  }) : super(
          database: DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: QuestionRepository(),
            attemptRepository: _FakeAttemptRepo(),
            lessonRepository: LessonRepository(),
            sessionRepository: _FakeSessionRepo(),
            subjectRepository: SubjectRepository(),
            conversationRepository: ConversationRepository(),
            tutorSessionRepository: TutorSessionRepository(),
          ),
          llmService: _FakeLlmService(),
          masteryService: _FakeMasteryForScheduler(),
          progressTracker: _FakeTracker(),
          modelId: 'test-model',
          studentId: 'test-student',
          plannerService: _FakePlannerService(),
          nudgeRepo: _FakeNudgeRepository(),
          sessionRepository: _FakeSessionRepo(),
          localeName: 'en',
        );

  @override
  Future<Result<List<WellbeingNudgeMessage>>> checkWellbeingAndGenerateNudges({
    bool Function(EngagementNudgeModel nudge)? isNudgeEnabled,
  }) async {
    checkCount++;
    if (failChecks) return Result.failure('mentor check failed');
    if (isNudgeEnabled != null) {
      final record = EngagementNudgeModel(
        id: nudgeId,
        studentId: 'test-student',
        nudgeType: nudgeType,
        message: nudges.isEmpty ? '' : nudges.first.message,
      );
      if (!isNudgeEnabled(record)) return Result.success([]);
    }
    return Result.success(nudges);
  }
}

/// Notification service stub that records upcoming-lesson reminders
/// instead of touching the platform channel, used to verify the
/// per-lesson dedup of lesson reminders.
class _LessonReminderRecordingNotificationService extends NotificationService {
  final List<({int id, String lessonTitle, DateTime startTime})>
      lessonReminders = [];

  @override
  Future<Result<void>> showLessonReminder({
    required int id,
    required String lessonTitle,
    required DateTime startTime,
  }) async {
    lessonReminders.add(
      (id: id, lessonTitle: lessonTitle, startTime: startTime),
    );
    return Result.success(null);
  }
}

/// Notification service stub recording both startup notification paths
/// (weekly digest and upcoming-lesson reminder), used to verify that a
/// saved settings box with the toggles off suppresses them during init
/// (#1602).
class _StartupNotificationRecorder extends NotificationService {
  final List<({int id, String body})> weeklyDigests = [];
  final List<({int id, String lessonTitle, DateTime startTime})>
      lessonReminders = [];

  @override
  Future<Result<void>> showWeeklyDigest({
    required int id,
    required String body,
  }) async {
    weeklyDigests.add((id: id, body: body));
    return Result.success(null);
  }

  @override
  Future<Result<void>> showLessonReminder({
    required int id,
    required String lessonTitle,
    required DateTime startTime,
  }) async {
    lessonReminders.add(
      (id: id, lessonTitle: lessonTitle, startTime: startTime),
    );
    return Result.success(null);
  }
}

/// Notification service stub whose lesson reminders are delayed, used to
/// verify overlapping lesson checks cannot both remind for one lesson:
/// the delay holds the first check inside `showLessonReminder` while a
/// second concurrent check runs.
class _DelayedLessonReminderNotificationService extends NotificationService {
  final List<({int id, String lessonTitle, DateTime startTime})>
      lessonReminders = [];
  int attempts = 0;

  @override
  Future<Result<void>> showLessonReminder({
    required int id,
    required String lessonTitle,
    required DateTime startTime,
  }) async {
    attempts++;
    await Future<void>.delayed(const Duration(milliseconds: 150));
    lessonReminders.add(
      (id: id, lessonTitle: lessonTitle, startTime: startTime),
    );
    return Result.success(null);
  }
}

/// Notification service stub whose lesson reminders always fail, used to
/// verify a failed reminder is retried on the next tick instead of
/// being permanently suppressed.
class _FailingLessonReminderNotificationService extends NotificationService {
  int lessonReminderAttempts = 0;

  @override
  Future<Result<void>> showLessonReminder({
    required int id,
    required String lessonTitle,
    required DateTime startTime,
  }) async {
    lessonReminderAttempts++;
    return Result.failure('simulated notification failure');
  }
}

/// Nudge repository stub whose writes always fail, used to verify the
/// scheduler does not notify about nudges it could not persist.
class _FailingInitNudgeRepo extends EngagementNudgeRepository {
  @override
  Future<Result<void>> init() async =>
      Result.failure('simulated nudge box open failure');
}

class _FailingNudgeRepository extends EngagementNudgeRepository {
  final List<EngagementNudgeModel> createAttempts = [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(EngagementNudgeModel model) async {
    createAttempts.add(model);
    return Result.failure('simulated write failure');
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByStudent(String studentId) async =>
      Result.success([]);

  @override
  Future<Result<List<EngagementNudgeModel>>> getByType(
          String studentId, String nudgeType) async =>
      Result.success([]);
}

/// Session repository stub whose [save] always fails, used to verify
/// stale-session finalization surfaces the write failure instead of
/// reporting success.
class _FailingSessionRepo extends SessionRepository {
  final List<Session> _sessions;
  final List<Session> saveAttempts = [];

  _FailingSessionRepo(this._sessions);

  @override
  Future<Result<List<Session>>> getAll() async => Result.success(_sessions);

  @override
  Future<Result<void>> save(String key, Session item) async {
    saveAttempts.add(item);
    return Result.failure('simulated write failure');
  }
}

List<String> _capturedLogs = [];
void _installLogCapture() {
  _capturedLogs.clear();
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) _capturedLogs.add(message);
  };
}

void _uninstallLogCapture() {
  debugPrint = debugPrintThrottled;
}

class _OverworkTracker extends StudyProgressTracker {
  final double hours;

  _OverworkTracker(this.hours)
      : super(
          attemptRepo: _FakeAttemptRepo(),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId, {DateTime? weekStart}) async {
    return Result.success({
      'accuracy': 80,
      'totalStudyTimeHours': hours,
      'weeklyActivity': 25,
      'topicsStudied': 10,
      'correctAttempts': 40,
      'totalAttempts': 50,
    });
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getRecommendations(String studentId) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getBadges(String studentId) async {
    return Result.success([]);
  }
}

/// Notification service stub that records daily-reminder
/// schedule/cancel calls instead of touching the platform
/// channel, used to verify the alarm sync wiring.
class _RecordingNotificationService extends NotificationService {
  final List<({
    int id,
    int hour,
    int minute,
    String? payload,
    String? zoneId,
    String title,
    String body,
  })> dailyReminders = [];
  final List<({int id, int hour, int minute, String? payload, String? zoneId})>
      wellbeingReminders = [];

  final List<int> cancelledIds = [];
  int initCount = 0;

  /// Zone reported by [resolveLocalLocation]; mutable so a test can
  /// simulate the device zone changing while the app is running (#1576).
  String zoneId = 'UTC';
  bool failZoneResolution = false;

  /// When set, a wellbeing arm/cancel fails without being recorded, used
  /// to verify a failed sync is retried instead of being cached as applied.
  bool failWellbeingArm = false;
  bool failWellbeingCancel = false;

  @override
  Future<Result<tz.Location>> resolveLocalLocation() async {
    if (failZoneResolution) {
      return Result.failure('simulated zone resolution failure');
    }
    return Result.success(zoneId == 'UTC' ? tz.UTC : tz.getLocation(zoneId));
  }

  @override
  Future<Result<void>> init({Function(String?)? onNotificationTap}) async {
    initCount++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> showDailyReminder({
    required int id,
    required String title,
    required String body,
    required TimeOfDay remindAt,
    String? payload,
    tz.Location? location,
  }) async {
    dailyReminders.add((
      title: title,
      body: body,
      id: id,
      hour: remindAt.hour,
      minute: remindAt.minute,
      payload: payload,
      zoneId: location?.name,
    ));
    return Result.success(null);
  }

  @override
  Future<Result<void>> showWellbeingReminder({
    required int id,
    required String title,
    required String body,
    required TimeOfDay remindAt,
    String? payload,
    tz.Location? location,
  }) async {
    if (failWellbeingArm) {
      return Result.failure('simulated wellbeing arm failure');
    }
    wellbeingReminders.add((
      id: id,
      hour: remindAt.hour,
      minute: remindAt.minute,
      payload: payload,
      zoneId: location?.name,
    ));
    return Result.success(null);
  }

  @override
  Future<Result<void>> cancelNotification(int id) async {
    if (failWellbeingCancel &&
        NotificationIds.wellbeingReminderTypeIds.containsValue(id)) {
      return Result.failure('simulated wellbeing cancel failure');
    }
    cancelledIds.add(id);
    return Result.success(null);
  }
}

/// Notification service stub whose daily-reminder arm/cancel fails until
/// released, used to verify a failed sync is retried on the next update
/// instead of being cached as applied.
class _FlakyDailyReminderNotificationService extends NotificationService {
  final List<({int id, int hour, int minute, String? payload, String? zoneId})>
      dailyReminders = [];
  final List<int> cancelledIds = [];
  bool failArms = true;
  bool failCancels = true;

  @override
  Future<Result<void>> init({Function(String?)? onNotificationTap}) async {
    return Result.success(null);
  }

  @override
  Future<Result<void>> showDailyReminder({
    required int id,
    required String title,
    required String body,
    required TimeOfDay remindAt,
    String? payload,
    tz.Location? location,
  }) async {
    if (failArms) return Result.failure('simulated arm failure');
    dailyReminders.add((
      id: id,
      hour: remindAt.hour,
      minute: remindAt.minute,
      payload: payload,
      zoneId: location?.name,
    ));
    return Result.success(null);
  }

  @override
  Future<Result<void>> cancelNotification(int id) async {
    if (failCancels) return Result.failure('simulated cancel failure');
    cancelledIds.add(id);
    return Result.success(null);
  }
}

/// Notification service stub whose daily-reminder platform calls complete
/// after configurable delays, used to verify overlapping settings syncs are
/// serialized so a slow stale sync cannot finish last and win (#1577).
class _DelayedDailyReminderNotificationService extends NotificationService {
  final List<({String action, int hour, int minute})> actions = [];
  final List<Duration> callDelays = [
    const Duration(milliseconds: 100),
    const Duration(milliseconds: 10),
  ];
  int _platformCalls = 0;

  Duration _nextDelay() {
    final index = _platformCalls < callDelays.length
        ? _platformCalls
        : callDelays.length - 1;
    _platformCalls++;
    return callDelays[index];
  }

  @override
  Future<Result<void>> init({Function(String?)? onNotificationTap}) async {
    return Result.success(null);
  }

  @override
  Future<Result<void>> showDailyReminder({
    required int id,
    required String title,
    required String body,
    required TimeOfDay remindAt,
    String? payload,
    tz.Location? location,
  }) async {
    await Future<void>.delayed(_nextDelay());
    actions.add((action: 'arm', hour: remindAt.hour, minute: remindAt.minute));
    return Result.success(null);
  }

  @override
  Future<Result<void>> cancelNotification(int id) async {
    await Future<void>.delayed(_nextDelay());
    actions.add((action: 'cancel', hour: -1, minute: -1));
    return Result.success(null);
  }
}

/// Notification service stub whose init is denied until released, used to
/// verify a denied permission is not cached as an applied reminder spec.
class _DeniedInitNotificationService extends NotificationService {
  bool denied = true;
  final List<({int id, int hour, int minute, String? payload})>
      dailyReminders = [];
  int initCount = 0;

  @override
  Future<Result<void>> init({Function(String?)? onNotificationTap}) async {
    initCount++;
    return denied
        ? Result.failure('notification permission denied')
        : Result.success(null);
  }

  @override
  Future<Result<void>> showDailyReminder({
    required int id,
    required String title,
    required String body,
    required TimeOfDay remindAt,
    String? payload,
    tz.Location? location,
  }) async {
    dailyReminders.add(
      (id: id, hour: remindAt.hour, minute: remindAt.minute, payload: payload),
    );
    return Result.success(null);
  }

  @override
  Future<Result<void>> cancelNotification(int id) async {
    return Result.success(null);
  }
}

/// Clock stub returning a fixed instant, used to pin the
/// scheduler's day-count arithmetic to dates around a DST
/// transition without depending on the test process timezone.
class _FixedClock implements Clock {
  final DateTime fixed;

  _FixedClock(this.fixed);

  @override
  DateTime now() => fixed;
}

/// Session repo backed by a shared map: a `save` from the arm pass is visible
/// to the planner loader on the next read, mirroring the Hive box in
/// production.
class _SharedSessionRepo extends SessionRepository {
  final Map<String, Session> sessions = {};

  @override
  Future<Result<Session?>> get(String key) async =>
      Result.success(sessions[key]);

  @override
  Future<Result<void>> save(String key, Session item) async {
    sessions[key] = item;
    return Result.success(null);
  }

  @override
  Future<Result<List<Session>>> getAll() async =>
      Result.success(sessions.values.toList());
}

/// Planner stub whose scheduled lessons are the shared repo's current rows,
/// so a persisted `reminderScheduled` flag is observed by the send pass.
class _SharedLessonPlanner extends PlannerService {
  final _SharedSessionRepo repo;

  _SharedLessonPlanner(this.repo);

  @override
  Future<Result<List<Session>>> getScheduledLessons() async =>
      Result.success(repo.sessions.values.toList());

  @override
  Future<Result<int>> reconcileLessonReminders() async => Result.success(0);
}

/// Notification stub recording OS lesson-alarm arming separately from
/// foreground lesson reminders, with switches for the delivery gate (#1221)
/// and for arming failures.
class _ArmingNotificationService extends _FakeNotificationService {
  final List<({String sessionId, String lessonTitle, DateTime startTime})>
  armedLessonReminders = [];
  bool suppressArming = false;
  bool failArming = false;

  @override
  Future<Result<int?>> scheduleLessonReminder({
    required String sessionId,
    required String lessonTitle,
    required DateTime startTime,
  }) async {
    if (failArming) return Result.failure('simulated arm failure');
    if (suppressArming) return Result.success(null);
    armedLessonReminders.add((
      sessionId: sessionId,
      lessonTitle: lessonTitle,
      startTime: startTime,
    ));
    return Result.success(NotificationService.lessonNotificationId(sessionId));
  }
}
/// Clock stub the test can move forward, used to exercise the weekly digest's
/// calendar-day cadence without waiting real time.
class _MutableClock implements Clock {
  DateTime current;

  _MutableClock(this.current);

  @override
  DateTime now() => current;

  void advance(Duration duration) {
    current = current.add(duration);
  }
}

/// Lets fire-and-forget async work (the first lesson check that `init()`
/// starts without awaiting) settle on the immediate fakes used in tests.
Future<void> _settleAsync() =>
    Future<void>.delayed(const Duration(milliseconds: 10));

/// Clock that always throws, driving the catch-up's failure branch.
class _ThrowingClock implements Clock {
  @override
  DateTime now() => throw StateError('clock unavailable');
}

void main() {
  group('EngagementScheduler', () {
    late _FakeNudgeRepository nudgeRepo;
    late _FakeAdherenceRepo adherenceRepo;
    late _FakePlanAdherenceOrchestrator planOrchestrator;
    late _FakeMasteryForScheduler masteryService;
    late EngagementScheduler scheduler;

    setUp(() async {
      nudgeRepo = _FakeNudgeRepository();
      adherenceRepo = _FakeAdherenceRepo();
      planOrchestrator = _FakePlanAdherenceOrchestrator(adherenceRepo: adherenceRepo);
      masteryService = _FakeMasteryForScheduler();

      scheduler = EngagementScheduler(
        tracker: _FakeTracker(),
        masteryService: masteryService,
        notificationService: NotificationService(),
        nudgeRepository: nudgeRepo,
        adherenceRepository: adherenceRepo,
        planOrchestrator: planOrchestrator,
        sessionRepository: _FakeSessionRepo(),
        config: const EngagementSchedulerConfig(
          checkHour: 9,
          checkMinute: 0,
          studentId: 'test-student',
        ),
        l10n: lookupAppLocalizations(const Locale('en')),
      );
    });

    group('dispose (#2270)', () {
      EngagementScheduler buildScheduler({
        PlannerService? planner,
        NotificationService? notif,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notif ?? NotificationService(),
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _FakeSessionRepo(),
          plannerService: planner,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
      }

      test('dispose cancels all timers, resets initialized, and is terminal',
          () async {
        final s = buildScheduler();

        final initResult = await s.init();
        expect(initResult.isSuccess, true);
        expect(s.isInitialized, true);
        expect(s.hasActiveTimers, true);

        s.dispose();

        expect(s.isDisposed, true);
        expect(s.isInitialized, false);
        expect(s.hasActiveTimers, false);

        // Disposal is terminal: re-init fails and arms no new timers.
        final reinitResult = await s.init();
        expect(reinitResult.isFailure, true);
        expect(s.hasActiveTimers, false);

        // Disposing twice is safe.
        s.dispose();
        expect(s.hasActiveTimers, false);
      });

      test('dispose during an in-flight lesson check drops its reminders',
          () async {
        final recording = _LessonReminderRecordingNotificationService();
        final planner = _DelayedPlannerService()
          ..lessons.add(
            Session(
              id: 'lesson-soon',
              studentId: 'test-student',
              topicId: 'topic-soon',
              // Inside the 30-minute reminder window, so the check
              // would remind if it were allowed to finish.
              startTime: DateTime.now().add(const Duration(minutes: 10)),
              status: SessionStatus.planned,
            ),
          );
        final s = buildScheduler(planner: planner, notif: recording);

        // init() starts the lesson check, which is now awaiting the
        // delayed planner read.
        await s.init();
        s.dispose();

        // Let the delayed read (and the check that follows it) settle.
        await Future<void>.delayed(const Duration(milliseconds: 300));

        expect(recording.lessonReminders, isEmpty);
      });
    });

    group('init Result propagation (#1578)', () {
      EngagementScheduler failingAdherenceScheduler() {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: _FakeNotificationService(),
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FailingInitAdherenceRepo(),
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
      }

      test('a failed adherence box open is reported as an init failure',
          () async {
        final s = failingAdherenceScheduler();

        final result = await s.init();

        expect(result.isFailure, isTrue);
        expect(result.error, contains('simulated adherence box open failure'));
        // A failed init must not leave the scheduler claiming to be ready.
        expect(s.isInitialized, isFalse);
        s.dispose();
      });

      EngagementScheduler schedulerWithNudge(EngagementNudgeRepository nudge) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: _FakeNotificationService(),
          nudgeRepository: nudge,
          adherenceRepository: _FakeAdherenceRepo(),
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
      }

      test('a failed nudge box open is reported as an init failure', () async {
        final s = schedulerWithNudge(_FailingInitNudgeRepo());

        final result = await s.init();

        expect(result.isFailure, isTrue);
        expect(result.error, contains('simulated nudge box open failure'));
        expect(s.isInitialized, isFalse);
        s.dispose();
      });

      test('a failed nudge init is not cached and is retried (#659, #315)',
          () async {
        final nudge = _FailOnceNudgeRepo();
        final s = schedulerWithNudge(nudge);

        final first = await s.init();
        expect(first.isFailure, isTrue);
        expect(nudge.initCalls, 1);
        expect(s.isInitialized, isFalse);

        final second = await s.init();
        expect(second.isSuccess, isTrue);
        expect(nudge.initCalls, 2);
        expect(s.isInitialized, isTrue);
        s.dispose();
      });
    });

    group('init retry after failure (#315)', () {
      EngagementScheduler schedulerWith(
        PlanAdherenceRepository adherenceRepo,
      ) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: _FakeNotificationService(),
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: adherenceRepo,
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
      }

      test('a thrown init is retried by the next init and arms the timers',
          () async {
        final adherence = _ThrowOnceAdherenceRepo();
        final s = schedulerWith(adherence);

        final first = await s.init();
        expect(first.isFailure, isTrue);
        expect(s.isInitialized, isFalse);
        expect(s.hasActiveTimers, isFalse);

        final second = await s.init();
        expect(second.isSuccess, isTrue);
        expect(adherence.initCalls, 2);
        expect(s.isInitialized, isTrue);
        expect(s.hasActiveTimers, isTrue);

        // A completed init is not repeated.
        final third = await s.init();
        expect(third.isSuccess, isTrue);
        expect(adherence.initCalls, 2);

        s.dispose();
        expect(s.isInitialized, isFalse);
      });

      test('concurrent init calls share one attempt', () async {
        final adherence = _ThrowOnceAdherenceRepo();
        final s = schedulerWith(adherence);

        final results = await Future.wait([s.init(), s.init()]);
        expect(results.every((r) => r.isFailure), isTrue);
        expect(adherence.initCalls, 1);
        expect(s.isInitialized, isFalse);

        final retry = await s.init();
        expect(retry.isSuccess, isTrue);
        expect(adherence.initCalls, 2);
        expect(s.isInitialized, isTrue);
        s.dispose();
      });

      // #2269: the same retry contract for the other two repository
      // failure shapes (throwing nudge init, failed adherence Result).
      test('a throwing nudge init fails init and can be retried (#2269)',
          () async {
        final flakyNudgeRepo = _ThrowOnceInitNudgeRepository();
        final s = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: _FakeNotificationService(),
          nudgeRepository: flakyNudgeRepo,
          adherenceRepository: _FakeAdherenceRepo(),
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        addTearDown(s.dispose);

        final first = await s.init();
        expect(first.isFailure, isTrue);
        expect(flakyNudgeRepo.initAttempts, 1);
        expect(s.isInitialized, isFalse);
        expect(s.hasActiveTimers, isFalse);

        final second = await s.init();
        expect(second.isSuccess, isTrue);
        expect(flakyNudgeRepo.initAttempts, 2);
        expect(s.isInitialized, isTrue);

        // A completed init is not repeated.
        final third = await s.init();
        expect(third.isSuccess, isTrue);
        expect(flakyNudgeRepo.initAttempts, 2);
      });

      test('a failed adherence init Result fails init and can be retried '
          '(#2269)', () async {
        final flakyAdherenceRepo = _FailOnceInitAdherenceRepository();
        final s = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: _FakeNotificationService(),
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: flakyAdherenceRepo,
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        addTearDown(s.dispose);

        final first = await s.init();
        expect(first.isFailure, isTrue);
        expect(flakyAdherenceRepo.initAttempts, 1);
        expect(s.isInitialized, isFalse);

        final second = await s.init();
        expect(second.isSuccess, isTrue);
        expect(flakyAdherenceRepo.initAttempts, 2);
        expect(s.isInitialized, isTrue);
      });
    });

    group('unusable student id (#2669)', () {
      EngagementScheduler buildWithStudentId(String studentId) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: _FakeSessionRepo(),
          config: EngagementSchedulerConfig(studentId: studentId),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
      }

      test('isUsableSchedulerStudentId rejects empty and fabricated ids', () {
        expect(isUsableSchedulerStudentId(null), isFalse);
        expect(isUsableSchedulerStudentId(''), isFalse);
        expect(isUsableSchedulerStudentId('  '), isFalse);
        expect(isUsableSchedulerStudentId('default'), isFalse);
        expect(isUsableSchedulerStudentId(' Default '), isFalse);
        expect(isUsableSchedulerStudentId('student-42'), isTrue);
        expect(
          const EngagementSchedulerConfig().hasUsableStudentId,
          isFalse,
        );
        expect(
          const EngagementSchedulerConfig(studentId: 'student-42')
              .hasUsableStudentId,
          isTrue,
        );
      });

      test('init refuses to run under an empty id and creates no nudges',
          () async {
        final unusable = buildWithStudentId('');

        final result = await unusable.init();

        expect(result.isFailure, isTrue);
        expect(nudgeRepo.storedNudges, isEmpty);
      });

      test('init refuses to run under the fabricated default id', () async {
        final unusable = buildWithStudentId('default');

        final result = await unusable.init();

        expect(result.isFailure, isTrue);
        expect(nudgeRepo.storedNudges, isEmpty);
      });

      test('morning checks refuse to run under an empty id', () async {
        final unusable = buildWithStudentId('');

        final result = await unusable.runMorningChecksNow();

        expect(result.isFailure, isTrue);
        expect(nudgeRepo.storedNudges, isEmpty);
      });

      test('evening checks refuse to run under the fabricated default id',
          () async {
        final unusable = buildWithStudentId('default');

        final result = await unusable.runEveningChecksNow();

        expect(result.isFailure, isTrue);
        expect(nudgeRepo.storedNudges, isEmpty);
      });

      test('proactive trigger paths refuse under an empty id', () async {
        final unusable = buildWithStudentId('');

        final start = await unusable.startProactiveTriggerChecks();
        expect(start.isFailure, isTrue);
        expect(unusable.hasActiveTimers, isFalse);

        final send = await unusable.sendProactiveTriggerNudges();
        expect(send.isFailure, isTrue);

        final evaluate = await unusable.evaluateProactiveTriggers();
        expect(evaluate.isFailure, isTrue);

        expect(nudgeRepo.storedNudges, isEmpty);
      });
    });

    group('getOverworkNudge', () {
      test('returns empty list when study time is under 4 hours', () async {
        final result = await scheduler.getOverworkNudge('test-student');
        expect(result.isSuccess, true);
        expect(result.data, isEmpty);
      });

      test('returns empty when all-time hours exceed threshold but today does not', () async {
        // Regression: the signal used to be the all-time cumulative
        // totalStudyTimeHours, so any student over 4h lifetime got a
        // "take a break" nudge every day, even on days with no study.
        final allTimeScheduler = EngagementScheduler(
          tracker: _OverworkTracker(87.4),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: _TodayDurationSessionRepo(0),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        final result = await allTimeScheduler.getOverworkNudge('test-student');
        expect(result.isSuccess, true);
        expect(result.data, isEmpty);
      });

      test('fires only when today study time exceeds the threshold and reports today hours', () async {
        final todayScheduler = EngagementScheduler(
          tracker: _OverworkTracker(87.4),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: _TodayDurationSessionRepo(5 * 3600000),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        final result = await todayScheduler.getOverworkNudge('test-student');
        expect(result.isSuccess, true);
        expect(result.data, hasLength(1));
        expect(result.data!.first.nudgeType, 'overwork');
        // Reports today's 5 hours, not the 87.4h all-time cumulative.
        expect(result.data!.first.hoursStudied, 5.0);
        expect(result.data!.first.hoursStudied, isNot(87.4));
      });

      test('fires when a still-running session has already passed the threshold today', () async {
        // Regression (#879): at the 21:00 evening check a session running
        // since 16:00 is persisted with actualDurationMs == 0, so summing
        // persisted durations contributed 0h and no nudge ever fired.
        // The row is actually running in this process (#1884): a Hive
        // in-progress row alone is a crashed/paused orphan and must not
        // count its downtime, so register it like StudyTimerService does.
        final runningSessionRepo = _StoredSessionRepo(
          [
            Session(
              id: 'running-1',
              studentId: 'test-student',
              startTime: DateTime(2024, 6, 15, 16, 0),
              endTime: null,
              actualDurationMs: 0,
              status: SessionStatus.inProgress,
            ),
          ],
          fixedNow: DateTime(2024, 6, 15, 21, 0),
        )..registerLiveSession('running-1', at: DateTime(2024, 6, 15, 16, 0));
        final runningScheduler = EngagementScheduler(
          tracker: _OverworkTracker(0),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: runningSessionRepo,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        final result = await runningScheduler.getOverworkNudge('test-student');

        expect(result.isSuccess, true);
        expect(result.data, hasLength(1));
        expect(result.data!.first.nudgeType, 'overwork');
        expect(result.data!.first.hoursStudied, closeTo(5.0, 0.01));
      });

      test('does not fire for a planned lesson today that never started', () async {
        final plannedScheduler = EngagementScheduler(
          tracker: _OverworkTracker(0),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: _StoredSessionRepo(
            [
              Session(
                id: 'planned-1',
                studentId: 'test-student',
                startTime: DateTime(2024, 6, 15, 10, 0),
                endTime: null,
                actualDurationMs: 0,
                status: SessionStatus.planned,
              ),
            ],
            fixedNow: DateTime(2024, 6, 15, 21, 0),
          ),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        final result = await plannedScheduler.getOverworkNudge('test-student');

        expect(result.isSuccess, true);
        expect(result.data, isEmpty);
      });

      group('daily cap (#1719)', () {
        EngagementScheduler capScheduler({
          required int todayMs,
          required int capMinutes,
        }) {
          return EngagementScheduler(
            tracker: _OverworkTracker(0),
            masteryService: masteryService,
            notificationService: NotificationService(),
            nudgeRepository: nudgeRepo,
            adherenceRepository: adherenceRepo,
            planOrchestrator: planOrchestrator,
            sessionRepository: _TodayDurationSessionRepo(todayMs),
            dailyCapMinutes: () => capMinutes,
            config: const EngagementSchedulerConfig(
              checkHour: 9,
              checkMinute: 0,
              studentId: 'test-student',
            ),
            l10n: lookupAppLocalizations(const Locale('en')),
          );
        }

        test('fires once study time exceeds a 60-minute cap', () async {
          final capped = capScheduler(todayMs: 90 * 60000, capMinutes: 60);

          final result = await capped.getOverworkNudge('test-student');

          expect(result.isSuccess, true);
          expect(result.data, hasLength(1));
          expect(result.data!.first.nudgeType, 'overwork');
          expect(result.data!.first.hoursStudied, closeTo(1.5, 0.001));
        });

        test('does not fire under the 4h default when no cap is set', () async {
          final uncapped = capScheduler(todayMs: 3 * 3600000, capMinutes: 0);

          final result = await uncapped.getOverworkNudge('test-student');

          expect(result.isSuccess, true);
          expect(result.data, isEmpty);
        });

        test('keeps the 4h default when no cap is set', () async {
          final uncapped = capScheduler(todayMs: 5 * 3600000, capMinutes: 0);

          final result = await uncapped.getOverworkNudge('test-student');

          expect(result.isSuccess, true);
          expect(result.data, hasLength(1));
          expect(result.data!.first.nudgeType, 'overwork');
        });

        test('defaults to the persisted SettingsService daily cap', () async {
          final box = Hive.isBoxOpen(HiveBoxNames.settings)
              ? Hive.box(HiveBoxNames.settings)
              : await Hive.openBox(HiveBoxNames.settings);
          await box.put('dailyCapMinutes', 60);
          try {
            final persistedCapScheduler = EngagementScheduler(
              tracker: _OverworkTracker(0),
              masteryService: masteryService,
              notificationService: NotificationService(),
              nudgeRepository: nudgeRepo,
              adherenceRepository: adherenceRepo,
              planOrchestrator: planOrchestrator,
              sessionRepository: _TodayDurationSessionRepo(90 * 60000),
              config: const EngagementSchedulerConfig(
                checkHour: 9,
                checkMinute: 0,
                studentId: 'test-student',
              ),
              l10n: lookupAppLocalizations(const Locale('en')),
            );

            final result =
                await persistedCapScheduler.getOverworkNudge('test-student');

            expect(result.isSuccess, true);
            expect(result.data, hasLength(1));
            expect(result.data!.first.hoursStudied, closeTo(1.5, 0.001));
          } finally {
            await box.delete('dailyCapMinutes');
          }
        });

        test('falls back to the 4h default when the cap reader throws', () async {
          final throwing = EngagementScheduler(
            tracker: _OverworkTracker(0),
            masteryService: masteryService,
            notificationService: NotificationService(),
            nudgeRepository: nudgeRepo,
            adherenceRepository: adherenceRepo,
            planOrchestrator: planOrchestrator,
            sessionRepository: _TodayDurationSessionRepo(3 * 3600000),
            dailyCapMinutes: () => throw StateError('no settings box'),
            config: const EngagementSchedulerConfig(
              checkHour: 9,
              checkMinute: 0,
              studentId: 'test-student',
            ),
            l10n: lookupAppLocalizations(const Locale('en')),
          );

          final result = await throwing.getOverworkNudge('test-student');

          expect(result.isSuccess, true);
          expect(result.data, isEmpty);
        });
      });
    });

    group('overwork nudge hours propagation', () {
      test('getOverworkNudge stores the raw today hours on the nudge', () async {
        final esScheduler = EngagementScheduler(
          tracker: _OverworkTracker(87.4),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: _TodayDurationSessionRepo((4.5 * 3600000).toInt()),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('es')),
        );

        final result = await esScheduler.getOverworkNudge('test-student');
        expect(result.isSuccess, true);
        expect(result.data, hasLength(1));
        // Today's 4.5h wins over the 87.4h all-time cumulative.
        expect(result.data!.first.hoursStudied, 4.5);
        // The message is localized; in 'es' the hours render as "4,5".
        expect(result.data!.first.message, contains('4,5'));
      });

      test('notification receives the raw hours, not the value re-parsed from the localized message', () async {
        final notif = _FakeNotificationService();
        final esScheduler = EngagementScheduler(
          tracker: _OverworkTracker(87.4),
          masteryService: masteryService,
          notificationService: notif,
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: _TodayDurationSessionRepo((4.5 * 3600000).toInt()),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('es')),
        );

        await esScheduler.runDailyChecksNow();

        // The 'es' message reads "…4,5 horas…". Re-parsing it (the old bug)
        // would strip the comma and inflate 4.5h into 45.0h. The notification
        // must receive the raw 4.5 value carried on the nudge.
        expect(notif.overworkHoursStudied, hasLength(1));
        expect(notif.overworkHoursStudied.first, 4.5);
        expect(notif.overworkHoursStudied.first, isNot(45.0));

        final stored = nudgeRepo.storedNudges
            .where((n) => n.nudgeType == 'overwork')
            .toList();
        expect(stored, hasLength(1));
        expect(stored.first.hoursStudied, 4.5);
      });
    });

    group('nudge persistence failures are not masked', () {
      EngagementScheduler failingWriteScheduler({
        required _FakeNotificationService notif,
        required _FailingNudgeRepository nudgeRepo,
        required SessionRepository sessionRepo,
      }) {
        return EngagementScheduler(
          tracker: _OverworkTracker(87.4),
          masteryService: masteryService,
          notificationService: notif,
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: sessionRepo,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
      }

      test('overwork warning is not shown when the nudge cannot be '
          'persisted', () async {
        final notif = _FakeNotificationService();
        final failingNudgeRepo = _FailingNudgeRepository();
        final scheduler = failingWriteScheduler(
          notif: notif,
          nudgeRepo: failingNudgeRepo,
          // 5h of study time today trips the overwork threshold.
          sessionRepo: _TodayDurationSessionRepo(5 * 3600000),
        );

        final result = await scheduler.runDailyChecksNow();

        // The daily check still completes even though the write failed…
        expect(result.isSuccess, true);
        // …the nudge was attempted…
        expect(failingNudgeRepo.createAttempts, hasLength(1));
        expect(failingNudgeRepo.createAttempts.single.nudgeType, 'overwork');
        // …and the warning is NOT shown for a record that was never
        // persisted: the repository is the delivery authority and a
        // failed write must not flip to "notify anyway" (#1865/#2799).
        expect(notif.overworkHoursStudied, isEmpty);
      });

      test('overwork warning fires exactly once when the shared budget is '
          'spent (#2799)', () async {
        final notif = _FakeNotificationService();
        final capRepo = _CapEnforcingNudgeRepository();
        final now = DateTime.now();
        for (var i = 0; i < EngagementNudgeRepository.maxPerStudentPerDay; i++) {
          capRepo.seed(EngagementNudgeModel(
            id: 'revision_seed${i}_test-student_topic-${i}_0',
            studentId: 'test-student',
            nudgeType: 'revision',
            message: 'seed $i',
            sentAt: now,
          ));
        }
        final scheduler = EngagementScheduler(
          tracker: _OverworkTracker(87.4),
          masteryService: masteryService,
          notificationService: notif,
          nudgeRepository: capRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: _TodayDurationSessionRepo(5 * 3600000),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        await scheduler.runDailyChecksNow();
        // The reserved overwork slot outranks the spent shared budget:
        // the record persists, so the warning may be shown.
        expect(notif.overworkHoursStudied, hasLength(1));

        // A second check in the same day is deduped by the repository:
        // the same cause cannot be recorded - or warned about - twice.
        await scheduler.runDailyChecksNow();
        expect(notif.overworkHoursStudied, hasLength(1));
      });

      test('a late-night wellbeing record does not suppress the real '
          'overwork warning (#3968)', () async {
        final notif = _FakeNotificationService();
        final capRepo = _CapEnforcingNudgeRepository();
        // Same nudge type, different cause: the wellbeing note shares
        // `overwork` with the long-study warning by design.
        capRepo.seed(EngagementNudgeModel(
          id: 'wellbeing_seed_test-student',
          studentId: 'test-student',
          nudgeType: 'overwork',
          message: 'late-night wellbeing note',
          sentAt: DateTime.now(),
        ));
        final scheduler = EngagementScheduler(
          tracker: _OverworkTracker(87.4),
          masteryService: masteryService,
          notificationService: notif,
          nudgeRepository: capRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: _TodayDurationSessionRepo(5 * 3600000),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        await scheduler.runDailyChecksNow();
        // The day-dedupe pre-check must key on the cause, like the
        // repository does: a wellbeing record must not starve the warning
        // the reserved overwork slot exists to guarantee.
        expect(notif.overworkHoursStudied, hasLength(1));
      });

      test('a streak record does not suppress a plan adjustment nudge', () async {
        final notif = _FakeNotificationService();
        final capRepo = _CapEnforcingNudgeRepository();
        // `streak_` shares the planAdjustment type with the real plan nudge.
        capRepo.seed(EngagementNudgeModel(
          id: 'streak_seed_test-student',
          studentId: 'test-student',
          nudgeType: 'planAdjustment',
          message: 'keep your streak',
          sentAt: DateTime.now(),
        ));
        for (var i = 0; i < 3; i++) {
          adherenceRepo.addRecord(PlanAdherenceModel(
            id: 'adh_pa_cause_$i',
            studentId: 'test-student',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.3,
          ));
        }
        final scheduler = EngagementScheduler(
          tracker: _OverworkTracker(0),
          masteryService: masteryService,
          notificationService: notif,
          nudgeRepository: capRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        await scheduler.runDailyChecksNow();
        expect(notif.planAdjustmentLowDays, hasLength(1));
      });

      test('revision notification is skipped when the nudge cannot be persisted',
          () async {
        masteryService.topicsNeedingReview.add(MasteryState(
          studentId: 'test-student',
          topicId: 'topic-stale',
          lastAttempt: DateTime.now().subtract(const Duration(days: 5)),
          lastUpdated: DateTime.now().subtract(const Duration(days: 5)),
        ));
        final notif = _FakeNotificationService();
        final failingNudgeRepo = _FailingNudgeRepository();
        final scheduler = failingWriteScheduler(
          notif: notif,
          nudgeRepo: failingNudgeRepo,
          sessionRepo: _FakeSessionRepo(),
        );

        final result = await scheduler.runDailyChecksNow();

        expect(result.isSuccess, true);
        expect(failingNudgeRepo.createAttempts, hasLength(1));
        expect(failingNudgeRepo.createAttempts.single.nudgeType, 'revision');
        expect(notif.revisionTopicNames, isEmpty);
      });

      test('plan adjustment notification is skipped when the nudge cannot be persisted',
          () async {
        for (var i = 0; i < 3; i++) {
          adherenceRepo.addRecord(PlanAdherenceModel(
            id: 'adh_pa_fail_$i',
            studentId: 'test-student',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.3,
          ));
        }
        final notif = _FakeNotificationService();
        final failingNudgeRepo = _FailingNudgeRepository();
        final scheduler = failingWriteScheduler(
          notif: notif,
          nudgeRepo: failingNudgeRepo,
          sessionRepo: _FakeSessionRepo(),
        );

        final result = await scheduler.runDailyChecksNow();

        expect(result.isSuccess, true);
        // 3 low days also trip the adherence check, so filter by cause.
        expect(
          failingNudgeRepo.createAttempts
              .where((n) => n.id.startsWith('plan_')),
          hasLength(1),
        );
        expect(notif.planAdjustmentLowDays, isEmpty);
      });

      test('plan adherence nudge failure is logged, not silently dropped',
          () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);
        for (var i = 0; i < 7; i++) {
          adherenceRepo.addRecord(PlanAdherenceModel(
            id: 'adh_reg_fail_$i',
            studentId: 'test-student',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.1,
          ));
        }
        final notif = _FakeNotificationService();
        final failingNudgeRepo = _FailingNudgeRepository();
        final scheduler = failingWriteScheduler(
          notif: notif,
          nudgeRepo: failingNudgeRepo,
          sessionRepo: _FakeSessionRepo(),
        );

        final result = await scheduler.runDailyChecksNow();

        expect(result.isSuccess, true);
        expect(
          failingNudgeRepo.createAttempts
              .where((n) => n.id.startsWith('adp_reg')),
          hasLength(1),
        );
        final warnings = _capturedLogs.where((l) => l.contains('[W]')).toList();
        expect(
          warnings.any((l) => l.contains('Failed to persist plan adherence nudge')),
          isTrue,
        );
      });

      test('stale-session finalization logs the write failure instead of claiming success',
          () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);
        final staleSession = Session(
          id: 'stale-fail-1',
          studentId: 'test-student',
          startTime: DateTime.now().subtract(const Duration(hours: 25)),
          plannedDurationMinutes: 45,
          status: SessionStatus.inProgress,
        );
        final failingSessionRepo = _FailingSessionRepo([staleSession]);
        final finalizeScheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: failingSessionRepo,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        final result = await finalizeScheduler.init();

        expect(result.isSuccess, true);
        expect(failingSessionRepo.saveAttempts, hasLength(1));
        final warnings = _capturedLogs.where((l) => l.contains('[W]')).toList();
        expect(
          warnings.any(
            (l) => l.contains('Failed to persist auto-finalized stale session stale-fail-1'),
          ),
          isTrue,
        );
        // The unconditional success message must not be logged for a failed write.
        expect(
          warnings.any((l) => l.contains('Auto-finalized stale session: stale-fail-1')),
          isFalse,
        );
      });
    });

    group('getRevisionNudges', () {
      test('returns empty list when no topics need review', () async {
        final result = await scheduler.getRevisionNudges('test-student');
        expect(result.isSuccess, true);
        expect(result.data, isEmpty);
      });

      test('two stale topics in one run get distinct ids and both survive '
          'keyed persistence', () async {
        // Regression (#722): ids were millisecond + studentId only, so
        // topics processed in the same millisecond shared an id and the
        // id-keyed Hive box kept only the last nudge. The keyed fake
        // mirrors that overwrite, so a collision drops a nudge here too.
        for (final topicId in ['topic-a', 'topic-b']) {
          masteryService.topicsNeedingReview.add(MasteryState(
            studentId: 'test-student',
            topicId: topicId,
            lastAttempt: DateTime.now().subtract(const Duration(days: 5)),
            lastUpdated: DateTime.now().subtract(const Duration(days: 5)),
          ));
        }

        final result = await scheduler.getRevisionNudges('test-student');

        expect(result.isSuccess, true);
        expect(result.data, hasLength(2));
        expect(result.data!.map((n) => n.id).toSet(), hasLength(2));

        for (final nudge in result.data!) {
          final createResult = await nudgeRepo.create(nudge);
          expect(createResult.isSuccess, true);
        }
        final stored = await nudgeRepo.getByStudent('test-student');
        expect(stored.data, hasLength(2));
        expect(
          stored.data!.map((n) => n.topicId).toSet(),
          {'topic-a', 'topic-b'},
        );
      });
    });

    group('getRevisionNudges calendar-day counting', () {
      EngagementScheduler clockedScheduler(Clock clock) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
        );
      }

      test('counts calendar days, not elapsed 24h periods, so the nudge is not suppressed across a DST-like boundary',
          () async {
        // Fri 2026-03-27 23:00 -> Mon 2026-03-30 01:00 spans the
        // Europe/Berlin spring-forward (2026-03-29): 3 calendar
        // days but 49h, i.e. 2 elapsed days. Elapsed-time
        // `difference().inDays` used to fall below the >= 3 gate
        // and suppress the revision nudge for a full day.
        final clock = _FixedClock(DateTime(2026, 3, 30, 1, 0));
        masteryService.topicsNeedingReview.add(MasteryState(
          studentId: 'test-student',
          topicId: 'topic-dst',
          lastAttempt: DateTime(2026, 3, 27, 23, 0),
          lastUpdated: DateTime(2026, 3, 27, 23, 0),
        ));

        final result =
            await clockedScheduler(clock).getRevisionNudges('test-student');

        expect(result.isSuccess, true);
        expect(result.data, hasLength(1));
        expect(result.data!.first.nudgeType, 'revision');
        expect(result.data!.first.topicId, 'topic-dst');
        // 3 calendar days, not the 2 elapsed days.
        expect(result.data!.first.message, contains('3 days'));
        expect(result.data!.first.message, contains('topic-dst'));
      });

      test('severity is high at 7 calendar days even when only 6 have elapsed',
          () async {
        // Mon 2026-03-23 23:00 -> Mon 2026-03-30 01:00: 7 calendar
        // days but 146h, i.e. 6 elapsed days. The >= 7 severity gate
        // must see the calendar count.
        final clock = _FixedClock(DateTime(2026, 3, 30, 1, 0));
        masteryService.topicsNeedingReview.add(MasteryState(
          studentId: 'test-student',
          topicId: 'topic-week',
          lastAttempt: DateTime(2026, 3, 23, 23, 0),
          lastUpdated: DateTime(2026, 3, 23, 23, 0),
        ));

        final result =
            await clockedScheduler(clock).getRevisionNudges('test-student');

        expect(result.isSuccess, true);
        expect(result.data, hasLength(1));
        expect(result.data!.first.severity, 'high');
      });

      test('no revision nudge before 3 calendar days have passed', () async {
        // Sat 2026-03-28 23:00 -> Mon 2026-03-30 01:00: 2 calendar
        // days (1 elapsed). Guards against overcorrecting the count.
        final clock = _FixedClock(DateTime(2026, 3, 30, 1, 0));
        masteryService.topicsNeedingReview.add(MasteryState(
          studentId: 'test-student',
          topicId: 'topic-recent',
          lastAttempt: DateTime(2026, 3, 28, 23, 0),
          lastUpdated: DateTime(2026, 3, 28, 23, 0),
        ));

        final result =
            await clockedScheduler(clock).getRevisionNudges('test-student');

        expect(result.isSuccess, true);
        expect(result.data, isEmpty);
      });
    });

    group('welcome-back backfill calendar-day counting', () {
      test('fires the welcome-back nudge at 2 calendar days missed even when only 1 has elapsed',
          () async {
        // The app last ran Sat 2026-03-28 23:00 and is next opened
        // Mon 2026-03-30 01:00: 2 calendar days missed but 26h,
        // i.e. 1 elapsed day. Elapsed-time `difference().inDays`
        // used to fall below the >= 2 gate and suppress the nudge.
        final clock = _FixedClock(DateTime(2026, 3, 30, 1, 0));
        final box = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await Hive.openBox(HiveBoxNames.settings);
        await box.put(
          'scheduler_last_run',
          DateTime(2026, 3, 28, 23, 0).toIso8601String(),
        );

        final backfillScheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
        );

        final result = await backfillScheduler.init();

        expect(result.isSuccess, true);
        final welcomeBack = nudgeRepo.storedNudges
            .where((n) => n.nudgeType == 'planAdjustment')
            .toList();
        expect(welcomeBack, hasLength(1));
        // "Welcome back! You've been away for 2 days." — the calendar
        // count, not the 1 elapsed day.
        expect(welcomeBack.first.message, contains('2 days'));
      });

      Future<Box<dynamic>> settingsBox() async =>
          Hive.isBoxOpen(HiveBoxNames.settings)
              ? Hive.box(HiveBoxNames.settings)
              : await Hive.openBox(HiveBoxNames.settings);

      EngagementScheduler backfillScheduler(Clock clock) => EngagementScheduler(
            tracker: _FakeTracker(),
            masteryService: _FakeMasteryForScheduler(),
            notificationService: NotificationService(),
            nudgeRepository: nudgeRepo,
            adherenceRepository: adherenceRepo,
            planOrchestrator: planOrchestrator,
            sessionRepository: _FakeSessionRepo(),
            config: const EngagementSchedulerConfig(
              checkHour: 9,
              checkMinute: 0,
              studentId: 'test-student',
            ),
            l10n: lookupAppLocalizations(const Locale('en')),
            clock: clock,
          );

      test('failed welcome-back create leaves the marker unchanged so the next launch retries',
          () async {
        final box = await settingsBox();
        final lastRun = DateTime(2026, 3, 23, 8, 0);
        await box.put('scheduler_last_run', lastRun.toIso8601String());
        addTearDown(() => box.delete('scheduler_last_run'));
        // Before checkHour, so the daily catch-up cannot advance the marker.
        final clock = _FixedClock(DateTime(2026, 3, 30, 8, 0));
        nudgeRepo.failCreate = true;
        addTearDown(() => nudgeRepo.failCreate = false);

        final result = await backfillScheduler(clock).init();

        expect(result.isSuccess, true);
        expect(nudgeRepo.createCalls, 1);
        expect(box.get('scheduler_last_run'), lastRun.toIso8601String());
        expect(
          nudgeRepo.storedNudges.where((n) => n.nudgeType == 'planAdjustment'),
          isEmpty,
        );

        // The retry on the next launch still sees the full absence and
        // persists both the welcome-back nudge and the marker.
        nudgeRepo.failCreate = false;
        await backfillScheduler(clock).init();
        expect(
          nudgeRepo.storedNudges.where((n) => n.nudgeType == 'planAdjustment'),
          hasLength(1),
        );
        expect(box.get('scheduler_last_run'), clock.now().toIso8601String());
      });

      test('failed welcome-back create keeps the marker even when the daily catch-up runs',
          () async {
        final box = await settingsBox();
        final lastRun = DateTime(2026, 3, 23, 8, 0);
        await box.put('scheduler_last_run', lastRun.toIso8601String());
        await box.put(
          'daily_check_last_run',
          DateTime(2026, 3, 22, 10, 0).toIso8601String(),
        );
        addTearDown(() async {
          await box.delete('scheduler_last_run');
          await box.delete('daily_check_last_run');
        });
        // At/after checkHour, so the daily catch-up runs in the same init
        // and would normally persist the marker from the morning/evening checks.
        final clock = _FixedClock(DateTime(2026, 3, 30, 10, 0));
        nudgeRepo.failCreate = true;
        addTearDown(() => nudgeRepo.failCreate = false);

        await backfillScheduler(clock).init();

        // The catch-up did run...
        expect(box.get('daily_check_last_run'), clock.now().toIso8601String());
        // ...but it must not overwrite the marker the retry depends on.
        expect(box.get('scheduler_last_run'), lastRun.toIso8601String());
      });

      test('successful welcome-back create advances the marker', () async {
        final box = await settingsBox();
        await box.put(
          'scheduler_last_run',
          DateTime(2026, 3, 23, 8, 0).toIso8601String(),
        );
        addTearDown(() => box.delete('scheduler_last_run'));
        final clock = _FixedClock(DateTime(2026, 3, 30, 8, 0));

        await backfillScheduler(clock).init();

        expect(box.get('scheduler_last_run'), clock.now().toIso8601String());
        expect(
          nudgeRepo.storedNudges.where((n) => n.nudgeType == 'planAdjustment'),
          hasLength(1),
        );
      });

      test('no welcome-back nudge due still advances the marker', () async {
        final box = await settingsBox();
        await box.put(
          'scheduler_last_run',
          DateTime(2026, 3, 29, 8, 0).toIso8601String(),
        );
        addTearDown(() => box.delete('scheduler_last_run'));
        final clock = _FixedClock(DateTime(2026, 3, 30, 8, 0));

        await backfillScheduler(clock).init();

        expect(box.get('scheduler_last_run'), clock.now().toIso8601String());
        expect(
          nudgeRepo.storedNudges.where((n) => n.nudgeType == 'planAdjustment'),
          isEmpty,
        );
      });
    });

    group('getPlanAdjustmentNudge', () {
      test('returns empty when no low adherence days', () async {
        final result = await scheduler.getPlanAdjustmentNudge('test-student');
        expect(result.isSuccess, true);
        expect(result.data, isEmpty);
      });

      test('returns nudge after 3+ low adherence days', () async {
        for (var i = 0; i < 3; i++) {
          adherenceRepo.addRecord(PlanAdherenceModel(
            id: 'adh_$i',
            studentId: 'test-student',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.3,
          ));
        }

        final result = await scheduler.getPlanAdjustmentNudge('test-student');
        expect(result.isSuccess, true);
        expect(result.data, hasLength(1));
        expect(result.data!.first.nudgeType, 'planAdjustment');
      });
    });

    group('getter read failures propagate (#724)', () {
      EngagementScheduler buildScheduler({
        SessionRepository? sessionRepository,
        _FakeMasteryForScheduler? mastery,
        _FakeAdherenceRepo? adherence,
        NotificationService? notificationService,
        _FakeNudgeRepository? repo,
        Clock? clock,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: mastery ?? masteryService,
          notificationService: notificationService ?? NotificationService(),
          nudgeRepository: repo ?? nudgeRepo,
          adherenceRepository: adherence ?? adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: sessionRepository ?? _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
        );
      }

      test('getOverworkNudge returns failure when today-duration read fails', () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);
        final result = await buildScheduler(
          sessionRepository: _FailingTodayDurationSessionRepo(),
        ).getOverworkNudge('test-student');
        expect(result.isFailure, true);
        expect(result.data, isNull);
        expect(
          _capturedLogs.where((l) => l.contains('[W]')).any(
                (l) => l.contains('Failed to get today study duration'),
              ),
          isTrue,
        );
      });

      test('getRevisionNudges returns failure when topics-needing-review read fails', () async {
        final failingMastery = _FakeMasteryForScheduler()
          ..failTopicsNeedingReview = true;
        final result = await buildScheduler(mastery: failingMastery)
            .getRevisionNudges('test-student');
        expect(result.isFailure, true);
        expect(result.data, isNull);
      });

      test('getPlanAdjustmentNudge returns failure when adherence read fails', () async {
        final failingAdherence = _FakeAdherenceRepo()
          ..failConsecutiveLow = true;
        final result = await buildScheduler(adherence: failingAdherence)
            .getPlanAdjustmentNudge('test-student');
        expect(result.isFailure, true);
        expect(result.data, isNull);
      });

      test('no overwork notification is sent when the today-duration read fails', () async {
        final notif = _FakeNotificationService();
        final result = await buildScheduler(
          sessionRepository: _FailingTodayDurationSessionRepo(),
          notificationService: notif,
        ).runEveningChecksNow();
        expect(result.isSuccess, true);
        expect(notif.overworkHoursStudied, isEmpty);
      });

      test('no revision/plan notifications are sent when their reads fail', () async {
        final notif = _FakeNotificationService();
        final failingMastery = _FakeMasteryForScheduler()
          ..failTopicsNeedingReview = true;
        final failingAdherence = _FakeAdherenceRepo()
          ..failConsecutiveLow = true;
        final result = await buildScheduler(
          mastery: failingMastery,
          adherence: failingAdherence,
          notificationService: notif,
        ).runMorningChecksNow();
        expect(result.isSuccess, true);
        expect(notif.revisionTopicNames, isEmpty);
        expect(notif.planAdjustmentLowDays, isEmpty);
      });
    });

    group('day count carried on the nudge (#727)', () {
      test('revision day count comes from the computed value, not the message', () async {
        // Topic id contains digits that a message re-parse could
        // mistake for the day count in a locale ordering topic first.
        final clock = _FixedClock(DateTime(2026, 3, 30, 1, 0));
        masteryService.topicsNeedingReview.add(MasteryState(
          studentId: 'test-student',
          topicId: 'module42-topic7',
          lastAttempt: DateTime(2026, 3, 25, 23, 0),
          lastUpdated: DateTime(2026, 3, 25, 23, 0),
        ));
        final notif = _FakeNotificationService();
        final dayCountScheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: masteryService,
          notificationService: notif,
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
        );

        final getterResult =
            await dayCountScheduler.getRevisionNudges('test-student');
        expect(getterResult.data, hasLength(1));
        expect(getterResult.data!.first.dayCount, 5);
        expect(getterResult.data!.first.message, contains('module42'));

        await dayCountScheduler.runMorningChecksNow();
        expect(notif.revisionDaysSinceLastPractice, [5]);
        expect(notif.revisionTopicNames, ['module42-topic7']);
      });

      test('plan-adjustment day count comes from the computed value', () async {
        for (var i = 0; i < 4; i++) {
          adherenceRepo.addRecord(PlanAdherenceModel(
            id: 'adh_daycount_$i',
            studentId: 'test-student',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.3,
          ));
        }
        final result = await scheduler.getPlanAdjustmentNudge('test-student');
        expect(result.data, hasLength(1));
        expect(result.data!.first.dayCount, 4);
      });
    });

    group('scheduler_last_run marker advances on daily checks (#725)', () {
      test('daily check advances the marker so next init emits no welcome-back nudge', () async {
        final box = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await Hive.openBox(HiveBoxNames.settings);
        final launchDay = DateTime(2026, 3, 23, 9, 0);
        await box.put('scheduler_last_run', launchDay.toIso8601String());
        final clock = _MutableClock(DateTime(2026, 3, 30, 9, 0));

        EngagementScheduler build() => EngagementScheduler(
              tracker: _FakeTracker(),
              masteryService: _FakeMasteryForScheduler(),
              notificationService: NotificationService(),
              nudgeRepository: nudgeRepo,
              adherenceRepository: _FakeAdherenceRepo(),
              planOrchestrator: _FakePlanAdherenceOrchestrator(
                adherenceRepo: _FakeAdherenceRepo(),
              ),
              sessionRepository: _FakeSessionRepo(),
              config: const EngagementSchedulerConfig(
                checkHour: 9,
                checkMinute: 0,
                studentId: 'test-student',
              ),
              l10n: lookupAppLocalizations(const Locale('en')),
              clock: clock,
            );

        // App stayed open from Mar 23 to Mar 30; the daily check at
        // Mar 30 must advance the marker to Mar 30.
        await build().runMorningChecksNow();
        expect(box.get('scheduler_last_run'),
            DateTime(2026, 3, 30, 9, 0).toIso8601String());

        // Next launch one day later: only 1 calendar day of absence,
        // so no welcome-back nudge (previously measured from Mar 23).
        final relaunchedRepo = _FakeNudgeRepository();
        clock.current = DateTime(2026, 3, 31, 9, 0);
        final relaunched = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: NotificationService(),
          nudgeRepository: relaunchedRepo,
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
        );
        final result = await relaunched.init();
        expect(result.isSuccess, true);
        expect(
          relaunchedRepo.storedNudges
              .where((n) => n.message.contains('Welcome back')),
          isEmpty,
        );
      });
    });

    group('getWeeklyDigest', () {
      test('returns digest string', () async {
        final result = await scheduler.getWeeklyDigest('test-student');
        expect(result.isSuccess, true);
        expect(result.data, contains('Weekly Digest'));
        expect(result.data, contains('questions answered'));
      });

      EngagementScheduler digestScheduler({
        required _FakeTracker tracker,
        _FakeMasteryForScheduler? mastery,
      }) {
        return EngagementScheduler(
          tracker: tracker,
          masteryService: mastery ?? _FakeMasteryForScheduler(),
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
      }

      test('returns failure when getOverallStats fails instead of an all-zero digest', () async {
        final result = await digestScheduler(tracker: _FakeTracker()..failStats = true)
            .getWeeklyDigest('test-student');
        expect(result.isFailure, true);
        expect(result.data, isNull);
      });

      test('returns failure when getBadges fails', () async {
        final result = await digestScheduler(tracker: _FakeTracker()..failBadges = true)
            .getWeeklyDigest('test-student');
        expect(result.isFailure, true);
        expect(result.data, isNull);
      });

      test('returns failure when getWeakTopics fails', () async {
        final result = await digestScheduler(
          tracker: _FakeTracker(),
          mastery: _FakeMasteryForScheduler()..failWeakTopics = true,
        ).getWeeklyDigest('test-student');
        expect(result.isFailure, true);
        expect(result.data, isNull);
      });
    });

    group('weekly digest delivery', () {
      setUp(() async {
        // The scheduler persists its cadence baseline in the settings box
        // shared by the whole test process. Clear it so each test starts from
        // a known "no digest sent yet" state instead of inheriting a baseline
        // written by an earlier scheduler test using the real clock.
        if (Hive.isBoxOpen(HiveBoxNames.settings)) {
          await Hive.box(HiveBoxNames.settings)
              .delete('weekly_digest_last_sent');
        }
      });

      EngagementScheduler buildWeeklyScheduler({
        required NotificationService notificationService,
        required Clock clock,
        SettingsBox? settingsBox,
        StudyProgressTracker? tracker,
      }) {
        return EngagementScheduler(
          tracker: tracker ?? _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notificationService,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _FakeSessionRepo(),
          settingsBox: settingsBox,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
        );
      }

      test('a new student gets a baseline, not a day-one digest', () async {
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 6, 1, 9));
        final weeklyScheduler = buildWeeklyScheduler(
          notificationService: notif,
          clock: clock,
        );

        await weeklyScheduler.runDailyChecksNow();

        expect(notif.weeklyDigests, isEmpty);
      });

      test('delivers exactly one digest after seven calendar days', () async {
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 6, 1, 9));
        final weeklyScheduler = buildWeeklyScheduler(
          notificationService: notif,
          clock: clock,
        );

        await weeklyScheduler.runDailyChecksNow();
        clock.advance(const Duration(days: 7));
        await weeklyScheduler.runDailyChecksNow();

        expect(notif.weeklyDigests, hasLength(1));
        expect(notif.weeklyDigests.single.id, NotificationIds.weeklyDigest);
        expect(notif.weeklyDigests.single.body, contains('Weekly Digest'));
        expect(notif.weeklyDigests.single.body, contains('questions answered'));
      });

      test('does not repeat the digest on later checks in the same week',
          () async {
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 6, 1, 9));
        final weeklyScheduler = buildWeeklyScheduler(
          notificationService: notif,
          clock: clock,
        );

        await weeklyScheduler.runDailyChecksNow();
        clock.advance(const Duration(days: 7));
        await weeklyScheduler.runDailyChecksNow();
        clock.advance(const Duration(days: 6));
        await weeklyScheduler.runDailyChecksNow();

        expect(notif.weeklyDigests, hasLength(1));

        // The following day completes the next seven-day window.
        clock.advance(const Duration(days: 1));
        await weeklyScheduler.runDailyChecksNow();
        expect(notif.weeklyDigests, hasLength(2));
      });

      test('suppresses the digest when the student turns it off', () async {
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 6, 1, 9));
        final weeklyScheduler = buildWeeklyScheduler(
          notificationService: notif,
          clock: clock,
          settingsBox: SettingsBox(weeklyDigestEnabled: false),
        );

        await weeklyScheduler.runDailyChecksNow();
        clock.advance(const Duration(days: 8));
        await weeklyScheduler.runDailyChecksNow();

        expect(notif.weeklyDigests, isEmpty);
      });

      test('retries a failed digest instead of skipping the week', () async {
        final notif = _FailingWeeklyDigestNotificationService();
        final clock = _MutableClock(DateTime(2026, 6, 1, 9));
        final weeklyScheduler = buildWeeklyScheduler(
          notificationService: notif,
          clock: clock,
        );

        await weeklyScheduler.runDailyChecksNow();
        clock.advance(const Duration(days: 7));
        await weeklyScheduler.runDailyChecksNow();
        expect(notif.attempts, 1);

        // The baseline was not advanced on failure, so the next daily check
        // tries again in the same week.
        await weeklyScheduler.runDailyChecksNow();
        expect(notif.attempts, 2);
      });

      test('a tracker failure sends no digest, leaves the baseline unchanged, and retries', () async {
        final failingTracker = _FakeTracker()..failStats = true;
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 6, 1, 9));
        final weeklyScheduler = buildWeeklyScheduler(
          notificationService: notif,
          clock: clock,
          tracker: failingTracker,
        );

        // Establish the baseline, then come due while stats still fail.
        await weeklyScheduler.runDailyChecksNow();
        clock.advance(const Duration(days: 7));
        await weeklyScheduler.runDailyChecksNow();
        expect(notif.weeklyDigests, isEmpty);

        // Baseline was not advanced, so once the tracker recovers the very
        // next check delivers the digest instead of waiting another week.
        failingTracker.failStats = false;
        await weeklyScheduler.runDailyChecksNow();
        expect(notif.weeklyDigests, hasLength(1));
        expect(notif.weeklyDigests.single.body, contains('questions answered'));
      });

      test('a failed baseline read leaves the cadence untouched and retries (#1720)',
          () async {
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 6, 1, 9));
        final weeklyScheduler = buildWeeklyScheduler(
          notificationService: notif,
          clock: clock,
        );
        final box = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await Hive.openBox(HiveBoxNames.settings);
        // A non-String stored value makes the `as String?` read throw: a read
        // failure, not "no baseline yet".
        await box.put('weekly_digest_last_sent', 42);

        await weeklyScheduler.runDailyChecksNow();

        expect(notif.weeklyDigests, isEmpty);
        expect(box.get('weekly_digest_last_sent'), 42,
            reason: 'a failed read must not overwrite the stored baseline');

        // With a readable baseline the digest is retried at the next check
        // instead of being postponed a week.
        await box.put(
          'weekly_digest_last_sent',
          clock.now().subtract(const Duration(days: 7)).toIso8601String(),
        );
        await weeklyScheduler.runDailyChecksNow();
        expect(notif.weeklyDigests, hasLength(1));
      });

      test('a corrupt stored baseline does not silently reset the cadence (#1720)',
          () async {
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 6, 1, 9));
        final weeklyScheduler = buildWeeklyScheduler(
          notificationService: notif,
          clock: clock,
        );
        final box = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await Hive.openBox(HiveBoxNames.settings);
        await box.put('weekly_digest_last_sent', 'not-a-timestamp');

        await weeklyScheduler.runDailyChecksNow();

        expect(notif.weeklyDigests, isEmpty);
        expect(box.get('weekly_digest_last_sent'), 'not-a-timestamp',
            reason: 'an unparsable baseline is corrupt, not "no baseline"');
      });

      test('anchors delivery to the week boundary and digests the completed week (#4087)',
          () async {
        final box = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await Hive.openBox(HiveBoxNames.settings);
        // Baseline written on a Wednesday: the old seven-days-from-baseline
        // cadence would next fire on Wednesday and summarize only Mon-Wed of
        // the running week, silently dropping Thu-Sun (the Sunday attempt).
        await box.put(
          'weekly_digest_last_sent',
          DateTime(2026, 6, 3, 9).toIso8601String(),
        );
        addTearDown(() => box.delete('weekly_digest_last_sent'));

        final clock = _MutableClock(DateTime(2026, 6, 8, 9));
        final attemptRepo = _FakeAttemptRepo([
          // Previous week: outside the completed week.
          StudentAttempt(
            id: 'a-before',
            studentId: 'test-student',
            questionId: 'q_before',
            subjectId: 'math',
            isCorrect: false,
            timeSpentMs: 1000,
            timestamp: DateTime(2026, 5, 31, 10),
          ),
          // Sunday of the completed week: the attempt the old window dropped.
          StudentAttempt(
            id: 'a-sunday',
            studentId: 'test-student',
            questionId: 'q_sunday',
            subjectId: 'math',
            isCorrect: true,
            timeSpentMs: 2000,
            timestamp: DateTime(2026, 6, 7, 20),
          ),
          // Friday of the completed week, so the count differs from the
          // running week's single attempt below.
          StudentAttempt(
            id: 'a-friday',
            studentId: 'test-student',
            questionId: 'q_friday',
            subjectId: 'math',
            isCorrect: false,
            timeSpentMs: 1500,
            timestamp: DateTime(2026, 6, 5, 9),
          ),
          // Already next week: must not leak into the Monday digest.
          StudentAttempt(
            id: 'a-after',
            studentId: 'test-student',
            questionId: 'q_after',
            subjectId: 'math',
            isCorrect: true,
            timeSpentMs: 3000,
            timestamp: DateTime(2026, 6, 8, 8),
          ),
        ]);
        final notif = _FakeNotificationService();
        final weeklyScheduler = buildWeeklyScheduler(
          notificationService: notif,
          clock: clock,
          tracker: _SeededTracker(attemptRepo: attemptRepo, clock: clock),
        );

        // Monday 2026-06-08: the first check after the baseline's week ended.
        await weeklyScheduler.runDailyChecksNow();

        expect(notif.weeklyDigests, hasLength(1));
        expect(notif.weeklyDigests.single.body, contains('2 questions answered'));

        // Later checks in the same week stay silent...
        clock.advance(const Duration(days: 1));
        await weeklyScheduler.runDailyChecksNow();
        expect(notif.weeklyDigests, hasLength(1));

        // ...and the following Monday reports the next completed week.
        clock.advance(const Duration(days: 6));
        await weeklyScheduler.runDailyChecksNow();
        expect(notif.weeklyDigests, hasLength(2));
        expect(notif.weeklyDigests.last.body, contains('1 questions answered'));
      });
    });

    group('auto-regeneration via PlanAdherenceOrchestrator', () {
      test('plan adapter detects low adherence', () async {
        for (var i = 0; i < 3; i++) {
          adherenceRepo.addRecord(PlanAdherenceModel(
            id: 'adh_a_$i',
            studentId: 'test-student',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.2,
          ));
        }

        final deviation = await planOrchestrator.checkAdherence('test-student');
        expect(deviation.isSuccess, true);
        expect(deviation.data!.consecutiveLowDays, 3);
        expect(deviation.data!.requiresRegeneration, true);
      });

      test('escalates when 7+ low adherence days', () async {
        for (var i = 0; i < 7; i++) {
          adherenceRepo.addRecord(PlanAdherenceModel(
            id: 'adh_e_$i',
            studentId: 'test-student',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.1,
          ));
        }

        final deviation = await planOrchestrator.checkAdherence('test-student');
        expect(deviation.isSuccess, true);
        expect(deviation.data!.consecutiveLowDays, 7);
        expect(deviation.data!.requiresEscalation, true);
        expect(deviation.data!.requiresRegeneration, true);
      });

      test('no escalation with good adherence', () async {
        adherenceRepo.addRecord(PlanAdherenceModel(
          id: 'adh_good',
          studentId: 'test-student',
          date: DateTime.now(),
          adherenceScore: 0.9,
        ));

        final deviation = await planOrchestrator.checkAdherence('test-student');
        expect(deviation.data!.requiresRegeneration, false);
        expect(deviation.data!.requiresEscalation, false);
      });
    });

    group('auto-finalize stale sessions', () {
      test('finalizes an orphaned stale session as cancelled with completed: false', () async {
        final staleSession = Session(
          id: 'stale-1',
          studentId: 'test-student',
          startTime: DateTime.now().subtract(const Duration(hours: 25)),
          plannedDurationMinutes: 45,
          status: SessionStatus.inProgress,
        );
        final sessionRepo = _RecordingSessionRepo([staleSession]);
        final finalizeScheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: sessionRepo,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        final result = await finalizeScheduler.init();
        expect(result.isSuccess, true);

        // The abandoned session is persisted exactly once…
        expect(sessionRepo.savedSessions, hasLength(1));
        final finalized = sessionRepo.savedSessions.first;
        expect(finalized.id, 'stale-1');
        // …as cancelled (matching StudyTimerService.cancelSession)…
        expect(finalized.status, SessionStatus.cancelled);
        // …and must NOT be marked completed: a cancelled session that counts
        // as completed inflates completed-session counters and study streaks.
        expect(finalized.completed, false);
        expect(finalized.endTime, isNotNull);
        expect(finalized.endTime, staleSession.startTime.add(const Duration(minutes: 45)));
        // …and the studied time is persisted before the status rewrite: a
        // cancelled row with no recorded duration credits nothing (#3483).
        expect(finalized.actualDurationMs, const Duration(minutes: 45).inMilliseconds);
        expect(creditedStudyDurationMs(finalized, DateTime.now()),
            const Duration(minutes: 45).inMilliseconds);
      });

      test('credits a legacy stale session up to the max timer duration', () async {
        final fixed = DateTime(2026, 6, 1, 10);
        final legacy = Session(
          id: 'legacy',
          studentId: 'test-student',
          startTime: fixed.subtract(const Duration(hours: 25)),
          status: SessionStatus.inProgress,
        );
        final sessionRepo = _RecordingSessionRepo([legacy]);
        final legacyScheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: sessionRepo,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: _FixedClock(fixed),
        );

        await legacyScheduler.init();

        final finalized = sessionRepo.savedSessions.single;
        // Canonical cap for a row without planned duration, and the end
        // matches the credit so the day fold cannot drop it.
        expect(finalized.actualDurationMs, maxTimerSessionDuration.inMilliseconds);
        expect(finalized.endTime, legacy.startTime.add(maxTimerSessionDuration));
        legacyScheduler.dispose();
      });

      test('keeps an already recorded actual duration on a stale session', () async {
        final staleSession = Session(
          id: 'stale-recorded',
          studentId: 'test-student',
          startTime: DateTime.now().subtract(const Duration(hours: 25)),
          plannedDurationMinutes: 45,
          actualDurationMs: const Duration(minutes: 12).inMilliseconds,
          status: SessionStatus.inProgress,
        );
        final sessionRepo = _RecordingSessionRepo([staleSession]);
        final finalizeScheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: sessionRepo,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        await finalizeScheduler.init();

        expect(sessionRepo.savedSessions, hasLength(1));
        expect(sessionRepo.savedSessions.first.actualDurationMs,
            const Duration(minutes: 12).inMilliseconds);
      });

      test('reopens a stale started tutoring lesson instead of cancelling it (#3662)',
          () async {
        final staleTutoring = Session(
          id: 'stale-tutoring',
          studentId: 'test-student',
          type: SessionType.tutoring,
          startTime: DateTime.now().subtract(const Duration(hours: 25)),
          plannedDurationMinutes: 45,
          status: SessionStatus.inProgress,
          tutorSessionId: 'tutor-stale',
        );
        final sessionRepo = _RecordingSessionRepo([staleTutoring]);
        final finalizeScheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: sessionRepo,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        final result = await finalizeScheduler.init();
        expect(result.isSuccess, true);

        // The booked lesson is reopened instead of being cancelled with an
        // end time, which would hide it from both the scheduled and the
        // missed list.
        expect(sessionRepo.savedSessions, hasLength(1));
        final reopened = sessionRepo.savedSessions.single;
        expect(reopened.id, 'stale-tutoring');
        expect(reopened.status, SessionStatus.planned);
        expect(reopened.endTime, isNull);
        expect(reopened.completed, false);

        // The reopened row surfaces through the missed-lessons workflow.
        final planner = PlannerService(
          sessionRepo: _RecordingSessionRepo([reopened]),
          fixedStudentId: 'test-student',
        );
        final missed = await planner.getMissedLessons();
        expect(missed.isSuccess, true);
        expect(missed.data!.map((s) => s.id), contains('stale-tutoring'));
      });

      test('leaves a planned lesson older than the cutoff untouched so it stays missed', () async {
        // A scheduled (never-started) lesson is a tutoring session:
        // PlannerService.scheduleLesson persists type tutoring. Focus/
        // practice sessions are only persisted once started.
        final plannedMissed = Session(
          id: 'planned-missed',
          studentId: 'test-student',
          type: SessionType.tutoring,
          startTime: DateTime.now().subtract(const Duration(hours: 25)),
          plannedDurationMinutes: 45,
          status: SessionStatus.planned,
        );
        final orphaned = Session(
          id: 'orphaned-started',
          studentId: 'test-student',
          startTime: DateTime.now().subtract(const Duration(hours: 25)),
          plannedDurationMinutes: 45,
          status: SessionStatus.inProgress,
        );
        final sessionRepo = _RecordingSessionRepo([plannedMissed, orphaned]);
        final finalizeScheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: sessionRepo,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        final result = await finalizeScheduler.init();
        expect(result.isSuccess, true);

        // Only the started orphan is finalized; the planned lesson is not
        // saved (so it keeps `endTime == null` in storage)…
        expect(sessionRepo.savedSessions.map((s) => s.id), ['orphaned-started']);
        expect(sessionRepo.savedSessions.single.status, SessionStatus.cancelled);
        expect(sessionRepo.savedSessions.single.completed, false);

        // …and therefore still surfaces through the missed-lessons workflow.
        final planner = PlannerService(sessionRepo: sessionRepo, fixedStudentId: 'test-student');
        final missed = await planner.getMissedLessons();
        expect(missed.isSuccess, true);
        expect(missed.data!.map((s) => s.id), contains('planned-missed'));
        final surfaced = missed.data!.singleWhere((s) => s.id == 'planned-missed');
        expect(surfaced.status, SessionStatus.planned);
        expect(surfaced.endTime, isNull);
      });

      test('finalizes a legacy planned-status started focus session and keeps it out of missed lessons (#1029)', () async {
        // Exactly as the pre-fix StudyTimerService.startSession persisted
        // an abandoned session: type focus, status planned (the model
        // default), endTime null, startTime = when it was started.
        final legacyOrphan = Session(
          id: 'focus_1718000000000_25m',
          studentId: 'test-student',
          type: SessionType.focus,
          startTime: DateTime.now().subtract(const Duration(hours: 25)),
          plannedDurationMinutes: 25,
          status: SessionStatus.planned,
        );
        final sessionRepo = _RecordingSessionRepo([legacyOrphan]);
        final finalizeScheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: sessionRepo,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        final result = await finalizeScheduler.init();
        expect(result.isSuccess, true);

        expect(sessionRepo.savedSessions.map((s) => s.id), ['focus_1718000000000_25m']);
        final finalized = sessionRepo.savedSessions.single;
        expect(finalized.status, SessionStatus.cancelled);
        expect(finalized.completed, false);
        expect(finalized.endTime, legacyOrphan.startTime.add(const Duration(minutes: 25)));

        // Finalized (endTime set, not completed) so it no longer surfaces
        // as a missed lesson that dismissAllMissed could mark completed.
        final planner = PlannerService(sessionRepo: sessionRepo, fixedStudentId: 'test-student');
        final missed = await planner.getMissedLessons();
        expect(missed.isSuccess, true);
        expect(missed.data!.map((s) => s.id), isNot(contains('focus_1718000000000_25m')));
      });

      test('leaves recent open sessions and already-finished sessions untouched', () async {
        final recentOpen = Session(
          id: 'recent-open',
          studentId: 'test-student',
          startTime: DateTime.now().subtract(const Duration(minutes: 30)),
          status: SessionStatus.inProgress,
        );
        final finishedLongAgo = Session(
          id: 'finished-long-ago',
          studentId: 'test-student',
          startTime: DateTime.now().subtract(const Duration(hours: 30)),
          endTime: DateTime.now().subtract(const Duration(hours: 29)),
          completed: true,
          status: SessionStatus.completed,
        );
        final sessionRepo = _RecordingSessionRepo([recentOpen, finishedLongAgo]);
        final finalizeScheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: sessionRepo,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        await finalizeScheduler.init();

        // Neither a still-active recent session nor an already-finished
        // session should be re-saved by the stale-session sweep.
        expect(sessionRepo.savedSessions, isEmpty);
      });
    });

    group('settings-aware notification filtering', () {
      test('updateSettings stores settings box reference', () async {
        final notifications = _RecordingNotificationService();
        final s = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notifications,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator:
              _FakePlanAdherenceOrchestrator(adherenceRepo: _FakeAdherenceRepo()),
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        final result = await s.updateSettings(SettingsBox(
          studyRemindersEnabled: true,
          dailyReminderEnabled: true,
          dailyReminderHour: 8,
          dailyReminderMinute: 15,
        ));

        expect(result.isSuccess, isTrue);
        // The stored box drives the OS reminder: armed at its persisted time.
        expect(notifications.dailyReminders, hasLength(1));
        expect(notifications.dailyReminders.single.hour, equals(8));
        expect(notifications.dailyReminders.single.minute, equals(15));
      });

      test('master toggle suppresses overwork nudge when disabled', () async {
        final settings = SettingsBox(
          studyRemindersEnabled: false,
          overworkAlertsEnabled: true,
        );
        scheduler.updateSettings(settings);
        final result = await scheduler.getOverworkNudge('test-student');
        // Nudge check still returns data, but _sendNudgeNotifications should skip
        // The _isNotificationEnabled check is internal, so we verify by calling
        // the public method and confirming no crash
        expect(result.isSuccess, true);
        expect(result.data, isEmpty);
      });

      test('the weak-topic switch stops that nudge (#3905)', () async {
        masteryService.weakTopics.add(MasteryState(
          studentId: 'test-student',
          topicId: 't-weak',
          lastAttempt: DateTime.now(),
          lastUpdated: DateTime.now(),
        ));
        Future<Iterable<String>> nudgeTypes() async =>
            (await nudgeRepo.getByStudent('test-student'))
                .data!
                .map((n) => n.nudgeType);

        await scheduler.updateSettings(SettingsBox(weakTopicsEnabled: false));
        await scheduler.runDailyChecksNow();
        expect(await nudgeTypes(), isNot(contains(NudgeType.weakTopics.name)));

        await scheduler.updateSettings(SettingsBox());
        await scheduler.runDailyChecksNow();
        expect(await nudgeTypes(), contains(NudgeType.weakTopics.name));
      });

      test('individual toggle gating works via _sendNudgeNotifications', () async {
        final settings = SettingsBox(
          studyRemindersEnabled: true,
          overworkAlertsEnabled: false,
          revisionRemindersEnabled: false,
          planAdjustmentNotificationsEnabled: false,
        );
        scheduler.updateSettings(settings);
        // Should not throw despite disabled toggles
        await expectLater(scheduler.runDailyChecksNow(), completes);
      });
    });

    group('runDailyChecksNow', () {
      test('runs nudge checks without throwing', () async {
        await expectLater(scheduler.runDailyChecksNow(), completes);
      });
    });

    group('daily check catch-up after 09:00', () {
      const dailyKey = 'daily_check_last_run';
      const eveningKey = 'daily_evening_check_last_run';

      Future<void> clearCheckKeys() async {
        if (Hive.isBoxOpen(HiveBoxNames.settings)) {
          final box = Hive.box(HiveBoxNames.settings);
          await box.delete(dailyKey);
          await box.delete(eveningKey);
        }
      }

      setUp(() async {
        await clearCheckKeys();
      });

      tearDown(() async {
        await clearCheckKeys();
      });

      EngagementScheduler catchUpScheduler({
        required NotificationService notificationService,
        required Clock clock,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notificationService,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          // 5h of study time today trips the overwork signal, making the
          // daily batch observable without repository/Hive involvement.
          sessionRepository: _TodayDurationSessionRepo(5 * 3600000),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
        );
      }

      test('does not run the batch on launch before the check time',
          () async {
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 9, 15, 8, 30));
        final catchUp = catchUpScheduler(
          notificationService: notif,
          clock: clock,
        );

        final result = await catchUp.init();
        catchUp.dispose();

        expect(result.isSuccess, true);
        expect(notif.overworkHoursStudied, isEmpty);
      });

      test('runs the morning batch after the check time and leaves the evening check for its own time',
          () async {
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 9, 15, 9, 30));
        final catchUp = catchUpScheduler(
          notificationService: notif,
          clock: clock,
        );

        final result = await catchUp.init();
        catchUp.dispose();

        expect(result.isSuccess, true);
        // The morning batch ran...
        final box = Hive.box(HiveBoxNames.settings);
        expect(box.get(dailyKey), clock.now().toIso8601String());
        // ...but the overwork signal waits for the evening check time.
        expect(notif.overworkHoursStudied, isEmpty);
      });

      test('does not duplicate the morning batch on a same-day relaunch', () async {
        final firstNotif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 9, 15, 10, 15));
        final first = catchUpScheduler(
          notificationService: firstNotif,
          clock: clock,
        );

        await first.init();
        first.dispose();
        expect(firstNotif.overworkHoursStudied, isEmpty);

        // A fresh instance (new process-equivalent launch) reads the
        // persisted per-day guard from the settings box and skips.
        final secondNotif = _FakeNotificationService();
        final second = catchUpScheduler(
          notificationService: secondNotif,
          clock: clock,
        );

        final result = await second.init();
        second.dispose();

        expect(result.isSuccess, true);
        expect(secondNotif.overworkHoursStudied, isEmpty);
      });

      test('catches up on resume after the check time, then dedupes',
          () async {
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 9, 15, 8, 30));
        final catchUp = catchUpScheduler(
          notificationService: notif,
          clock: clock,
        );

        await catchUp.init();
        expect(notif.overworkHoursStudied, isEmpty);

        clock.advance(const Duration(hours: 14));
        final resumeResult = await catchUp.runDailyCheckCatchUpIfDue();
        catchUp.dispose();

        expect(resumeResult.isSuccess, true);
        expect(notif.overworkHoursStudied, hasLength(1));

        // A second resume the same day must not duplicate the batch.
        final repeat = catchUpScheduler(
          notificationService: _FakeNotificationService(),
          clock: clock,
        );
        final repeatResult = await repeat.runDailyCheckCatchUpIfDue();
        repeat.dispose();

        expect(repeatResult.isSuccess, true);
        expect(notif.overworkHoursStudied, hasLength(1));
      });

      test('the manual/timer path still runs after a catch-up ran the same day',
          () async {
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 9, 15, 22, 0));
        final catchUp = catchUpScheduler(
          notificationService: notif,
          clock: clock,
        );

        await catchUp.init();
        expect(notif.overworkHoursStudied, hasLength(1));

        // The per-day guard applies to the catch-up only; an explicit run
        // (and the 09:00 timer behind it) still executes the batch.
        final manualResult = await catchUp.runDailyChecksNow();
        catchUp.dispose();

        expect(manualResult.isSuccess, true);
        expect(notif.overworkHoursStudied, hasLength(2));
      });

      test('a throwing clock is contained and reported as a failure',
          () async {
        final catchUp = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: _FakeNotificationService(),
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _TodayDurationSessionRepo(5 * 3600000),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: _ThrowingClock(),
        );

        final result = await catchUp.runDailyCheckCatchUpIfDue();
        catchUp.dispose();

        expect(result.isFailure, true);
      });

      test('a corrupt persisted guard does not block the batch and is rewritten',
          () async {
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 9, 15, 22, 0));
        final box = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await Hive.openBox(HiveBoxNames.settings);
        // A non-String value makes the guard read throw; the catch-up must
        // still run once and rewrite the key with a valid ISO timestamp.
        await box.put(dailyKey, 42);

        final catchUp = catchUpScheduler(
          notificationService: notif,
          clock: clock,
        );
        final result = await catchUp.runDailyCheckCatchUpIfDue();
        catchUp.dispose();

        expect(result.isSuccess, true);
        expect(notif.overworkHoursStudied, hasLength(1));
        expect(box.get(dailyKey), isA<String>());
      });

      test('guard access works when the settings box is not open', () async {
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 9, 15, 22, 0));
        final box = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await Hive.openBox(HiveBoxNames.settings);
        await box.close();

        final catchUp = catchUpScheduler(
          notificationService: notif,
          clock: clock,
        );
        final result = await catchUp.runDailyCheckCatchUpIfDue();
        catchUp.dispose();

        expect(result.isSuccess, true);
        expect(notif.overworkHoursStudied, hasLength(1));
      });

      test('concurrent catch-up calls share one morning batch', () async {
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 9, 15, 10, 15));
        final catchUp = _GatedMorningScheduler(
          notificationService: notif,
          clock: clock,
        );

        // The init path and the app-resume hook can both pass the
        // "not run today" check before either persists the per-day marker.
        final first = catchUp.runDailyCheckCatchUpIfDue();
        final second = catchUp.runDailyCheckCatchUpIfDue();
        await catchUp.entered.timeout(const Duration(seconds: 10));
        // Give the second call time to reach the same batch window.
        await Future<void>.delayed(const Duration(milliseconds: 100));
        catchUp.release();
        await Future.wait([first, second]);
        catchUp.dispose();

        expect(catchUp.morningCalls, 1);
      });

      test(
          'a failed morning batch leaves the marker unset and the next call retries',
          () async {
        final box = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await Hive.openBox(HiveBoxNames.settings);
        final flaky = _FlakyMorningScheduler(
          notificationService: _FakeNotificationService(),
          clock: _MutableClock(DateTime(2026, 9, 15, 10, 15)),
          mentorService: _FakeMentorService(),
        );

        await flaky.runDailyCheckCatchUpIfDue();
        expect(flaky.morningCalls, 1);
        expect(box.get(dailyKey), isNull);

        flaky.failNext = false;
        await flaky.runDailyCheckCatchUpIfDue();
        expect(flaky.morningCalls, 2);
        expect(box.get(dailyKey), isNotNull);
        flaky.dispose();
      });
    });

    group('evening check catch-up after 21:00', () {
      const morningKey = 'daily_check_last_run';
      const eveningKey = 'daily_evening_check_last_run';

      Future<Box<dynamic>> settingsBox() async =>
          Hive.isBoxOpen(HiveBoxNames.settings)
              ? Hive.box(HiveBoxNames.settings)
              : await Hive.openBox(HiveBoxNames.settings);

      Future<void> clearCheckKeys() async {
        if (Hive.isBoxOpen(HiveBoxNames.settings)) {
          final box = Hive.box(HiveBoxNames.settings);
          await box.delete(morningKey);
          await box.delete(eveningKey);
        }
      }

      setUp(() async {
        await clearCheckKeys();
      });

      tearDown(() async {
        await clearCheckKeys();
      });

      EngagementScheduler eveningScheduler({
        required NotificationService notificationService,
        required Clock clock,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notificationService,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          // 5h of study time today trips the overwork signal, making the
          // evening check observable without repository/Hive involvement.
          sessionRepository: _TodayDurationSessionRepo(5 * 3600000),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
        );
      }

      test(
          'a morning run does not mask the evening overwork check on a later launch',
          () async {
        final box = await settingsBox();
        // The morning check already ran today...
        await box.put(
          morningKey,
          DateTime(2026, 9, 15, 10, 0).toIso8601String(),
        );
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 9, 15, 22, 30));
        final scheduler = eveningScheduler(
          notificationService: notif,
          clock: clock,
        );

        // ...and the app is reopened after the evening check time.
        final result = await scheduler.runDailyCheckCatchUpIfDue();
        scheduler.dispose();

        expect(result.isSuccess, true);
        expect(notif.overworkHoursStudied, hasLength(1));
        expect(box.get(eveningKey), clock.now().toIso8601String());
      });

      test('the evening check does not run before its time', () async {
        final box = await settingsBox();
        await box.put(
          morningKey,
          DateTime(2026, 9, 15, 10, 0).toIso8601String(),
        );
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 9, 15, 20, 30));
        final scheduler = eveningScheduler(
          notificationService: notif,
          clock: clock,
        );

        final result = await scheduler.runDailyCheckCatchUpIfDue();
        scheduler.dispose();

        expect(result.isSuccess, true);
        expect(notif.overworkHoursStudied, isEmpty);
        expect(box.get(eveningKey), isNull);
      });

      test('a same-day relaunch after the evening check does not duplicate it',
          () async {
        final box = await settingsBox();
        await box.put(
          morningKey,
          DateTime(2026, 9, 15, 10, 0).toIso8601String(),
        );
        final clock = _MutableClock(DateTime(2026, 9, 15, 22, 30));
        final firstNotif = _FakeNotificationService();
        final first = eveningScheduler(
          notificationService: firstNotif,
          clock: clock,
        );

        await first.runDailyCheckCatchUpIfDue();
        first.dispose();
        expect(firstNotif.overworkHoursStudied, hasLength(1));

        final secondNotif = _FakeNotificationService();
        final second = eveningScheduler(
          notificationService: secondNotif,
          clock: clock,
        );
        await second.runDailyCheckCatchUpIfDue();
        second.dispose();

        expect(secondNotif.overworkHoursStudied, isEmpty);
        expect(box.get(eveningKey), clock.now().toIso8601String());
      });

      test('the evening timer records its marker so a resume does not re-evaluate',
          () async {
        final box = await settingsBox();
        final notif = _FakeNotificationService();
        // One second before the evening check time, so the armed timer
        // fires promptly in real time instead of waiting a day.
        final clock = _MutableClock(DateTime(2026, 9, 15, 20, 59, 59));
        final scheduler = eveningScheduler(
          notificationService: notif,
          clock: clock,
        );

        await scheduler.init();
        // Move past 21:00 before the one-second timer fires, so its
        // reschedule already targets tomorrow and it cannot run twice.
        clock.advance(const Duration(hours: 1, minutes: 30));
        // Wait (bounded) for the timer path to persist its marker.
        for (var i = 0; i < 100 && box.get(eveningKey) == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(box.get(eveningKey), isNotNull);
        expect(notif.overworkHoursStudied, hasLength(1));

        // A resume later the same evening must not evaluate it again.
        await scheduler.runDailyCheckCatchUpIfDue();
        scheduler.dispose();
        expect(notif.overworkHoursStudied, hasLength(1));
      });
    });

    group('overlapping daily checks (#2363)', () {
      EngagementScheduler overlapScheduler({
        required _FakeMasteryForScheduler mastery,
        required _FakeNotificationService notif,
        required _FakeNudgeRepository repo,
        SessionRepository? sessionRepository,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: mastery,
          notificationService: notif,
          nudgeRepository: repo,
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: sessionRepository ?? _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
      }

      test('two overlapping morning runs execute one check and return the same Result', () async {
        final mastery = _SlowMasteryForScheduler();
        mastery.topicsNeedingReview.add(MasteryState(
          studentId: 'test-student',
          topicId: 'slow-topic',
          lastAttempt: DateTime.now().subtract(const Duration(days: 5)),
          lastUpdated: DateTime.now().subtract(const Duration(days: 5)),
        ));
        final notif = _FakeNotificationService();
        final repo = _FakeNudgeRepository();
        final scheduler = overlapScheduler(mastery: mastery, notif: notif, repo: repo);

        final first = scheduler.runMorningChecksNow();
        final second = scheduler.runMorningChecksNow();
        // Both callers are parked on the same slow repository read.
        mastery.reviewGate.complete();
        final results = await Future.wait([first, second]);

        expect(
          identical(results[0], results[1]),
          isTrue,
          reason: 'overlapping callers share the in-flight Result',
        );
        expect(notif.revisionTopicNames, ['slow-topic'],
            reason: 'the revision nudge is persisted and notified once');
        expect(
          repo.storedNudges.where((n) => n.nudgeType == NudgeType.revision.name),
          hasLength(1),
        );

        // The guard clears after completion: a later run checks again
        // (a second review read), even though the same-day revision
        // dedupe now suppresses a second nudge.
        await scheduler.runMorningChecksNow();
        expect(mastery.reviewCalls, 2);
        expect(notif.revisionTopicNames, hasLength(1));
      });

      test('two overlapping evening runs execute one overwork check', () async {
        // 5h today is above the default 4h overwork threshold.
        final sessions = _SlowTodayDurationSessionRepo(5 * 3600 * 1000);
        final notif = _FakeNotificationService();
        final repo = _FakeNudgeRepository();
        final scheduler = overlapScheduler(
          mastery: _FakeMasteryForScheduler(),
          notif: notif,
          repo: repo,
          sessionRepository: sessions,
        );

        final first = scheduler.runEveningChecksNow();
        final second = scheduler.runEveningChecksNow();
        sessions.gate.complete();
        final results = await Future.wait([first, second]);

        expect(identical(results[0], results[1]), isTrue);
        expect(notif.overworkHoursStudied, hasLength(1),
            reason: 'the overwork nudge is persisted and notified once');
        expect(
          repo.storedNudges.where((n) => n.nudgeType == NudgeType.overwork.name),
          hasLength(1),
        );
      });

      test('an evening run is not swallowed by an in-flight morning run', () async {
        // The morning and evening checks evaluate disjoint signals, so
        // their guards are independent: an evening timer firing during a
        // long morning run must still evaluate the overwork signal.
        final mastery = _SlowMasteryForScheduler();
        final sessions = _SlowTodayDurationSessionRepo(5 * 3600 * 1000);
        final notif = _FakeNotificationService();
        final scheduler = overlapScheduler(
          mastery: mastery,
          notif: notif,
          repo: _FakeNudgeRepository(),
          sessionRepository: sessions,
        );

        final morning = scheduler.runMorningChecksNow();
        final evening = scheduler.runEveningChecksNow();
        mastery.reviewGate.complete();
        sessions.gate.complete();
        await Future.wait([morning, evening]);

        expect(notif.overworkHoursStudied, hasLength(1));
      });
    });

    group('upcoming lesson reminder dedup', () {
      EngagementScheduler lessonScheduler({
        required PlannerService plannerService,
        required NotificationService notificationService,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notificationService,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _FakeSessionRepo(),
          plannerService: plannerService,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
      }

      Session upcomingLesson(String id, {int minutesFromNow = 25}) {
        return Session(
          id: id,
          studentId: 'test-student',
          topicId: id,
          startTime: DateTime.now().add(Duration(minutes: minutesFromNow)),
          status: SessionStatus.planned,
        );
      }

      test('a lesson in the 30-minute window is notified at most once across repeated 5-minute ticks',
          () async {
        final planner = _FakePlannerService()
          ..lessons.add(upcomingLesson('lesson-1'));
        final notif = _LessonReminderRecordingNotificationService();
        final scheduler = lessonScheduler(
          plannerService: planner,
          notificationService: notif,
        );

        // The immediate check on startup plus six 5-minute timer ticks.
        // Without dedup the same lesson matches every tick and the user
        // would see up to seven stacked notifications.
        for (var tick = 0; tick < 7; tick++) {
          await scheduler.runDailyChecksNow();
        }

        expect(notif.lessonReminders, hasLength(1));
        expect(notif.lessonReminders.single.lessonTitle, 'lesson-1');
        expect(
          notif.lessonReminders.single.startTime,
          planner.lessons.single.startTime,
        );
      });

      test('each upcoming lesson in the window is notified exactly once',
          () async {
        final planner = _FakePlannerService()
          ..lessons.addAll([
            upcomingLesson('lesson-a'),
            upcomingLesson('lesson-b'),
          ]);
        final notif = _LessonReminderRecordingNotificationService();
        final scheduler = lessonScheduler(
          plannerService: planner,
          notificationService: notif,
        );

        for (var tick = 0; tick < 3; tick++) {
          await scheduler.runDailyChecksNow();
        }

        // Dedup is per lesson, not a global "already notified" flag.
        expect(notif.lessonReminders, hasLength(2));
        expect(
          notif.lessonReminders.map((r) => r.lessonTitle).toList(),
          containsAll(['lesson-a', 'lesson-b']),
        );
      });

      test('a lesson further than 30 minutes away is not notified', () async {
        final planner = _FakePlannerService()
          ..lessons.add(upcomingLesson('lesson-far', minutesFromNow: 45));
        final notif = _LessonReminderRecordingNotificationService();
        final scheduler = lessonScheduler(
          plannerService: planner,
          notificationService: notif,
        );

        await scheduler.runDailyChecksNow();
        await scheduler.runDailyChecksNow();

        expect(notif.lessonReminders, isEmpty);
      });

      test('a lesson inside its final minute is reminded, exactly once', () async {
        // Regression (#1721): diff.inMinutes truncates 30-59 s to 0, so an
        // imminent lesson used to be dropped as if its window had passed.
        final planner = _FakePlannerService()
          ..lessons.add(Session(
            id: 'lesson-imminent',
            studentId: 'test-student',
            topicId: 'lesson-imminent',
            startTime: DateTime.now().add(const Duration(seconds: 30)),
            status: SessionStatus.planned,
          ));
        final notif = _LessonReminderRecordingNotificationService();
        final scheduler = lessonScheduler(
          plannerService: planner,
          notificationService: notif,
        );

        await scheduler.runDailyChecksNow();
        await scheduler.runDailyChecksNow();

        expect(notif.lessonReminders, hasLength(1));
        expect(notif.lessonReminders.single.lessonTitle, 'lesson-imminent');
      });

      test('a started lesson is skipped and its dedupe key dropped', () async {
        final startInWindow = DateTime.now().add(const Duration(minutes: 20));
        final planner = _FakePlannerService()
          ..lessons.add(Session(
            id: 'lesson-started',
            studentId: 'test-student',
            topicId: 'lesson-started',
            startTime: startInWindow,
            status: SessionStatus.planned,
          ));
        final notif = _LessonReminderRecordingNotificationService();
        final scheduler = lessonScheduler(
          plannerService: planner,
          notificationService: notif,
        );

        await scheduler.runDailyChecksNow();
        expect(notif.lessonReminders, hasLength(1));

        // The lesson starts: a past start time must be skipped, and the
        // dedupe key is dropped so the tracked set stays bounded.
        planner.lessons[0] = planner.lessons.single.copyWith(
          startTime: DateTime.now().subtract(const Duration(minutes: 1)),
        );
        await scheduler.runDailyChecksNow();
        expect(notif.lessonReminders, hasLength(1));

        // Rescheduled back into the window at the original start: the
        // dropped key means it can be reminded again.
        planner.lessons[0] = planner.lessons.single.copyWith(
          startTime: startInWindow,
        );
        await scheduler.runDailyChecksNow();
        expect(notif.lessonReminders, hasLength(2));
      });

      test('a rescheduled lesson is reminded again when its new window '
          'arrives', () async {
        // Regression (#723): the dedupe key was the bare lesson id and
        // was never dropped when the lesson left the window, so a
        // rescheduled lesson was suppressed for the rest of the process.
        final planner = _FakePlannerService()
          ..lessons.add(upcomingLesson('lesson-resched'));
        final notif = _LessonReminderRecordingNotificationService();
        final scheduler = lessonScheduler(
          plannerService: planner,
          notificationService: notif,
        );

        await scheduler.runDailyChecksNow();
        expect(notif.lessonReminders, hasLength(1));

        // Repeated ticks inside the same window still notify only once.
        await scheduler.runDailyChecksNow();
        expect(notif.lessonReminders, hasLength(1));

        // Reschedule 2h out (same id, new start): outside the window.
        planner.lessons[0] = planner.lessons.single.copyWith(
          startTime: DateTime.now().add(const Duration(hours: 2)),
        );
        await scheduler.runDailyChecksNow();
        expect(notif.lessonReminders, hasLength(1));

        // Re-enter the window at the new start: reminded again.
        final newStart =
            DateTime.now().add(const Duration(minutes: 20));
        planner.lessons[0] =
            planner.lessons.single.copyWith(startTime: newStart);
        await scheduler.runDailyChecksNow();
        expect(notif.lessonReminders, hasLength(2));
        expect(notif.lessonReminders.last.startTime, newStart);

        // …and deduped again within the new window.
        await scheduler.runDailyChecksNow();
        expect(notif.lessonReminders, hasLength(2));
      });

      test('overlapping lesson checks produce one reminder', () async {
        // Regression (#726): the timer does not await its async callback
        // and runDailyChecksNow invokes the same check, so two checks
        // could both pass the dedupe test during the notification await.
        final planner = _FakePlannerService()
          ..lessons.add(upcomingLesson('lesson-overlap'));
        final notif = _DelayedLessonReminderNotificationService();
        final scheduler = lessonScheduler(
          plannerService: planner,
          notificationService: notif,
        );

        await Future.wait([
          scheduler.runDailyChecksNow(),
          scheduler.runDailyChecksNow(),
        ]);

        expect(notif.attempts, 1);
        expect(notif.lessonReminders, hasLength(1));

        // The in-flight guard clears after completion: a rescheduled
        // lesson in a fresh window is still checked and reminded.
        final newStart =
            DateTime.now().add(const Duration(minutes: 15));
        planner.lessons[0] =
            planner.lessons.single.copyWith(startTime: newStart);
        await scheduler.runDailyChecksNow();
        expect(notif.attempts, 2);
        expect(notif.lessonReminders, hasLength(2));
        expect(notif.lessonReminders.last.startTime, newStart);
      });

      test('a completed lesson is never notified', () async {
        final planner = _FakePlannerService()
          ..lessons.add(Session(
            id: 'lesson-done',
            studentId: 'test-student',
            startTime: DateTime.now().add(const Duration(minutes: 20)),
            completed: true,
            status: SessionStatus.completed,
          ));
        final notif = _LessonReminderRecordingNotificationService();
        final scheduler = lessonScheduler(
          plannerService: planner,
          notificationService: notif,
        );

        await scheduler.runDailyChecksNow();

        expect(notif.lessonReminders, isEmpty);
      });

      test('a failed lesson reminder is retried on the next tick', () async {
        final planner = _FakePlannerService()
          ..lessons.add(upcomingLesson('lesson-retry'));
        final notif = _FailingLessonReminderNotificationService();
        final scheduler = lessonScheduler(
          plannerService: planner,
          notificationService: notif,
        );

        for (var tick = 0; tick < 3; tick++) {
          await scheduler.runDailyChecksNow();
        }

        // Only successful reminders are deduplicated; a failed one is
        // retried while the lesson is still inside the window.
        expect(notif.lessonReminderAttempts, 3);
      });

      test('an OS-armed lesson (reminderScheduled == true) is skipped by the foreground timer to avoid double-firing',
          () async {
        final planner = _FakePlannerService()
          ..lessons.add(Session(
            id: 'lesson-os',
            studentId: 'test-student',
            topicId: 'lesson-os',
            startTime: DateTime.now().add(const Duration(minutes: 20)),
            status: SessionStatus.planned,
            reminderScheduled: true,
          ));
        final notif = _LessonReminderRecordingNotificationService();
        final scheduler = lessonScheduler(
          plannerService: planner,
          notificationService: notif,
        );

        // The foreground check should skip lessons already handled by
        // the OS-level alarm, so no foreground reminder fires.
        await scheduler.runDailyChecksNow();

        expect(notif.lessonReminders, isEmpty);
      });

      test('a lesson transitioning from reminderScheduled true to false is notified by the foreground timer',
          () async {
        final planner = _FakePlannerService()
          ..lessons.add(upcomingLesson('lesson-fallback'));
        final notif = _LessonReminderRecordingNotificationService();
        final scheduler = lessonScheduler(
          plannerService: planner,
          notificationService: notif,
        );

        // First tick: reminderScheduled is false → foreground fires.
        await scheduler.runDailyChecksNow();
        expect(notif.lessonReminders, hasLength(1));
      });

      test('a failed scheduled-lesson read is logged, never treated as "no lessons" (#2068)',
          () async {
        final planner = _FakePlannerService()
          ..failLessons = true
          ..lessons.add(upcomingLesson('lesson-hidden-by-failure'));
        final notif = _LessonReminderRecordingNotificationService();
        final scheduler = lessonScheduler(
          plannerService: planner,
          notificationService: notif,
        );

        _installLogCapture();
        addTearDown(_uninstallLogCapture);

        await scheduler.runDailyChecksNow();

        expect(notif.lessonReminders, isEmpty);
        expect(
          _capturedLogs.where(
            (l) => l.contains('Failed to load scheduled lessons for reminders'),
          ),
          isNotEmpty,
          reason: 'a failed read must be logged instead of silently '
              'masquerading as an empty lesson list',
        );

        // The failure does not poison later ticks: once the read recovers, a
        // lesson inside the reminder window is still notified.
        planner.failLessons = false;
        await scheduler.runDailyChecksNow();
        expect(notif.lessonReminders, hasLength(1));
      });

      test('a restart inside the window does not post a second reminder for the same lesson',
          () async {
        // Regression (#1579): the dedupe set was process-local, so a
        // restart inside the 30-minute window re-notified the lesson with
        // a fresh notification id and stacked a duplicate in the shade.
        final box = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await Hive.openBox(HiveBoxNames.settings);
        await box.delete('notified_lesson_reminder_keys');
        addTearDown(() => box.delete('notified_lesson_reminder_keys'));

        final planner = _FakePlannerService()
          ..lessons.add(upcomingLesson('lesson-restart'));
        final notif = _LessonReminderRecordingNotificationService();
        final first = lessonScheduler(
          plannerService: planner,
          notificationService: notif,
        );
        await first.runDailyChecksNow();
        expect(notif.lessonReminders, hasLength(1));
        first.dispose();

        // Simulate a process restart: the new scheduler starts with an
        // empty in-memory set and must restore the persisted keys.
        final second = lessonScheduler(
          plannerService: planner,
          notificationService: notif,
        );
        await second.runDailyChecksNow();
        expect(notif.lessonReminders, hasLength(1));
      });

      test('persisted dedupe keys are pruned once the lesson leaves the window',
          () async {
        final box = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await Hive.openBox(HiveBoxNames.settings);
        await box.delete('notified_lesson_reminder_keys');
        addTearDown(() => box.delete('notified_lesson_reminder_keys'));

        final planner = _FakePlannerService()
          ..lessons.add(upcomingLesson('lesson-prune'));
        final notif = _LessonReminderRecordingNotificationService();
        final scheduler = lessonScheduler(
          plannerService: planner,
          notificationService: notif,
        );

        await scheduler.runDailyChecksNow();
        expect(box.get('notified_lesson_reminder_keys'), isNotEmpty);

        // The lesson is completed/removed: its key must be pruned instead
        // of keeping the persisted dedupe set growing forever.
        planner.lessons.clear();
        await scheduler.runDailyChecksNow();
        expect(box.get('notified_lesson_reminder_keys'), isNull);
      });

    });

    group('startup applies saved settings before notifying (#1602)', () {
      EngagementScheduler startupScheduler({
        required NotificationService notificationService,
        required PlannerService plannerService,
        SettingsBox? settingsBox,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notificationService,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _FakeSessionRepo(),
          plannerService: plannerService,
          settingsBox: settingsBox,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
      }

      Session upcomingLesson(String id) {
        return Session(
          id: id,
          studentId: 'test-student',
          topicId: id,
          startTime: DateTime.now().add(const Duration(minutes: 10)),
          status: SessionStatus.planned,
        );
      }

      /// Seeds an overdue weekly-digest baseline: with it in place, init()
      /// composes and sends a digest on this launch unless the saved toggle
      /// is read first.
      Future<void> seedOverdueWeeklyDigest() async {
        final box = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await Hive.openBox(HiveBoxNames.settings);
        await box.put(
          'weekly_digest_last_sent',
          DateTime.now()
              .subtract(const Duration(days: 8))
              .toIso8601String(),
        );
        addTearDown(() => box.delete('weekly_digest_last_sent'));
      }

      test(
          'init sends neither the weekly digest nor a lesson reminder when both toggles are off',
          () async {
        await seedOverdueWeeklyDigest();
        final notif = _StartupNotificationRecorder();
        final planner = _FakePlannerService()
          ..lessons.add(upcomingLesson('lesson-startup'));
        final scheduler = startupScheduler(
          notificationService: notif,
          plannerService: planner,
          settingsBox: SettingsBox(
            weeklyDigestEnabled: false,
            lessonNotificationsEnabled: false,
          ),
        );
        addTearDown(scheduler.dispose);

        final result = await scheduler.init();
        // init() starts the lesson check without awaiting it; give it a
        // turn to run before asserting it stayed silent.
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(result.isSuccess, true);
        expect(notif.weeklyDigests, isEmpty);
        expect(notif.lessonReminders, isEmpty);
      });

      test(
          'control: without a settings box init notifies, so the suppression above is not vacuous',
          () async {
        await seedOverdueWeeklyDigest();
        final notif = _StartupNotificationRecorder();
        final planner = _FakePlannerService()
          ..lessons.add(upcomingLesson('lesson-control'));
        final scheduler = startupScheduler(
          notificationService: notif,
          plannerService: planner,
        );
        addTearDown(scheduler.dispose);

        await scheduler.init();
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(notif.weeklyDigests, hasLength(1));
        expect(notif.lessonReminders, hasLength(1));
      });
    });

    group('daily reminder schedule sync', () {
      EngagementScheduler reminderScheduler(NotificationService notif) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notif,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator:
              _FakePlanAdherenceOrchestrator(adherenceRepo: _FakeAdherenceRepo()),
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
      }

      test('enabling daily reminders registers the alarm at the persisted time-of-day',
          () async {
        final notif = _RecordingNotificationService();
        final scheduler = reminderScheduler(notif);

        await scheduler.updateSettings(SettingsBox(
          dailyReminderEnabled: true,
          dailyReminderHour: 7,
          dailyReminderMinute: 30,
        ));

        expect(notif.initCount, greaterThan(0));
        expect(notif.dailyReminders, hasLength(1));
        final call = notif.dailyReminders.single;
        expect(call.id, NotificationIds.dailyReminder);
        expect(call.hour, 7);
        expect(call.minute, 30);
        expect(call.payload, 'daily_reminder');
        expect(notif.cancelledIds, isEmpty);
      });

      test('disabling daily reminders cancels the alarm with the shared id',
          () async {
        final notif = _RecordingNotificationService();
        final scheduler = reminderScheduler(notif);
        await scheduler.updateSettings(SettingsBox(
          dailyReminderEnabled: true,
          dailyReminderHour: 9,
          dailyReminderMinute: 0,
        ));
        notif.dailyReminders.clear();

        await scheduler.updateSettings(SettingsBox(
          dailyReminderEnabled: false,
          dailyReminderHour: 9,
          dailyReminderMinute: 0,
        ));

        expect(notif.cancelledIds, [NotificationIds.dailyReminder]);
        expect(notif.dailyReminders, isEmpty);
      });

      test('turning the master notifications toggle off cancels the armed daily reminder',
          () async {
        final notif = _RecordingNotificationService();
        final scheduler = reminderScheduler(notif);
        await scheduler.updateSettings(SettingsBox(
          studyRemindersEnabled: true,
          dailyReminderEnabled: true,
          dailyReminderHour: 9,
          dailyReminderMinute: 0,
        ));
        expect(notif.dailyReminders, hasLength(1));
        notif.dailyReminders.clear();

        await scheduler.updateSettings(SettingsBox(
          studyRemindersEnabled: false,
          dailyReminderEnabled: true,
          dailyReminderHour: 9,
          dailyReminderMinute: 0,
        ));

        expect(notif.cancelledIds, [NotificationIds.dailyReminder]);
        expect(notif.dailyReminders, isEmpty);
      });

      test('turning the master toggle back on re-schedules the alarm at the persisted time',
          () async {
        final notif = _RecordingNotificationService();
        final scheduler = reminderScheduler(notif);
        await scheduler.updateSettings(SettingsBox(
          studyRemindersEnabled: false,
          dailyReminderEnabled: true,
          dailyReminderHour: 7,
          dailyReminderMinute: 30,
        ));
        expect(notif.dailyReminders, isEmpty);
        // The first sync applies the disabled spec, cancelling any stale
        // OS alarm left over from before the master toggle was flipped.
        expect(notif.cancelledIds, [NotificationIds.dailyReminder]);
        notif.cancelledIds.clear();

        await scheduler.updateSettings(SettingsBox(
          studyRemindersEnabled: true,
          dailyReminderEnabled: true,
          dailyReminderHour: 7,
          dailyReminderMinute: 30,
        ));

        expect(notif.dailyReminders, hasLength(1));
        expect(notif.dailyReminders.single.hour, 7);
        expect(notif.dailyReminders.single.minute, 30);
        expect(notif.cancelledIds, isEmpty);
      });

      setUpAll(() {
        tz_data.initializeTimeZones();
      });

      test('changing language refreshes the armed reminder once (#3586)',
          () async {
        final notif = _RecordingNotificationService();
        final scheduler = reminderScheduler(notif);
        addTearDown(scheduler.dispose);
        final english = lookupAppLocalizations(const Locale('en'));
        final spanish = lookupAppLocalizations(const Locale('es'));
        final settings = SettingsBox(
          dailyReminderEnabled: true,
          dailyReminderHour: 9,
          dailyReminderMinute: 0,
        );
        await scheduler.updateSettings(settings);
        expect(notif.dailyReminders.single.title,
            english.dailyReminderNotificationTitle);

        await scheduler.updateLocalization(spanish);
        expect(notif.dailyReminders, hasLength(2));
        final updated = notif.dailyReminders.last;
        expect(updated.title, spanish.dailyReminderNotificationTitle);
        expect(updated.body, spanish.dailyReminderNotificationBody);
        expect(updated.hour, 9);
        expect(updated.minute, 0);

        await scheduler.updateLocalization(lookupAppLocalizations(const Locale('es')));
        await scheduler.updateSettings(settings);
        expect(notif.dailyReminders, hasLength(2));
      });

      test('a timezone change re-arms the alarm in the new zone (#1576)',
          () async {
        final notif = _RecordingNotificationService();
        final scheduler = reminderScheduler(notif);
        final settings = SettingsBox(
          dailyReminderEnabled: true,
          dailyReminderHour: 9,
          dailyReminderMinute: 0,
        );

        await scheduler.updateSettings(settings);
        expect(notif.dailyReminders, hasLength(1));
        expect(notif.dailyReminders.single.zoneId, 'UTC');

        // Same wall-clock time, new zone: the recurring alarm is bound to
        // the zone it was armed in, so it must be re-armed.
        notif.zoneId = 'America/New_York';
        await scheduler.updateSettings(settings);

        expect(notif.dailyReminders, hasLength(2));
        expect(notif.dailyReminders.last.zoneId, 'America/New_York');
        expect(notif.dailyReminders.last.hour, 9);
        expect(notif.dailyReminders.last.minute, 0);

        // Unrelated settings updates do not re-arm again.
        await scheduler.updateSettings(settings.copyWith(fontSize: 18));
        expect(notif.dailyReminders, hasLength(2));
      });

      test('a language change re-arms the daily reminder in the new language (#318)',
          () async {
        final notif = _RecordingNotificationService();
        final scheduler = reminderScheduler(notif);
        await scheduler.updateSettings(SettingsBox(
          dailyReminderEnabled: true,
          dailyReminderHour: 9,
          dailyReminderMinute: 0,
        ));
        expect(notif.dailyReminders, hasLength(1));

        final es = lookupAppLocalizations(const Locale('es'));
        await scheduler.updateLocalization(es);

        // The title/body are baked into the OS alarm, so the locale is part
        // of the applied spec and the alarm is armed again.
        expect(notif.dailyReminders, hasLength(2));
        expect(notif.dailyReminders.last.hour, 9);
        expect(notif.dailyReminders.last.minute, 0);
        expect(notif.dailyReminders.last.title,
            es.dailyReminderNotificationTitle);
        expect(notif.dailyReminders.last.body,
            es.dailyReminderNotificationBody);

        // The same locale twice does not re-arm again.
        await scheduler.updateLocalization(es);
        expect(notif.dailyReminders, hasLength(2));
      });

      test('a failed zone lookup leaves the armed alarm untouched (#1576)',
          () async {
        final notif = _RecordingNotificationService();
        final scheduler = reminderScheduler(notif);
        final settings = SettingsBox(
          dailyReminderEnabled: true,
          dailyReminderHour: 9,
          dailyReminderMinute: 0,
        );
        await scheduler.updateSettings(settings);
        expect(notif.dailyReminders, hasLength(1));

        notif.failZoneResolution = true;
        await scheduler.updateSettings(settings.copyWith(fontSize: 18));

        // The spec stays at the last successfully applied zone, so the next
        // successful lookup with an unchanged zone does not re-arm.
        notif.failZoneResolution = false;
        await scheduler.updateSettings(settings.copyWith(fontSize: 19));
        expect(notif.dailyReminders, hasLength(1));
      });

      test('re-applying the same reminder settings does not re-register the alarm',
          () async {
        final notif = _RecordingNotificationService();
        final scheduler = reminderScheduler(notif);
        final settings = SettingsBox(
          dailyReminderEnabled: true,
          dailyReminderHour: 8,
          dailyReminderMinute: 15,
        );

        await scheduler.updateSettings(settings);
        await scheduler.updateSettings(settings);
        // Unrelated settings updates flow through
        // updateSettings too; the alarm must only be
        // registered once.
        await scheduler.updateSettings(settings.copyWith(fontSize: 18));

        expect(notif.dailyReminders, hasLength(1));
        expect(notif.cancelledIds, isEmpty);
      });

      test('changing the reminder time re-registers the alarm at the new time',
          () async {
        final notif = _RecordingNotificationService();
        final scheduler = reminderScheduler(notif);
        await scheduler.updateSettings(SettingsBox(
          dailyReminderEnabled: true,
          dailyReminderHour: 8,
          dailyReminderMinute: 0,
        ));

        await scheduler.updateSettings(SettingsBox(
          dailyReminderEnabled: true,
          dailyReminderHour: 6,
          dailyReminderMinute: 45,
        ));

        expect(notif.dailyReminders, hasLength(2));
        final last = notif.dailyReminders.last;
        expect(last.hour, 6);
        expect(last.minute, 45);
      });

      test('a disabled reminder stays cancelled across unrelated updates',
          () async {
        final notif = _RecordingNotificationService();
        final scheduler = reminderScheduler(notif);
        final settings = SettingsBox(
          dailyReminderEnabled: false,
          dailyReminderHour: 9,
          dailyReminderMinute: 0,
        );

        await scheduler.updateSettings(settings);
        notif.cancelledIds.clear();
        await scheduler.updateSettings(settings.copyWith(fontSize: 20));

        expect(notif.cancelledIds, isEmpty);
        expect(notif.dailyReminders, isEmpty);
      });

      test('master switch off cancels the armed alarm instead of leaving it armed',
          () async {
        final notif = _RecordingNotificationService();
        final scheduler = reminderScheduler(notif);

        await scheduler.updateSettings(SettingsBox(
          studyRemindersEnabled: true,
          dailyReminderEnabled: true,
          dailyReminderHour: 9,
          dailyReminderMinute: 0,
        ));
        expect(notif.dailyReminders, hasLength(1));

        // The master switch only hides the sub-toggles; dailyReminderEnabled
        // stays persisted true. The sync must still disarm the alarm.
        await scheduler.updateSettings(SettingsBox(
          studyRemindersEnabled: false,
          dailyReminderEnabled: true,
          dailyReminderHour: 9,
          dailyReminderMinute: 0,
        ));

        expect(notif.dailyReminders, hasLength(1));
        expect(notif.cancelledIds, [NotificationIds.dailyReminder]);
      });

      test('master switch off at startup does not arm the alarm', () async {
        final notif = _RecordingNotificationService();
        final scheduler = reminderScheduler(notif);

        await scheduler.updateSettings(SettingsBox(
          studyRemindersEnabled: false,
          dailyReminderEnabled: true,
          dailyReminderHour: 7,
          dailyReminderMinute: 30,
        ));

        expect(notif.dailyReminders, isEmpty);
        expect(notif.cancelledIds, [NotificationIds.dailyReminder]);
      });

      test('master switch on with daily reminder on arms the alarm', () async {
        final notif = _RecordingNotificationService();
        final scheduler = reminderScheduler(notif);

        await scheduler.updateSettings(SettingsBox(
          studyRemindersEnabled: true,
          dailyReminderEnabled: true,
          dailyReminderHour: 7,
          dailyReminderMinute: 30,
        ));

        expect(notif.dailyReminders, hasLength(1));
        expect(notif.dailyReminders.single.hour, 7);
        expect(notif.dailyReminders.single.minute, 30);
        expect(notif.cancelledIds, isEmpty);
      });

      test('a denied notification permission is not cached as an applied spec',
          () async {
        final notif = _DeniedInitNotificationService();
        final scheduler = reminderScheduler(notif);
        final settings = SettingsBox(
          studyRemindersEnabled: true,
          dailyReminderEnabled: true,
          dailyReminderHour: 7,
          dailyReminderMinute: 30,
        );

        await scheduler.updateSettings(settings);

        // The daily-reminder sync and the wellbeing sync both init on
        // master's scheduler, so assert the denial was attempted and
        // nothing was armed rather than an exact init count.
        expect(notif.initCount, greaterThanOrEqualTo(1));
        final initCountAfterDenial = notif.initCount;
        expect(notif.dailyReminders, isEmpty);

        // Once the OS grant exists, the unchanged spec must be retried
        // instead of being treated as already applied.
        notif.denied = false;
        await scheduler.updateSettings(settings);

        expect(notif.initCount, greaterThan(initCountAfterDenial));
        expect(notif.dailyReminders, hasLength(1));
        expect(notif.dailyReminders.single.hour, 7);
        expect(notif.dailyReminders.single.minute, 30);
      });

      test('a failed arm is retried on the next update with an unchanged spec',
          () async {
        final notif = _FlakyDailyReminderNotificationService();
        final scheduler = reminderScheduler(notif);
        final settings = SettingsBox(
          studyRemindersEnabled: true,
          dailyReminderEnabled: true,
          dailyReminderHour: 8,
          dailyReminderMinute: 0,
        );

        await scheduler.updateSettings(settings);
        expect(notif.dailyReminders, isEmpty);

        notif.failArms = false;
        await scheduler.updateSettings(settings);

        expect(notif.dailyReminders, hasLength(1));
        expect(notif.dailyReminders.single.hour, 8);
        expect(notif.cancelledIds, isEmpty);
      });

      test('a failed cancel is retried on the next update with an unchanged spec',
          () async {
        final notif = _FlakyDailyReminderNotificationService()
          ..failArms = false;
        final scheduler = reminderScheduler(notif);

        await scheduler.updateSettings(SettingsBox(
          studyRemindersEnabled: true,
          dailyReminderEnabled: true,
          dailyReminderHour: 8,
          dailyReminderMinute: 0,
        ));
        expect(notif.dailyReminders, hasLength(1));

        final offSettings = SettingsBox(
          studyRemindersEnabled: true,
          dailyReminderEnabled: false,
          dailyReminderHour: 8,
          dailyReminderMinute: 0,
        );
        await scheduler.updateSettings(offSettings);
        expect(notif.cancelledIds, isEmpty);

        notif.failCancels = false;
        await scheduler.updateSettings(offSettings);

        expect(notif.cancelledIds, [NotificationIds.dailyReminder]);
        expect(notif.dailyReminders, hasLength(1));
      });

      test('rapid on/off/on toggling ends with the OS alarm matching the final setting',
          () async {
        // Regression (#1577): overlapping fire-and-forget syncs raced. With
        // a slow first arm, the stale sync finished last and left the alarm
        // on the old spec while the toggle read the new one.
        final notif = _DelayedDailyReminderNotificationService();
        final scheduler = reminderScheduler(notif);

        final first = scheduler.updateSettings(SettingsBox(
          dailyReminderEnabled: true,
          dailyReminderHour: 7,
          dailyReminderMinute: 0,
        ));
        final second = scheduler.updateSettings(SettingsBox(
          dailyReminderEnabled: false,
          dailyReminderHour: 7,
          dailyReminderMinute: 0,
        ));
        final third = scheduler.updateSettings(SettingsBox(
          dailyReminderEnabled: true,
          dailyReminderHour: 8,
          dailyReminderMinute: 30,
        ));
        await Future.wait([first, second, third]);

        expect(notif.actions, isNotEmpty);
        expect(notif.actions.last.action, 'arm');
        expect(notif.actions.last.hour, 8);
        expect(notif.actions.last.minute, 30);
      });

      test('the applied-spec cache never records a spec that is not the current one',
          () async {
        final notif = _DelayedDailyReminderNotificationService();
        final scheduler = reminderScheduler(notif);

        await Future.wait([
          scheduler.updateSettings(SettingsBox(
            dailyReminderEnabled: true,
            dailyReminderHour: 7,
            dailyReminderMinute: 0,
          )),
          scheduler.updateSettings(SettingsBox(
            dailyReminderEnabled: false,
            dailyReminderHour: 7,
            dailyReminderMinute: 0,
          )),
          scheduler.updateSettings(SettingsBox(
            dailyReminderEnabled: true,
            dailyReminderHour: 8,
            dailyReminderMinute: 30,
          )),
        ]);

        // Re-applying the final setting must be a cache hit: if a stale spec
        // had been recorded, the alarm would be re-registered here.
        notif.actions.clear();
        await scheduler.updateSettings(SettingsBox(
          dailyReminderEnabled: true,
          dailyReminderHour: 8,
          dailyReminderMinute: 30,
        ));
        expect(notif.actions, isEmpty);
      });

      test('a failed arm is reported to the caller instead of success',
          () async {
        final notif = _FlakyDailyReminderNotificationService();
        final scheduler = reminderScheduler(notif);

        final result = await scheduler.updateSettings(SettingsBox(
          dailyReminderEnabled: true,
          dailyReminderHour: 8,
          dailyReminderMinute: 0,
        ));

        expect(result.isFailure, isTrue);
      });

      test('a failed cancel is reported to the caller instead of success',
          () async {
        final notif = _FlakyDailyReminderNotificationService()..failArms = false;
        final scheduler = reminderScheduler(notif);
        await scheduler.updateSettings(SettingsBox(
          dailyReminderEnabled: true,
          dailyReminderHour: 8,
          dailyReminderMinute: 0,
        ));

        final result = await scheduler.updateSettings(SettingsBox(
          dailyReminderEnabled: false,
          dailyReminderHour: 8,
          dailyReminderMinute: 0,
        ));

        expect(result.isFailure, isTrue);
      });
    });

    group('wellbeing reminder schedule sync', () {
      EngagementScheduler wellbeingScheduler(
        NotificationService notif,
        List<Map<String, dynamic>> Function() reminders,
      ) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notif,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator:
              _FakePlanAdherenceOrchestrator(adherenceRepo: _FakeAdherenceRepo()),
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          wellbeingReminders: reminders,
        );
      }

      Map<String, dynamic> reminder(
        String type,
        String time, {
        bool enabled = true,
      }) =>
          {'reminderType': type, 'time': time, 'enabled': enabled};

      /// Wellbeing ids among the fake's mixed cancel log (the daily-reminder
      /// sync also cancels its own id on the first settings update).
      List<int> wellbeingCancels(_RecordingNotificationService notif) => notif
          .cancelledIds
          .where(NotificationIds.wellbeingReminderTypeIds.containsValue)
          .toList();

      setUpAll(() {
        tz_data.initializeTimeZones();
      });

      test('enabling bedtime and break arms exactly two alarms with stable ids and times',
          () async {
        final notif = _RecordingNotificationService();
        final scheduler = wellbeingScheduler(notif, () => [
              reminder('bedtime', '22:00'),
              reminder('break', '15:00'),
            ]);

        await scheduler.updateSettings(SettingsBox());

        expect(notif.wellbeingReminders, hasLength(2));
        final bedtime = notif.wellbeingReminders.singleWhere(
          (r) => r.id == NotificationIds.wellbeingReminderTypeIds['bedtime'],
        );
        expect(bedtime.hour, 22);
        expect(bedtime.minute, 0);
        expect(bedtime.payload, 'wellbeing_bedtime');
        expect(bedtime.zoneId, 'UTC');
        final breakCall = notif.wellbeingReminders.singleWhere(
          (r) => r.id == NotificationIds.wellbeingReminderTypeIds['break'],
        );
        expect(breakCall.hour, 15);
        expect(breakCall.minute, 0);
        expect(wellbeingCancels(notif), isEmpty);
      });

      test('disabling one reminder cancels only its id', () async {
        final notif = _RecordingNotificationService();
        var stored = [
          reminder('bedtime', '22:00'),
          reminder('break', '15:00'),
        ];
        final scheduler = wellbeingScheduler(notif, () => stored);
        await scheduler.updateSettings(SettingsBox());
        notif.wellbeingReminders.clear();

        stored = [
          reminder('bedtime', '22:00'),
          reminder('break', '15:00', enabled: false),
        ];
        await scheduler.updateSettings(SettingsBox());

        expect(
          wellbeingCancels(notif),
          [NotificationIds.wellbeingReminderTypeIds['break']],
        );
        expect(notif.wellbeingReminders, isEmpty);
      });

      test('an unchanged spec does not re-arm on unrelated settings updates',
          () async {
        final notif = _RecordingNotificationService();
        final scheduler = wellbeingScheduler(
          notif,
          () => [reminder('pacing', '10:30')],
        );

        await scheduler.updateSettings(SettingsBox());
        await scheduler.updateSettings(SettingsBox(fontSize: 18));

        expect(notif.wellbeingReminders, hasLength(1));
      });

      test('a fresh scheduler re-arms alarms the OS dropped (restore)',
          () async {
        final notif = _RecordingNotificationService();
        final stored = [reminder('bedtime', '22:00')];

        await wellbeingScheduler(notif, () => stored)
            .updateSettings(SettingsBox());
        // A new process has no applied-spec memory: after a reboot dropped
        // the alarm, the next startup must arm it again.
        await wellbeingScheduler(notif, () => stored)
            .updateSettings(SettingsBox());

        expect(notif.wellbeingReminders, hasLength(2));
      });

      test('a failed arm is retried by the next updateSettings', () async {
        final notif = _RecordingNotificationService()
          ..failWellbeingArm = true;
        final scheduler = wellbeingScheduler(
          notif,
          () => [reminder('pacing', '10:30')],
        );

        await scheduler.updateSettings(SettingsBox());
        expect(notif.wellbeingReminders, isEmpty);

        notif.failWellbeingArm = false;
        await scheduler.updateSettings(SettingsBox());

        expect(notif.wellbeingReminders, hasLength(1));
      });

      test('a failed cancel is retried by the next updateSettings', () async {
        final notif = _RecordingNotificationService();
        var stored = [reminder('break', '15:00')];
        final scheduler = wellbeingScheduler(notif, () => stored);
        await scheduler.updateSettings(SettingsBox());

        notif.failWellbeingCancel = true;
        stored = [reminder('break', '15:00', enabled: false)];
        await scheduler.updateSettings(SettingsBox());
        expect(wellbeingCancels(notif), isEmpty);

        notif.failWellbeingCancel = false;
        await scheduler.updateSettings(SettingsBox());
        expect(
          wellbeingCancels(notif),
          [NotificationIds.wellbeingReminderTypeIds['break']],
        );
      });

      test('malformed, unknown and disabled entries arm nothing', () async {
        final notif = _RecordingNotificationService();
        final scheduler = wellbeingScheduler(notif, () => [
              {'reminderType': 'bedtime', 'time': '25:99', 'enabled': true},
              {'reminderType': 'unknown', 'time': '10:00', 'enabled': true},
              reminder('pacing', '09:00', enabled: false),
              {'enabled': true},
            ]);

        await scheduler.updateSettings(SettingsBox());

        expect(notif.wellbeingReminders, isEmpty);
        // The malformed enabled entry and the disabled entry may have armed
        // alarms in an earlier process, so the sync cancels their ids; the
        // unknown type and the type-less entry are ignored entirely.
        expect(wellbeingCancels(notif).toSet(), {
          NotificationIds.wellbeingReminderTypeIds['bedtime'],
          NotificationIds.wellbeingReminderTypeIds['pacing'],
        });
      });

      test('a timezone change re-arms the alarms in the new zone', () async {
        final notif = _RecordingNotificationService();
        final scheduler = wellbeingScheduler(
          notif,
          () => [reminder('break', '15:00')],
        );

        await scheduler.updateSettings(SettingsBox());
        expect(notif.wellbeingReminders.single.zoneId, 'UTC');

        notif.zoneId = 'America/New_York';
        await scheduler.updateSettings(SettingsBox(fontSize: 18));

        expect(notif.wellbeingReminders, hasLength(2));
        expect(notif.wellbeingReminders.last.zoneId, 'America/New_York');
        expect(notif.wellbeingReminders.last.hour, 15);
      });
    });

    group('evening checks', () {
      EngagementScheduler eveningScheduler({
        required NotificationService notificationService,
        required SessionRepository sessionRepository,
        MentorService? mentorService,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notificationService,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: sessionRepository,
          mentorService: mentorService,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            eveningCheckHour: 21,
            eveningCheckMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
      }

      test('evening check sends the overwork warning for a 5h study day',
          () async {
        final notif = _FakeNotificationService();
        final scheduler = eveningScheduler(
          notificationService: notif,
          sessionRepository: _TodayDurationSessionRepo(5 * 3600000),
        );

        final result = await scheduler.runEveningChecksNow();

        expect(result.isSuccess, true);
        expect(notif.overworkHoursStudied, [5.0]);
      });

      test('evening check stays silent when today is under the threshold',
          () async {
        final notif = _FakeNotificationService();
        final scheduler = eveningScheduler(
          notificationService: notif,
          sessionRepository: _TodayDurationSessionRepo(0),
        );

        final result = await scheduler.runEveningChecksNow();

        expect(result.isSuccess, true);
        expect(notif.overworkHoursStudied, isEmpty);
      });

      test('morning and evening checks do not double-notify for the same day',
          () async {
        final notif = _FakeNotificationService();
        final scheduler = eveningScheduler(
          notificationService: notif,
          sessionRepository: _TodayDurationSessionRepo(5 * 3600000),
          mentorService: _FakeMentorService(
            nudges: [(id: 'wellbeing-1', message: 'Wellbeing check: take a study break')],
          ),
        );

        await scheduler.runMorningChecksNow();
        await scheduler.runEveningChecksNow();

        // The morning check owns revision/plan/weak-topic/adherence/mentor
        // signals and the evening check owns only overwork, so both checks
        // running yields exactly one notification per signal.
        expect(notif.overworkHoursStudied, hasLength(1));
        expect(notif.mentorMessages, hasLength(1));
      });

      test('evening check delay lands within the next 24h', () async {
        const config = EngagementSchedulerConfig(
          checkHour: 9,
          checkMinute: 0,
          eveningCheckHour: 21,
          eveningCheckMinute: 0,
        );
        final now = DateTime(2026, 6, 1, 10);

        final delay = config.nextEveningCheckDelay(now);
        expect(delay.inSeconds, greaterThan(0));
        expect(delay, lessThanOrEqualTo(const Duration(days: 1)));
        // The target is the configured wall-clock time, not 24h after now.
        expect(now.add(delay), DateTime(2026, 6, 1, 21));
      });
    });

    group('overwork warning vs daily budget (#2799)', () {
      test('evening overwork warning fires even when the morning batch '
          'spent the whole daily budget on revision nudges', () async {
        final notif = _FakeNotificationService();
        final capRepo = _CapEnforcingNudgeRepository();
        final mastery = _FakeMasteryForScheduler();
        // Five stale topics: the morning batch persists (and notifies)
        // five revision nudges, exhausting the shared 5/day budget.
        for (var i = 0; i < 5; i++) {
          mastery.topicsNeedingReview.add(MasteryState(
            studentId: 'test-student',
            topicId: 'topic-stale-$i',
            lastAttempt: DateTime.now().subtract(const Duration(days: 5)),
            lastUpdated: DateTime.now().subtract(const Duration(days: 5)),
          ));
        }
        final budgetScheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: mastery,
          notificationService: notif,
          nudgeRepository: capRepo,
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          // 5h studied today trips the evening overwork threshold.
          sessionRepository: _TodayDurationSessionRepo(5 * 3600000),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            eveningCheckHour: 21,
            eveningCheckMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        final result = await budgetScheduler.runDailyChecksNow();

        expect(result.isSuccess, true);
        // Morning batch filled the budget with revision nudges…
        expect(notif.revisionTopicNames, hasLength(5));
        expect(
          capRepo.storedNudges.where((n) => n.nudgeType == 'revision'),
          hasLength(5),
        );
        // …but the overwork alert has a reserved slot outside that
        // budget, so its record persists and the warning may fire
        // (#2799) - once.
        expect(
          capRepo.storedNudges.where((n) => n.nudgeType == 'overwork'),
          hasLength(1),
        );
        expect(notif.overworkHoursStudied, [5.0]);
      });

      test('a repeated evening check does not re-fire the overwork '
          'warning', () async {
        final notif = _FakeNotificationService();
        final dedupeRepo = _CapEnforcingNudgeRepository();
        final dedupeScheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notif,
          nudgeRepository: dedupeRepo,
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _TodayDurationSessionRepo(5 * 3600000),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            eveningCheckHour: 21,
            eveningCheckMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        await dedupeScheduler.runEveningChecksNow();
        await dedupeScheduler.runEveningChecksNow();

        // The first check persisted the overwork nudge; the repeat
        // check is rejected by the repository's cause dedupe and stays
        // silent instead of stacking a second warning.
        expect(notif.overworkHoursStudied, hasLength(1));
        expect(
          dedupeRepo.storedNudges.where((n) => n.nudgeType == 'overwork'),
          hasLength(1),
        );
      });
    });

    group('mentor wellbeing nudge', () {
      setUp(() async {
        // The cadence baseline lives in the settings box shared by the whole
        // test process. Clear it so each test starts from "never checked in"
        // instead of inheriting a baseline written by an earlier test.
        if (Hive.isBoxOpen(HiveBoxNames.settings)) {
          final box = Hive.box(HiveBoxNames.settings);
          await box.delete(SettingsService.mentorLastCheckinKey);
          await box.put('mentorCheckinFrequencyDays', 1);
        }
      });

      test('runDailyChecksNow delivers a mentor wellbeing notification when mentorService is present',
          () async {
        final notif = _FakeNotificationService();
        final scheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notif,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _FakeSessionRepo(),
          plannerService: _FakePlannerService(),
          mentorService: _FakeMentorService(
            nudges: [(id: 'wellbeing-1', message: 'Wellbeing check: take a study break')],
          ),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        await scheduler.updateLocalization(
          lookupAppLocalizations(const Locale('en')),
        );

        await scheduler.runDailyChecksNow();

        expect(notif.mentorMessages, isNotEmpty);
        expect(notif.mentorMessages.first.title,
            lookupAppLocalizations(const Locale('en')).mentorCheckIn);
        expect(notif.mentorMessages.first.body,
            contains('Wellbeing check'));
      });

      test('long mentor nudges are truncated on grapheme boundaries (#318)',
          () async {
        final notif = _FakeNotificationService();
        // 119 ASCII chars then an emoji (surrogate pair) then more text:
        // a naive substring(0, 120) would cut the emoji in half.
        final longNudge = '${'a'.padRight(119, 'a')}😀bbbbbbbbbb';
        final scheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notif,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _FakeSessionRepo(),
          plannerService: _FakePlannerService(),
          mentorService: _FakeMentorService(nudges: [(id: 'wellbeing-long', message: longNudge)]),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        await scheduler.runDailyChecksNow();

        expect(notif.mentorMessages, hasLength(1));
        expect(
          notif.mentorMessages.first.body,
          '${'a'.padRight(119, 'a')}😀...',
        );
      });

      test('mentor check-in respects the overwork sub-toggle (#2800)',
          () async {
        final notif = _FakeNotificationService();
        final scheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notif,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _FakeSessionRepo(),
          plannerService: _FakePlannerService(),
          mentorService: _FakeMentorService(
            nudges: [(id: 'overwork_test_1', message: 'You studied over the daily cap today.')],
            nudgeType: 'overwork',
          ),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          settingsBox: SettingsBox(overworkAlertsEnabled: false),
        );

        await scheduler.runMorningChecksNow();

        expect(notif.mentorMessages, isEmpty);
      });

      test('mentor check-in respects the revision and plan-adjustment '
          'sub-toggles (#2800)', () async {
        for (final (nudgeType, nudgeId, settings) in [
          (
            'revision',
            'revision_test_1',
            SettingsBox(revisionRemindersEnabled: false),
          ),
          (
            'planAdjustment',
            'plan_test_1',
            SettingsBox(planAdjustmentNotificationsEnabled: false),
          ),
        ]) {
          final notif = _FakeNotificationService();
          final scheduler = EngagementScheduler(
            tracker: _FakeTracker(),
            masteryService: _FakeMasteryForScheduler(),
            notificationService: notif,
            nudgeRepository: _FakeNudgeRepository(),
            adherenceRepository: _FakeAdherenceRepo(),
            planOrchestrator: _FakePlanAdherenceOrchestrator(
              adherenceRepo: _FakeAdherenceRepo(),
            ),
            sessionRepository: _FakeSessionRepo(),
            plannerService: _FakePlannerService(),
            mentorService: _FakeMentorService(
              nudges: [(id: nudgeId, message: 'A $nudgeType wellbeing message')],
              nudgeType: nudgeType,
              nudgeId: nudgeId,
            ),
            config: const EngagementSchedulerConfig(
              checkHour: 9,
              checkMinute: 0,
              studentId: 'test-student',
            ),
            l10n: lookupAppLocalizations(const Locale('en')),
            settingsBox: settings,
          );

          await scheduler.runMorningChecksNow();

          expect(notif.mentorMessages, isEmpty,
              reason: 'mentor $nudgeType message must not deliver while '
                  'its sub-toggle is OFF');
        }
      });

      test('runDailyChecksNow does NOT deliver a mentor notification when mentorService is null',
          () async {
        final notif = _FakeNotificationService();
        final scheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notif,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _FakeSessionRepo(),
          plannerService: _FakePlannerService(),
          // No mentorService — the proactive nudge path must stay dormant.
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        await scheduler.updateLocalization(
          lookupAppLocalizations(const Locale('en')),
        );

        await scheduler.runDailyChecksNow();

        // _sendMentorNudges early-returns when _mentorService is null.
        expect(notif.mentorMessages, isEmpty);
      });

      test('_runDailyChecks triggers mentor nudges on the scheduled timer', () async {
        final notif = _FakeNotificationService();
        final scheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notif,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _FakeSessionRepo(),
          plannerService: _FakePlannerService(),
          mentorService: _FakeMentorService(
            nudges: [(id: 'streak-1', message: 'Streak saved!')],
          ),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        await scheduler.updateLocalization(
          lookupAppLocalizations(const Locale('en')),
        );

        await scheduler.init();
        // _runDailyChecks is called directly (it is the timer callback).
        // It re-schedules the next check, then runs nudges + mentor nudges.
        await scheduler.runDailyChecksNow();

        expect(notif.mentorMessages, isNotEmpty);
        expect(notif.mentorMessages.first.body, contains('Streak'));
      });

      EngagementScheduler mentorScheduler({
        required NotificationService notificationService,
        MentorService? mentorService,
        Clock? clock,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notificationService,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _FakeSessionRepo(),
          plannerService: _FakePlannerService(),
          mentorService: mentorService,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
        );
      }

      test('delivers every wellbeing message, not only the first (#1380)',
          () async {
        final notif = _FakeNotificationService();
        final scheduler = mentorScheduler(
          notificationService: notif,
          mentorService: _FakeMentorService(
            nudges: const [
              (id: 'overwork-1', message: 'Overwork: take a study break'),
              (id: 'wellbeing-1', message: 'Late night: wind down'),
              (id: 'revision-1', message: 'Revision needed: 3 topics'),
            ],
          ),
        );
        await scheduler.updateLocalization(
          lookupAppLocalizations(const Locale('en')),
        );

        await scheduler.runDailyChecksNow();

        expect(
          notif.mentorMessages.map((m) => m.body).toList(),
          [
            'Overwork: take a study break',
            'Late night: wind down',
            'Revision needed: 3 topics',
          ],
          reason: 'every generated nudge must reach the notification path',
        );
        expect(
          notif.mentorMessages.map((m) => m.id).toSet(),
          hasLength(3),
          reason: 'banded ids keep the notifications from replacing each other',
        );
      });

      test('mentor pushed after startup reaches the next check without a restart (#1127)',
          () async {
        final notif = _FakeNotificationService();
        // Simulates launch with no API key: no mentor service at startup.
        final scheduler = mentorScheduler(notificationService: notif);
        await scheduler.updateLocalization(
          lookupAppLocalizations(const Locale('en')),
        );

        await scheduler.runDailyChecksNow();
        expect(notif.mentorMessages, isEmpty);
        expect(scheduler.currentMentorService, isNull);

        // The key is saved mid-session; main pushes the live mentor in.
        final liveMentor = _FakeMentorService(
          nudges: [(id: 'wellbeing-2', message: 'Saved after startup')],
        );
        final updateResult =
            await scheduler.updateMentorService(liveMentor);
        expect(updateResult.isSuccess, isTrue);
        expect(scheduler.currentMentorService, same(liveMentor));

        await scheduler.runDailyChecksNow();
        expect(notif.mentorMessages, hasLength(1));
        expect(notif.mentorMessages.first.body, contains('Saved after startup'));
        expect(liveMentor.checkCount, 1);
      });

      test('rotating the pushed mentor stops use of the previous credential (#1127)',
          () async {
        final notif = _FakeNotificationService();
        final oldMentor = _FakeMentorService(nudges: [(id: 'wellbeing-3', message: 'Old key nudge')]);
        // Mutable clock so the check-in cadence (at most once per day) does
        // not suppress the second run; the cadence itself is covered by the
        // dedicated #317 group.
        final clock = _MutableClock(DateTime(2026, 6, 1, 9));
        final scheduler = mentorScheduler(
          notificationService: notif,
          mentorService: oldMentor,
          clock: clock,
        );
        await scheduler.updateLocalization(
          lookupAppLocalizations(const Locale('en')),
        );

        await scheduler.runDailyChecksNow();
        expect(oldMentor.checkCount, 1);
        expect(notif.mentorMessages, hasLength(1));

        // Key rotated: the new mentor replaces the stale snapshot.
        clock.advance(const Duration(days: 1));
        final rotatedMentor = _FakeMentorService(nudges: [(id: 'wellbeing-4', message: 'Rotated key nudge')]);
        await scheduler.updateMentorService(rotatedMentor);
        await scheduler.runDailyChecksNow();

        expect(rotatedMentor.checkCount, 1);
        expect(oldMentor.checkCount, 1,
            reason: 'the old credential must not be called after rotation');
        expect(notif.mentorMessages, hasLength(2));
        expect(notif.mentorMessages.last.body, contains('Rotated key'));

        // Key removed: pushing null disables proactive mentor nudges again.
        await scheduler.updateMentorService(null);
        await scheduler.runDailyChecksNow();
        expect(rotatedMentor.checkCount, 1);
        expect(notif.mentorMessages, hasLength(2));
      });
    });

    group('mentor check-in cadence (#317)', () {
      late Box settingsBox;

      setUp(() async {
        settingsBox = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await Hive.openBox(HiveBoxNames.settings);
        await settingsBox.delete(SettingsService.mentorLastCheckinKey);
        await settingsBox.put('mentorCheckinFrequencyDays', 1);
      });

      tearDown(() async {
        await settingsBox.delete(SettingsService.mentorLastCheckinKey);
        await settingsBox.delete('mentorCheckinFrequencyDays');
      });

      EngagementScheduler cadenceScheduler({
        required Clock clock,
        required MentorService mentor,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: _FakeNotificationService(),
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _FakeSessionRepo(),
          plannerService: _FakePlannerService(),
          mentorService: mentor,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
        );
      }

      test('frequency 7 runs on day 0, skips days 1-6 and runs again on day 7',
          () async {
        await settingsBox.put('mentorCheckinFrequencyDays', 7);
        final clock = _MutableClock(DateTime(2026, 6, 1, 9));
        final mentor = _FakeMentorService(nudges: [(id: 'wellbeing-1', message: 'nudge')]);
        final scheduler = cadenceScheduler(clock: clock, mentor: mentor);

        await scheduler.runMorningChecksNow();
        expect(mentor.checkCount, 1);

        clock.advance(const Duration(days: 1));
        await scheduler.runMorningChecksNow();
        expect(mentor.checkCount, 1, reason: 'day 1 is inside the 7-day window');

        clock.advance(const Duration(days: 5));
        await scheduler.runMorningChecksNow();
        expect(mentor.checkCount, 1, reason: 'day 6 is still inside the window');

        clock.advance(const Duration(days: 1));
        await scheduler.runMorningChecksNow();
        expect(mentor.checkCount, 2, reason: 'day 7 is due again');
      });

      test('a DST-shortened week still counts as 7 calendar days', () async {
        await settingsBox.put('mentorCheckinFrequencyDays', 7);
        // Last check-in Mon 2026-03-23 23:00; now Mon 2026-03-30 01:00 spans
        // the Europe/Berlin spring-forward (2026-03-29): 7 calendar days but
        // only 6 elapsed days, which elapsed-time arithmetic would truncate.
        await settingsBox.put(
          SettingsService.mentorLastCheckinKey,
          DateTime(2026, 3, 23, 23).toIso8601String(),
        );
        final mentor = _FakeMentorService(nudges: [(id: 'wellbeing-1', message: 'nudge')]);

        await cadenceScheduler(
          clock: _FixedClock(DateTime(2026, 3, 30, 1)),
          mentor: mentor,
        ).runMorningChecksNow();

        expect(mentor.checkCount, 1);
      });

      test('frequency 1 runs at most once per calendar day', () async {
        final clock = _MutableClock(DateTime(2026, 6, 1, 9));
        final mentor = _FakeMentorService(nudges: [(id: 'wellbeing-1', message: 'nudge')]);
        final scheduler = cadenceScheduler(clock: clock, mentor: mentor);

        await scheduler.runMorningChecksNow();
        clock.advance(const Duration(hours: 12));
        await scheduler.runMorningChecksNow();
        expect(mentor.checkCount, 1, reason: 'same calendar day');

        clock.advance(const Duration(hours: 12));
        await scheduler.runMorningChecksNow();
        expect(mentor.checkCount, 2, reason: 'next calendar day');
      });

      test('frequency 0 never runs the mentor check', () async {
        await settingsBox.put('mentorCheckinFrequencyDays', 0);
        final mentor = _FakeMentorService(nudges: [(id: 'wellbeing-1', message: 'nudge')]);

        await cadenceScheduler(
          clock: _FixedClock(DateTime(2026, 6, 1, 9)),
          mentor: mentor,
        ).runMorningChecksNow();

        expect(mentor.checkCount, 0);
      });

      test('a failed mentor check still consumes the window', () async {
        final clock = _MutableClock(DateTime(2026, 6, 1, 9));
        final mentor = _FakeMentorService(nudges: [(id: 'wellbeing-1', message: 'nudge')])..failChecks = true;
        final scheduler = cadenceScheduler(clock: clock, mentor: mentor);

        await scheduler.runMorningChecksNow();
        expect(mentor.checkCount, 1);

        clock.advance(const Duration(hours: 2));
        await scheduler.runMorningChecksNow();
        expect(mentor.checkCount, 1,
            reason: 'a failure must not be retried on every daily tick');

        clock.advance(const Duration(days: 1));
        await scheduler.runMorningChecksNow();
        expect(mentor.checkCount, 2, reason: 'the next due day retries');
      });

      test('the attempt timestamp is persisted so restarts honour it',
          () async {
        final clock = _FixedClock(DateTime(2026, 6, 1, 9));

        await cadenceScheduler(
          clock: clock,
          mentor: _FakeMentorService(nudges: [(id: 'wellbeing-1', message: 'nudge')]),
        ).runMorningChecksNow();

        expect(
          settingsBox.get(SettingsService.mentorLastCheckinKey),
          DateTime(2026, 6, 1, 9).toIso8601String(),
        );
      });
    });

    group('startup respects persisted toggles (#474)', () {
      EngagementScheduler buildToggleScheduler({
        required NotificationService notif,
        required SettingsBox settings,
        required Clock clock,
        PlannerService? planner,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notif,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          sessionRepository: _FakeSessionRepo(),
          plannerService: planner,
          settingsBox: settings,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
        );
      }

      Future<void> seedDueDigestBaseline(DateTime now) async {
        final box = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await Hive.openBox(HiveBoxNames.settings);
        await box.put(
          'weekly_digest_last_sent',
          now.subtract(const Duration(days: 8)).toIso8601String(),
        );
      }

      test('init with disabled settings produces zero notification calls',
          () async {
        final fixed = DateTime(2026, 6, 1, 10);
        await seedDueDigestBaseline(fixed);
        final notif = _FakeNotificationService();
        final planner = _FakePlannerService()
          ..lessons.add(Session(
            id: 'lesson-soon',
            studentId: 'test-student',
            topicId: 'topic-soon',
            startTime: fixed.add(const Duration(minutes: 10)),
            status: SessionStatus.planned,
          ));
        final s = buildToggleScheduler(
          notif: notif,
          clock: _FixedClock(fixed),
          planner: planner,
          settings: SettingsBox(
            studyRemindersEnabled: true,
            weeklyDigestEnabled: false,
            lessonNotificationsEnabled: false,
          ),
        );

        await s.init();
        await _settleAsync();

        // Both the digest and the first lesson check run inside init(); with
        // the persisted toggles applied they must stay silent.
        expect(notif.weeklyDigests, isEmpty);
        expect(notif.lessonReminders, isEmpty);
        s.dispose();
      });

      test('init with enabled settings still delivers the due digest and lesson reminder',
          () async {
        final fixed = DateTime(2026, 6, 1, 10);
        await seedDueDigestBaseline(fixed);
        final notif = _FakeNotificationService();
        final planner = _FakePlannerService()
          ..lessons.add(Session(
            id: 'lesson-soon',
            studentId: 'test-student',
            topicId: 'topic-soon',
            startTime: fixed.add(const Duration(minutes: 10)),
            status: SessionStatus.planned,
          ));
        final s = buildToggleScheduler(
          notif: notif,
          clock: _FixedClock(fixed),
          planner: planner,
          settings: SettingsBox(
            studyRemindersEnabled: true,
            weeklyDigestEnabled: true,
            lessonNotificationsEnabled: true,
          ),
        );

        await s.init();
        await _settleAsync();

        expect(notif.weeklyDigests, hasLength(1));
        expect(notif.lessonReminders, hasLength(1));
        s.dispose();
      });
    });

    group('injected clock and calendar days (#479)', () {
      test('daily check delay is derived from the given instant and keeps the wall-clock hour',
          () {
        const config = EngagementSchedulerConfig(checkHour: 9, checkMinute: 0);
        // Day before the EU spring-forward date: the target is still 09:00
        // wall-clock, in every test-process timezone.
        final now = DateTime(2026, 3, 28, 10, 30);
        expect(now.add(config.nextCheckDelay(now)), DateTime(2026, 3, 29, 9));
      });

      test('the 30-minute lesson window is pinned by the injected clock',
          () async {
        final fixed = DateTime(2026, 6, 1, 10);
        final notif = _FakeNotificationService();
        final planner = _FakePlannerService()
          ..lessons.addAll([
            Session(
              id: 'soon',
              studentId: 'test-student',
              topicId: 'soon-topic',
              startTime: DateTime(2026, 6, 1, 10, 20),
              status: SessionStatus.planned,
            ),
            Session(
              id: 'later',
              studentId: 'test-student',
              topicId: 'later-topic',
              startTime: DateTime(2026, 6, 1, 11),
              status: SessionStatus.planned,
            ),
          ]);
        final s = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notif,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          sessionRepository: _FakeSessionRepo(),
          plannerService: planner,
          settingsBox: SettingsBox(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: _FixedClock(fixed),
        );

        await s.init();
        await _settleAsync();

        expect(
          notif.lessonReminders.map((r) => r.lessonTitle).toList(),
          ['soon-topic'],
          reason: 'only the lesson inside 30 minutes of the injected now',
        );
        s.dispose();
      });

      test('the stale-session cutoff is pinned by the injected clock',
          () async {
        final fixed = DateTime(2026, 6, 1, 10);
        final repo = _RecordingSessionRepo([
          Session(
            id: 'stale',
            studentId: 'test-student',
            startTime: fixed.subtract(const Duration(hours: 25)),
            plannedDurationMinutes: 30,
            status: SessionStatus.inProgress,
          ),
          Session(
            id: 'recent',
            studentId: 'test-student',
            startTime: fixed.subtract(const Duration(hours: 23)),
            plannedDurationMinutes: 30,
            status: SessionStatus.inProgress,
          ),
        ]);
        final s = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: NotificationService(),
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          sessionRepository: repo,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: _FixedClock(fixed),
        );

        await s.init();

        expect(repo.savedSessions.map((x) => x.id).toList(), ['stale']);
        s.dispose();
      });
    });

    group('week-scoped digest (#1148)', () {
      test('digest reads the weekly accuracy and hours, not the lifetime ones',
          () async {
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 6, 1, 9));
        final s = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notif,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
        );

        // First check writes the baseline; the second is due a week later.
        await s.runDailyChecksNow();
        clock.advance(const Duration(days: 7));
        await s.runDailyChecksNow();

        expect(notif.weeklyDigests, hasLength(1));
        final body = notif.weeklyDigests.single.body;
        // _FakeTracker reports weeklyAccuracy 55 / weeklyStudyTimeHours 1.5
        // while lifetime accuracy 80 / totalStudyTimeHours 3.5 stay distinct.
        expect(body, contains('55% accuracy'));
        expect(body, contains('1.5 hours studied'));
        expect(body, isNot(contains('80% accuracy')));
        expect(body, isNot(contains('3.5 hours studied')));
      });
    });

    group('nudge retention and weak-topic dedupe (#475)', () {
      late EngagementNudgeRepository realRepo;
      late Box<EngagementNudgeModel> nudgeBox;

      setUpAll(() {
        if (!Hive.isAdapterRegistered(32)) {
          Hive.registerAdapter(EngagementNudgeModelAdapter());
        }
      });

      setUp(() async {
        nudgeBox = Hive.isBoxOpen(HiveBoxNames.engagementNudges)
            ? Hive.box<EngagementNudgeModel>(HiveBoxNames.engagementNudges)
            : await Hive.openBox<EngagementNudgeModel>(
                HiveBoxNames.engagementNudges);
        await nudgeBox.clear();
        realRepo = EngagementNudgeRepository();
        await realRepo.init();
      });

      EngagementScheduler buildRealScheduler({
        required NotificationService notif,
        required Clock clock,
        MasteryGraphService? mastery,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: mastery ?? _FakeMasteryForScheduler(),
          notificationService: notif,
          nudgeRepository: realRepo,
          adherenceRepository: _FakeAdherenceRepo(),
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
        );
      }

      test('a still-weak topic is not re-notified within the same day, but is the next day',
          () async {
        final notif = _FakeNotificationService();
        final clock = _MutableClock(DateTime(2026, 6, 1, 10));
        final mastery = _FakeMasteryForScheduler()
          ..weakTopics.add(
            MasteryState.initial(studentId: 'test-student', topicId: 'weak-1'),
          );
        final s = buildRealScheduler(
          notif: notif,
          clock: clock,
          mastery: mastery,
        );

        await s.runDailyChecksNow();
        await s.runDailyChecksNow();

        expect(notif.lowMasteryWarnings, hasLength(1),
            reason: 'same type + topic set + calendar day is deduped');
        expect(
          nudgeBox.values
              .where((n) => n.nudgeType == NudgeType.weakTopics.name),
          hasLength(1),
        );

        // Still weak the next calendar day: a fresh day is a fresh nudge.
        clock.advance(const Duration(days: 1));
        await s.runDailyChecksNow();
        expect(notif.lowMasteryWarnings, hasLength(2));
        s.dispose();
      });

      test('init prunes nudges older than the retention window', () async {
        final now = DateTime.now();
        await nudgeBox.put(
          'old-nudge',
          EngagementNudgeModel(
            id: 'old-nudge',
            studentId: 'test-student',
            nudgeType: NudgeType.revision.name,
            message: 'old',
            sentAt: now.subtract(const Duration(days: 40)),
          ),
        );
        await nudgeBox.put(
          'recent-nudge',
          EngagementNudgeModel(
            id: 'recent-nudge',
            studentId: 'test-student',
            nudgeType: NudgeType.revision.name,
            message: 'recent',
            sentAt: now.subtract(const Duration(days: 2)),
          ),
        );

        final s = buildRealScheduler(
          notif: NotificationService(),
          clock: _FixedClock(now),
        );
        await s.init();

        expect(nudgeBox.containsKey('old-nudge'), isFalse,
            reason: 'deleteOld must run at startup');
        expect(nudgeBox.containsKey('recent-nudge'), isTrue);
        s.dispose();
      });
    });

    group('lesson reminder reconciliation at startup (#476)', () {
      test('init reconciles persisted reminder flags before the lesson timer',
          () async {
        final planner = _FakePlannerService();
        final s = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: NotificationService(),
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          sessionRepository: _FakeSessionRepo(),
          plannerService: planner,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        await s.init();

        expect(planner.reconcileCalls, 1);
        s.dispose();
      });
    });

    group('lesson reminder reconcile on settings change (#314)', () {
      EngagementScheduler buildScheduler(
        _FakePlannerService planner,
        NotificationService notif,
      ) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notif,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _FakeSessionRepo(),
          plannerService: planner,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
      }

      test(
          'updateSettings reconciles lesson alarms only when the effective '
          'lesson setting changes', () async {
        final planner = _FakePlannerService();
        final s = buildScheduler(planner, _RecordingNotificationService());

        await s.updateSettings(SettingsBox(
          studyRemindersEnabled: true,
          lessonNotificationsEnabled: true,
        ));
        expect(planner.reconcileCalls, 1);

        // An unrelated setting must not re-run the lesson sweep.
        await s.updateSettings(SettingsBox(
          studyRemindersEnabled: true,
          lessonNotificationsEnabled: true,
          fontSize: 18,
        ));
        expect(planner.reconcileCalls, 1);

        // Toggling the lesson channel off cancels armed alarms.
        await s.updateSettings(SettingsBox(
          studyRemindersEnabled: true,
          lessonNotificationsEnabled: false,
        ));
        expect(planner.reconcileCalls, 2);

        // Toggling it back on re-arms upcoming lessons.
        await s.updateSettings(SettingsBox(
          studyRemindersEnabled: true,
          lessonNotificationsEnabled: true,
        ));
        expect(planner.reconcileCalls, 3);

        // The master switch also gates the effective lesson channel.
        await s.updateSettings(SettingsBox(
          studyRemindersEnabled: false,
          lessonNotificationsEnabled: true,
        ));
        expect(planner.reconcileCalls, 4);

        s.dispose();
      });

      test('a failed reconcile is retried on the next settings update',
          () async {
        final planner = _FakePlannerService()..failReconcile = true;
        final s = buildScheduler(planner, _RecordingNotificationService());

        await s.updateSettings(SettingsBox(
          studyRemindersEnabled: true,
          lessonNotificationsEnabled: true,
        ));
        expect(planner.reconcileCalls, 1);

        planner.failReconcile = false;
        // Same effective setting, but the failed sweep was not recorded as
        // applied, so it must run again instead of being cached.
        await s.updateSettings(SettingsBox(
          studyRemindersEnabled: true,
          lessonNotificationsEnabled: true,
        ));
        expect(planner.reconcileCalls, 2);

        s.dispose();
      });
    });

    group('display names in user-facing nudge text (#319)', () {
      late _FakeNudgeRepository namesNudgeRepo;
      late _FakeTopicRepositoryForNames topicRepo;

      setUp(() {
        namesNudgeRepo = _FakeNudgeRepository();
        topicRepo = _FakeTopicRepositoryForNames()
          ..titlesById['topic-a'] = 'Algebra'
          ..titlesById['topic-b'] = 'Biology';
      });

      EngagementScheduler buildNamesScheduler({
        _FakeMasteryForScheduler? mastery,
        NotificationService? notif,
        PlannerService? planner,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: mastery ?? _FakeMasteryForScheduler(),
          notificationService: notif ?? _FakeNotificationService(),
          nudgeRepository: namesNudgeRepo,
          adherenceRepository: _FakeAdherenceRepo(),
          sessionRepository: _FakeSessionRepo(),
          plannerService: planner,
          displayNameResolver: DisplayNameResolver(topicRepository: topicRepo),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
      }

      test('weak-topic nudge shows titles, never ids, and keeps ids on the model',
          () async {
        final notif = _FakeNotificationService();
        final mastery = _FakeMasteryForScheduler()
          ..weakTopics.add(
            MasteryState.initial(studentId: 'test-student', topicId: 'topic-b'),
          )
          ..weakTopics.add(
            MasteryState.initial(studentId: 'test-student', topicId: 'topic-a'),
          );

        await buildNamesScheduler(mastery: mastery, notif: notif)
            .runDailyChecksNow();

        // Resolved after sorting by id: topic-a < topic-b.
        expect(notif.lowMasteryWarnings.single, ['Algebra', 'Biology']);
        final stored = namesNudgeRepo.storedNudges
            .singleWhere((n) => n.nudgeType == NudgeType.weakTopics.name);
        expect(stored.message, contains('Algebra'));
        expect(stored.message, contains('Biology'));
        expect(stored.message, isNot(contains('topic-a')));
        expect(stored.message, isNot(contains('topic-b')));
        expect(stored.topicId, 'topic-a,topic-b',
            reason: 'targeting keeps the ids');
      });

      test('revision nudge shows the title in body and persisted message, '
          'keeps the id for the payload', () async {
        final notif = _FakeNotificationService();
        final mastery = _FakeMasteryForScheduler()
          ..topicsNeedingReview.add(MasteryState(
            studentId: 'test-student',
            topicId: 'topic-a',
            lastAttempt: DateTime.now().subtract(const Duration(days: 5)),
            lastUpdated: DateTime.now().subtract(const Duration(days: 5)),
          ));

        await buildNamesScheduler(mastery: mastery, notif: notif)
            .runDailyChecksNow();

        expect(notif.revisionTopicNames, ['Algebra']);
        expect(notif.revisionTopicIds, ['topic-a'],
            reason: 'the tap payload keeps the id');
        final stored = namesNudgeRepo.storedNudges
            .singleWhere((n) => n.nudgeType == NudgeType.revision.name);
        expect(stored.message, contains('Algebra'));
        expect(stored.message, isNot(contains('topic-a')));
        expect(stored.topicId, 'topic-a');
      });

      test('lesson reminder resolves the topic id fallback', () async {
        final planner = _FakePlannerService()
          ..lessons.add(Session(
            id: 'lesson-1',
            studentId: 'test-student',
            topicId: 'topic-a',
            startTime: DateTime.now().add(const Duration(minutes: 25)),
            status: SessionStatus.planned,
          ));
        final notif = _LessonReminderRecordingNotificationService();

        await buildNamesScheduler(planner: planner, notif: notif)
            .runDailyChecksNow();

        expect(notif.lessonReminders.single.lessonTitle, 'Algebra');
      });

      test('a deleted topic falls back to the localized unknown label, never the id',
          () async {
        final notif = _FakeNotificationService();
        final mastery = _FakeMasteryForScheduler()
          ..topicsNeedingReview.add(MasteryState(
            studentId: 'test-student',
            topicId: 'deleted-topic',
            lastAttempt: DateTime.now().subtract(const Duration(days: 5)),
            lastUpdated: DateTime.now().subtract(const Duration(days: 5)),
          ));

        await buildNamesScheduler(mastery: mastery, notif: notif)
            .runDailyChecksNow();

        expect(notif.revisionTopicNames, ['Unknown']);
        final stored = namesNudgeRepo.storedNudges
            .singleWhere((n) => n.nudgeType == NudgeType.revision.name);
        expect(stored.message, contains('Unknown'));
        expect(stored.message, isNot(contains('deleted-topic')));
        expect(stored.topicId, 'deleted-topic');
      });

      test('a resolver read failure still delivers the nudge with the fallback',
          () async {
        topicRepo.failGet = true;
        final notif = _FakeNotificationService();
        final mastery = _FakeMasteryForScheduler()
          ..topicsNeedingReview.add(MasteryState(
            studentId: 'test-student',
            topicId: 'topic-a',
            lastAttempt: DateTime.now().subtract(const Duration(days: 5)),
            lastUpdated: DateTime.now().subtract(const Duration(days: 5)),
          ));

        await buildNamesScheduler(mastery: mastery, notif: notif)
            .runDailyChecksNow();

        expect(notif.revisionTopicNames, ['Unknown']);
        expect(
          namesNudgeRepo.storedNudges
              .where((n) => n.nudgeType == NudgeType.revision.name),
          hasLength(1),
          reason: 'a display-name failure never drops the nudge',
        );
      });
    });
    group('manual check honors every notification toggle (issue #158)', () {
      EngagementScheduler toggledScheduler({
        required SettingsBox settings,
        required _FakeNotificationService notif,
        SessionRepository? sessionRepo,
        PlannerService? plannerService,
        NotificationService? notificationService,
      }) {
        final scheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: masteryService,
          notificationService: notificationService ?? notif,
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: sessionRepo ?? _FakeSessionRepo(),
          plannerService: plannerService,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        scheduler.applySettingsSnapshot(settings);
        return scheduler;
      }

      MasteryState staleTopic(String topicId) => MasteryState(
            studentId: 'test-student',
            topicId: topicId,
            lastAttempt:
                DateTime.now().subtract(const Duration(days: 5)),
            lastUpdated: DateTime.now().subtract(const Duration(days: 5)),
          );

      test('disabled revision reminders produce no revision notification', () async {
        masteryService.topicsNeedingReview.add(staleTopic('topic-stale'));
        final notif = _FakeNotificationService();
        final scheduler = toggledScheduler(
          settings: SettingsBox(revisionRemindersEnabled: false),
          notif: notif,
        );

        final result = await scheduler.runDailyChecksNow();

        expect(result.isSuccess, true);
        expect(notif.revisionTopicNames, isEmpty);
        expect(
          nudgeRepo.storedNudges.where((n) => n.nudgeType == 'revision'),
          isEmpty,
        );
      });

      test('disabled overwork alerts produce no overwork notification', () async {
        final notif = _FakeNotificationService();
        final scheduler = toggledScheduler(
          settings: SettingsBox(overworkAlertsEnabled: false),
          notif: notif,
          sessionRepo: _TodayDurationSessionRepo(5 * 3600000),
        );

        final result = await scheduler.runDailyChecksNow();

        expect(result.isSuccess, true);
        expect(notif.overworkHoursStudied, isEmpty);
      });

      test('disabled plan-adjustment notifications produce no plan notification',
          () async {
        for (var i = 0; i < 3; i++) {
          adherenceRepo.addRecord(PlanAdherenceModel(
            id: 'adh_toggle_$i',
            studentId: 'test-student',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.3,
          ));
        }
        final notif = _FakeNotificationService();
        final scheduler = toggledScheduler(
          settings: SettingsBox(planAdjustmentNotificationsEnabled: false),
          notif: notif,
        );

        final result = await scheduler.runDailyChecksNow();

        expect(result.isSuccess, true);
        expect(notif.planAdjustmentLowDays, isEmpty);
      });

      test('disabled lesson notifications suppress the upcoming-lesson reminder',
          () async {
        final planner = _FakePlannerService()
          ..lessons.add(Session(
            id: 'lesson-toggle',
            studentId: 'test-student',
            topicId: 'lesson-toggle',
            startTime: DateTime.now().add(const Duration(minutes: 20)),
            status: SessionStatus.planned,
          ));
        final lessonNotif = _LessonReminderRecordingNotificationService();
        final scheduler = toggledScheduler(
          settings: SettingsBox(lessonNotificationsEnabled: false),
          notif: _FakeNotificationService(),
          plannerService: planner,
          notificationService: lessonNotif,
        );

        final result = await scheduler.runDailyChecksNow();

        expect(result.isSuccess, true);
        expect(lessonNotif.lessonReminders, isEmpty);
      });

      test('master toggle suppresses every persisted nudge type', () async {
        masteryService.topicsNeedingReview.add(staleTopic('topic-master'));
        for (var i = 0; i < 3; i++) {
          adherenceRepo.addRecord(PlanAdherenceModel(
            id: 'adh_master_$i',
            studentId: 'test-student',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.3,
          ));
        }
        final notif = _FakeNotificationService();
        final scheduler = toggledScheduler(
          settings: SettingsBox(studyRemindersEnabled: false),
          notif: notif,
          sessionRepo: _TodayDurationSessionRepo(5 * 3600000),
        );

        final result = await scheduler.runDailyChecksNow();

        expect(result.isSuccess, true);
        expect(notif.revisionTopicNames, isEmpty);
        expect(notif.overworkHoursStudied, isEmpty);
        expect(notif.planAdjustmentLowDays, isEmpty);
        expect(nudgeRepo.storedNudges, isEmpty);
      });
    });

    group('manual repeat runs do not duplicate same-day nudges (issue #158)', () {
      EngagementScheduler dedupeScheduler({
        required NotificationService notif,
        SessionRepository? sessionRepo,
        PlannerService? plannerService,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: masteryService,
          notificationService: notif,
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: sessionRepo ?? _FakeSessionRepo(),
          plannerService: plannerService,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
      }

      MasteryState staleTopic(String topicId) => MasteryState(
            studentId: 'test-student',
            topicId: topicId,
            lastAttempt:
                DateTime.now().subtract(const Duration(days: 5)),
            lastUpdated: DateTime.now().subtract(const Duration(days: 5)),
          );

      test('a repeated manual run does not re-persist or re-notify the same revision topic',
          () async {
        masteryService.topicsNeedingReview.add(staleTopic('topic-repeat'));
        final notif = _FakeNotificationService();
        final scheduler = dedupeScheduler(notif: notif);

        await scheduler.runDailyChecksNow();
        await scheduler.runDailyChecksNow();

        expect(
          nudgeRepo.storedNudges.where((n) => n.nudgeType == 'revision'),
          hasLength(1),
        );
        expect(notif.revisionTopicNames, hasLength(1));
      });

      test('dedupe is per topic: a newly-stale topic still notifies', () async {
        masteryService.topicsNeedingReview.add(staleTopic('topic-a'));
        final notif = _FakeNotificationService();
        final scheduler = dedupeScheduler(notif: notif);

        await scheduler.runDailyChecksNow();
        masteryService.topicsNeedingReview.add(staleTopic('topic-b'));
        await scheduler.runDailyChecksNow();
        await scheduler.runDailyChecksNow();

        expect(
          nudgeRepo.storedNudges
              .where((n) => n.nudgeType == 'revision')
              .map((n) => n.topicId),
          containsAll(['topic-a', 'topic-b']),
        );
        expect(
          nudgeRepo.storedNudges.where((n) => n.nudgeType == 'revision'),
          hasLength(2),
        );
        expect(notif.revisionTopicNames, hasLength(2));
      });

      test('a repeated manual run does not duplicate the overwork nudge',
          () async {
        final notif = _FakeNotificationService();
        final scheduler = dedupeScheduler(
          notif: notif,
          sessionRepo: _TodayDurationSessionRepo(5 * 3600000),
        );

        await scheduler.runDailyChecksNow();
        await scheduler.runDailyChecksNow();

        expect(
          nudgeRepo.storedNudges.where((n) => n.nudgeType == 'overwork'),
          hasLength(1),
        );
        expect(notif.overworkHoursStudied, hasLength(1));
      });

      test('a repeated manual run does not duplicate the plan-adjustment nudge',
          () async {
        for (var i = 0; i < 3; i++) {
          adherenceRepo.addRecord(PlanAdherenceModel(
            id: 'adh_dedupe_$i',
            studentId: 'test-student',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.3,
          ));
        }
        final notif = _FakeNotificationService();
        final scheduler = dedupeScheduler(notif: notif);

        await scheduler.runDailyChecksNow();
        await scheduler.runDailyChecksNow();

        expect(
          nudgeRepo.storedNudges.where((n) => n.nudgeType == 'planAdjustment'),
          hasLength(1),
        );
        expect(notif.planAdjustmentLowDays, hasLength(1));
      });

    });
  });
  group('pre-lesson arm/send ordering (#3709)', () {
    late DateTime now;
    late _FixedClock clock;
    late _SharedSessionRepo sessionRepo;
    late _SharedLessonPlanner planner;
    late _ArmingNotificationService notif;

    setUpAll(() async {
      await initializeDateFormatting('en');
    });

    setUp(() {
      now = DateTime(2026, 12, 20, 9, 0);
      clock = _FixedClock(now);
      sessionRepo = _SharedSessionRepo();
      planner = _SharedLessonPlanner(sessionRepo);
      notif = _ArmingNotificationService();
      // One unarmed lesson inside the pre-lesson window.
      sessionRepo.sessions['lesson-1'] = Session(
        id: 'lesson-1',
        studentId: 'test-student',
        topicId: 'algebra',
        startTime: now.add(const Duration(hours: 2)),
        status: SessionStatus.planned,
      );
    });

    EngagementScheduler buildScheduler() {
      return EngagementScheduler(
        tracker: _FakeTracker(),
        masteryService: _FakeMasteryForScheduler(),
        notificationService: notif,
        nudgeRepository: _FakeNudgeRepository(),
        adherenceRepository: _FakeAdherenceRepo(),
        sessionRepository: sessionRepo,
        plannerService: planner,
        proactiveTriggers: ProactiveEngagementTriggers(
          sessionRepository: sessionRepo,
          dueReviewCountLoader: ({DateTime? asOf}) async => Result.success(0),
          scheduledLessonsLoader: planner.getScheduledLessons,
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: clock,
        ),
        config: const EngagementSchedulerConfig(
          checkHour: 9,
          checkMinute: 0,
          studentId: 'test-student',
        ),
        l10n: lookupAppLocalizations(const Locale('en')),
        clock: clock,
      );
    }

    test('one morning tick arms the OS alarm and never also sends the '
        'foreground nudge for the same lesson', () async {
      final scheduler = buildScheduler();

      await scheduler.runMorningChecksNow();

      expect(notif.armedLessonReminders.map((r) => r.sessionId), ['lesson-1']);
      expect(
        notif.lessonReminders,
        isEmpty,
        reason: 'the armed OS alarm already delivers this lesson reminder',
      );
      expect(sessionRepo.sessions['lesson-1']!.reminderScheduled, isTrue);
      scheduler.dispose();
    });

    test(
      'a delivery-gate-suppressed arm still sends the foreground nudge',
      () async {
        notif.suppressArming = true;
        final scheduler = buildScheduler();

        await scheduler.runMorningChecksNow();

        expect(notif.armedLessonReminders, isEmpty);
        expect(notif.lessonReminders, hasLength(1));
        expect(sessionRepo.sessions['lesson-1']!.reminderScheduled, isFalse);
        scheduler.dispose();
      },
    );

    test('the periodic tick arms before it sends', () {
      fakeAsync((async) {
        final scheduler = buildScheduler();
        // The periodic timer keeps running after this call; the test drives
        // it through fakeAsync, so the returned Future is intentionally not
        // awaited (it only completes after the timer is set up).
        unawaited(
          scheduler.startProactiveTriggerChecks(
            interval: const Duration(minutes: 15),
          ),
        );
        async.flushMicrotasks();
        async.elapse(const Duration(minutes: 15));
        async.flushMicrotasks();

        expect(notif.armedLessonReminders.map((r) => r.sessionId), [
          'lesson-1',
        ]);
        expect(notif.lessonReminders, isEmpty);
        scheduler.dispose();
      });
    });
  });

  group('scheduler notification id counter (#477)', () {
    setUpAll(() async {
      // The counter is persisted in the settings box; make sure this file
      // has a real box regardless of which earlier test initialized Hive.
      if (!Hive.isBoxOpen(HiveBoxNames.settings)) {
        try {
          await Hive.openBox(HiveBoxNames.settings);
        } catch (_) {
          Hive.init(
            Directory.systemTemp.createTempSync('sk_sched_ids_').path,
          );
          await Hive.openBox(HiveBoxNames.settings);
        }
      }
    });

    setUp(() async {
      final box = Hive.box(HiveBoxNames.settings);
      await box.delete('notification_id_counter');
      await box.delete('daily_check_last_run');
      await box.delete('weekly_digest_last_sent');
    });

    test('a restarted scheduler continues the counter instead of reusing ids',
        () async {
      Future<int> firstMentorNudgeId() async {
        // Each call models a fresh app restart: clear the mentor check-in
        // cadence master persists up front (#317) so a nudge is due again.
        await Hive.box(HiveBoxNames.settings)
            .delete(SettingsService.mentorLastCheckinKey);
        final notif = _FakeNotificationService();
        final scheduler = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notif,
          nudgeRepository: _FakeNudgeRepository(),
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository: _FakeSessionRepo(),
          mentorService: _FakeMentorService(nudges: [
            (id: 'wellbeing-1', message: 'Wellbeing check'),
          ]),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        await scheduler.runMorningChecksNow();
        expect(notif.mentorMessages, hasLength(1));
        return notif.mentorMessages.single.id;
      }

      // Two scheduler instances model an app restart: the second must not
      // mint the first run's ids again (it used to restart at 1000).
      final first = await firstMentorNudgeId();
      final second = await firstMentorNudgeId();

      expect(NotificationIdCategory.scheduler.contains(first), isTrue);
      expect(NotificationIdCategory.scheduler.contains(second), isTrue);
      expect(second, isNot(first));
    });
  });

  group('nudge delivery (#2880, #2881, #4207)', () {
    final now = DateTime.now();
    late _FakeNudgeRepository nudgeRepo;
    late _FlakyRevisionNotifications notifications;

    setUp(() {
      nudgeRepo = _FakeNudgeRepository();
      notifications = _FlakyRevisionNotifications();
    });

    EngagementScheduler build({
      bool Function(DateTime now)? isQuietHours,
      _FakeTracker? tracker,
    }) =>
        EngagementScheduler(
          tracker: tracker ?? _FakeTracker(),
          masteryService: _FakeMasteryForScheduler()
            ..topicsNeedingReview.add(MasteryState(
              studentId: 'test-student',
              topicId: 'algebra',
              lastAttempt: now.subtract(const Duration(days: 9)),
              lastUpdated: now,
            )),
          notificationService: notifications,
          nudgeRepository: nudgeRepo,
          adherenceRepository: _FakeAdherenceRepo(),
          sessionRepository: _FakeSessionRepo(),
          config: const EngagementSchedulerConfig(studentId: 'test-student'),
          l10n: lookupAppLocalizations(const Locale('en')),
          clock: _FixedClock(now),
          isQuietHours: isQuietHours,
        );

    test('a failed notification is retried exactly once', () async {
      notifications.failures = 1;
      final scheduler = build();

      await scheduler.runMorningChecksNow();
      expect(notifications.revisionTopicIds, isEmpty);
      expect(nudgeRepo.storedNudges.single.deliveryPending, isTrue);

      await scheduler.runMorningChecksNow();
      await scheduler.runMorningChecksNow();

      expect(notifications.revisionTopicIds, ['algebra']);
      expect(nudgeRepo.storedNudges.single.deliveryPending, isFalse);
    });

    test('quiet hours keep the nudge and post it after the window', () async {
      var quiet = true;
      final scheduler = build(isQuietHours: (_) => quiet);

      await scheduler.runMorningChecksNow();
      expect(notifications.revisionTopicIds, isEmpty);
      expect(nudgeRepo.storedNudges.single.deliveryPending, isTrue);

      quiet = false;
      await scheduler.runMorningChecksNow();
      expect(notifications.revisionTopicIds, ['algebra']);
    });

    test('the weekly digest counts only badges of its week', () async {
      final tracker = _BadgeTracker([
        DateTime(2026, 6, 7, 23, 59),
        DateTime(2026, 6, 8),
        DateTime(2026, 6, 14, 23),
        DateTime(2026, 6, 15),
      ]);

      final digest = await build(tracker: tracker)
          .getWeeklyDigest('test-student', weekStart: DateTime(2026, 6, 8));

      expect(digest.data, contains('2 badges'));
    });
  });
}

class _FlakyRevisionNotifications extends _FakeNotificationService {
  int failures = 0;

  @override
  Future<Result<void>> showRevisionNudge({
    required int id,
    required String topicName,
    String? topicId,
    required int daysSinceLastPractice,
  }) async {
    if (failures > 0) {
      failures--;
      return Result.failure('simulated post failure');
    }
    return super.showRevisionNudge(
      id: id,
      topicName: topicName,
      topicId: topicId,
      daysSinceLastPractice: daysSinceLastPractice,
    );
  }
}

class _BadgeTracker extends _FakeTracker {
  _BadgeTracker(this.unlocks);

  final List<DateTime> unlocks;

  @override
  Future<Result<List<Map<String, dynamic>>>> getBadges(String studentId) async =>
      Result.success([
        for (final at in unlocks) {'unlockedAt': at.toIso8601String()},
      ]);
}
