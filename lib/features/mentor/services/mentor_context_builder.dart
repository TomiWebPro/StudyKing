import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:studyking/core/utils/date_utils.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/plan_text.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/untrusted_content.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/providers/plan_completion.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/services/redistribution_window.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/core/services/learning_method_analytics_service.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_memory.dart';
import 'package:studyking/features/mentor/services/syllabus_focus_service.dart';
import 'package:studyking/features/practice/services/readiness_scorer.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_recap_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class MentorContextBuilder {
  static final Logger _logger = const Logger('MentorContextBuilder');

  final StudyProgressTracker _progressTracker;
  final MasteryGraphService _masteryService;
  final PlannerService _plannerService;
  final SessionRepository _sessionRepository;
  final LearningMethodAnalyticsService? _learningAnalyticsService;
  final SourceRepository? _sourceRepository;

  /// Optional question repository used to resolve question IDs to concept
  /// labels (topic/topicId) and to surface already-generated variant counts
  /// in the recent-mistakes context block (Vision Next-Term §3.1
  /// scenario_practice_review_context). Null when unavailable — the per-question
  /// accuracy snapshot still injects question IDs so the prompt is never broken.
  final QuestionRepository? _questionRepository;
  final String _localeName;

  /// Per-topic readiness scores from [ReadinessScorer] — the SAME signal used
  /// by [CreatePracticeSessionTool] for difficulty selection (Vision Next-Term
  /// §3.1). When present, a bounded readiness block is injected into the mentor
  /// context so the LLM can reason about "ready" vs "not ready" topics instead
  /// of relying only on raw weak-topic accuracy. Null when unavailable so the
  /// existing context is untouched (tests/fallback).
  final ReadinessScorer? _readinessScorer;

  /// Device/system-load awareness (Vision Next-Term §4.3). When present, a
  /// concise device-status line is injected into the mentor context so the LLM
  /// can proactively advise on offline, battery, or CPU state (e.g.
  /// "I see you're offline — I'll switch to local Ollama"). Null on platforms
  /// without sensors (web) or when monitoring is unavailable — never throws.
  final SystemMonitorService? _systemMonitor;

  /// Holds the student's explicitly-set syllabus focus, set mid-conversation
  /// by the [SwitchSyllabusFocusTool]. When present, it overrides the
  /// implicit resolution in [_buildSyllabusContext] (Vision Next-Term §3.1).
  final SyllabusFocusService? _focusService;

  /// Reads the student's last-activity date for absence-aware context lines.
  /// Defaults to the app-wide singleton; injectable so tests can control the
  /// absence length without opening Hive.
  final StudentIdService _studentIdService;

  /// Read-only access to the persisted end-of-lesson recaps ("how the class
  /// went"). When present, [buildContextPrompt] injects a bounded block of the
  /// most recent recaps so the mentor can follow up on assigned homework and
  /// recorded struggles instead of starting every off-period conversation
  /// blind to the last lesson (vision §Mentor "persistent mentor that
  /// understands the student's history"; vision_next_term §3.1 context audit).
  /// Null when unavailable (tests/fallback) — the prompt is left unchanged.
  final LessonRecapRepository? _lessonRecapRepository;

  /// The student's configured LLM provider and backup/failover (Vision
  /// Next-Term §3.1 scenario audit: "List context the LLM needed vs what the
  /// system prompt actually injects"). When present, the active provider and
  /// backup status are injected into the mentor context so the LLM can advise
  /// on provider status and failover instead of guessing. Null when no config
  /// is available (tests/fallback) so existing context is untouched.
  final LlmConfiguration? _llmConfig;

  /// Per-student self-reported wellbeing facts (fatigue level, stress, etc.)
  /// remembered by the agent during conversation. When present, a wellbeing
  /// line is injected into the mentor context so the LLM can personalise its
  /// response (Vision Next-Term §3.1 scenario audit:
  /// scenario_overworked_student.md context audit). Null when no memory
  /// store is wired — the prompt is left unchanged (existing behaviour).
  final AgentMemoryStore? _agentMemoryStore;

  /// Human-readable summary of the student's active syllabi, so the mentor can
  /// understand which syllabus the student is referring to when they chat.
  String get currentSyllabusContext => _currentSyllabusContext;
  String _currentSyllabusContext = '';

  MentorContextBuilder({
    this.expandSearch,
    required StudyProgressTracker progressTracker,
    required MasteryGraphService masteryService,
    required PlannerService plannerService,
    required SessionRepository sessionRepository,
    LearningMethodAnalyticsService? learningAnalyticsService,
    SourceRepository? sourceRepository,
    QuestionRepository? questionRepository,
    required String localeName,
    SystemMonitorService? systemMonitor,
    SyllabusFocusService? focusService,
    LlmConfiguration? llmConfig,
    ReadinessScorer? readinessScorer,
    AgentMemoryStore? agentMemoryStore,
    LessonRecapRepository? lessonRecapRepository,
    StudentIdService? studentIdService,
  })  : _progressTracker = progressTracker,
        _masteryService = masteryService,
        _plannerService = plannerService,
        _sessionRepository = sessionRepository,
        _learningAnalyticsService = learningAnalyticsService,
        _sourceRepository = sourceRepository,
        _questionRepository = questionRepository,
        _localeName = localeName,
        _focusService = focusService,
        _llmConfig = llmConfig,
        _readinessScorer = readinessScorer,
        _systemMonitor = systemMonitor,
        _agentMemoryStore = agentMemoryStore,
        _lessonRecapRepository = lessonRecapRepository,
        _studentIdService = studentIdService ?? StudentIdService.shared;

  /// Upper bound on the number of per-topic readiness lines injected into the
  /// mentor context (keeps the prompt bounded).
  static const int _maxReadinessTopics = 5;

  /// Upper bound on the recent-accuracy trend points shown per topic.
  static const int _maxRecentAccuracyPoints = 3;

  /// Upper bound on the number of per-question mistake lines injected into the
  /// mentor context (Vision Next-Term §3.1 scenario_practice_review_context).
  static const int _maxRecentMistakes = 5;

  /// Upper bound on the number of source chunk excerpts proactively injected
  /// into the mentor context so the LLM can cite textbook material instead of
  /// reasoning from metadata alone (Vision Next-Term §3.1 / §4.1).
  static const int _maxSourceExcerpts = 3;

  /// Upper bound on the number of end-of-lesson recaps injected into the
  /// mentor context. Two is enough to cover "last class" plus the one before
  /// while keeping the prompt bounded.
  static const int _maxRecentRecaps = 2;

  /// Upper bound on recorded struggles shown per recap.
  static const int _maxRecapStruggles = 3;

  /// Upper bound on assigned homework items shown per recap.
  static const int _maxRecapHomework = 2;

  /// Upper bound on plan days detailed in the mentor context: today plus the
  /// next two days is what scheduling questions ("what's planned today?",
  /// "can I fit this in?") actually need (#1480).
  static const int _maxPlanDaysInContext = 3;

  /// Upper bound on priority topics listed per plan day (prompt stays
  /// bounded even for days with long topic lists).
  static const int _maxPlanTopicsPerDay = 5;

  /// Upper bound on plan-wide focus areas listed in the summary totals line.
  static const int _maxPlanFocusAreas = 3;

  Future<Result<String>> buildContextPrompt({String? userMessage}) async {
    try {
      final statsResult = await _progressTracker.getOverallStats(_plannerService.studentId);
    if (statsResult.isFailure) {
      // A failed stats read must be visible in the logs and must never be
      // interpolated into the prompt as raw map values (#2838): missing keys
      // would otherwise reach the LLM as the literal text "null".
      _logger.w(
        'Failed to load overall stats for mentor context',
        statsResult.error,
      );
    }
    final weakTopicsResult = await _loadWeakTopics();
    final planResult = await _loadPlan();
    if (planResult.isFailure) {
      _logger.w('Failed to load plan for mentor context', planResult.error);
    }
    final plan = planResult.data;
    final roadmaps = (await _loadRoadmaps()).data ?? [];
    final pendingActions = (await _loadPendingActions()).data ?? [];
    final upcomingLessons = (await loadUpcomingLessons()).data ?? [];
    final missedLessons = (await _loadMissedLessons()).data ?? [];
    final adherenceDeviation = (await _loadAdherence()).data;
    final todayMinutes = await _getTodayStudyMinutes();
    final dailyCap = SettingsService.getDailyCapMinutes();
    // Null means the streak read failed: skip the streak lines rather
    // than telling the LLM the student has a 0-day streak
    // (architect-marker: failure-as-empty).
    final consecutiveDays = (await _getConsecutiveStudyDays(
      restDays: plan?.restDays ?? const {},
    ))
        .data;
    final daysSinceLastActivity = _studentIdService.getDaysSinceLastActivity();
    final l10n = lookupAppLocalizations(Locale(_localeName));
    final bullet = l10n.mentorBulletPoint;

    // Reuse the plan already loaded above instead of reading it a second time:
    // a second read can fail or return a different plan, and a masked failure
    // would tell the LLM the student has no subjects or syllabi at all (#1340).
    final syllabusGoalsKnown = planResult.isSuccess;
    final syllabusGoals = plan?.syllabusGoals ?? const <SyllabusGoal>[];
    final upcomingLessonsForSyllabus = upcomingLessons;
    buildSyllabusContext(syllabusGoals, upcomingLessonsForSyllabus, l10n);

    final sources = await _getSourceInventory();

    final buffer = StringBuffer();
    buffer.writeln(l10n.mentorContextHeader);
    // Render stats lines only when the read succeeded: a failed read means
    // "unknown", and zero defaults would reach the mentor LLM as facts
    // ("0 attempts", "0% accuracy"). Within a successful read each line is
    // still omitted when its key is missing or unparseable (#370).
    if (statsResult.isSuccess) {
      final stats = statsResult.data ?? const <String, dynamic>{};
      final totalAttempts = _intStat(stats, 'totalAttempts');
      if (totalAttempts != null) {
        buffer.writeln('$bullet${l10n.mentorContextTotalAttempts(totalAttempts)}');
      }
      final correctAttempts = _intStat(stats, 'correctAttempts');
      if (correctAttempts != null) {
        buffer.writeln('$bullet${l10n.mentorContextCorrectAttempts(correctAttempts)}');
      }
      final accuracy = _numStat(stats, 'accuracy');
      if (accuracy != null) {
        buffer.writeln('$bullet${l10n.mentorContextAccuracy(formatDecimal(accuracy.toDouble(), _localeName, minFractionDigits: 0, maxFractionDigits: 1))}');
      }
      final topicsStudied = _intStat(stats, 'topicsStudied');
      if (topicsStudied != null) {
        buffer.writeln('$bullet${l10n.mentorContextTopicsStudied(topicsStudied)}');
      }
      final weeklyActivity = _intStat(stats, 'weeklyActivity');
      if (weeklyActivity != null) {
        buffer.writeln('$bullet${l10n.mentorContextWeeklyActivity(weeklyActivity)}');
      }
      final totalStudyTimeHours = _numStat(stats, 'totalStudyTimeHours');
      if (totalStudyTimeHours != null) {
        buffer.writeln('$bullet${l10n.mentorContextTotalStudyTime(formatDecimal(totalStudyTimeHours.toDouble(), _localeName, minFractionDigits: 0, maxFractionDigits: 1))}');
      }
    }

    if (sources != null) {
      if (sources.isEmpty) {
        buffer.writeln('$bullet${l10n.mentorContextNoMaterials}');
      } else {
        // Vision §11 / §3.1: surface the student's uploaded materials so the
        // mentor LLM is not blind to content added since the last session.
        // Inventory is grouped per-syllabus (by subjectId) with capped titles
        // plus an overflow count, keeping the prompt bounded while making every
        // source visible to the agent. LLM-facing text -> en-invariant per
        // AGENTS i18n convention (prompts/tutor notes may stay invariant).
        _appendSourceInventory(buffer, sources, syllabusGoals, bullet);

        // Vision Next-Term §3.1 / §4.1 (scenario_ingestion_pdf_to_knowledge_base
        // Step 3): proactively inject bounded chunk excerpts relevant to the
        // student's active syllabus topics AND their current message so the LLM
        // can cite textbook content ("What did my textbook say about X?")
        // instead of guessing from metadata. Best-effort: a search failure
        // leaves the prompt unchanged.
        final sourceExcerpts = await _loadSourceExcerpts(
          sources,
          syllabusGoals,
          upcomingLessons,
          userMessage: userMessage,
        );
        _appendSourceExcerpts(buffer, sourceExcerpts, bullet);
      }
    }

    // Vision Next-Term §3.1 (scenario_new_user_learn_chemistry Step 5):
    // When the student has uploaded materials but has not set up any subjects
    // or syllabus goals, nudge the LLM to encourage subject/syllabus creation
    // so the materials can be linked to a learning plan. Without this, the
    // mentor sees the source inventory but has no explicit signal that the
    // student is still in first-run setup. LLM-facing: invariant English per
    // AGENTS.md i18n convention (prompt context lines).
    if (syllabusGoalsKnown &&
        syllabusGoals.isEmpty &&
        sources != null &&
        sources.isNotEmpty) {
      buffer.writeln('$bullet The student has uploaded ${sources.length} study material(s) but has not set up any subjects or syllabi yet. Encourage them to create a subject so their materials can be linked to a plan, or guide them to upload a syllabus.');
    }

    if (plan != null) {
      final planDay = _getPlanDay(plan);
      if (planDay != null) {
        buffer.writeln('$bullet${l10n.mentorContextPlanPhase(planDay, plan.dailyPlans.length)}');
      }
      // The mentor manages the schedule, so it must see the actual day-by-day
      // plan (topics, targets, totals), not just the phase line (#1480).
      _appendPlanSchedule(buffer, plan, bullet);
      if (adherenceDeviation != null) {
        // Unknown adherence is omitted, not printed as a measured percentage:
        // the absence branch returns before any adherence record is read
        // (#3774), and a failed read is unknown too (#521).
        final averageAdherence = adherenceDeviation.averageAdherence;
        if (averageAdherence != null) {
          buffer.writeln('$bullet${l10n.mentorContextPlanAdherence(formatPercent(averageAdherence * 100, _localeName, minFractionDigits: 1, maxFractionDigits: 1))}');
        }
        if (adherenceDeviation.consecutiveLowDays > 0) {
          buffer.writeln('$bullet${l10n.mentorContextLowAdherence(adherenceDeviation.consecutiveLowDays)}');
        }
      }
      // Remaining workload: how much planned work is still ahead. Lets the
      // mentor reason about whether the student is on pace instead of only
      // seeing the day number. LLM-facing: invariant English per AGENTS.md.
      final remaining = _remainingWorkload(plan, await _completedDays(plan));
      if (remaining != null) {
        buffer.writeln(
          '$bullet Remaining workload: '
          '${formatDecimal(remaining.minutes.toDouble(), _localeName, minFractionDigits: 0)} min '
          'over ${remaining.days} day(s) '
          '(~${formatDecimal(remaining.minutesPerDay, _localeName, minFractionDigits: 0)} min/day).',
        );
      }
    }

    if (_currentSyllabusContext.isNotEmpty) {
      // Vision §3.1: inject the current/active syllabus context so the LLM
      // can disambiguate which syllabus a student utterance refers to when
      // multiple syllabi are active.
      buffer.writeln('$bullet$_currentSyllabusContext');
      // Vision Next-Term §3.1: surface an explicit focus set mid-conversation
      // so the LLM knows the student deliberately chose this syllabus.
      final focusService = _focusService;
      if (focusService != null && focusService.hasFocus) {
        final focusLabel =
            focusService.subjectTitle ?? focusService.subjectId ?? 'unknown';
        final focusDays = focusService.days;
        final daysNote = focusDays != null ? ' for $focusDays days' : '';
        buffer.writeln('$bullet Syllabus focus explicitly set to "$focusLabel"$daysNote');
      }
      // The line above already names the single resolved syllabus, or lists
      // every goal under the goals label when the active one is ambiguous
      // (#1594). Re-labelling each goal as "Active syllabus" here contradicted
      // that resolution (Math was called active right after Science was).
    }

    if (daysSinceLastActivity >= 0) {
      buffer.writeln('$bullet${l10n.mentorContextDaysSinceActivity(daysSinceLastActivity)}');
      if (daysSinceLastActivity >= 3) {
        buffer.writeln(l10n.mentorContextWelcomeBack(daysSinceLastActivity));
      }
    }

    if (missedLessons.isNotEmpty) {
      buffer.writeln('$bullet Missed lessons: ${missedLessons.length}');
      for (final lesson in missedLessons.take(3)) {
        final title = lesson.tutorMetadata?.topicTitle ?? lesson.topicId ?? l10n.unknown;
        buffer.writeln('  $bullet$title');
      }
    }

    if (plan != null && daysSinceLastActivity >= 3) {
      // Presence and size come from the shared planner predicate: a
      // redistribution stamped outside the current absence is stale, and the
      // catch-up minutes are the actual dailyPlans deltas -- never
      // targetMinutesPerDay arithmetic (#2837).
      final extraMinutes =
          RedistributionWindow.appliedExtraMinutesForCurrentAbsence(
        plan,
        today: _plannerService.now,
        absenceDays: daysSinceLastActivity,
      );
      if (extraMinutes != null) {
        buffer.writeln('$bullet Redistribution was applied for the absence.');
        if (extraMinutes > 0) {
          final window = RedistributionWindow.compute(
            plan,
            today: _plannerService.now,
            strategy: 'days:3',
            absenceDays: daysSinceLastActivity,
          );
          final formatted = formatDecimal(
            extraMinutes.toDouble(),
            _localeName,
            minFractionDigits: 0,
            maxFractionDigits: 0,
          );
          buffer.writeln(
            '$bullet Catch-up minutes added to the plan: $formatted min over '
            '${window.dayIndexes.length} remaining day(s)',
          );
        }
      }
    }

    if (roadmaps.isNotEmpty) {
      final activeRoadmaps = roadmaps.where((r) => r.status == 'active').toList();
      if (activeRoadmaps.isNotEmpty) {
        buffer.writeln('$bullet${l10n.mentorContextActiveRoadmaps(activeRoadmaps.length)}');
        for (final roadmap in activeRoadmaps.take(2)) {
          final completedMilestones = roadmap.milestones.where((m) => m.isCompleted).length;
          final nearest = roadmap.milestones.where((m) => !m.isCompleted).firstOrNull;
          buffer.writeln('  $bullet${l10n.mentorContextRoadmapProgress(roadmap.goal, completedMilestones, roadmap.milestones.length)}');
          if (nearest != null) {
            buffer.writeln('    ${l10n.mentorContextNextMilestone(PlanText.resolve(nearest.title, l10n), localizedDateTime(nearest.deadline, _localeName))}');
          }
        }
      }
    }

    if (pendingActions.isNotEmpty) {
      buffer.writeln('$bullet${l10n.mentorContextPendingActions(pendingActions.length)}');
      for (final action in pendingActions.take(3)) {
        buffer.writeln('  $bullet${l10n.mentorContextPendingActionItem(_actionName(action), action.topicTitle)}');
      }
    }

    if (upcomingLessons.isNotEmpty) {
      final shownCount = upcomingLessons.length > 3 ? 3 : upcomingLessons.length;
      buffer.writeln('$bullet${l10n.mentorContextUpcomingLessons(shownCount)}');
      for (final lesson in upcomingLessons.take(3)) {
        final title = lesson.tutorMetadata?.topicTitle ?? lesson.topicId ?? l10n.unknown;
        buffer.writeln('  $bullet${l10n.mentorContextLessonItem(title, localizedDateTime(lesson.startTime, _localeName), lesson.plannedDurationMinutes ?? 30)}'
            // What reschedule_lesson and cancel_lesson name a lesson by.
            ' [sessionId: ${lesson.id}]');
      }
    }

    // Vision §Mentor / Next-Term §3.1 context audit: inject the persisted
    // end-of-lesson recaps so the mentor remembers how the last class actually
    // went — recorded struggles and assigned homework — and can follow up
    // ("how did Chapter 4 go?") instead of starting every off-period chat blind
    // to the lesson record the tutor already produced. Bounded and best-effort:
    // an absent repository or a failed read leaves the prompt unchanged.
    // LLM-facing: invariant English per AGENTS.md i18n convention.
    _appendRecentRecaps(buffer, await _loadRecentRecaps(), bullet);

    if (weakTopicsResult.isFailure) {
      // Never render a failed mastery read as "no weak topics": the mentor
      // would tell the student they have no weak areas when the box read
      // failed (architect rework: failure-as-empty).
      buffer.writeln('$bullet${l10n.mentorContextWeakTopics} unavailable (mastery read failed)');
    } else if ((weakTopicsResult.data ?? const <MasteryState>[]).isNotEmpty) {
      final weakTopics = weakTopicsResult.data ?? const <MasteryState>[];
      buffer.writeln('$bullet${l10n.mentorContextWeakTopics}');
      for (final topic in weakTopics.take(5)) {
        buffer.writeln('  $bullet${l10n.mentorContextWeakTopicItem(topic.topicId, formatPercent(topic.accuracy * 100, _localeName, minFractionDigits: 0))}');
      }
    }

    // Vision Next-Term §3.1 / §2 (scenario_practice_context): inject per-topic
    // readiness scores — the SAME signal [CreatePracticeSessionTool] uses for
    // difficulty selection — so the mentor can reason about readiness instead
    // of relying only on raw weak-topic accuracy. Also surfaces a short
    // accuracy trend per topic (past-session accuracy history).
    // LLM-facing: invariant English per AGENTS.md i18n convention (the
    // device/provider status lines in this file follow the same convention).
    final readinessTopics = await _loadTopicReadiness();
    if (readinessTopics.isNotEmpty) {
      buffer.writeln('$bullet Readiness to practice (per topic):');
      for (final topic in readinessTopics.take(_maxReadinessTopics)) {
        final scorePct = formatPercent(topic.readinessScore * 100, _localeName, minFractionDigits: 0);
        buffer.writeln('  $bullet${topic.topicId}: readiness $scorePct');
        if (topic.recentAccuracy.isNotEmpty) {
          buffer.writeln('    recent: ${_formatRecentAccuracy(topic.recentAccuracy)}');
        }
      }
    }

    // Vision Next-Term §3.1 (scenario_practice_review_context): inject a
    // bounded per-question accuracy snapshot of the student's most recent
    // incorrect answers, plus per-question variant availability, so the mentor
    // can cite specific wrong questions and offer variant remediation instead
    // of redirecting to UI navigation. Best-effort: a mastery/repo failure
    // leaves the prompt unchanged.
    final mistakeLines = await _buildMistakeLines(bullet);
    if (mistakeLines.isNotEmpty) {
      buffer.writeln('$bullet Recent mistakes (per-question accuracy):');
      // The concept labels can come from a document (#4228).
      buffer.writeln(
        untrustedContentBlock('recent mistakes', mistakeLines.join('\n')),
      );
    }

    if (todayMinutes != null && todayMinutes > 0) {
      buffer.writeln('$bullet${l10n.mentorContextStudyTimeToday(todayMinutes)}');
      if (dailyCap > 0 && todayMinutes > dailyCap) {
        buffer.writeln('$bullet${l10n.mentorContextCapExceeded(dailyCap, todayMinutes - dailyCap)}');
      } else if (dailyCap > 0) {
        buffer.writeln('$bullet${l10n.mentorContextCapRemaining(dailyCap, dailyCap - todayMinutes)}');
      }
    }

    // Vision Next-Term §3.1 / §4.1 (scenario_multisubject_juggling): inject a
    // per-subject study-time breakdown so the mentor LLM can reason about which
    // syllabus consumed today's study minutes ("How much time did I spend on
    // Chemistry today?"). LLM-facing: invariant English per AGENTS.md i18n
    // convention, with locale-aware number formatting for minutes.
    final perSubjectMinutes = await _getTodayStudyMinutesBySubject();
    if (perSubjectMinutes == null) {
      buffer.writeln('$bullet Per-subject study time today: unavailable (session read failed)');
    } else if (perSubjectMinutes.isNotEmpty) {
      // Map subjectId → subjectTitle using the active syllabus goals so the LLM
      // sees human-readable labels, falling back to the raw subjectId.
      final titleById = <String, String>{};
      for (final goal in syllabusGoals) {
        if (goal.subjectId.isNotEmpty) {
          titleById[goal.subjectId] = goal.subjectTitle;
        }
      }
      final sortedEntries = perSubjectMinutes.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      buffer.writeln('$bullet Per-subject study time today:');
      for (final entry in sortedEntries) {
        final label = titleById[entry.key] ?? entry.key;
        final mins = entry.value ~/ msPerMinute;
        // Cap adherence: show fraction of global daily cap when cap > 0
        // (Vision Next-Term §3.1 scenario_multisubject_juggling).
        // LLM-facing: invariant English — no locale formatting needed.
        String capNote = '';
        if (dailyCap > 0 && todayMinutes != null && todayMinutes > 0) {
          final sharePct = ((mins / dailyCap) * 100).round();
          capNote = ' ($sharePct% of $dailyCap-min daily cap)';
        }
        buffer.writeln('  $bullet$label: ${formatDecimal(mins.toDouble(), _localeName, minFractionDigits: 0)} minutes$capNote');
      }
    }

    // Vision Next-Term §4.3 / §3.1: inject a concise device/system-status line so
    // the mentor LLM can proactively advise on offline, battery, or CPU state
    // (e.g. "I see you're offline — I'll switch to local Ollama" /
    // "heavy prep deferred under load"). Omitted when no monitor is available
    // (web / fallback) so existing context is untouched.
    if (_systemMonitor != null) {
      buffer.writeln('$bullet${_buildDeviceStatusLine()}');
    }

    // Vision Next-Term §3.1 (scenario_provider_config): inject the active LLM
    // provider and backup/failover status so the mentor LLM can reason about
    // provider status ("I see you're on OpenRouter — switch to Ollama?") rather
    // than guessing. Omitted when no config is available so existing context is
    // untouched. LLM-facing: invariant English per AGENTS.md i18n convention
    // (prompt context lines, like the device-status line above).
    if (_llmConfig != null) {
      buffer.writeln('$bullet${_buildProviderStatusLine()}');
    }

    if (consecutiveDays != null) {
      // A planned rest day never breaks the streak, so nothing is at risk
      // then; same rule as ProactiveEngagementTriggers.checkStreakAtRisk
      // (#4089).
      final isRestDay =
          plan?.restDays.contains(_plannerService.now.dateOnly) ?? false;
      if (consecutiveDays >= 1 && todayMinutes == 0 && !isRestDay) {
        // Streak at risk: student has a streak but hasn't studied today.
        // Inject the at-risk directive so the LLM can proactively nudge
        // (Vision Next-Term §3.1 scenario audit: streak-risk context injection).
        buffer.writeln('$bullet${l10n.mentorContextStreakAtRisk(consecutiveDays)}');
      } else if (consecutiveDays >= 7) {
        buffer.writeln('$bullet${l10n.mentorContextStreak(consecutiveDays)}');
      } else if (consecutiveDays >= 3) {
        buffer.writeln('$bullet${l10n.mentorContextStreakGood(consecutiveDays)}');
      }
    }

    // Vision Next-Term §3.1 (scenario_overworked_student.md context audit):
    // inject the student's self-reported wellbeing (fatigue level) so the LLM
    // can personalise its response instead of giving generic encouragement.
    // The fact is stored under 'wellbeing_fatigue_level' by the wellbeing
    // input / nudge flow. Omitted when no memory store is wired or the fact
    // is absent, so the prompt is never broken.
    final wellbeingLine = _buildWellbeingLine(l10n);
    if (wellbeingLine != null) {
      buffer.writeln('$bullet$wellbeingLine');
    }

    final recentResult = await _sessionRepository.getByDate(_plannerService.studentId, _plannerService.now);
    final todaySessions = recentResult.data;
    if (recentResult.isFailure || todaySessions == null) {
      // A failed session read must not read as "no sessions today": that is a
      // fabricated fact the mentor would state with confidence (architect
      // rework: failure-as-empty).
      _logger.w("Failed to load today's sessions for mentor context", recentResult.error);
      buffer.writeln('$bullet Today\'s sessions: unavailable (session history read failed)');
    } else if (todaySessions.isNotEmpty) {
        buffer.writeln('$bullet${l10n.mentorContextSessionsToday(todaySessions.length)}');
        // Count only sessions that actually happened (canonical predicate):
        // a lesson merely booked for tonight or cancelled must not be
        // reported as late-night study before it takes place (#2839).
        final lateNight = todaySessions
            .where((s) =>
                isLateNight(s.startTime) &&
                SessionRepository.sessionActuallyHappened(s))
            .toList();
        if (lateNight.isNotEmpty) {
          buffer.writeln('$bullet${l10n.mentorContextLateNightWarning(lateNight.length)}');
        }
    }

    if (_learningAnalyticsService != null) {
      // Best-effort: a Hive hiccup must never sink the whole mentor context.
      try {
        await _learningAnalyticsService.init();
        final insightsResult = await _learningAnalyticsService
            .getLearningInsights(_plannerService.studentId);
        final insights = insightsResult.data;
        if (insightsResult.isFailure || insights == null) {
          // Never let a failed analytics read look like "no insights": the
          // mentor would confidently claim a default learning method
          // (architect rework: failure-as-empty).
          _logger.w(
            'Failed to load learning insights for mentor context',
            insightsResult.error,
          );
          buffer.writeln('$bullet Learning Method Insights: unavailable (analytics read failed)');
        } else {
          final hasData = insights['hasData'] as bool? ?? false;
          if (hasData) {
            buffer.writeln('$bullet Learning Method Insights:');
            final preferred = insights['preferredBlockType'] as String? ?? 'exercise';
            buffer.writeln('  $bullet Preferred content type: $preferred');
            final optimalMinutes = insights['optimalSessionMinutes'] as int? ?? 25;
            buffer.writeln('  $bullet Optimal session length: $optimalMinutes minutes');
            final prefersVisual = insights['prefersVisual'] as bool? ?? false;
            buffer.writeln('  $bullet Prefers visual explanations: $prefersVisual');
            final srEffectiveness = insights['srEffectiveness'] as double? ?? 0.0;
            if (srEffectiveness > 0.5) {
              buffer.writeln('  $bullet Spaced repetition is highly effective');
            }
          }
        }
      } catch (e) {
        _logger.w('Failed to include learning method insights', e);
      }
    }

      return Result.success(buffer.toString());
    } catch (e, stack) {
      _logger.w('Failed to build mentor context prompt', e, stack);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Session>>> loadUpcomingLessons() async {
    return _plannerService.getScheduledLessons();
  }

  Future<Result<List<MasteryState>>> _loadWeakTopics() async {
    final captured = await Result.capture(
      () => _masteryService.getWeakTopics(_plannerService.studentId),
      context: '_loadWeakTopics',
    );
    final result = captured.data;
    if (captured.isFailure || result == null) {
      return Result.failure(captured.error ?? 'Failed to load weak topics');
    }
    if (result.isFailure) {
      _logger.w('Failed to load weak topics for mentor context', result.error);
      return Result.failure(
        result.error ?? 'Failed to load weak topics',
        errorKind: result.errorKind,
      );
    }
    return Result.success(result.data ?? const <MasteryState>[]);
  }

  /// Loads per-topic readiness scores from [ReadinessScorer] (the same scorer
  /// used by [CreatePracticeSessionTool] for difficulty selection), so the
  /// mentor context reflects the readiness signal that actually drives practice
  /// (Vision Next-Term §3.1). Omitted entirely when no scorer is wired in.
  Future<List<TopicReadiness>> _loadTopicReadiness() async {
    final scorer = _readinessScorer;
    if (scorer == null) return const [];
    final captured = await Result.capture(
      scorer.topicReadiness,
      context: '_loadTopicReadiness',
    );
    final readiness = captured.data;
    if (readiness == null) return const [];
    if (readiness.isFailure) {
      _logger.w(
        'Failed to load topic readiness for mentor context',
        readiness.error,
      );
      return const [];
    }
    return readiness.data ?? const [];
  }

  /// Builds a bounded, per-question accuracy snapshot of the student's most
  /// recently-incorrect questions for the mentor context prompt
  /// (Vision Next-Term §3.1 scenario_practice_review_context).
  ///
  /// Each emitted line states the question ID, an optional concept label
  /// (resolved from [_questionRepository] when present), accuracy,
  /// correct/total counts, and how many variants have already been generated
  /// for that question's family. Returns an empty list when at-risk questions
  /// are unavailable so the prompt is left unchanged.
  Future<List<String>> _buildMistakeLines(String bullet) async {
    final result = await _masteryService.getAtRiskQuestions(
      _plannerService.studentId,
    );
    final atRiskQuestions = result.data;
    if (result.isFailure || atRiskQuestions == null) {
      // A failed mastery read must not look like "no recent mistakes"
      // (architect rework: failure-as-empty).
      _logger.w(
        'Failed to load at-risk questions for mentor context',
        result.error,
      );
      return ['$bullet Recent mistakes unavailable (mastery read failed)'];
    }

    final atRisk = atRiskQuestions;
    final recent = atRisk
        .where((s) => s.incorrectCount > 0 && s.totalAttempts > 0)
        .toList()
      ..sort((a, b) {
        final da = a.lastIncorrect ?? DateTime.fromMicrosecondsSinceEpoch(0);
        final db = b.lastIncorrect ?? DateTime.fromMicrosecondsSinceEpoch(0);
        return db.compareTo(da);
      });

    final lines = <String>[];
    for (final s in recent.take(_maxRecentMistakes)) {
      String? conceptLabel;
      int variantCount = 0;
      if (_questionRepository != null) {
        final qResult = await _questionRepository.get(s.questionId);
        if (qResult.isSuccess && qResult.data != null) {
          final q = qResult.data;
          if (q != null) {
            conceptLabel = q.topic?.isNotEmpty == true
                ? q.topic
                : (q.topicId.isNotEmpty ? q.topicId : null);
            variantCount = q.variantIds.length;
          }
        }
      }
      final total = s.correctCount + s.incorrectCount;
      final accPct = formatPercent(
        s.accuracy * 100,
        _localeName,
        minFractionDigits: 0,
      );
      final conceptPart = conceptLabel != null ? ' ($conceptLabel)' : '';
      final variantPart = variantCount > 0
          ? ' — $variantCount variant(s) already generated'
          : '';
      lines.add('  $bullet${s.questionId}$conceptPart: $accPct accuracy, '
          '${s.correctCount}/$total correct, ${s.incorrectCount} wrong$variantPart');
    }
    return lines;
  }

  Future<Result<PersonalLearningPlan?>> _loadPlan() async {
    return _plannerService.loadExistingPlan();
  }

  Future<Result<List<RoadmapModel>>> _loadRoadmaps() async {
    return _plannerService.loadRoadmaps();
  }

  /// Loads the active learning plan's syllabus goals (multi-syllabus support).
  ///
  /// A failed plan read is propagated as [Result.failure] so callers can tell
  /// "no goals" apart from "could not read the plan" (#1340).
  Future<Result<List<SyllabusGoal>>> loadSyllabusGoals() async {
    final planResult = await _loadPlan();
    if (planResult.isFailure) {
      _logger.w('Failed to load syllabus goals for mentor context', planResult.error);
      return Result.failure(planResult.error ?? 'Failed to load plan');
    }
    return Result.success(planResult.data?.syllabusGoals ?? const <SyllabusGoal>[]);
  }

  /// First goal whose subjectId is [subjectId], or null when none matches.
  static SyllabusGoal? _goalForSubject(
    List<SyllabusGoal> goals,
    String? subjectId,
  ) {
    if (subjectId == null) return null;
    for (final goal in goals) {
      if (goal.subjectId == subjectId) return goal;
    }
    return null;
  }

  /// First goal whose subjectId is in [subjectIds], or null when none
  /// matches.
  static SyllabusGoal? _goalForSubjects(
    List<SyllabusGoal> goals,
    Set<String> subjectIds,
  ) {
    for (final goal in goals) {
      if (subjectIds.contains(goal.subjectId)) return goal;
    }
    return null;
  }

  /// The ambiguity/no-focus path: list every syllabus goal so the LLM can
  /// ask the student which one they mean. Never names one goal as active.
  void _setAmbiguousSyllabusContext(
    List<SyllabusGoal> goals,
    AppLocalizations l10n,
  ) {
    final titles = goals.map((g) => g.subjectTitle).join(', ');
    _currentSyllabusContext = '${l10n.mentorContextSyllabusGoals}: $titles';
  }

  /// Builds [_currentSyllabusContext] — a structured line that identifies the
  /// syllabus the student is most likely discussing, enabling syllabus-scoped
  /// agent tool calls (Vision §3.1 tool/context audit).
  ///
  /// Resolution order:
  /// 0. If the [SwitchSyllabusFocusTool] has set an explicit focus and it
  ///    matches a syllabus goal, that goal takes priority over implicit
  ///    resolution. An unmatched (stale/legacy) focus is cleared and never
  ///    replaced by an arbitrary goal (#2506, #1260).
  /// 1. If upcoming scheduled lessons map to a syllabus goal, that goal is the
  ///    active syllabus.
  /// 2. If there is exactly one syllabus goal, it is the active syllabus.
  /// 3. If multiple syllabi are active with no upcoming lesson to pin one
  ///    (or the lessons match no goal), surface an ambiguity notice so the
  ///    LLM can ask the student to disambiguate.
  void buildSyllabusContext(
    List<SyllabusGoal> goals,
    List<Session> upcomingLessons,
    AppLocalizations l10n,
  ) {
    if (goals.isEmpty) {
      _currentSyllabusContext = '';
      return;
    }

    // Vision Next-Term §3.1: honor an explicit syllabus focus set by the
    // switch_syllabus_focus tool over implicit (upcoming-lesson) resolution.
    final focusService = _focusService;
    if (focusService != null && focusService.hasFocus) {
      final focusedGoal = _goalForSubject(goals, focusService.subjectId);
      if (focusedGoal != null) {
        _currentSyllabusContext =
            '${l10n.mentorContextActiveSyllabus}: ${focusedGoal.subjectTitle}';
        return;
      }
      // The focused subject is not part of the current plan (stale focus,
      // e.g. after the student switched plans). Never present it as the
      // active syllabus: clear it and fall back to implicit resolution
      // instead of silently substituting the first goal (#1260, #2506).
      _logger.w(
        'Clearing syllabus focus "${focusService.subjectId}": subject is not in '
        'the current plan',
      );
      focusService.clearFocus();
    }

    final upcomingSubjectIds = upcomingLessons
        .map((s) => s.subjectId)
        .whereType<String>()
        .toSet();

    SyllabusGoal? activeGoal;
    if (upcomingSubjectIds.isNotEmpty) {
      // No silent substitution: an upcoming lesson whose subject is not in
      // the plan must resolve as ambiguous (or single-goal) below, never as
      // the first goal (#1260, #2506).
      activeGoal = _goalForSubjects(goals, upcomingSubjectIds);
    }
    if (activeGoal == null && goals.length == 1) {
      activeGoal = goals.first;
    }

    if (activeGoal != null) {
      _currentSyllabusContext =
          '${l10n.mentorContextActiveSyllabus}: ${activeGoal.subjectTitle}';
    } else {
      // Multiple syllabi active, no upcoming lesson to pin a current one.
      _setAmbiguousSyllabusContext(goals, l10n);
    }
  }

  Future<Result<List<PendingActionModel>>> _loadPendingActions() async {
    return _plannerService.loadPendingActions();
  }

  Future<Result<AdherenceDeviation?>> _loadAdherence() async {
    return _plannerService.planOrchestrator.checkAdherence(_plannerService.studentId);
  }

  Future<Result<List<Session>>> _loadMissedLessons() async {
    return _plannerService.getMissedLessons();
  }

  /// Loads the student's most recent persisted lesson recaps, newest first.
  ///
  /// Best-effort: returns an empty list when no repository is wired (tests /
  /// fallback) or the read fails, so the mentor prompt is never broken by an
  /// unavailable box. The repository already sorts newest-first, so we only
  /// cap the result.
  Future<List<LessonRecapModel>> _loadRecentRecaps() async {
    final repository = _lessonRecapRepository;
    if (repository == null) return const [];
    final result = await repository.getStudentRecaps(_plannerService.studentId);
    if (result.isFailure) {
      _logger.w('Failed to load lesson recaps for mentor context', result.error);
      return const [];
    }
    final recaps = result.data ?? const <LessonRecapModel>[];
    return recaps.take(_maxRecentRecaps).toList();
  }

  /// Appends a bounded "Recent lesson recaps" block: topic title + accuracy,
  /// then the recorded struggles and assigned homework. LLM-facing: invariant
  /// English per AGENTS.md i18n convention (accuracy uses the locale-aware
  /// formatter so the model never sees a malformed percentage).
  void _appendRecentRecaps(
    StringBuffer buffer,
    List<LessonRecapModel> recaps,
    String bullet,
  ) {
    if (recaps.isEmpty) return;
    buffer.writeln('$bullet Recent lesson recaps (most recent first):');
    // Topic titles, struggles and homework stem from documents and earlier
    // model answers, so they are data as well (#4228).
    final lines = StringBuffer();
    for (final recap in recaps) {
      final accuracy = formatPercent(
        recap.accuracyPercent,
        _localeName,
        minFractionDigits: 0,
      );
      final date = localizedDateTime(recap.generatedAt, _localeName);
      lines.writeln('  $bullet${recap.topicTitle} ($date) — accuracy $accuracy');
      if (recap.struggles.isNotEmpty) {
        final struggles = recap.struggles.take(_maxRecapStruggles).join('; ');
        lines.writeln('    $bullet Struggled with: $struggles');
      }
      if (recap.homework.isNotEmpty) {
        final homework = recap.homework.take(_maxRecapHomework).join('; ');
        lines.writeln('    $bullet Homework: $homework');
      }
    }
    buffer.writeln(
      untrustedContentBlock('lesson recaps', lines.toString().trimRight()),
    );
  }

  /// Plan days whose adherence records meet their targets. A failed read
  /// counts nothing as completed.
  Future<Set<DateTime>> _completedDays(PersonalLearningPlan plan) async {
    final records = await _plannerService.getAdherenceRecords();
    if (records.isFailure) {
      _logger.w('Failed to read adherence records: ${records.error}');
      return const {};
    }
    return completedPlanDays(
      records: records.data!.where((m) => m.countsTowardAdherence),
      planDays: plan.dailyPlans,
    );
  }

  /// Remaining planned workload from today onwards: minutes on open, non-rest days, the number of such days, and the average per day.
  /// Returns null when nothing remains or the plan has no future days.
  ({int minutes, int days, double minutesPerDay})? _remainingWorkload(
    PersonalLearningPlan plan,
    Set<DateTime> completedDays,
  ) {
    final today = _plannerService.now.dateOnly;
    final remainingDays = plan.dailyPlans
        .where((d) =>
            !d.isRestDay &&
            !completedDays.contains(d.date.dateOnly) &&
            !d.date.dateOnly.isBefore(today))
        .toList();
    if (remainingDays.isEmpty) return null;
    final minutes =
        remainingDays.fold<int>(0, (sum, d) => sum + d.targetMinutes);
    return (
      minutes: minutes,
      days: remainingDays.length,
      minutesPerDay: minutes / remainingDays.length,
    );
  }

  /// The plan day matching today, or null when today falls outside the plan
  /// (expired plan, or one starting in the future). Callers omit the phase
  /// line for null instead of describing the plan as "day 0 of N" (#1261).
  int? _getPlanDay(PersonalLearningPlan plan) {    final now = _plannerService.now;
    final today = now.dateOnly;
    for (final day in plan.dailyPlans) {
      final dDay = day.date.dateOnly;
      if (dDay == today) return day.dayNumber;
    }
    return null;
  }

  /// Appends today's and the next days' plan entries (bounded) plus the
  /// plan-wide summary totals.
  ///
  /// The mentor previously received only the phase line, so it could not
  /// answer "what's on my plan today?" or judge whether new work fits the
  /// schedule it is supposed to manage (#1480). Days outside the horizon
  /// (expired/future plan) are omitted, mirroring the phase line's #1261
  /// treatment, so an inactive plan is never described as if it were current.
  /// LLM-facing text stays invariant English per AGENTS.md i18n rules.
  void _appendPlanSchedule(
    StringBuffer buffer,
    PersonalLearningPlan plan,
    String bullet,
  ) {
    final today = _plannerService.now.dateOnly;
    final horizon = addCalendarDays(today, _maxPlanDaysInContext - 1);
    final days = plan.dailyPlans
        .where((day) {
          final date = day.date.dateOnly;
          return !date.isBefore(today) && !date.isAfter(horizon);
        })
        .take(_maxPlanDaysInContext)
        .toList();
    if (days.isEmpty) return;

    buffer.writeln(
      '$bullet Plan schedule for today and the next '
      '${_maxPlanDaysInContext - 1} day(s):',
    );
    for (final day in days) {
      final topics = day.priorityTopics
          .map((topic) => topic.topicTitle)
          .where((title) => title.isNotEmpty)
          .take(_maxPlanTopicsPerDay)
          .toList();
      final topicPart =
          topics.isEmpty ? 'no topics assigned' : topics.join(', ');
      final focusPart = (day.focus != null && day.focus!.isNotEmpty)
          ? '; focus: ${day.focus}'
          : '';
      final restPart = day.isRestDay ? '; REST DAY' : '';
      buffer.writeln(
        '  - ${_formatPlanDate(day.date)} (day ${day.dayNumber}): $topicPart; '
        'targets ${day.targetQuestions} questions / ${day.targetMinutes} '
        'minutes$focusPart$restPart',
      );
    }

    final summary = plan.summary;
    final focusAreas =
        summary.focusAreas.take(_maxPlanFocusAreas).join(', ');
    buffer.writeln(
      '  $bullet Plan totals: ${summary.totalQuestions} questions / '
      '${summary.totalMinutes} minutes; new topics ${summary.newTopics}, '
      'review topics ${summary.reviewTopics}; estimated coverage '
      '${(summary.estimatedCoverage * 100).round()}%'
      '${focusAreas.isEmpty ? '' : '; focus areas: $focusAreas'}',
    );
  }

  /// What a pending action would do: a change proposed by a tool is only told
  /// apart from the others by the name of that tool.
  static String _actionName(PendingActionModel action) =>
      action.actionType == PendingActionType.toolChange.name
          ? '${action.payload['tool']}'
          : action.actionType;

  /// Locale-neutral ISO date for LLM-facing plan lines.
  static String _formatPlanDate(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  /// Formats the newest accuracy points for a readiness trend line.
  ///
  /// [MasteryState.recentAccuracy] is appended chronologically and trimmed
  /// from the front, so it is oldest-first: taking the tail (not the head)
  /// keeps the most recent attempts while preserving chronological order
  /// (#1339).
  String _formatRecentAccuracy(List<double> recentAccuracy) {
    final start = recentAccuracy.length > _maxRecentAccuracyPoints
        ? recentAccuracy.length - _maxRecentAccuracyPoints
        : 0;
    return recentAccuracy
        .sublist(start)
        .map((a) => formatPercent(a * 100, _localeName, minFractionDigits: 0))
        .join(', ');
  }

  /// Typed stat read: accepts a real number or a numeric string, and returns
  /// null for a missing/`null`/non-numeric value. Callers decide whether to
  /// omit the line or use a default, so an untyped map value can never leak
  /// into the prompt as the literal text "null" (#2838).
  static num? _numStat(Map<String, dynamic> stats, String key) {
    final value = stats[key];
    if (value is num) return value;
    if (value is String) return num.tryParse(value.trim());
    return null;
  }

  static int? _intStat(Map<String, dynamic> stats, String key) =>
      _numStat(stats, key)?.toInt();

  /// Today's study time in minutes, or null when the session-box read failed.
  ///
  /// Callers must treat null as "unknown": they skip the cap and streak-at-risk
  /// lines rather than reporting 0 minutes, which would falsely claim the
  /// student has not studied today and that the full daily cap remains (#1341).
  Future<int?> _getTodayStudyMinutes() async {
    final result = await _sessionRepository.getTodayDurationMs(_plannerService.studentId);
    if (result.isFailure || result.data == null) {
      _logger.w(
        "Failed to load today's study duration for mentor context",
        result.error,
      );
      return null;
    }
    return result.data! ~/ msPerMinute;
  }

  /// Returns per-subject study time (in minutes) for today, keyed by `subjectId`.
  /// Sessions without a `subjectId` are omitted. This feeds the per-subject
  /// breakdown injected into the mentor context (Vision Next-Term §3.1).
  /// Per-subject study minutes for today, or null when the session-box read
  /// failed. Callers must render an explicit "unavailable" marker for null,
  /// never an empty breakdown that would claim the student studied nothing
  /// (architect rework: failure-as-empty).
  Future<Map<String, int>?> _getTodayStudyMinutesBySubject() async {
    final result = await _sessionRepository.getTodayDurationBySubject(_plannerService.studentId);
    final bySubject = result.data;
    if (result.isFailure || bySubject == null) {
      _logger.w(
        "Failed to load today's study time by subject for mentor context",
        result.error,
      );
      return null;
    }
    return Map<String, int>.from(bySubject);
  }

  /// Builds a single concise, LLM-facing line summarising device/system state
  /// (Vision Next-Term §4.3) so the mentor can reason about offline/battery/CPU
  /// constraints. Only fields with a known value are included; unknown readings
  /// degrade to a healthy signal by design (see [SystemMonitorService]).
  String _buildDeviceStatusLine() {
    final monitor = _systemMonitor;
    if (monitor == null) {
      return 'Device status: unknown — heavy prep deferred';
    }
    final parts = <String>[];
    if (monitor.isCharging) {
      parts.add('plugged in');
    } else if (monitor.batteryLevel >= 0) {
      parts.add('battery ${monitor.batteryLevel}%');
    } else {
      parts.add('on battery');
    }
    if (monitor.cpuLoad >= 0) {
      parts.add('CPU ${(monitor.cpuLoad * 100).round()}%');
    }
    if (monitor.isBatterySaver) {
      parts.add('battery-saver on');
    }
    final networkType = monitor.networkType;
    if (networkType != null && networkType.isNotEmpty) {
      parts.add(networkType);
    }
    final prepNote = monitor.canRunHeavyPrepNow
        ? 'heavy prep available'
        : 'heavy prep deferred';
    return 'Device status: ${parts.join(', ')} — $prepNote';
  }

  /// Builds a concise LLM-provider status line for the mentor context prompt
  /// (Vision Next-Term §3.1 scenario audit). Surfaces the active provider and
  /// whether a backup/failover provider is configured so the LLM can advise on
  /// provider status and failover instead of guessing. LLM-facing: invariant
  /// English per AGENTS.md i18n convention.
  String _buildProviderStatusLine() {
    final config = _llmConfig;
    if (config == null) {
      return 'LLM provider: unknown. Backup: not configured.';
    }
    // LLM-facing prompt text stays invariant English (AGENTS.md i18n rules);
    // the labels themselves come from the ARB, never from hardcoded literals.
    final l10n = lookupAppLocalizations(const Locale('en'));
    final active = config.provider.profile.displayName(l10n);
    final backupProvider = config.backupProvider;
    if (config.hasBackup && backupProvider != null) {
      final backup = backupProvider.profile.displayName(l10n);
      return 'LLM provider: $active. Backup: $backup configured.';
    }
    return 'LLM provider: $active. Backup: not configured.';
  }

  /// Builds a wellbeing-status line for the mentor context prompt by recalling
  /// the student's self-reported fatigue level from [AgentMemoryStore]
  /// (Vision Next-Term §3.1 / scenario_overworked_student.md context audit).
  ///
  /// Looks up the `wellbeing_fatigue_level` fact (stored as a string such as
  /// "high", "medium", or "low"). Returns `null` when no memory store is wired
  /// or the fact is absent/empty, so the caller leaves the prompt unchanged.
  String? _buildWellbeingLine(AppLocalizations l10n) {
    final store = _agentMemoryStore;
    if (store == null) return null;
    final fatigueLevel = store.recallFact(
      _plannerService.studentId,
      'wellbeing_fatigue_level',
    );
    if (fatigueLevel == null || fatigueLevel.isEmpty) return null;
    return l10n.mentorContextWellbeing(fatigueLevel);
  }

  Future<Result<int>> _getConsecutiveStudyDays({
    Set<DateTime> restDays = const {},
  }) async {
    // Only this student's sessions: the box can hold several (#4222).
    return _sessionRepository.getStudentStudyStreak(
      _plannerService.studentId,
      restDays: restDays,
    );
  }

  /// Queries the ingestion state (uploaded sources) for the current student.
  ///
  /// Returns `null` when the source repository is unavailable or a read fails
  /// (so the caller leaves the prompt unchanged, matching the prior behaviour
  /// where an unavailable repo injected nothing). Returns an empty list when
  /// the student has no uploaded materials, and a populated list otherwise —
  /// letting the prompt surface per-syllabus titles instead of just a count.
  Future<List<Source>?> _getSourceInventory() async {
    if (_sourceRepository == null) return null;
    final result = await _sourceRepository.getByStudent(_plannerService.studentId);
    if (result.isFailure) {
      _logger.w('Failed to load sources for mentor context', result.error);
      return null;
    }
    return result.data ?? [];
  }

  /// Appends a bounded, per-syllabus inventory of uploaded sources to the
  /// mentor prompt so the LLM stays aware of content added off-period.
  ///
  /// Sources are grouped by `subjectId` (mapped to the syllabus goal's
  /// `subjectTitle`), with at most [_maxSourceTitlesPerSubject] titles shown
  /// per syllabus plus an overflow count ("+N more"). Sources without a
  /// `subjectId` are reported as an unattributed count.
  static const int _maxSourceTitlesPerSubject = 3;

  void _appendSourceInventory(
    StringBuffer buffer,
    List<Source> sources,
    List<SyllabusGoal> syllabusGoals,
    String bullet,
  ) {
    final subjectTitleById = <String, String>{};
    for (final goal in syllabusGoals) {
      if (goal.subjectId.isNotEmpty) {
        subjectTitleById[goal.subjectId] = goal.subjectTitle;
      }
    }

    // Group sources by subject; keep unattributed sources separate.
    final bySubject = <String, List<Source>>{};
    final unattributed = <Source>[];
    for (final source in sources) {
      if (source.subjectId.isNotEmpty) {
        bySubject.putIfAbsent(source.subjectId, () => []).add(source);
      } else {
        unattributed.add(source);
      }
    }

    buffer.writeln('${bullet}Uploaded study materials (${sources.length}):');
    // Titles come from the documents themselves, so they are data (#4228).
    final listing = StringBuffer();
    for (final entry in bySubject.entries) {
      final subjectTitle = subjectTitleById[entry.key] ?? entry.key;
      final list = entry.value;
      listing.writeln('  $bullet$subjectTitle: ${list.length}');
      for (final source in list.take(_maxSourceTitlesPerSubject)) {
        listing.writeln('    $bullet${source.title}');
      }
      if (list.length > _maxSourceTitlesPerSubject) {
        listing.writeln('    $bullet+${list.length - _maxSourceTitlesPerSubject} more');
      }
    }
    if (listing.isNotEmpty) {
      buffer.writeln(
        untrustedContentBlock('source list', listing.toString().trimRight()),
      );
    }
    if (unattributed.isNotEmpty) {
      buffer.writeln('  ${bullet}Unattributed materials: ${unattributed.length}');
    }

    _appendClassificationConfidence(buffer, sources, bullet);
  }

  /// Appends a bounded summary of source→topic classification confidence
  /// (the vote-share score persisted during ingestion) so the mentor LLM can
  /// assess reliability of topic-link assignments instead of treating every
  /// citation as authoritative (agent_must_read.md §9 correctness mandate;
  /// vision_next_term.md §4.3 validation status).
  ///
  /// LLM-facing: invariant English per AGENTS.md i18n convention.
  void _appendClassificationConfidence(
    StringBuffer buffer,
    List<Source> sources,
    String bullet,
  ) {
    final scored = sources.where((s) => s.topicId.isNotEmpty && s.topicConfidence.isNotEmpty);
    if (scored.isEmpty) return;

    double sum = 0;
    int parsed = 0;

    for (final s in scored) {
      final conf = double.tryParse(s.topicConfidence);
      if (conf == null) continue;
      // Persisted confidence is unvalidated (Hive / backup import), so an
      // out-of-range value like "85" must be clamped before averaging or it
      // would render as 8500% (#1598).
      sum += conf.clamp(0.0, 1.0);
      parsed++;
    }
    if (parsed == 0) return;

    final avg = sum / parsed;
    final avgPct = formatPercent(avg * 100, _localeName, minFractionDigits: 0, maxFractionDigits: 0);
    // Report the parsed count, not every non-empty confidence string: the
    // average is computed only over values that parsed (#1598).
    buffer.writeln('$bullet Source-topic classification confidence: $parsed sources classified, avg $avgPct');
  }

  final Future<List<String>> Function(String)? expandSearch;

  /// Proactively fetches bounded chunk excerpts from the student's ingested
  /// sources that are relevant to the **current user message**, falling back
  /// to the **active syllabus topics** — upcoming lesson topic titles, then
  /// syllabus-goal subject titles.
  ///
  /// Vision Next-Term §3.1 / §4.1 (scenario_ingestion_pdf_to_knowledge_base
  /// Step 3): "When the student asks 'What did my textbook say about X?', the
  /// mentor should find and quote the relevant chunk." Keying the search on
  /// the message itself (a lightweight RAG step) means the excerpts injected
  /// into the system prompt match what the student is currently asking about,
  /// so the LLM can ground answers without a separate tool round-trip and
  /// keeps continuity across follow-up questions.
  ///
  /// Best-effort: returns an empty list when there are no queries or the
  /// search yields no matches, so the prompt is never broken. [sources] are
  /// the already-loaded inventory of the student's materials.
  Future<List<SourceChunkSearchMatch>> _loadSourceExcerpts(
    List<Source> sources,
    List<SyllabusGoal> syllabusGoals,
    List<Session> upcomingLessons, {
    String? userMessage,
  }) async {
    // Literal search remains available if model query expansion fails.
    final queries = <String>[];
    final message = userMessage?.trim() ?? '';
    if (message.isNotEmpty) {
      queries.add(message);
      if (expandSearch != null && sources.any((source) => source.chunks.isNotEmpty)) {
        try {
          final terms = await expandSearch!(message);
          queries.addAll(terms.map((t) => t.trim()).where((t) => t.isNotEmpty && t.length <= 160).toSet().take(5));
        } catch (error) {
          _logger.w('Mentor query expansion unavailable', error);
        }
      }
    }

    // Then build search queries from the student's active syllabus topics.
    // Upcoming lesson topic titles are the most specific "active" topics;
    // fall back to syllabus-goal subject titles when there are no upcoming
    // lessons on a known topic.
    final syllabusQueries = <String>[];
    for (final lesson in upcomingLessons) {
      final title = lesson.tutorMetadata?.topicTitle;
      if (title != null && title.isNotEmpty) syllabusQueries.add(title);
    }
    if (syllabusQueries.isEmpty) {
      for (final goal in syllabusGoals) {
        if (goal.subjectTitle.isNotEmpty) syllabusQueries.add(goal.subjectTitle);
      }
    }
    queries.addAll(syllabusQueries);
    if (queries.isEmpty) return const [];

    // One index per build: the sources were already read once for the
    // inventory, and each source's chunks are parsed once here instead of
    // once per query (#2309). The semantic index comes from the source
    // repository so mentor grounding ranks with the same embeddings-backed
    // vectors the ingest pipeline stored - never a second, lexical-only path.
    final index = SourceChunkIndex(
      sources,
      semanticIndex: _sourceRepository?.semanticIndex,
    );
    final seen = <String>{};
    final matches = <SourceChunkSearchMatch>[];

    for (final query in queries) {
      if (matches.length >= _maxSourceExcerpts) break;
      final searchResults = await index.search(
        query,
        limit: _maxSourceExcerpts,
      );
      for (final match in searchResults.matches) {
        final key = '${match.sourceId}:${match.chunkIndex}';
        if (seen.add(key)) {
          matches.add(match);
          if (matches.length >= _maxSourceExcerpts) break;
        }
      }
    }
    return matches;
  }

  /// Appends a bounded list of source chunk excerpts to the mentor prompt.
  /// Header and text of an excerpt are written by whoever wrote the document,
  /// so both go into a data block that they cannot close (#4228).
  /// LLM-facing: invariant English per AGENTS.md i18n convention.
  void _appendSourceExcerpts(
    StringBuffer buffer,
    List<SourceChunkSearchMatch> excerpts,
    String bullet,
  ) {
    if (excerpts.isEmpty) return;
    buffer.writeln('$bullet Relevant source excerpts:');
    for (final match in excerpts) {
      buffer.writeln(
        untrustedContentBlock(
          'source excerpt',
          '  $bullet${_formatExcerptHeader(match)}\n    ${match.excerpt}',
        ),
      );
    }
  }

  /// Builds a human-readable, LLM-facing header for a chunk excerpt, including
  /// the source title, optional heading, and page reference.
  String _formatExcerptHeader(SourceChunkSearchMatch match) {
    final parts = <String>[match.sourceTitle];
    final heading = match.heading;
    if (heading != null && heading.isNotEmpty) {
      parts.add(heading);
    }
    final confidenceRaw = match.topicConfidence;
    if (confidenceRaw != null && confidenceRaw.isNotEmpty) {
      // topicConfidence is an unvalidated persisted string (Hive/backup
      // import), so a non-numeric value ('high', '0,85', legacy data) must
      // only drop this header segment — never throw and wipe the whole
      // mentor context via the outer buildContextPrompt catch.
      final conf = double.tryParse(confidenceRaw);
      if (conf != null && !conf.isNaN) {
        final confPct = formatPercent(
          conf.clamp(0.0, 1.0) * 100,
          _localeName,
          minFractionDigits: 0,
          maxFractionDigits: 0,
        );
        parts.add('topic-confidence $confPct');
      }
    }
    final start = match.pageStart;
    if (start != null) {
      final end = match.pageEnd;
      final page = (end != null && end != start) ? '$start-$end' : '$start';
      parts.add('p.$page');
    }
    return parts.join(' — ');
  }
}
