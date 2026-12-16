import 'package:flutter/material.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/conversation_memory.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/utils/date_utils.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class ScheduleProposal {
  final String topicTitle;
  final String? topicId;
  final String? subjectId;
  final DateTime proposedTime;
  final int durationMinutes;

  ScheduleProposal({
    required this.topicTitle,
    this.topicId,
    this.subjectId,
    required this.proposedTime,
    this.durationMinutes = defaultSessionDurationMinutes,
  });
}

class MentorScheduleHandler {
  static final Logger _logger = const Logger('MentorScheduleHandler');

  final DatabaseService _database;
  final PlannerService _plannerService;
  final PendingActionRepository _pendingActionRepo;
  final String _localeName;
  final ConversationMemory _memory;

  MentorScheduleHandler({
    required DatabaseService database,
    required PlannerService plannerService,
    required PendingActionRepository pendingActionRepo,
    required String localeName,
    required ConversationMemory memory,
  })  : _database = database,
        _plannerService = plannerService,
        _pendingActionRepo = pendingActionRepo,
        _localeName = localeName,
        _memory = memory;

  ScheduleProposal extractScheduleProposal(
      String topicTitle, int extractedDurationMinutes) {
    final proposedTime = DateTime.now().add(Timeouts.hour);
    final nextHour = DateTime(
      proposedTime.year,
      proposedTime.month,
      proposedTime.day,
      proposedTime.hour,
      0,
    );

    final durationMinutes = extractedDurationMinutes > 0
        ? extractedDurationMinutes
        : _getDefaultDurationMinutes();

    return ScheduleProposal(
      topicTitle: topicTitle,
      proposedTime: nextHour,
      durationMinutes: durationMinutes,
    );
  }

  int _getDefaultDurationMinutes() {
    try {
      return SettingsService.getScheduleDurationMinutes();
    } catch (e) {
      _logger.w('Failed to read default schedule duration', e);
      return defaultSessionDurationMinutes;
    }
  }

  Future<Result<String>> confirmSchedule(ScheduleProposal proposal) async {
    final result = await Result.capture(() => _confirmScheduleInner(proposal),
        context: 'confirmSchedule');
    if (result.isSuccess) return result.data!;
    final l10n = lookupAppLocalizations(Locale(_localeName));
    final msg = l10n.mentorScheduleFail;
    await _memory.addAssistantMessage(msg);
    _logger.w('confirmSchedule failed: ${result.error}');
    return Result.failure(msg);
  }

  /// Resolves a student-confirmed [proposal] to concrete topic/subject ids.
  ///
  /// Resolution is deterministic only (AGENTS.md: no fuzzy/keyword matching
  /// over user intent): an explicit proposal topicId wins, otherwise the
  /// UI-confirmed topic title must match exactly one known topic title under
  /// normalized equality. Substring/score matching is deliberately NOT used:
  /// "algebra" must never silently book "Algebra Basics" (or "Linear
  /// Algebra"). Returns null when the topic is absent, ambiguous, or would
  /// resolve to an empty id — the caller must then book nothing.
  Future<({String topicId, String subjectId})?> _resolveTopicIds(
    ScheduleProposal proposal,
  ) async {
    final proposalTopicId = proposal.topicId?.trim() ?? '';
    final proposalSubjectId = proposal.subjectId?.trim() ?? '';

    if (proposalTopicId.isNotEmpty && proposalSubjectId.isNotEmpty) {
      return (topicId: proposalTopicId, subjectId: proposalSubjectId);
    }

    final title = proposal.topicTitle.normalized;
    // 'general' is the no-topic sentinel from proposal extraction: with no
    // explicit topicId there is no candidate to resolve, so fail closed
    // instead of booking an orphan session with empty ids.
    if (proposalTopicId.isEmpty && (title.isEmpty || title == 'general')) {
      _logger.w(
        'confirmSchedule: no topic selected (topicTitle="${proposal.topicTitle}")',
      );
      return null;
    }

    await _database.topicRepository.init();
    final allTopicsResult = await _database.topicRepository.getAll();
    if (allTopicsResult.isFailure) {
      _logger.w(
        'confirmSchedule: failed to load topics: ${allTopicsResult.error}',
      );
      return null;
    }
    final allTopics = allTopicsResult.data ?? [];

    if (proposalTopicId.isNotEmpty) {
      final byId =
          allTopics.where((t) => t.id == proposalTopicId).firstOrNull;
      if (byId == null) {
        _logger.w('confirmSchedule: unknown topicId "$proposalTopicId"');
        return null;
      }
      final subjectId =
          proposalSubjectId.isNotEmpty ? proposalSubjectId : byId.subjectId;
      if (subjectId.isEmpty) {
        _logger.w(
          'confirmSchedule: topic "$proposalTopicId" has no subjectId',
        );
        return null;
      }
      return (topicId: proposalTopicId, subjectId: subjectId);
    }

    final exactMatches =
        allTopics.where((t) => t.title.normalized == title).toList();
    if (exactMatches.length != 1) {
      _logger.w(
        'confirmSchedule: topicTitle "${proposal.topicTitle}" matched '
        '${exactMatches.length} topics exactly (expected exactly 1); refusing to guess',
      );
      return null;
    }
    final match = exactMatches.first;
    if (match.id.isEmpty || match.subjectId.isEmpty) {
      _logger.w(
        'confirmSchedule: matched topic "${match.title}" has empty id/subjectId',
      );
      return null;
    }
    return (topicId: match.id, subjectId: match.subjectId);
  }

  Future<Result<String>> _confirmScheduleInner(ScheduleProposal proposal) async {
    final l10n = lookupAppLocalizations(Locale(_localeName));

    final resolved = await _resolveTopicIds(proposal);
    if (resolved == null) {
      final msg = l10n.mentorScheduleTopicNotFound(proposal.topicTitle);
      await _memory.addAssistantMessage(msg);
      return Result.failure(msg);
    }
    final topicId = resolved.topicId;
    final subjectId = resolved.subjectId;

    final hasConflictResult = await _plannerService.hasSchedulingConflict(
      startTime: proposal.proposedTime,
      durationMinutes: proposal.durationMinutes,
    );

    if (hasConflictResult.isFailure) {
      // Fail closed (#2033/#2048): an unreadable schedule is not a free
      // slot — refuse to book on top of an unknown schedule.
      _logger.w(
        'Failed to check scheduling conflict before booking '
        '"${proposal.topicTitle}"; refusing to book',
        hasConflictResult.error,
      );
      final msg = l10n.mentorScheduleFail;
      await _memory.addAssistantMessage(msg);
      return Result.failure(msg);
    }

    if (hasConflictResult.data ?? false) {
      final existingLessonsResult = await _plannerService.getScheduledLessons();
      final existingLessons = existingLessonsResult.data ?? [];
      final nextFree = _findNextFreeSlot(existingLessons, proposal.durationMinutes);
      final msg = l10n.mentorScheduleConflict(
        localizedDateTime(proposal.proposedTime, _localeName),
        localizedDateTime(nextFree, _localeName),
      );
      await _memory.addAssistantMessage(msg);
      return Result.failure(msg);
    }

    final successResult = await _plannerService.scheduleLesson(
      topicId: topicId,
      topicTitle: proposal.topicTitle,
      subjectId: subjectId,
      scheduledTime: proposal.proposedTime,
      durationMinutes: proposal.durationMinutes,
    );
    final success = successResult.data ?? false;

    final msg = success
        ? l10n.mentorScheduleSuccess(
            proposal.topicTitle,
            localizedDateTime(proposal.proposedTime, _localeName),
          )
        : l10n.mentorScheduleFail;
    await _memory.addAssistantMessage(msg);
    return success ? Result.success(msg) : Result.failure(msg);
  }

  DateTime _findNextFreeSlot(List<Session> existingLessons, int durationMinutes) {
    final now = DateTime.now();
    var candidate = DateTime(now.year, now.month, now.day, now.hour + 1, 0);
    final sorted = List<Session>.from(existingLessons)
      ..sort((a, b) => a.startTime.compareTo(b.startTime));

    for (final lesson in sorted) {
      if (lesson.completed || lesson.endTime != null) continue;
      final plannedDur = lesson.plannedDurationMinutes ?? durationMinutes;
      final end = lesson.startTime.add(Duration(minutes: plannedDur));
      if (candidate.isBefore(lesson.startTime) &&
          lesson.startTime.difference(candidate).inMinutes >= durationMinutes) {
        return candidate;
      }
      if (candidate.isBefore(end)) {
        candidate = end;
      }
    }
    return candidate;
  }

  Future<Result<String>> suggestReschedule(String sessionId) async {
    final result = await Result.capture(
        () => _suggestRescheduleInner(sessionId),
        context: 'suggestReschedule');
    if (result.isSuccess) return result.data!;
    final l10n = lookupAppLocalizations(Locale(_localeName));
    final msg = l10n.mentorRescheduleNoFreeSlot(sessionId);
    await _memory.addSystemMessage(msg);
    _logger.w('suggestReschedule failed: ${result.error}');
    return Result.failure(msg);
  }

  Future<Result<String>> _suggestRescheduleInner(String sessionId) async {
    // Callers pass planner `Session` ids (see `getScheduledLessons`):
    // resolve them against the planner sessions first. The
    // tutor-sessions box is only a legacy fallback — `TutorSession`
    // ids are minted independently and never coincide with planner ids.
    final plannerResult = await _plannerService.getSession(sessionId);
    final plannerSession = plannerResult.data;

    final String topicTitle;
    final String? topicId;
    final String? subjectId;
    final DateTime startTime;
    final int durationMinutes;
    if (plannerSession != null) {
      topicTitle = plannerSession.tutorMetadata?.topicTitle ??
          plannerSession.topicId ??
          '';
      topicId = plannerSession.topicId;
      subjectId = plannerSession.subjectId;
      startTime = plannerSession.startTime;
      durationMinutes = plannerSession.plannedDurationMinutes ??
          defaultSessionDurationMinutes;
    } else {
      final sessionResult =
          await _database.tutorSessionRepository.getSession(sessionId);
      final session = sessionResult.data;
      if (session == null) {
        final msg =
            lookupAppLocalizations(Locale(_localeName)).mentorRescheduleNotFound;
        await _memory.addSystemMessage(msg);
        return Result.failure(msg);
      }
      topicTitle = session.topicTitle;
      topicId = session.topicId;
      subjectId = session.subjectId;
      startTime = session.startTime;
      durationMinutes = session.plannedDurationMinutes;
    }

    final existingLessonsResult = await _plannerService.getScheduledLessons();
    final existingLessons = existingLessonsResult.data ?? [];
    final nextFree = _findNextFreeSlot(
      existingLessons.where((l) => l.id != sessionId).toList(),
      durationMinutes,
    );

    final hasConflictResult = await _plannerService.hasSchedulingConflict(
      startTime: nextFree,
      durationMinutes: durationMinutes,
      excludeSessionId: sessionId,
    );

    if (hasConflictResult.isFailure) {
      // Fail closed (#2033/#2048): never record a reschedule pending
      // action when the schedule could not be read.
      _logger.w(
        'Failed to check scheduling conflict for reschedule of $sessionId; '
        'refusing to record a pending action',
        hasConflictResult.error,
      );
      final msg = lookupAppLocalizations(Locale(_localeName))
          .mentorRescheduleNoFreeSlot(topicTitle);
      await _memory.addSystemMessage(msg);
      return Result.failure(msg);
    }

    if (hasConflictResult.data ?? false) {
      final msg = lookupAppLocalizations(Locale(_localeName)).mentorRescheduleNoFreeSlot(
        topicTitle,
      );
      await _memory.addSystemMessage(msg);
      return Result.failure(msg);
    }

    final studentId = _plannerService.studentId;
    final action = PendingActionModel(
      id: 'resched_${DateTime.now().millisecondsSinceEpoch}',
      studentId: studentId,
      actionType: PendingActionType.reschedule.name,
      topicTitle: topicTitle,
      sessionId: sessionId,
      payload: {
        'sessionId': sessionId,
        'topicId': topicId,
        'subjectId': subjectId,
        'scheduledTime': nextFree.toIso8601String(),
        'durationMinutes': durationMinutes,
        'originalSessionStart': startTime.toIso8601String(),
      },
    );
    await _pendingActionRepo.init();
    final createResult = await _pendingActionRepo.create(action);
    if (createResult.isFailure) {
      _logger.w(
        'Failed to record reschedule pending action for session $sessionId',
        createResult.error,
      );
      return Result.failure(createResult.error);
    }

    final msg = lookupAppLocalizations(Locale(_localeName)).mentorReschedulePending(
      topicTitle,
      localizedDateTime(nextFree, _localeName),
    );
    await _memory.addSystemMessage(msg);
    return Result.success(msg);
  }
}
