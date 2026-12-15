import 'package:flutter/material.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/conversation_memory.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/utils/clock.dart';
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

  /// Clock anchoring proposed/next-free-slot times. Injectable so tests
  /// can pin "now" at day boundaries (23:59/00:01).
  final Clock _clock;

  MentorScheduleHandler({
    required DatabaseService database,
    required PlannerService plannerService,
    required PendingActionRepository pendingActionRepo,
    required String localeName,
    required ConversationMemory memory,
    Clock? clock,
  })  : _database = database,
        _plannerService = plannerService,
        _pendingActionRepo = pendingActionRepo,
        _localeName = localeName,
        _memory = memory,
        _clock = clock ?? SystemClock();

  ScheduleProposal extractScheduleProposal(
      String topicTitle, int extractedDurationMinutes) {
    final proposedTime = _clock.now().add(Timeouts.hour);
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

  Future<Result<String>> _confirmScheduleInner(ScheduleProposal proposal) async {
    String? topicId;
    String? subjectId;
    if (proposal.topicTitle.isNotEmpty && proposal.topicTitle != 'general') {
      await _database.topicRepository.init();
      final allTopicsResult = await _database.topicRepository.getAll();
      final allTopics = allTopicsResult.data ?? [];
      final match = allTopics.where(
        (t) => t.title.normalized.contains(proposal.topicTitle.normalized),
      ).firstOrNull;
      topicId = match?.id;
      subjectId = match?.subjectId;
    }

    final hasConflictResult = await _plannerService.hasSchedulingConflict(
      startTime: proposal.proposedTime,
      durationMinutes: proposal.durationMinutes,
    );

    final l10n = lookupAppLocalizations(Locale(_localeName));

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
      topicId: topicId ?? '',
      topicTitle: proposal.topicTitle,
      subjectId: subjectId ?? '',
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
    final now = _clock.now();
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

    if (hasConflictResult.data ?? false) {
      final msg = lookupAppLocalizations(Locale(_localeName)).mentorRescheduleNoFreeSlot(
        topicTitle,
      );
      await _memory.addSystemMessage(msg);
      return Result.failure(msg);
    }

    final studentId = _plannerService.studentId;
    final action = PendingActionModel(
      id: 'resched_${_clock.now().millisecondsSinceEpoch}',
      studentId: studentId,
      actionType: PendingActionType.reschedule.name,
      topicTitle: topicTitle,
      sessionId: sessionId,
      payload: {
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
