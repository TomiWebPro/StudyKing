import 'package:flutter/material.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:studyking/core/utils/date_utils.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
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
    final stats = statsResult.data ?? const <String, dynamic>{};
    final accuracy = _numStat(stats, 'accuracy');
    final totalStudyTimeHours = _numStat(stats, 'totalStudyTimeHours');
    final weakTopics = (await _loadWeakTopics()).data ?? [];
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
    final consecutiveDays = (await _getConsecutiveStudyDays()).data ?? 0;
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
    buffer.writeln('$bullet${l10n.mentorContextTotalAttempts(_intStat(stats, 'totalAttempts') ?? 0)}');
    buffer.writeln('$bullet${l10n.mentorContextCorrectAttempts(_intStat(stats, 'correctAttempts') ?? 0)}');
    if (accuracy != null) {
      buffer.writeln('$bullet${l10n.mentorContextAccuracy(formatDecimal(accuracy.toDouble(), _localeName, minFractionDigits: 0, maxFractionDigits: 1))}');
    }
    buffer.writeln('$bullet${l10n.mentorContextTopicsStudied(_intStat(stats, 'topicsStudied') ?? 0)}');
    buffer.writeln('$bullet${l10n.mentorContextWeeklyActivity(_intStat(stats, 'weeklyActivity') ?? 0)}');
    if (totalStudyTimeHours != null) {
      buffer.writeln('$bullet${l10n.mentorContextTotalStudyTime(formatDecimal(totalStudyTimeHours.toDouble(), _localeName, minFractionDigits: 0, maxFractionDigits: 1))}');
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
        buffer.writeln('$bullet${l10n.mentorContextPlanAdherence(formatPercent(adherenceDeviation.averageAdherence * 100, _localeName, minFractionDigits: 1, maxFractionDigits: 1))}');
        if (adherenceDeviation.consecutiveLowDays > 0) {
          buffer.writeln('$bullet${l10n.mentorContextLowAdherence(adherenceDeviation.consecutiveLowDays)}');
        }
      }
    }

    if (_currentSyllabusContext.isNotEmpty) {
      // Vision §3.1: inject the current/active syllabus context so the LLM
      // can disambiguate which syllabus a student utterance refers to when
      // multiple syllabi are active.
      buffer.writeln('$bullet$_currentSyllabusContext');
      // Vision Next-Term §3.1: surface an explicit focus set mid-conversation
      // so the LLM knows the student deliberately chose this syllabus.
      if (_focusService?.hasFocus == true) {
        final focus = _focusService!;
        final focusLabel = focus.subjectTitle ?? focus.subjectId;
        final daysNote = focus.days != null ? ' for ${focus.days} days' : '';
        buffer.writeln('$bullet Syllabus focus explicitly set to "$focusLabel"$daysNote');
      }
      for (final goal in syllabusGoals) {
        buffer.writeln('  $bullet${l10n.mentorContextActiveSyllabus}: ${goal.subjectTitle}');
      }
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
        today: DateTime.now(),
        absenceDays: daysSinceLastActivity,
      );
      if (extraMinutes != null) {
        buffer.writeln('$bullet Redistribution was applied for the absence.');
        if (extraMinutes > 0) {
          final window = RedistributionWindow.compute(
            plan,
            today: DateTime.now(),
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
            buffer.writeln('    ${l10n.mentorContextNextMilestone(nearest.title, localizedDateTime(nearest.deadline, _localeName))}');
          }
        }
      }
    }

    if (pendingActions.isNotEmpty) {
      buffer.writeln('$bullet${l10n.mentorContextPendingActions(pendingActions.length)}');
      for (final action in pendingActions.take(3)) {
        buffer.writeln('  $bullet${l10n.mentorContextPendingActionItem(action.actionType, action.topicTitle)}');
      }
    }

    if (upcomingLessons.isNotEmpty) {
      final shownCount = upcomingLessons.length > 3 ? 3 : upcomingLessons.length;
      buffer.writeln('$bullet${l10n.mentorContextUpcomingLessons(shownCount)}');
      for (final lesson in upcomingLessons.take(3)) {
        final title = lesson.tutorMetadata?.topicTitle ?? lesson.topicId ?? l10n.unknown;
        buffer.writeln('  $bullet${l10n.mentorContextLessonItem(title, localizedDateTime(lesson.startTime, _localeName), lesson.plannedDurationMinutes ?? 30)}');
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

    if (weakTopics.isNotEmpty) {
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
      for (final line in mistakeLines) {
        buffer.writeln(line);
      }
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
    if (perSubjectMinutes.isNotEmpty) {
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

    if (consecutiveDays >= 1 && todayMinutes == 0) {
      // Streak at risk: student has a streak but hasn't studied today.
      // Inject the at-risk directive so the LLM can proactively nudge
      // (Vision Next-Term §3.1 scenario audit: streak-risk context injection).
      buffer.writeln('$bullet${l10n.mentorContextStreakAtRisk(consecutiveDays)}');
    } else if (consecutiveDays >= 7) {
      buffer.writeln('$bullet${l10n.mentorContextStreak(consecutiveDays)}');
    } else if (consecutiveDays >= 3) {
      buffer.writeln('$bullet${l10n.mentorContextStreakGood(consecutiveDays)}');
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

    final recentResult = await _sessionRepository.getByDate(_plannerService.studentId, DateTime.now());
    if (recentResult.isSuccess) {
      final todaySessions = recentResult.data!;
      if (todaySessions.isNotEmpty) {
        buffer.writeln('$bullet${l10n.mentorContextSessionsToday(todaySessions.length)}');
        // Count only sessions that actually happened (canonical predicate):
        // a lesson merely booked for tonight or cancelled must not be
        // reported as late-night study before it takes place (#2839).
        final lateNight = todaySessions
            .where((s) =>
                s.startTime.hour >= lateNightHour &&
                SessionRepository.sessionActuallyHappened(s))
            .toList();
        if (lateNight.isNotEmpty) {
          buffer.writeln('$bullet${l10n.mentorContextLateNightWarning(lateNight.length)}');
        }
      }
    }

    if (_learningAnalyticsService != null) {
      // Best-effort: a Hive hiccup must never sink the whole mentor context.
      try {
        await _learningAnalyticsService.init();
        final insightsResult = await _learningAnalyticsService
            .getLearningInsights(_plannerService.studentId);
        if (insightsResult.isSuccess && insightsResult.data != null) {
          final insights = insightsResult.data!;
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
    return Result.capture(() async {
      final result = await _masteryService.getWeakTopics(_plannerService.studentId);
      return result.isSuccess ? result.data! : [];
    }, context: '_loadWeakTopics');
  }

  /// Loads per-topic readiness scores from [ReadinessScorer] (the same scorer
  /// used by [CreatePracticeSessionTool] for difficulty selection), so the
  /// mentor context reflects the readiness signal that actually drives practice
  /// (Vision Next-Term §3.1). Omitted entirely when no scorer is wired in.
  Future<List<TopicReadiness>> _loadTopicReadiness() async {
    final scorer = _readinessScorer;
    if (scorer == null) return const [];
    final result = await Result.capture(
      scorer.topicReadiness,
      context: '_loadTopicReadiness',
    );
    return result.data ?? const [];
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
    if (result.isFailure || result.data == null) return const <String>[];

    final recent = result.data!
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
          final q = qResult.data!;
          conceptLabel = q.topic?.isNotEmpty == true
              ? q.topic
              : (q.topicId.isNotEmpty ? q.topicId : null);
          variantCount = q.variantIds.length;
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

  /// Builds [_currentSyllabusContext] — a structured line that identifies the
  /// syllabus the student is most likely discussing, enabling syllabus-scoped
  /// agent tool calls (Vision §3.1 tool/context audit).
  ///
  /// Resolution order:
  /// 0. If the [SwitchSyllabusFocusTool] has set an explicit focus, that
  ///    goal takes priority over implicit resolution.
  /// 1. If upcoming scheduled lessons map to a syllabus goal, that goal is the
  ///    active syllabus.
  /// 2. If there is exactly one syllabus goal, it is the active syllabus.
  /// 3. If multiple syllabi are active with no upcoming lesson to pin one,
  ///    surface an ambiguity notice so the LLM can ask the student to
  ///    disambiguate.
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
    if (_focusService?.hasFocus == true) {
      final focus = _focusService!;
      final focusedGoal =
          goals.where((g) => g.subjectId == focus.subjectId).firstOrNull;
      if (focusedGoal != null) {
        _currentSyllabusContext =
            '${l10n.mentorContextActiveSyllabus}: ${focusedGoal.subjectTitle}';
        return;
      }
      // The focused subject is not part of the current plan (stale focus,
      // e.g. after the student switched plans). Never present it as the
      // active syllabus: clear it and fall back to implicit resolution
      // instead of silently substituting the first goal (#1260).
      _logger.w(
        'Clearing syllabus focus "${focus.subjectId}": subject is not in '
        'the current plan',
      );
      focus.clearFocus();
    }

    final upcomingSubjectIds = upcomingLessons
        .map((s) => s.subjectId)
        .whereType<String>()
        .toSet();

    SyllabusGoal? activeGoal;
    if (upcomingSubjectIds.isNotEmpty) {
      // No silent substitution: an upcoming lesson whose subject is not in
      // the plan must resolve as ambiguous (or single-goal) below, never as
      // the first goal (#1260).
      activeGoal = goals
          .where((g) => upcomingSubjectIds.contains(g.subjectId))
          .firstOrNull;
    }
    if (activeGoal == null && goals.length == 1) {
      activeGoal = goals.first;
    }

    if (activeGoal != null) {
      _currentSyllabusContext =
          '${l10n.mentorContextActiveSyllabus}: ${activeGoal.subjectTitle}';
    } else {
      // Multiple syllabi active, no upcoming lesson to pin a current one.
      final titles = goals.map((g) => g.subjectTitle).join(', ');
      _currentSyllabusContext =
          '${l10n.mentorContextSyllabusGoals}: $titles';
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
    for (final recap in recaps) {
      final accuracy = formatPercent(
        recap.accuracyPercent,
        _localeName,
        minFractionDigits: 0,
      );
      final date = localizedDateTime(recap.generatedAt, _localeName);
      buffer.writeln('  $bullet${recap.topicTitle} ($date) — accuracy $accuracy');
      if (recap.struggles.isNotEmpty) {
        final struggles = recap.struggles.take(_maxRecapStruggles).join('; ');
        buffer.writeln('    $bullet Struggled with: $struggles');
      }
      if (recap.homework.isNotEmpty) {
        final homework = recap.homework.take(_maxRecapHomework).join('; ');
        buffer.writeln('    $bullet Homework: $homework');
      }
    }
  }

  /// The plan day matching today, or null when today falls outside the plan
  /// (expired plan, or one starting in the future). Callers omit the phase
  /// line for null instead of describing the plan as "day 0 of N" (#1261).
  int? _getPlanDay(PersonalLearningPlan plan) {
    final now = DateTime.now();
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
    final today = DateTime.now().dateOnly;
    final horizon =
        today.add(const Duration(days: _maxPlanDaysInContext - 1));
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
  Future<Map<String, int>> _getTodayStudyMinutesBySubject() async {
    final result = await _sessionRepository.getTodayDurationBySubject(_plannerService.studentId);
    if (result.isFailure || result.data == null) return const <String, int>{};
    return Map<String, int>.from(result.data!);
  }

  /// Builds a single concise, LLM-facing line summarising device/system state
  /// (Vision Next-Term §4.3) so the mentor can reason about offline/battery/CPU
  /// constraints. Only fields with a known value are included; unknown readings
  /// degrade to a healthy signal by design (see [SystemMonitorService]).
  String _buildDeviceStatusLine() {
    final monitor = _systemMonitor!;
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
    if (monitor.networkType != null) {
      parts.add(monitor.networkType!);
    }
    final prepNote = monitor.canRunHeavyPrepNow
        ? 'heavy prep available'
        : 'heavy prep deferred';
    return 'Device status: ${parts.join(', ')} — $prepNote';
  }

  /// Human-readable label for an [LlmProvider] (LLM-facing context line).
  static String _providerLabel(LlmProvider provider) {
    switch (provider) {
      case LlmProvider.openRouter:
        return 'OpenRouter';
      case LlmProvider.ollama:
        return 'Ollama';
      case LlmProvider.openAI:
        return 'OpenAI';
      case LlmProvider.custom:
        return 'Custom';
    }
  }

  /// Builds a concise LLM-provider status line for the mentor context prompt
  /// (Vision Next-Term §3.1 scenario audit). Surfaces the active provider and
  /// whether a backup/failover provider is configured so the LLM can advise on
  /// provider status and failover instead of guessing. LLM-facing: invariant
  /// English per AGENTS.md i18n convention.
  String _buildProviderStatusLine() {
    final config = _llmConfig!;
    final active = _providerLabel(config.provider);
    if (config.hasBackup && config.backupProvider != null) {
      final backup = _providerLabel(config.backupProvider!);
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

  Future<Result<int>> _getConsecutiveStudyDays() async {
    return _sessionRepository.getConsecutiveStudyDays();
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
    for (final entry in bySubject.entries) {
      final subjectTitle = subjectTitleById[entry.key] ?? entry.key;
      final list = entry.value;
      buffer.writeln('  $bullet$subjectTitle: ${list.length}');
      for (final source in list.take(_maxSourceTitlesPerSubject)) {
        buffer.writeln('    $bullet${source.title}');
      }
      if (list.length > _maxSourceTitlesPerSubject) {
        buffer.writeln('    $bullet+${list.length - _maxSourceTitlesPerSubject} more');
      }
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
    final count = scored.length;
    if (count == 0) return;

    double sum = 0;
    int parsed = 0;

    for (final s in scored) {
      final conf = double.tryParse(s.topicConfidence);
      if (conf == null) continue;
      sum += conf;
      parsed++;
    }
    if (parsed == 0) return;

    final avg = sum / parsed;
    final avgPct = formatPercent(avg * 100, _localeName, minFractionDigits: 0, maxFractionDigits: 0);
    buffer.writeln('$bullet Source-topic classification confidence: $count sources classified, avg $avgPct');
  }

  /// Upper bound on the number of significant terms extracted from the
  /// student's current message for proactive chunk search (bounds the number
  /// of repository calls per mentor turn).
  static const int _maxMessageTerms = 5;

  /// Common English question/function words dropped when turning the student's
  /// message into chunk-search terms. Proactive RAG context lines are
  /// en-invariant per AGENTS.md i18n convention (prompt text may stay in 'en'),
  /// so an English stopword set is sufficient for the default UI language.
  static const Set<String> _searchStopwords = {
    // question words
    'what', 'which', 'when', 'where', 'why', 'how', 'who', 'whose',
    'did', 'does', 'do', 'would', 'could', 'should', 'will', 'can', 'may', 'might',
    // auxiliaries / copulas
    'is', 'are', 'was', 'were', 'am', 'be', 'been', 'being', 'have', 'has', 'had',
    // articles / demonstratives / pronouns
    'the', 'a', 'an', 'this', 'that', 'these', 'those', 'my', 'your', 'our',
    'their', 'his', 'her', 'its', 'me', 'you', 'we', 'they', 'us', 'it', 'i',
    // prepositions / conjunctions
    'about', 'with', 'from', 'into', 'onto', 'over', 'under', 'for', 'of', 'to',
    'at', 'on', 'by', 'in', 'and', 'or', 'but', 'so', 'if', 'then', 'than', 'not', 'no',
    // generic ask/study verbs and filler — not topic-specific, add no signal
    'please', 'say', 'said', 'tell', 'explain', 'teach', 'learn', 'study', 'review',
    'revision', 'want', 'need', 'give', 'show', 'find', 'know', 'think', 'mean',
    'understand', 'talk', 'cover', 'like', 'really', 'just', 'also', 'very', 'well',
    // document-generic words — describe the medium, not the topic
    'textbook', 'book', 'books', 'chapter', 'chapters', 'page', 'pages',
    'notes', 'materials', 'material', 'content', 'source', 'sources',
    'section', 'sections', 'syllabus', 'upload', 'uploaded', 'uploading',
  };

  /// Builds chunk-search queries from the student's current message:
  /// the full phrase first (best when the chunk mirrors the student's wording),
  /// then the message's significant terms so natural-language questions still
  /// hit chunks that share vocabulary without the exact phrase.
  /// Returns an empty list when the message is absent or blank, so the caller
  /// falls back to syllabus-topic queries (existing behaviour).
  List<String> _messageSearchQueries(String? userMessage) {
    if (userMessage == null) return const [];
    final trimmed = userMessage.trim();
    if (trimmed.isEmpty) return const [];
    final terms = trimmed
        .normalized
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.length >= 4 && !_searchStopwords.contains(t))
        .toList();
    final unique = <String>[];
    for (final term in terms) {
      if (!unique.contains(term)) unique.add(term);
      if (unique.length >= _maxMessageTerms) break;
    }
    return [trimmed, ...unique];
  }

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
  /// Best-effort: returns an empty list when the repository is unavailable or
  /// the search yields no matches, so the prompt is never broken.
  Future<List<SourceChunkSearchMatch>> _loadSourceExcerpts(
    List<SyllabusGoal> syllabusGoals,
    List<Session> upcomingLessons, {
    String? userMessage,
  }) async {
    final sourceRepo = _sourceRepository;
    if (sourceRepo == null) return const [];

    // RAG on the student's CURRENT message first — the full phrase, then its
    // significant terms so natural-language questions still hit chunks that
    // share vocabulary without the exact phrasing.
    final queries = <String>[..._messageSearchQueries(userMessage)];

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

    final studentId = _plannerService.studentId;
    final seen = <String>{};
    final matches = <SourceChunkSearchMatch>[];

    for (final query in queries) {
      if (matches.length >= _maxSourceExcerpts) break;
      final result = await sourceRepo.searchChunks(
        query,
        studentId,
        limit: _maxSourceExcerpts,
      );
      if (result.isFailure || result.data == null) continue;
      for (final match in result.data!) {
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
  /// LLM-facing: invariant English per AGENTS.md i18n convention.
  void _appendSourceExcerpts(
    StringBuffer buffer,
    List<SourceChunkSearchMatch> excerpts,
    String bullet,
  ) {
    if (excerpts.isEmpty) return;
    buffer.writeln('$bullet Relevant source excerpts:');
    for (final match in excerpts) {
      buffer.writeln('  $bullet${_formatExcerptHeader(match)}');
      buffer.writeln('    ${match.excerpt}');
    }
  }

  /// Builds a human-readable, LLM-facing header for a chunk excerpt, including
  /// the source title, optional heading, and page reference.
  String _formatExcerptHeader(SourceChunkSearchMatch match) {
    final parts = <String>[match.sourceTitle];
    if (match.heading != null && match.heading!.isNotEmpty) {
      parts.add(match.heading!);
    }
    if (match.topicConfidence != null && match.topicConfidence!.isNotEmpty) {
      // topicConfidence is an unvalidated persisted string (Hive/backup
      // import), so a non-numeric value ('high', '0,85', legacy data) must
      // only drop this header segment — never throw and wipe the whole
      // mentor context via the outer buildContextPrompt catch.
      final conf = double.tryParse(match.topicConfidence!);
      if (conf != null) {
        final confPct = formatPercent(
          conf.clamp(0.0, 1.0) * 100,
          _localeName,
          minFractionDigits: 0,
          maxFractionDigits: 0,
        );
        parts.add('topic-confidence $confPct');
      }
    }
    if (match.pageStart != null) {
      final start = match.pageStart!;
      final end = match.pageEnd;
      final page = (end != null && end != start) ? '$start-$end' : '$start';
      parts.add('p.$page');
    }
    return parts.join(' — ');
  }
}
