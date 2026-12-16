import 'dart:async';
import 'package:flutter/material.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/features/mentor/services/mentor_keywords.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/secret_redaction.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/llm_agent.dart';
import 'package:studyking/core/services/long_term_memory.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/learning_method_analytics_service.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_recap_repository.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/mentor/data/models/progress_report.dart';
import 'package:studyking/features/mentor/data/models/mentor_action.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'mentor_context_builder.dart';
import 'mentor_wellbeing_service.dart';
import 'mentor_schedule_handler.dart';
import 'syllabus_focus_service.dart';
import 'package:studyking/features/practice/services/readiness_scorer.dart';

class PlanProposal {
  final int days;
  final String? goal;
  final String? subjectId;

  PlanProposal({this.days = 30, this.goal, this.subjectId});
}

class MentorService {
  static final _logger = const Logger('MentorService');

  final DatabaseService _database;
  final LlmService _llmService;
  final MasteryGraphService _masteryService;
  final StudyProgressTracker _progressTracker;
  final String _modelId;
  final ConversationMemory _memory;
  final String _studentId;
  final PendingActionRepository _pendingActionRepo;
  final PlannerService _plannerService;
  final EngagementNudgeRepository _nudgeRepo;
  final SessionRepository _sessionRepository;
  final SourceRepository _sourceRepository;
  final QuestionRepository _questionRepository;
  final String _localeName;
  final LlmAgent? _agent;
  final LongTermMemory? _longTermMemory;
  final SyllabusFocusService? _focusService;
  final ReadinessScorer? _readinessScorer;

  late final MentorContextBuilder _contextBuilder;
  late final MentorWellbeingService _wellbeingService;
  late final MentorScheduleHandler _scheduleHandler;

  ScheduleProposal? _pendingSchedule;
  PlanProposal? _pendingPlan;
  String? _pendingRescheduleSessionId;

  MentorService({
    required DatabaseService database,
    required LlmService llmService,
    required MasteryGraphService masteryService,
    required StudyProgressTracker progressTracker,
    required String modelId,
    required String studentId,
    required PlannerService plannerService,
    PendingActionRepository? pendingActionRepo,
    EngagementNudgeRepository? nudgeRepo,
    SessionRepository? sessionRepository,
    ConversationRepository? conversationRepo,
    SourceRepository? sourceRepository,
    QuestionRepository? questionRepository,
    required String localeName,
    LlmAgent? agent,
    LongTermMemory? longTermMemory,
    SystemMonitorService? systemMonitor,
    SyllabusFocusService? focusService,
    ReadinessScorer? readinessScorer,
    LessonRecapRepository? lessonRecapRepository,
    LearningMethodAnalyticsService? learningAnalyticsService,
  })  : _database = database,
        _llmService = llmService,
        _masteryService = masteryService,
        _progressTracker = progressTracker,
        _modelId = modelId,
        _studentId = studentId,
        _plannerService = plannerService,
        _pendingActionRepo = pendingActionRepo ?? PendingActionRepository(),
        _nudgeRepo = nudgeRepo ?? EngagementNudgeRepository(),
        _sessionRepository = sessionRepository ?? SessionRepository(),
        _sourceRepository = sourceRepository ?? SourceRepository(),
        _questionRepository = questionRepository ?? QuestionRepository(),
        _localeName = localeName,
        _agent = agent,
        _longTermMemory = longTermMemory,
        _focusService = focusService,
        _readinessScorer = readinessScorer,
        _memory = ConversationMemory(
          maxTurns: 50,
          sessionId: 'mentor_$studentId',
          repository: conversationRepo,
          summarizer: (messages) => _summarizeMessages(messages, llmService, modelId),
        ) {
    _contextBuilder = MentorContextBuilder(
      progressTracker: _progressTracker,
      masteryService: _masteryService,
      plannerService: _plannerService,
      sessionRepository: _sessionRepository,
      sourceRepository: _sourceRepository,
      questionRepository: _questionRepository,
      localeName: _localeName,
      systemMonitor: systemMonitor,
      focusService: _focusService,
      llmConfig: _llmService.config,
      readinessScorer: _readinessScorer,
      agentMemoryStore: _agent?.memory,
      lessonRecapRepository: lessonRecapRepository,
      learningAnalyticsService: learningAnalyticsService,
    );
    _wellbeingService = MentorWellbeingService(
      sessionRepository: _sessionRepository,
      nudgeRepo: _nudgeRepo,
      masteryService: _masteryService,
      localeName: _localeName,
      studentId: _studentId,
    );
    _scheduleHandler = MentorScheduleHandler(
      database: _database,
      plannerService: _plannerService,
      pendingActionRepo: _pendingActionRepo,
      localeName: _localeName,
      memory: _memory,
    );
  }

  ConversationMemory get memory => _memory;
  ScheduleProposal? get pendingScheduleProposal => _pendingSchedule;
  PlanProposal? get pendingPlanProposal => _pendingPlan;
  String? get pendingRescheduleSessionId => _pendingRescheduleSessionId;
  bool get hasApiKey => _llmService.config.provider == LlmProvider.ollama ||
      _llmService.config.apiKey.isNotEmpty;
  bool get wasThrottleActive => _llmService.wasThrottleActive;

  void clearPendingSchedule() => _pendingSchedule = null;
  void clearPendingPlan() => _pendingPlan = null;
  void clearPendingReschedule() => _pendingRescheduleSessionId = null;

  Future<Result<void>> initialize() async {
    final result = await Result.capture(() async {
      await _memory.loadFromRepository();
      await _nudgeRepo.init();
      try {
        await _longTermMemory?.init();
      } catch (e) {
        _logger.w('LongTermMemory.init failed during MentorService.initialize', e);
      }
    }, context: 'MentorService.initialize');
    if (result.isFailure) {
      _logger.w('MentorService.initialize failed: ${result.error}');
    }
    return result;
  }

  Future<Result<bool>> hasMeaningfulData() async {
    final result = await Result.capture(() async {
      final subjectsResult = await _database.subjectRepository.getAll();
      final hasSubjects = subjectsResult.data != null && subjectsResult.data!.isNotEmpty;
      final statsResult = await _progressTracker.getOverallStats(_studentId);
      final stats = statsResult.data ?? <String, dynamic>{};
      final attempts = stats['totalAttempts'] as int? ?? 0;

      // Vision Next-Term §3.1 (scenario_new_user_learn_chemistry): a student
      // who has uploaded a syllabus or other materials but not yet created
      // subjects must NOT be routed to the empty-start path. The source
      // inventory is best-effort — a repository failure degrades to false so
      // the existing subjects/attempts verdict is unchanged.
      var hasMaterials = false;
      final sourcesResult = await _sourceRepository.getByStudent(_studentId);
      if (sourcesResult.isSuccess &&
          sourcesResult.data != null &&
          sourcesResult.data!.isNotEmpty) {
        hasMaterials = true;
      }

      return attempts > 0 || hasSubjects || hasMaterials;
    }, context: 'hasMeaningfulData');
    return result;
  }

  Stream<String> chat(String message) async* {
    _pendingSchedule = null;
    _pendingPlan = null;
    _pendingRescheduleSessionId = null;

    final hasDataResult = await hasMeaningfulData();
    final hasData = hasDataResult.data ?? true;
    final isEmptyUser = !hasData;

    { final memResult = await _memory.addUserMessage(message); if (memResult.isFailure) _logger.w('Failed to persist mentor message: ${memResult.error}'); }

    final memoryContext = await _buildLongTermMemoryContext();

    // Vision §2.1 + §5: empty-start users (no subjects, no attempts, no
    // materials) must NOT receive a dead-end string. Instead, route them into
    // the agent/LLM path with explicit onboarding guidance so they can reach
    // CreatePlanTool, seed-curriculum, or upload flows.
    // LLM-facing note — invariant 'en' per AGENTS.md i18n rules.
    final emptyStartContext = isEmptyUser ? _buildEmptyStartContext() : '';

    if (_agent != null) {
      final contextResult = await _contextBuilder.buildContextPrompt(
        userMessage: message,
      );
      if (contextResult.isFailure) {
        _logger.w('Failed to build mentor context: ${contextResult.error}');
      }
      final context = contextResult.data ?? '';
      final systemPrompt = '${_mentorSystemPrompt()}\n\n$context\n\n$memoryContext\n\n$emptyStartContext\n\n$_agentSchedulingRule\n\n$_agentPlanMutationRule';
      // Canonical converter: student→user, tutor/mentor→assistant,
      // system→system (tool results, reschedule notices, compression
      // summaries), and streaming placeholders are skipped (#1744).
      final history = ConversationMemory.fromConversationMessages(
        _memory.getHistory(),
      );

      // Stream the agent's reply progressively so the UI shows a live,
      // word-by-word response while tool calls are executing (vision
      // next-term §2.1 + agent_must_read.md conversational mentor mode).
      final buffer = StringBuffer();
      var agentHandledSchedule = false;
      await for (final chunk in _agent.chatStream(
        message: message,
        systemPrompt: systemPrompt,
        feature: 'mentor',
        history: history,
        onToolCall: (call) async {
          if (call.toolName == 'schedule_lesson') {
            agentHandledSchedule = true;
          }
          // Tool results are persisted to conversation memory: redact any key
          // material (notably the switch_provider API key) so secrets never
          // reach long-term storage outside the secure credential store.
          final toolMsg = '[${call.toolName}] '
              '${redactApiKeyValues(call.result ?? 'executed')}';
          await _memory.addSystemMessage(toolMsg);
        },
      )) {
        buffer.write(chunk);
        yield chunk;
      }

      final content = buffer.toString();
      await _memory.addAssistantMessage(content);
      await _storeMentorSessionSummary(content);
      // The agent's schedule_lesson tool owns the confirmation flow (it
      // returns a proposal token on the first call). Running the keyword
      // intent again would surface a second confirmation dialog and could
      // double-book the same lesson — Vision §Mentor "no silent schedule
      // changes" demands exactly one confirmation path per turn.
      await _checkAndHandlePlanningIntent(
        message,
        agentHandledSchedule: agentHandledSchedule,
      );
      return;
    }

    // Vision §2.1: empty-start users (no agent) must NOT fall through to a
    // key-less LLM call that can dead-end. Instead, yield an explicit guided
    // choice so they can reach plan / curriculum / upload tooling directly.
    if (isEmptyUser) {
      final guidedMessage = _buildEmptyStartGuidedMessage();
      yield guidedMessage;
      await _memory.addAssistantMessage(guidedMessage);
      await _storeMentorSessionSummary(guidedMessage);
      await _checkAndHandlePlanningIntent(message);
      return;
    }

    final contextResult2 = await _contextBuilder.buildContextPrompt(
      userMessage: message,
    );
    if (contextResult2.isFailure) {
      _logger.w('Failed to build mentor context: ${contextResult2.error}');
    }
    final context2 = contextResult2.data ?? '';
    final fullPrompt = '$context2\n\n$memoryContext\n\n$emptyStartContext\n\nStudent: $message';

    final buffer = StringBuffer();
    try {
      await for (final chunk in _llmService.chatStream(
        message: fullPrompt,
        modelId: _modelId,
        memory: _memory,
        systemPrompt: _mentorSystemPrompt(),
        // Non-agent fallback path: attribute mentor turns so usage is not
        // hidden under 'unknown' in the task-manager portal (Vision §0).
        feature: 'mentor',
      )) {
        buffer.write(chunk);
        yield chunk;
      }
    } catch (e) {
      _logger.w('Mentor chat stream failed', e);
      final partialContent = buffer.toString();
      if (partialContent.isNotEmpty) {
        await _memory.addAssistantMessage(partialContent);
      }
      rethrow;
    }

    await _memory.addAssistantMessage(buffer.toString());
    await _storeMentorSessionSummary(buffer.toString());

    await _checkAndHandlePlanningIntent(message);
  }

  /// Agent-mode clarification for schedule_lesson. The localized mentor prompt
  /// promises a system confirmation dialog, which is true for the non-agent
  /// keyword path but NOT for agent tool calls. In agent mode the tool itself
  /// returns a proposal token and the model must ask the student in-chat.
  /// LLM-facing invariant English per AGENTS.md.
  static const String _agentSchedulingRule =
      'AGENT SCHEDULING RULE: schedule_lesson never books a lesson on its first '
      'call. It returns requiresConfirmation=true and a confirmationToken. '
      'Present the proposed topic/time/duration to the student and ask them to '
      'explicitly confirm. Do NOT say the lesson is booked yet. Only after the '
      'student agrees, call schedule_lesson again with the same arguments plus '
      'the confirmationToken. In agent mode no automatic confirmation dialog '
      'appears, so the chat message itself must ask for confirmation.';

  static const String _agentPlanMutationRule =
      'AGENT PLAN-MUTATION RULE: create_plan, modify_plan and '
      'add_subject_to_plan never change the plan on their first call either. '
      'They return requiresConfirmation=true and a confirmationToken. '
      'Present the proposed new/replacement plan, pace/duration/subject '
      'change to the student and ask them to explicitly confirm. Do NOT say '
      'the plan was created or changed yet. Only after the student agrees, '
      'call the same tool again with the same arguments plus the '
      'confirmationToken. For create_plan replacing an active plan, the '
      'arguments must also carry replaceExisting=true.';

  String _mentorSystemPrompt() {
    final l10n = lookupAppLocalizations(Locale(_localeName));
    final base = l10n.mentorSystemPrompt;
    final l10nSuffix = lookupAppLocalizations(Locale(_localeName)).mentorSystemPromptScheduling;
    return '$base\n\n$l10nSuffix';
  }

  /// LLM-facing guidance injected into the system prompt for first-time students
  /// with no subjects, attempts, or uploaded materials. Per AGENTS.md i18n rules,
  /// prompt strings remain invariant 'en'. This ensures the agent can engage
  /// them toward plan creation, seed-curriculum, or upload — never a dead-end
  /// string (agent_must_read.md §2.1 conversational mentor mode).
  String _buildEmptyStartContext() {
    return 'STUDENT ONBOARDING NOTE: This is a first-time student with no subjects, '
        'no attempts, and no uploaded materials. If they express a learning goal '
        '(e.g. "learn chemistry in a year"), offer to create a study plan via '
        'create_plan, suggest a standard curriculum seed, or guide them to upload '
        'materials. Surface a clear next step — do not dead-end.';
  }

  /// Direct guided message for empty-start users (no subjects, no attempts,
  /// no materials) when no agent is available. Reuses the localized
  /// `mentorNoSubjects` string and surfaces explicit next steps (plan,
  /// curriculum seed, or upload) rather than delegating to a key-less LLM
  /// call that could dead-end (Vision §2.1 + agent_must_read.md §2.1).
  String _buildEmptyStartGuidedMessage() {
    final l10n = lookupAppLocalizations(Locale(_localeName));
    return '${l10n.mentorNoSubjects}\n\n${l10n.mentorFirstSteps}';
  }

  Future<String> _buildLongTermMemoryContext() async {
    final ltm = _longTermMemory;
    if (ltm == null) return '';
    try {
      await ltm.init();
      return await ltm.buildMemoryContext(_studentId);
    } catch (e) {
      _logger.w('Failed to build long-term memory context', e);
      return '';
    }
  }

  Future<void> _storeMentorSessionSummary(String responseContent) async {
    final ltm = _longTermMemory;
    if (ltm == null) return;
    try {
      final sessionId = 'mentor_${DateTime.now().millisecondsSinceEpoch}';
      final messages = ConversationMemory.fromConversationMessages(
        _memory.getHistory(),
      );
      if (messages.length < 2) return;
      await ltm.generateAndStoreSummary(
        llmService: _llmService,
        modelId: _modelId,
        studentId: _studentId,
        sessionId: sessionId,
        conversationMessages: messages,
        topicTitle: 'Mentor Session',
      );
    } catch (e) {
      _logger.w('Failed to store mentor session summary', e);
    }
  }

  String _extractTopic(String message) {
    final lower = message.normalized;
    // `lower` is the trimmed + lowercased message, so keyword indices only
    // align with the trimmed string. Slicing the original message with them
    // corrupts the topic whenever the message has leading whitespace.
    final trimmed = message.trim();
    final keywords = MentorKeywords.extractKeywordsByLocale[_localeName] ?? MentorKeywords.extractKeywordsByLocale['en']!;
    for (final kw in keywords) {
      final idx = lower.indexOf(kw);
      if (idx != -1) {
        final after = trimmed.substring(idx + kw.length).trim();
        final end = after.indexOf(RegExp(r'[.,!?\n]'));
        return end != -1 ? after.substring(0, end).trim() : after;
      }
    }
    final topicKeywords = MentorKeywords.extractTopicKeywordsByLocale[_localeName] ?? MentorKeywords.extractTopicKeywordsByLocale['en']!;
    for (final kw in topicKeywords) {
      final idx = lower.indexOf(kw);
      if (idx != -1) {
        final after = trimmed.substring(idx + kw.length).trim();
        final end = after.indexOf(RegExp(r'[.,!?\n]'));
        return end != -1 ? after.substring(0, end).trim() : after;
      }
    }
    return 'general';
  }

  int _extractDurationMinutes(String message) {
    final lower = message.normalized;
    final enMinPattern = RegExp(r'(\d+)\s*mins?\b');
    final esMinPattern = RegExp(r'(\d+)\s*minutos?\b');
    final enHourPattern = RegExp(r'(\d+(?:\.\d+)?)\s*hours?\b');
    final esHourPattern = RegExp(r'(\d+(?:\.\d+)?)\s*hora?s?\b');

    for (final pattern in [enMinPattern, esMinPattern]) {
      final match = pattern.firstMatch(lower);
      if (match != null) {
        final value = int.parse(match.group(1)!);
        if (value > 0 && value <= 480) return value;
      }
    }

    for (final pattern in [enHourPattern, esHourPattern]) {
      final match = pattern.firstMatch(lower);
      if (match != null) {
        final value = double.parse(match.group(1)!);
        final minutes = (value * 60).round();
        if (minutes > 0 && minutes <= 480) return minutes;
      }
    }

    return 0;
  }

  Future<void> _checkAndHandlePlanningIntent(
    String originalMessage, {
    bool agentHandledSchedule = false,
  }) async {
    final lower = originalMessage.normalized;
    final scheduleKeywords = MentorKeywords.scheduleKeywordsByLocale[_localeName] ?? MentorKeywords.scheduleKeywordsByLocale['en']!;
    final planKeywords = MentorKeywords.planKeywordsByLocale[_localeName] ?? MentorKeywords.planKeywordsByLocale['en']!;
    final rescheduleKeywords = MentorKeywords.rescheduleKeywordsByLocale[_localeName] ?? MentorKeywords.rescheduleKeywordsByLocale['en']!;
    // When the agent invoked schedule_lesson, that tool is the source of truth
    // for the confirmation flow; skip the keyword-based duplicate proposal.
    final hasScheduleIntent = !agentHandledSchedule &&
        scheduleKeywords.any((kw) => lower.contains(kw));
    final hasPlanIntent = planKeywords.any((kw) => lower.contains(kw));
    final hasRescheduleIntent = rescheduleKeywords.any((kw) => lower.contains(kw));

    if (!hasScheduleIntent && !hasPlanIntent && !hasRescheduleIntent) return;

    if (hasRescheduleIntent) {
      await _handleRescheduleIntent(originalMessage);
    } else if (hasScheduleIntent) {
      final topicTitle = _extractTopic(originalMessage);
      final durationMinutes = _extractDurationMinutes(originalMessage);
      _pendingSchedule = _scheduleHandler.extractScheduleProposal(topicTitle, durationMinutes);
    } else if (hasPlanIntent) {
      _pendingPlan = _extractPlanProposal(originalMessage);
    }
  }

  Future<void> _handleRescheduleIntent(String originalMessage) async {
    final topicTitle = _extractTopic(originalMessage);
    final lessonsResult = await _plannerService.getScheduledLessons();
    final lessons = lessonsResult.data ?? [];
    if (lessons.isEmpty) return;

    Session? targetSession;
    if (topicTitle.isNotEmpty && topicTitle != 'general') {
      final lowerTopic = topicTitle.normalized;
      targetSession = lessons.where(
        (s) => (s.tutorMetadata?.topicTitle?.normalized.contains(lowerTopic) ?? false)
            || (s.topicId?.normalized.contains(lowerTopic) ?? false),
      ).firstOrNull;
    }
    targetSession ??= lessons.first;

    _pendingRescheduleSessionId = targetSession.id;
  }

  PlanProposal _extractPlanProposal(String originalMessage) {
    final lower = originalMessage.normalized;
    final daysMatch = RegExp(r'(\d+)\s*days?').firstMatch(lower);
    final days = daysMatch != null ? int.parse(daysMatch.group(1)!) : 30;
    final goalMatch = RegExp(r'(?:roadmap|hoja de ruta|plan|planificar)\s+(?:for|de|para|to|of|por)\s+(.+?)(?:\.|$|in\s+\d|\s+with\s+)', caseSensitive: false).firstMatch(originalMessage);
    final goal = goalMatch?.group(1)?.trim();
    return PlanProposal(days: days, goal: goal);
  }

  /// Generates proactive wellbeing nudges. [isNudgeTypeEnabled] is
  /// forwarded to the wellbeing service so disabled categories are
  /// dropped before persisting (#2800).
  ///
  /// Messages are deliberately NOT written into conversation memory
  /// (#2801): the nudge box is the store of record and the mentor
  /// screen renders nudges from it (the "While you were away" block,
  /// plus the in-chat append after a chat turn). Persisting them in
  /// memory as well made every proactive nudge render twice.
  Future<Result<List<String>>> checkWellbeingAndGenerateNudges({
    bool Function(String nudgeType)? isNudgeTypeEnabled,
  }) async {
    return _wellbeingService.checkWellbeingAndGenerateNudges(
      isNudgeTypeEnabled: isNudgeTypeEnabled,
    );
  }

  Future<Result<String>> confirmSchedule(ScheduleProposal proposal) async {
    return _scheduleHandler.confirmSchedule(proposal);
  }

  Future<Result<String>> suggestReschedule(String sessionId) async {
    return _scheduleHandler.suggestReschedule(sessionId);
  }

  String planDaysMessage(int days) {
    final l10n = lookupAppLocalizations(Locale(_localeName));
    final msg = l10n.mentorPlanDaysPrompt(days);
    return msg;
  }

  // Returns a Result to keep the public API consistent with the project's
  // Result<T> convention. It is exception-safe: a failed read (stats, weak
  // topics, recommendations, badges, or completed lessons) is logged and
  // propagated as the first failure instead of being masked as zero data
  // (#1738) — `mentor_screen` already renders a failure Result as an error.
  Future<Result<ProgressReport>> getProgressReport() async {
    try {
      final statsResult = await _progressTracker.getOverallStats(_studentId);
      if (statsResult.isFailure) {
        _logger.w(
          'Failed to load overall stats for progress report',
          statsResult.error,
        );
        return Result.failure(statsResult.error);
      }
      final stats = statsResult.data ?? <String, dynamic>{};

      final weakResult = await _masteryService.getWeakTopics(_studentId);
      if (weakResult.isFailure) {
        _logger.w(
          'Failed to load weak topics for progress report',
          weakResult.error,
        );
        return Result.failure(weakResult.error);
      }

      final recommendationsResult =
          await _progressTracker.getRecommendations(_studentId);
      if (recommendationsResult.isFailure) {
        _logger.w(
          'Failed to load recommendations for progress report',
          recommendationsResult.error,
        );
        return Result.failure(recommendationsResult.error);
      }
      final recommendations = recommendationsResult.data ?? [];

      final badgesResult = await _progressTracker.getBadges(_studentId);
      if (badgesResult.isFailure) {
        _logger.w(
          'Failed to load badges for progress report',
          badgesResult.error,
        );
        return Result.failure(badgesResult.error);
      }
      final badges = badgesResult.data ?? [];

      final completedResult =
          await _database.tutorSessionRepository.getCompletedSessions(_studentId);
      if (completedResult.isFailure) {
        _logger.w(
          'Failed to load completed lessons for progress report',
          completedResult.error,
        );
        return Result.failure(completedResult.error);
      }
      final completedLessons = completedResult.data?.length ?? 0;

      return Result.success(ProgressReport(
        totalAttempts: stats['totalAttempts'] as int? ?? 0,
        correctAttempts: stats['correctAttempts'] as int? ?? 0,
        accuracy: (stats['accuracy'] as num?)?.toDouble() ?? 0.0,
        topicsStudied: stats['topicsStudied'] as int? ?? 0,
        completedLessons: completedLessons,
        weeklyActivity: stats['weeklyActivity'] as int? ?? 0,
        totalStudyTimeHours: (stats['totalStudyTimeHours'] as num?)?.toDouble() ?? 0,
        weakTopics: weakResult.data ?? [],
        badges: badges,
        recommendations: recommendations,
      ));
    } catch (e) {
      _logger.w('Failed to build progress report', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<MentorAction>> suggestNextAction() async {
    final recommendationsResult = await _progressTracker.getRecommendations(_studentId);
    if (recommendationsResult.isFailure) {
      _logger.w(
        'Failed to load recommendations for suggested action',
        recommendationsResult.error,
      );
      return Result.failure(recommendationsResult.error);
    }
    final recommendations = recommendationsResult.data ?? [];
    if (recommendations.isNotEmpty) {
      return Result.success(MentorAction(
        message: recommendations.first['message'] as String,
        type: recommendations.first['type'] as String,
      ));
    }

    final l10n = lookupAppLocalizations(Locale(_localeName));
    final subjectsResult = await _database.subjectRepository.getAll();
    if (subjectsResult.isFailure) {
      _logger.w(
        'Failed to load subjects for suggested action',
        subjectsResult.error,
      );
      return Result.failure(subjectsResult.error);
    }
    final subjects = subjectsResult.data ?? [];
    if (subjects.isEmpty) {
      return Result.success(MentorAction(
        message: l10n.mentorNoSubjects,
        type: 'setup',
      ));
    }

    return Result.success(MentorAction(
      message: l10n.mentorDoingWell,
      type: 'generic',
    ));
  }

  Future<Result<List<EngagementNudgeModel>>> getRecentNudges({int limit = 10}) async {
    final result = await _nudgeRepo.getRecentByStudent(_studentId, limit: limit);
    if (result.isFailure) {
      _logger.w('Failed to load recent nudges', result.error);
      return result;
    }
    // One copy only (#2801): nudges written into conversation memory
    // by older builds already render as chat history, so nudge-box
    // records whose text is already in memory must not render again
    // in the while-away block.
    final data = result.data;
    if (data == null) return result;
    final memoryContents =
        _memory.getHistory().map((m) => m.content).toSet();
    if (memoryContents.isEmpty) return result;
    return Result.success(
      data.where((n) => !memoryContents.contains(n.message)).toList(),
    );
  }

  Future<Result<List<Session>>> getUpcomingLessons() async {
    final result = await _contextBuilder.loadUpcomingLessons();
    if (result.isFailure) {
      _logger.w('Failed to load upcoming lessons', result.error);
    }
    return result;
  }

  static Future<String?> _summarizeMessages(
    List<ConversationMessage> messages,
    LlmService llmService,
    String modelId,
  ) async {
    final convMaps = ConversationMemory.fromConversationMessages(messages);
    if (convMaps.isEmpty) return null;

    final messagesStr = convMaps
        .map((m) => '[${m['role']}]: ${m['content']}')
        .join('\n');

    final result = await llmService.chat(
      message: 'Summarise the key points from this conversation. '
          'Be concise: list topics, questions, and decisions made.\n\n'
          '$messagesStr',
      modelId: modelId,
      systemPrompt: 'You compress conversation history into a short summary '
          'that preserves context for an AI mentor. Output 1-3 sentences.',
      feature: 'conversation_memory_compression',
    );

    if (result.isFailure) return null;
    return result.data;
  }
}
