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

  Future<Result<String>> _confirmScheduleInner(ScheduleProposal proposal) async {
    final l10n = lookupAppLocalizations(Locale(_localeName));

    String? topicId;
    String? subjectId;
    if (proposal.topicTitle.isNotEmpty && proposal.topicTitle != 'general') {
      await _database.topicRepository.init();
      final allTopicsResult = await _database.topicRepository.getAll();
      final allTopics = allTopicsResult.data ?? [];
      final normalizedTitle = proposal.topicTitle.normalized;
      final matches = allTopics
          .where((t) => t.title.normalized == normalizedTitle)
          .toList();
      if (matches.length != 1) {
        final msg = l10n.mentorScheduleFail;
        await _memory.addAssistantMessage(msg);
        _logger.w(
          'Topic "${proposal.topicTitle}" matched ${matches.length} topics; '
          'refusing to book without a unique match',
        );
        return Result.failure(msg);
      }
      topicId = matches.single.id;
      subjectId = matches.single.subjectId;
    }

    final hasConflictResult = await _plannerService.hasSchedulingConflict(
      startTime: proposal.proposedTime,
      durationMinutes: proposal.durationMinutes,
    );

    if (hasConflictResult.isFailure) {
      final msg = l10n.mentorScheduleFail;
      await _memory.addAssistantMessage(msg);
      _logger.w(
        'Conflict check failed; blocking booking: ${hasConflictResult.error}',
      );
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

    if (topicId == null || subjectId == null) {
      final msg = l10n.mentorScheduleFail;
      await _memory.addAssistantMessage(msg);
      _logger.w(
        'No topic match for "${proposal.topicTitle}"; '
        'refusing to book a session with empty ids',
      );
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
    final sessionResult = await _database.tutorSessionRepository.getSession(sessionId);
    final session = sessionResult.data;
    if (session == null) {
      final msg = lookupAppLocalizations(Locale(_localeName)).mentorRescheduleNotFound;
      await _memory.addSystemMessage(msg);
      return Result.failure(msg);
    }

    final existingLessonsResult = await _plannerService.getScheduledLessons();
    final existingLessons = existingLessonsResult.data ?? [];
    final nextFree = _findNextFreeSlot(
      existingLessons.where((l) => l.id != sessionId).toList(),
      session.plannedDurationMinutes,
    );

    final hasConflictResult = await _plannerService.hasSchedulingConflict(
      startTime: nextFree,
      durationMinutes: session.plannedDurationMinutes,
      excludeSessionId: sessionId,
    );

    if (hasConflictResult.isFailure) {
      final msg = lookupAppLocalizations(Locale(_localeName)).mentorScheduleFail;
      await _memory.addSystemMessage(msg);
      _logger.w(
        'Conflict check failed for reschedule of $sessionId; '
        'blocking booking: ${hasConflictResult.error}',
      );
      return Result.failure(msg);
    }

    if (hasConflictResult.data ?? false) {
      final msg = lookupAppLocalizations(Locale(_localeName)).mentorRescheduleNoFreeSlot(
        session.topicTitle,
      );
      await _memory.addSystemMessage(msg);
      return Result.failure(msg);
    }

    final studentId = _plannerService.studentId;
    final action = PendingActionModel(
      id: 'resched_${DateTime.now().millisecondsSinceEpoch}',
      studentId: studentId,
      actionType: PendingActionType.reschedule.name,
      topicTitle: session.topicTitle,
      sessionId: sessionId,
      payload: {
        'sessionId': sessionId,
        'topicId': session.topicId,
        'subjectId': session.subjectId,
        'scheduledTime': nextFree.toIso8601String(),
        'durationMinutes': session.plannedDurationMinutes,
        'originalSessionStart': session.startTime.toIso8601String(),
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
      session.topicTitle,
      localizedDateTime(nextFree, _localeName),
    );
    await _memory.addSystemMessage(msg);
    return Result.success(msg);
  }
}
