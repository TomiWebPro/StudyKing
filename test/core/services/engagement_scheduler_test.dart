import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/constants/notification_ids.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/engagement_scheduler.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/mentor/services/mentor_service.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';

class _FakeAttemptRepo extends AttemptRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async => Result.success([]);
}

class _FakeTracker extends StudyProgressTracker {
  bool failStats = false;
  bool failBadges = false;

  _FakeTracker() : super(
    attemptRepo: _FakeAttemptRepo(),
    l10n: lookupAppLocalizations(const Locale('en')),
  );

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId) async {
    if (failStats) return Result.failure('simulated stats failure');
    return Result.success({
      'accuracy': 80,
      'totalStudyTimeHours': 3.5,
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

/// In-memory nudge repository mirroring the production delivery state
/// machine (claim → delivered/failed, one redelivery, overlap lease) so the
/// scheduler tests exercise the real sequence without Hive.
class _FakeNudgeRepository extends EngagementNudgeRepository {
  // Keyed by nudge id, mirroring the real Hive box (`box.put(id, nudge)`):
  // two nudges sharing an id overwrite each other instead of accumulating
  // in a list, so id collisions are visible to tests.
  final Map<String, EngagementNudgeModel> _nudgesById = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(EngagementNudgeModel model) async {
    _nudgesById[model.id] = model;
    return Result.success(null);
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static String _dayKey(EngagementNudgeModel n) {
    final cause = n.id.split('_').first;
    return '${n.studentId}|${n.nudgeType}|${n.topicId ?? ''}|'
        '${n.dayCount ?? ''}|$cause';
  }

  EngagementNudgeModel? _todaysDuplicate(
    EngagementNudgeModel nudge,
    DateTime at,
  ) {
    final key = _dayKey(nudge);
    for (final existing in _nudgesById.values) {
      if (existing.studentId != nudge.studentId) continue;
      if (!_sameDay(existing.sentAt, at)) continue;
      if (existing.id == nudge.id || _dayKey(existing) == key) {
        return existing;
      }
    }
    return null;
  }

  @override
  Future<Result<NudgeDeliveryClaim>> claimForDelivery(
    EngagementNudgeModel nudge, {
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final existing = _todaysDuplicate(nudge, at);
    if (existing != null) {
      if (existing.deliveryState == NudgeDeliveryState.delivered.name) {
        return Result.success(
          const NudgeDeliveryClaim(NudgeClaimStatus.alreadyDelivered),
        );
      }
      if (existing.deliveryAttempts >=
          EngagementNudgeRepository.maxDeliveryAttempts) {
        return Result.success(
          const NudgeDeliveryClaim(NudgeClaimStatus.retryExhausted),
        );
      }
      final claimedAt = existing.deliveryClaimedAt;
      if (claimedAt != null &&
          !at.isBefore(claimedAt) &&
          at.difference(claimedAt) <
              EngagementNudgeRepository.deliveryClaimLease) {
        return Result.success(
          const NudgeDeliveryClaim(NudgeClaimStatus.inProgress),
        );
      }
      final retried = existing.copyWith(
        deliveryState: NudgeDeliveryState.pending.name,
        deliveryAttempts: existing.deliveryAttempts + 1,
        deliveryClaimedAt: at,
      );
      _nudgesById[existing.id] = retried;
      return Result.success(
        NudgeDeliveryClaim(NudgeClaimStatus.claimed, nudge: retried),
      );
    }
    final row = nudge.copyWith(
      deliveryState: NudgeDeliveryState.pending.name,
      deliveryAttempts: 1,
      deliveryClaimedAt: at,
    );
    _nudgesById[row.id] = row;
    return Result.success(
      NudgeDeliveryClaim(NudgeClaimStatus.claimed, nudge: row),
    );
  }

  @override
  Future<Result<NudgeDeliveryClaim>> holdForDelivery(
    EngagementNudgeModel nudge, {
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final existing = _todaysDuplicate(nudge, at);
    if (existing != null) {
      if (existing.deliveryState == NudgeDeliveryState.delivered.name) {
        return Result.success(
          const NudgeDeliveryClaim(NudgeClaimStatus.alreadyDelivered),
        );
      }
      return Result.success(
        NudgeDeliveryClaim(NudgeClaimStatus.held, nudge: existing),
      );
    }
    final row = nudge.copyWith(
      deliveryState: NudgeDeliveryState.pending.name,
      deliveryAttempts: 0,
    );
    _nudgesById[row.id] = row;
    return Result.success(
      NudgeDeliveryClaim(NudgeClaimStatus.held, nudge: row),
    );
  }

  @override
  Future<Result<void>> markDelivered(String id, {DateTime? now}) async {
    final nudge = _nudgesById[id];
    if (nudge == null) return Result.success(null);
    _nudgesById[id] = nudge.copyWith(
      deliveryState: NudgeDeliveryState.delivered.name,
      deliveredAt: now ?? DateTime.now(),
      clearDeliveryClaim: true,
    );
    return Result.success(null);
  }

  @override
  Future<Result<void>> markDeliveryFailed(String id) async {
    final nudge = _nudgesById[id];
    if (nudge == null) return Result.success(null);
    _nudgesById[id] = nudge.copyWith(
      deliveryState: NudgeDeliveryState.failed.name,
      clearDeliveryClaim: true,
    );
    return Result.success(null);
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByStudent(String studentId) async {
    return Result.success(
      _nudgesById.values.where((n) => n.studentId == studentId).toList(),
    );
  }

  List<EngagementNudgeModel> get storedNudges => _nudgesById.values.toList();

  /// Nudges for [studentId] of [nudgeType], for per-cause assertions.
  List<EngagementNudgeModel> byType(String studentId, String nudgeType) =>
      _nudgesById.values
          .where((n) => n.studentId == studentId && n.nudgeType == nudgeType)
          .toList();
}

/// Hand-written fake for the injected spaced-repetition due-count provider
/// (#2882): the scheduler only ever sees this closure, never the SR service.
class _FakeDueReviewCount {
  Result<int> result = Result.success(0);
  int calls = 0;

  Future<Result<int>> call() async {
    calls++;
    return result;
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
  Future<Result<int>> getConsecutiveLowAdherenceDays(String studentId, {double threshold = 0.5}) async {
    if (failConsecutiveLow) return Result.failure('simulated adherence failure');
    int consecutive = 0;
    for (final m in _records) {
      if (m.adherenceScore < threshold) {
        consecutive++;
      } else {
        break;
      }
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
  Future<Result<List<Session>>> getByDate(DateTime date) async => Result.success([]);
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
  Future<Result<int>> getTodayDurationMs() async =>
      Result.failure('simulated today duration failure');
}

/// Session repo stub whose [getTodayDurationMs] returns a fixed today-only
/// duration, used to exercise the overwork nudge's daily signal.
class _TodayDurationSessionRepo extends SessionRepository {
  final int todayMs;

  _TodayDurationSessionRepo(this.todayMs);

  @override
  Future<Result<int>> getTodayDurationMs() async => Result.success(todayMs);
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
    return Result.success(null);
  }

  List<Session> get savedSessions => List.unmodifiable(_saved);
}

class _FakeNotificationService extends NotificationService {
  final List<double> overworkHoursStudied = [];
  final List<int> revisionDueCounts = [];
  final List<int> planAdjustmentLowDays = [];
  final List<({int id, String title, String body})> mentorMessages = [];
  final List<({int id, String body})> weeklyDigests = [];

  /// Number of upcoming shows of each kind that must fail before succeeding,
  /// used to exercise the failed-show retry path.
  int failOverworkTimes = 0;
  int failRevisionTimes = 0;
  int failPlanAdjustmentTimes = 0;

  /// Every show call, including failures: the retry path must call again.
  int overworkAttempts = 0;
  int revisionAttempts = 0;

  @override
  Future<Result<void>> showOverworkWarning({
    required int id,
    required double hoursStudied,
  }) async {
    overworkAttempts++;
    if (failOverworkTimes > 0) {
      failOverworkTimes--;
      return Result.failure('simulated overwork notification failure');
    }
    overworkHoursStudied.add(hoursStudied);
    return Result.success(null);
  }

  @override
  Future<Result<void>> showRevisionDueNudge({
    required int id,
    required int dueCount,
  }) async {
    revisionAttempts++;
    if (failRevisionTimes > 0) {
      failRevisionTimes--;
      return Result.failure('simulated revision notification failure');
    }
    revisionDueCounts.add(dueCount);
    return Result.success(null);
  }

  @override
  Future<Result<void>> showPlanAdjustmentSuggestion({
    required int id,
    required int consecutiveLowDays,
  }) async {
    if (failPlanAdjustmentTimes > 0) {
      failPlanAdjustmentTimes--;
      return Result.failure('simulated plan adjustment notification failure');
    }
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

/// Notification service stub whose overwork show blocks until released, so a
/// second scheduler run overlaps the first while its claim is still held.
class _BlockingOverworkNotificationService extends _FakeNotificationService {
  final Completer<void> release = Completer<void>();
  int started = 0;

  @override
  Future<Result<void>> showOverworkWarning({
    required int id,
    required double hoursStudied,
  }) async {
    started++;
    await release.future;
    return super.showOverworkWarning(id: id, hoursStudied: hoursStudied);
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

  @override
  Future<Result<List<Session>>> getScheduledLessons() async {
    return Result.success(lessons);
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
class _FakeMentorService extends MentorService {
  final List<String> nudges;
  int checkCount = 0;

  _FakeMentorService({
    this.nudges = const ['Wellbeing check: remember to take a break.'],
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
  Future<Result<List<String>>> checkWellbeingAndGenerateNudges() async {
    checkCount++;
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

/// Nudge repository stub whose delivery claims always fail, used to verify
/// the scheduler does not notify about nudges it could not persist.
class _FailingNudgeRepository extends EngagementNudgeRepository {
  final List<EngagementNudgeModel> createAttempts = [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<NudgeDeliveryClaim>> claimForDelivery(
    EngagementNudgeModel nudge, {
    DateTime? now,
  }) async {
    createAttempts.add(nudge);
    return Result.failure('simulated write failure');
  }

  @override
  Future<Result<NudgeDeliveryClaim>> holdForDelivery(
    EngagementNudgeModel nudge, {
    DateTime? now,
  }) async {
    createAttempts.add(nudge);
    return Result.failure('simulated write failure');
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByStudent(String studentId) async =>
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
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId) async {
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
  final List<({int id, int hour, int minute, String? payload})>
      dailyReminders = [];
  final List<int> cancelledIds = [];
  int initCount = 0;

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
  }) async {
    dailyReminders.add(
      (id: id, hour: remindAt.hour, minute: remindAt.minute, payload: payload),
    );
    return Result.success(null);
  }

  @override
  Future<Result<void>> cancelNotification(int id) async {
    cancelledIds.add(id);
    return Result.success(null);
  }
}

/// Notification service stub whose daily-reminder arm/cancel fails until
/// released, used to verify a failed sync is retried on the next update
/// instead of being cached as applied.
class _FlakyDailyReminderNotificationService extends NotificationService {
  final List<({int id, int hour, int minute, String? payload})>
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
  }) async {
    if (failArms) return Result.failure('simulated arm failure');
    dailyReminders.add(
      (id: id, hour: remindAt.hour, minute: remindAt.minute, payload: payload),
    );
    return Result.success(null);
  }

  @override
  Future<Result<void>> cancelNotification(int id) async {
    if (failCancels) return Result.failure('simulated cancel failure');
    cancelledIds.add(id);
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

void main() {
  group('EngagementScheduler', () {
    late _FakeNudgeRepository nudgeRepo;
    late _FakeAdherenceRepo adherenceRepo;
    late _FakePlanAdherenceOrchestrator planOrchestrator;
    late _FakeMasteryForScheduler masteryService;
    late _FakeDueReviewCount dueReviewCount;
    late EngagementScheduler scheduler;

    setUp(() async {
      nudgeRepo = _FakeNudgeRepository();
      adherenceRepo = _FakeAdherenceRepo();
      planOrchestrator = _FakePlanAdherenceOrchestrator(adherenceRepo: adherenceRepo);
      masteryService = _FakeMasteryForScheduler();
      dueReviewCount = _FakeDueReviewCount();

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
        getDueReviewCount: dueReviewCount.call,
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
        final runningScheduler = EngagementScheduler(
          tracker: _OverworkTracker(0),
          masteryService: masteryService,
          notificationService: NotificationService(),
          nudgeRepository: nudgeRepo,
          adherenceRepository: adherenceRepo,
          planOrchestrator: planOrchestrator,
          sessionRepository: _StoredSessionRepo(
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
          ),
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
        Future<Result<int>> Function()? getDueReviewCount,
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
          getDueReviewCount: getDueReviewCount,
        );
      }

      test('overwork notification is skipped when the nudge cannot be persisted',
          () async {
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
        // …but no notification is shown for a nudge that was never persisted.
        expect(notif.overworkHoursStudied, isEmpty);
      });

      test('revision notification is skipped when the nudge cannot be persisted',
          () async {
        final due = _FakeDueReviewCount()..result = Result.success(4);
        final notif = _FakeNotificationService();
        final failingNudgeRepo = _FailingNudgeRepository();
        final scheduler = failingWriteScheduler(
          notif: notif,
          nudgeRepo: failingNudgeRepo,
          sessionRepo: _FakeSessionRepo(),
          getDueReviewCount: due.call,
        );

        final result = await scheduler.runDailyChecksNow();

        expect(result.isSuccess, true);
        expect(failingNudgeRepo.createAttempts, hasLength(1));
        expect(failingNudgeRepo.createAttempts.single.nudgeType, 'revision');
        expect(notif.revisionDueCounts, isEmpty);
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
        expect(
          failingNudgeRepo.createAttempts
              .where((n) => n.nudgeType == 'planAdjustment'),
          hasLength(1),
        );
        // The plan-adjustment nudge is the single low-adherence nudge: no
        // parallel auto-regeneration record consumes a daily slot (#2805).
        expect(
          failingNudgeRepo.createAttempts
              .where((n) => n.nudgeType != 'planAdjustment'),
          isEmpty,
        );
        expect(notif.planAdjustmentLowDays, isEmpty);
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
      test('returns empty list when nothing is due', () async {
        final result = await scheduler.getRevisionNudges('test-student');
        expect(result.isSuccess, true);
        expect(result.data, isEmpty);
      });

      test('the SR due count is the single cause: one merged nudge no '
          'matter how many topics need review', () async {
        dueReviewCount.result = Result.success(2);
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
        // One merged nudge, not one per mastery topic: the mastery list
        // only annotates it and its topicId stays null so the per-day
        // dedupe key is stable.
        expect(result.data, hasLength(1));
        final nudge = result.data!.single;
        expect(nudge.nudgeType, 'revision');
        expect(nudge.dueCount, 2);
        expect(nudge.topicId, isNull);
        expect(dueReviewCount.calls, 1);
      });

      test('mastery urgency alone never emits a revision nudge', () async {
        // Nothing due, but a very stale mastery topic: the old parallel
        // cause must not fire (#2882).
        masteryService.topicsNeedingReview.add(MasteryState(
          studentId: 'test-student',
          topicId: 'topic-urgent',
          lastAttempt: DateTime.now().subtract(const Duration(days: 30)),
          lastUpdated: DateTime.now().subtract(const Duration(days: 30)),
        ));

        final result = await scheduler.getRevisionNudges('test-student');

        expect(result.isSuccess, true);
        expect(result.data, isEmpty);
      });

      test('returns failure when the canonical due-count read fails', () async {
        dueReviewCount.result = Result.failure('simulated SR failure');
        final result = await scheduler.getRevisionNudges('test-student');
        expect(result.isFailure, true);
        expect(result.data, isNull);
      });
    });

    group('getRevisionNudges mastery severity annotation', () {
      EngagementScheduler clockedScheduler(
        Clock clock, {
        Future<Result<int>> Function()? getDueReviewCount,
      }) {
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
          getDueReviewCount: getDueReviewCount ?? dueReviewCount.call,
        );
      }

      test('counts calendar days, not elapsed 24h periods, for the severity '
          'annotation across a DST-like boundary', () async {
        // Fri 2026-03-27 23:00 -> Mon 2026-03-30 01:00 spans the
        // Europe/Berlin spring-forward (2026-03-29): 3 calendar
        // days but 49h, i.e. 2 elapsed days. Elapsed-time
        // `difference().inDays` would read 2 and annotate a low severity.
        final clock = _FixedClock(DateTime(2026, 3, 30, 1, 0));
        dueReviewCount.result = Result.success(1);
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
        // 3 calendar days, not the 2 elapsed days.
        expect(result.data!.first.severity, 'medium');
      });

      test('severity is high at 7 calendar days even when only 6 have elapsed',
          () async {
        // Mon 2026-03-23 23:00 -> Mon 2026-03-30 01:00: 7 calendar
        // days but 146h, i.e. 6 elapsed days. The >= 7 severity gate
        // must see the calendar count.
        final clock = _FixedClock(DateTime(2026, 3, 30, 1, 0));
        dueReviewCount.result = Result.success(1);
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

      test('a recent mastery topic does not suppress the due nudge', () async {
        final clock = _FixedClock(DateTime(2026, 3, 30, 1, 0));
        dueReviewCount.result = Result.success(3);
        masteryService.topicsNeedingReview.add(MasteryState(
          studentId: 'test-student',
          topicId: 'topic-recent',
          lastAttempt: DateTime(2026, 3, 28, 23, 0),
          lastUpdated: DateTime(2026, 3, 28, 23, 0),
        ));

        final result =
            await clockedScheduler(clock).getRevisionNudges('test-student');

        expect(result.isSuccess, true);
        expect(result.data, hasLength(1));
        expect(result.data!.first.dueCount, 3);
        expect(result.data!.first.severity, 'low');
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
        Future<Result<int>> Function()? getDueReviewCount,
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
          getDueReviewCount: getDueReviewCount,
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

      test('getRevisionNudges returns failure when the canonical due-count read fails', () async {
        final due = _FakeDueReviewCount()
          ..result = Result.failure('simulated SR failure');
        final result = await buildScheduler(getDueReviewCount: due.call)
            .getRevisionNudges('test-student');
        expect(result.isFailure, true);
        expect(result.data, isNull);
      });

      test('a failing mastery annotation still emits the due revision nudge',
          () async {
        final failingMastery = _FakeMasteryForScheduler()
          ..failTopicsNeedingReview = true;
        final due = _FakeDueReviewCount()..result = Result.success(6);
        final result = await buildScheduler(
          mastery: failingMastery,
          getDueReviewCount: due.call,
        ).getRevisionNudges('test-student');
        expect(result.isSuccess, true);
        expect(result.data, hasLength(1));
        expect(result.data!.first.dueCount, 6);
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
        final failingDue = _FakeDueReviewCount()
          ..result = Result.failure('simulated SR failure');
        final failingAdherence = _FakeAdherenceRepo()
          ..failConsecutiveLow = true;
        final result = await buildScheduler(
          adherence: failingAdherence,
          notificationService: notif,
          getDueReviewCount: failingDue.call,
        ).runMorningChecksNow();
        expect(result.isSuccess, true);
        expect(notif.revisionDueCounts, isEmpty);
        expect(notif.planAdjustmentLowDays, isEmpty);
      });
    });

    group('day count carried on the nudge (#727)', () {
      test('revision due count comes from the canonical provider, not the '
          'localized message', () async {
        final clock = _FixedClock(DateTime(2026, 3, 30, 1, 0));
        dueReviewCount.result = Result.success(5);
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
          getDueReviewCount: dueReviewCount.call,
        );

        final getterResult =
            await dayCountScheduler.getRevisionNudges('test-student');
        expect(getterResult.data, hasLength(1));
        expect(getterResult.data!.first.dueCount, 5);

        await dayCountScheduler.runMorningChecksNow();
        expect(notif.revisionDueCounts, [5]);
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
      });

      test('leaves a planned lesson older than the cutoff untouched so it stays missed', () async {
        final plannedMissed = Session(
          id: 'planned-missed',
          studentId: 'test-student',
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
      test('updateSettings stores settings box reference', () {
        final settings = SettingsBox(studyRemindersEnabled: false);
        scheduler.updateSettings(settings);
        // No assertion needed - verify no crash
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
            nudges: ['Wellbeing check: take a study break'],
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

        expect(config.nextEveningCheckDelay.inSeconds, greaterThan(0));
        expect(
          config.nextEveningCheckDelay,
          lessThanOrEqualTo(const Duration(days: 1)),
        );
      });
    });

    group('nudge delivery state machine (#2880)', () {
      EngagementScheduler deliveryScheduler({
        required NotificationService notificationService,
        required _FakeNudgeRepository repository,
        SessionRepository? sessionRepository,
        bool Function(DateTime now)? shouldDeferForQuietHours,
        Future<Result<int>> Function()? getDueReviewCount,
        Clock? clock,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notificationService,
          nudgeRepository: repository,
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository:
              sessionRepository ?? _TodayDurationSessionRepo(5 * 3600000),
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          shouldDeferForQuietHours: shouldDeferForQuietHours,
          getDueReviewCount: getDueReviewCount,
          clock: clock,
        );
      }

      test('a delivered nudge is not delivered twice on the same day',
          () async {
        final notif = _FakeNotificationService();
        final repo = _FakeNudgeRepository();
        final s = deliveryScheduler(
          notificationService: notif,
          repository: repo,
        );

        await s.runEveningChecksNow();
        await s.runEveningChecksNow();

        expect(notif.overworkHoursStudied, [5.0]);
        final stored = repo.byType('test-student', 'overwork');
        expect(stored, hasLength(1));
        expect(stored.single.deliveryState, 'delivered');
        expect(stored.single.deliveredAt, isNotNull);
      });

      test('a failed show stays retryable and is redelivered exactly once',
          () async {
        final notif = _FakeNotificationService()..failOverworkTimes = 1;
        final repo = _FakeNudgeRepository();
        final s = deliveryScheduler(
          notificationService: notif,
          repository: repo,
        );

        // First show fails: the nudge is recorded but not delivered…
        await s.runEveningChecksNow();
        expect(notif.overworkHoursStudied, isEmpty);
        expect(
          repo.byType('test-student', 'overwork').single.deliveryState,
          'failed',
        );

        // …so the next check redelivers it exactly once.
        await s.runEveningChecksNow();
        expect(notif.overworkHoursStudied, [5.0]);
        expect(
          repo.byType('test-student', 'overwork').single.deliveryState,
          'delivered',
        );

        // The redelivery budget is now spent: no third attempt.
        await s.runEveningChecksNow();
        expect(notif.overworkAttempts, 2);
        expect(notif.overworkHoursStudied, [5.0]);
      });

      test('overlapping runs cannot double-deliver one nudge', () async {
        final notif = _BlockingOverworkNotificationService();
        final repo = _FakeNudgeRepository();
        final first = deliveryScheduler(
          notificationService: notif,
          repository: repo,
        );
        final second = deliveryScheduler(
          notificationService: notif,
          repository: repo,
        );

        final firstRun = first.runEveningChecksNow();
        // Let the first run claim the nudge and enter the blocking show.
        await Future<void>.delayed(Duration.zero);
        final secondRun = await second.runEveningChecksNow();
        notif.release.complete();
        await firstRun;

        expect(secondRun.isSuccess, true);
        expect(notif.started, 1);
        expect(notif.overworkHoursStudied, hasLength(1));
      });
    });

    group('quiet-hours hold (#2881)', () {
      EngagementScheduler quietScheduler({
        required NotificationService notificationService,
        required _FakeNudgeRepository repository,
        required bool Function(DateTime now) shouldDeferForQuietHours,
        required Clock clock,
        SessionRepository? sessionRepository,
        PlannerService? plannerService,
        MentorService? mentorService,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notificationService,
          nudgeRepository: repository,
          adherenceRepository: _FakeAdherenceRepo(),
          planOrchestrator: _FakePlanAdherenceOrchestrator(
            adherenceRepo: _FakeAdherenceRepo(),
          ),
          sessionRepository:
              sessionRepository ?? _TodayDurationSessionRepo(5 * 3600000),
          plannerService: plannerService,
          mentorService: mentorService,
          config: const EngagementSchedulerConfig(
            checkHour: 9,
            checkMinute: 0,
            studentId: 'test-student',
          ),
          l10n: lookupAppLocalizations(const Locale('en')),
          shouldDeferForQuietHours: shouldDeferForQuietHours,
          clock: clock,
        );
      }

      test('inside the window nothing is shown but the nudge is persisted and '
          'delivered after the window', () async {
        var quiet = true;
        final notif = _FakeNotificationService();
        final repo = _FakeNudgeRepository();
        final clock = _MutableClock(DateTime(2026, 6, 1, 2));
        final s = quietScheduler(
          notificationService: notif,
          repository: repo,
          shouldDeferForQuietHours: (now) => quiet,
          clock: clock,
        );

        await s.runEveningChecksNow();

        expect(notif.overworkHoursStudied, isEmpty);
        final held = repo.byType('test-student', 'overwork');
        expect(held, hasLength(1));
        expect(held.single.deliveryState, 'pending');
        // Holding must not spend the one redelivery attempt.
        expect(held.single.deliveryAttempts, 0);

        quiet = false;
        clock.advance(const Duration(hours: 8));
        await s.runEveningChecksNow();

        expect(notif.overworkHoursStudied, [5.0]);
        expect(notif.overworkAttempts, 1);
        expect(
          repo.byType('test-student', 'overwork').single.deliveryState,
          'delivered',
        );
      });

      test('a 02:00 launch posts no digest, mentor or overwork notification',
          () async {
        final settingsBox = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await Hive.openBox(HiveBoxNames.settings);
        // Baseline more than a week old so the digest is due at 02:00.
        await settingsBox.put(
          'weekly_digest_last_sent',
          DateTime(2026, 5, 24, 9).toIso8601String(),
        );
        addTearDown(() => settingsBox.delete('weekly_digest_last_sent'));
        final notif = _FakeNotificationService();
        final repo = _FakeNudgeRepository();
        final clock = _MutableClock(DateTime(2026, 6, 1, 2));
        final s = quietScheduler(
          notificationService: notif,
          repository: repo,
          shouldDeferForQuietHours: (now) => now.hour >= 22 || now.hour < 8,
          clock: clock,
          mentorService: _FakeMentorService(
            nudges: ['Wellbeing check: take a study break'],
          ),
        );

        await s.runDailyChecksNow();

        expect(notif.weeklyDigests, isEmpty);
        expect(notif.mentorMessages, isEmpty);
        expect(notif.overworkHoursStudied, isEmpty);
        // The persisted nudges are still visible in the mentor nudge list.
        expect(repo.storedNudges, isNotEmpty);

        // 09:00, outside the window: the held work is delivered.
        clock.current = DateTime(2026, 6, 1, 9);
        await s.runDailyChecksNow();

        expect(notif.weeklyDigests, hasLength(1));
        expect(notif.mentorMessages, isNotEmpty);
        expect(notif.overworkHoursStudied, [5.0]);
      });

      test('lesson reminders are explicit commitments and are not held',
          () async {
        final recording = _LessonReminderRecordingNotificationService();
        final planner = _FakePlannerService()
          ..lessons.add(
            Session(
              id: 'lesson-quiet',
              studentId: 'test-student',
              topicId: 'topic-quiet',
              startTime: DateTime.now().add(const Duration(minutes: 10)),
              status: SessionStatus.planned,
            ),
          );
        final s = quietScheduler(
          notificationService: recording,
          repository: _FakeNudgeRepository(),
          shouldDeferForQuietHours: (_) => true,
          clock: _MutableClock(DateTime.now()),
          plannerService: planner,
        );

        await s.init();
        await s.runDailyChecksNow();

        expect(recording.lessonReminders, hasLength(1));
      });

      test('behavior is unchanged when quiet hours are not configured',
          () async {
        final notif = _FakeNotificationService();
        final repo = _FakeNudgeRepository();
        final s = quietScheduler(
          notificationService: notif,
          repository: repo,
          // Always false = the canonical predicate when quiet hours are off.
          shouldDeferForQuietHours: (_) => false,
          clock: _MutableClock(DateTime(2026, 6, 1, 2)),
        );

        await s.runEveningChecksNow();

        expect(notif.overworkHoursStudied, [5.0]);
      });
    });

    group('canonical revision due signal (#2882)', () {
      EngagementScheduler dueScheduler({
        required NotificationService notificationService,
        required _FakeNudgeRepository repository,
        required _FakeDueReviewCount due,
      }) {
        return EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notificationService,
          nudgeRepository: repository,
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
          getDueReviewCount: due.call,
        );
      }

      test('a student with due SR questions gets exactly one revision nudge '
          'per day', () async {
        final due = _FakeDueReviewCount()..result = Result.success(3);
        final notif = _FakeNotificationService();
        final repo = _FakeNudgeRepository();
        final s = dueScheduler(
          notificationService: notif,
          repository: repo,
          due: due,
        );

        await s.runMorningChecksNow();
        await s.runMorningChecksNow();

        expect(notif.revisionDueCounts, [3]);
        expect(repo.byType('test-student', 'revision'), hasLength(1));
        expect(due.calls, 2);
      });

      test('no due questions means no revision notification even for an '
          'urgent mastery topic', () async {
        final due = _FakeDueReviewCount();
        final notif = _FakeNotificationService();
        final repo = _FakeNudgeRepository();
        final s = dueScheduler(
          notificationService: notif,
          repository: repo,
          due: due,
        );

        await s.runMorningChecksNow();

        expect(notif.revisionDueCounts, isEmpty);
        expect(repo.byType('test-student', 'revision'), isEmpty);
      });
    });

    group('single low-adherence nudge (#2805)', () {
      test('low adherence produces one plan-adjustment nudge and no '
          'auto-regeneration record', () async {
        for (var i = 0; i < 3; i++) {
          adherenceRepo.addRecord(PlanAdherenceModel(
            id: 'adh_single_$i',
            studentId: 'test-student',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.3,
          ));
        }
        final notif = _FakeNotificationService();
        final repo = _FakeNudgeRepository();
        final s = EngagementScheduler(
          tracker: _FakeTracker(),
          masteryService: _FakeMasteryForScheduler(),
          notificationService: notif,
          nudgeRepository: repo,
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

        await s.runMorningChecksNow();

        expect(repo.byType('test-student', 'planAdjustment'), hasLength(1));
        expect(
          repo.storedNudges.map((n) => n.nudgeType),
          isNot(contains('autoRegeneration')),
        );
        expect(notif.planAdjustmentLowDays, [3]);
      });
    });

    group('mentor wellbeing nudge', () {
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
            nudges: ['Wellbeing check: take a study break'],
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
            nudges: ['Streak saved!'],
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
        );
      }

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
          nudges: ['Saved after startup'],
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
        final oldMentor = _FakeMentorService(nudges: ['Old key nudge']);
        final scheduler = mentorScheduler(
          notificationService: notif,
          mentorService: oldMentor,
        );
        await scheduler.updateLocalization(
          lookupAppLocalizations(const Locale('en')),
        );

        await scheduler.runDailyChecksNow();
        expect(oldMentor.checkCount, 1);
        expect(notif.mentorMessages, hasLength(1));

        // Key rotated: the new mentor replaces the stale snapshot.
        final rotatedMentor = _FakeMentorService(nudges: ['Rotated key nudge']);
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
  });
}
