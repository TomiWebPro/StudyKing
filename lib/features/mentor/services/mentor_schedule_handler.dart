import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/conversation_memory.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/utils/date_utils.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/result_extensions.dart';
import 'package:studyking/core/utils/in_flight_guard.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/student_availability_model.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';
import 'package:studyking/features/planner/data/repositories/student_availability_repository.dart';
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

  /// Optional availability store. When present, proposals and next-free-slot
  /// searches respect the student's study days, preferred hours, blackout
  /// dates and max sessions per day. Null in tests/degraded paths keeps the
  /// previous behaviour.
  final StudentAvailabilityRepository? _availabilityRepository;

  /// Cached availability, loaded once per handler instance.
  StudentAvailabilityModel? _availability;

  MentorScheduleHandler({
    required DatabaseService database,
    required PlannerService plannerService,
    required PendingActionRepository pendingActionRepo,
    required String localeName,
    required ConversationMemory memory,
    StudentAvailabilityRepository? availabilityRepository,
  })  : _database = database,
        _plannerService = plannerService,
        _pendingActionRepo = pendingActionRepo,
        _localeName = localeName,
        _memory = memory,
        _availabilityRepository = availabilityRepository;

  /// Loads (once) the student's saved availability. Returns null when no
  /// repository is wired or the read fails, so scheduling degrades to the
  /// previous behaviour instead of inventing availability.
  Future<StudentAvailabilityModel?> _loadAvailability() async {
    final cached = _availability;
    if (cached != null) return cached;
    final repo = _availabilityRepository;
    if (repo == null) return null;
    try {
      final initResult = await repo.init();
      if (initResult.isFailure) {
        _logger.w(
          'Failed to initialize availability repository',
          initResult.error,
        );
        return null;
      }
      final result = await repo.getByStudent(_plannerService.studentId);
      if (result.isFailure) {
        _logger.w('Failed to load availability', result.error);
        return null;
      }
      _availability = result.data;
      return _availability;
    } catch (e) {
      _logger.w('Failed to load availability', e);
      return null;
    }
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Whether [time] is inside the availability window and that day still has
  /// a free session slot.
  bool _isSlotAvailable(
    DateTime time,
    int durationMinutes,
    StudentAvailabilityModel availability,
    List<Session> sessions,
  ) {
    if (!availability.isAvailableOn(time)) return false;
    if (time.hour < availability.preferredStartHour) return false;
    if (time.hour * 60 + time.minute + durationMinutes >
        availability.preferredEndHour * 60) {
      return false;
    }
    final bookedThatDay = sessions
        .where((s) => !s.completed && s.endTime == null && _sameDay(s.startTime, time))
        .length;
    return bookedThatDay < availability.maxSessionsPerDay;
  }

  /// First slot on/after [from] that respects study days, preferred hours,
  /// blackout dates and the daily session cap. Bounded to a year so a fully
  /// unavailable calendar still terminates.
  DateTime _nextAvailableSlot(
    DateTime from,
    int durationMinutes,
    StudentAvailabilityModel availability,
    List<Session> sessions,
  ) {
    var candidate = DateTime(from.year, from.month, from.day, from.hour, 0);
    for (var i = 0; i < 366; i++) {
      if (!availability.isAvailableOn(candidate)) {
        candidate = DateTime(
          candidate.year,
          candidate.month,
          candidate.day + 1,
          availability.preferredStartHour,
          0,
        );
        continue;
      }
      final latestStartMinutes =
          availability.preferredEndHour * 60 - durationMinutes;
      final candidateMinutes = candidate.hour * 60 + candidate.minute;
      if (candidateMinutes < availability.preferredStartHour * 60) {
        candidate = DateTime(
          candidate.year,
          candidate.month,
          candidate.day,
          availability.preferredStartHour,
          0,
        );
        continue;
      }
      if (candidateMinutes > latestStartMinutes) {
        candidate = DateTime(
          candidate.year,
          candidate.month,
          candidate.day + 1,
          availability.preferredStartHour,
          0,
        );
        continue;
      }
      final bookedThatDay = sessions
          .where((s) =>
              !s.completed && s.endTime == null && _sameDay(s.startTime, candidate))
          .length;
      if (bookedThatDay >= availability.maxSessionsPerDay) {
        candidate = DateTime(
          candidate.year,
          candidate.month,
          candidate.day + 1,
          availability.preferredStartHour,
          0,
        );
        continue;
      }
      return candidate;
    }
    return candidate;
  }

  Future<ScheduleProposal> extractScheduleProposal(
      String topicTitle, int extractedDurationMinutes,
      {String? topicId, String? subjectId, DateTime? requestedTime}) async {
    final durationMinutes = extractedDurationMinutes > 0
        ? extractedDurationMinutes
        : _getDefaultDurationMinutes();

    // A time the student asked for is proposed as asked; the confirmation
    // checks availability and conflicts and says why it cannot be booked.
    if (requestedTime != null && requestedTime.isAfter(_plannerService.now)) {
      return ScheduleProposal(
        topicTitle: topicTitle,
        topicId: topicId,
        subjectId: subjectId,
        proposedTime: requestedTime,
        durationMinutes: durationMinutes,
      );
    }

    final availability = await _loadAvailability();
    final proposedTime = _plannerService.now.add(Timeouts.hour);
    var nextHour = DateTime(
      proposedTime.year,
      proposedTime.month,
      proposedTime.day,
      proposedTime.hour,
      0,
    );

    if (availability != null) {
      final lessonsResult = await _plannerService.getScheduledLessons();
      final lessons = lessonsResult.data;
      if (lessons != null) {
        nextHour = _nextAvailableSlot(
          nextHour,
          durationMinutes,
          availability,
          lessons,
        );
      }
    }

    return ScheduleProposal(
      topicTitle: topicTitle,
      topicId: topicId,
      subjectId: subjectId,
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
    final confirmData = result.data;
    if (result.isSuccess && confirmData != null) return confirmData;
    final l10n = lookupAppLocalizations(Locale(_localeName));
    final msg = l10n.mentorScheduleFail;
    await _memory.addAssistantMessage(msg).logFailure(_logger, 'Failed to persist mentor schedule reply');
    _logger.w('confirmSchedule failed: ${result.error}');
    return Result.failure(msg);
  }

  /// Resolves a student-confirmed [proposal] to concrete topic/subject ids.
  ///
  /// The topic is resolved ONCE, by the LLM tool call, before the dialog
  /// shows it (#2836). This method only validates that structured result:
  /// a proposal without a [ScheduleProposal.topicId] is refused, the topic
  /// must still exist, and a proposal subject id must match the topic's
  /// subject. Title matching is deliberately NOT done here: re-resolving
  /// "algebra" against topic titles at confirm time would book the wrong
  /// topic (or an orphan) after the student already saw something else.
  /// Returns null when unresolved — the caller must then book nothing.
  Future<({String topicId, String subjectId})?> _resolveTopicIds(
    ScheduleProposal proposal,
  ) async {
    final proposalTopicId = proposal.topicId?.trim() ?? '';
    final proposalSubjectId = proposal.subjectId?.trim() ?? '';

    if (proposalTopicId.isEmpty) {
      _logger.w(
        'confirmSchedule: no resolved topicId '
        '(topicTitle="${proposal.topicTitle}"); refusing to book',
      );
      return null;
    }

    // The proposal may be stale: the student can delete the topic between the
    // dialog and the confirm. Always re-check existence (and subject) instead
    // of trusting a carried subjectId, mirroring ScheduleLessonTool (#3755).
    await _database.topicRepository.init();
    final allTopicsResult = await _database.topicRepository.getAll();
    if (allTopicsResult.isFailure) {
      _logger.w(
        'confirmSchedule: failed to load topics: ${allTopicsResult.error}',
      );
      return null;
    }
    final byId = (allTopicsResult.data ?? [])
        .where((t) => t.id == proposalTopicId)
        .firstOrNull;
    if (byId == null) {
      _logger.w('confirmSchedule: unknown topicId "$proposalTopicId"');
      return null;
    }
    final topicSubjectId = byId.subjectId.trim();
    if (topicSubjectId.isEmpty) {
      _logger.w('confirmSchedule: topic "$proposalTopicId" has no subjectId');
      return null;
    }
    if (proposalSubjectId.isNotEmpty && proposalSubjectId != topicSubjectId) {
      _logger.w(
        'confirmSchedule: proposal subjectId "$proposalSubjectId" does not '
        'match topic "$proposalTopicId" (subject "$topicSubjectId")',
      );
      return null;
    }
    return (topicId: proposalTopicId, subjectId: topicSubjectId);
  }

  Future<Result<String>> _confirmScheduleInner(ScheduleProposal proposal) async {
    final l10n = lookupAppLocalizations(Locale(_localeName));

    final resolved = await _resolveTopicIds(proposal);
    if (resolved == null) {
      final msg = l10n.mentorScheduleTopicNotFound(proposal.topicTitle);
      await _memory.addAssistantMessage(msg).logFailure(_logger, 'Failed to persist mentor schedule reply');
      return Result.failure(msg);
    }
    final topicId = resolved.topicId;
    final subjectId = resolved.subjectId;

    final availability = await _loadAvailability();
    if (availability != null) {
      final lessonsResult = await _plannerService.getScheduledLessons();
      final existingLessons = lessonsResult.data;
      if (existingLessons == null) {
        _logger.w(
          'Failed to read schedule while checking availability; '
          'refusing to book',
          lessonsResult.error,
        );
        final msg = l10n.mentorScheduleFail;
        await _memory.addAssistantMessage(msg).logFailure(_logger, 'Failed to persist mentor schedule reply');
        return Result.failure(msg);
      }
      if (!_isSlotAvailable(
        proposal.proposedTime,
        proposal.durationMinutes,
        availability,
        existingLessons,
      )) {
        final nextAvailable = _nextAvailableSlot(
          proposal.proposedTime,
          proposal.durationMinutes,
          availability,
          existingLessons,
        );
        final msg = l10n.mentorScheduleOutsideAvailability(
          localizedDateTime(nextAvailable, _localeName),
        );
        _logger.w(
          'confirmSchedule: ${localizedDateTime(proposal.proposedTime, _localeName)} '
          'is outside the student availability',
        );
        await _memory.addAssistantMessage(msg).logFailure(_logger, 'Failed to persist mentor schedule reply');
        return Result.failure(msg);
      }
    }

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
      await _memory.addAssistantMessage(msg).logFailure(_logger, 'Failed to persist mentor schedule reply');
      return Result.failure(msg);
    }

    if (hasConflictResult.data ?? false) {
      final existingLessonsResult = await _plannerService.getScheduledLessons();
      final existingLessons = existingLessonsResult.data ?? [];
      var nextFree = _findNextFreeSlot(existingLessons, proposal.durationMinutes);
      final availability = _availability;
      if (availability != null) {
        nextFree = _nextAvailableSlot(
          nextFree,
          proposal.durationMinutes,
          availability,
          existingLessons,
        );
      }
      final msg = l10n.mentorScheduleConflict(
        localizedDateTime(proposal.proposedTime, _localeName),
        localizedDateTime(nextFree, _localeName),
      );
      await _memory.addAssistantMessage(msg).logFailure(_logger, 'Failed to persist mentor schedule reply');
      return Result.failure(msg);
    }

    final successResult = await _plannerService.scheduleLesson(
      topicId: topicId,
      topicTitle: proposal.topicTitle,
      subjectId: subjectId,
      scheduledTime: proposal.proposedTime,
      durationMinutes: proposal.durationMinutes,
    );

    final String msg;
    final bool success;
    if (successResult.isSuccess && successResult.data == true) {
      success = true;
      msg = l10n.mentorScheduleSuccess(
        proposal.topicTitle,
        localizedDateTime(proposal.proposedTime, _localeName),
        proposal.durationMinutes,
      );
    } else {
      success = false;
      msg = await _scheduleFailureMessage(l10n, proposal, successResult);
      _logger.w(
        'scheduleLesson failed for "${proposal.topicTitle}": '
        '${successResult.error ?? 'no reason returned'}',
      );
    }
    await _memory.addAssistantMessage(msg).logFailure(_logger, 'Failed to persist mentor schedule reply');
    return success ? Result.success(msg) : Result.failure(msg);
  }

  /// Turns a failed booking into an actionable, localized message instead of
  /// collapsing every reason to the generic failure (#2840): the daily-cap
  /// refusal names the cap and the minutes already planned (read from the
  /// planner, never parsed out of the error text), and any other failure with
  /// a reason includes that reason. The generic string stays as the fallback.
  Future<String> _scheduleFailureMessage(
    AppLocalizations l10n,
    ScheduleProposal proposal,
    Result<bool> successResult,
  ) async {
    if (successResult.isFailure) {
      final capStatus =
          await _plannerService.dailyCapStatus(proposal.proposedTime);
      if (capStatus.isSuccess) {
        final cap = capStatus.data!.capMinutes;
        final planned = capStatus.data!.plannedMinutes;
        if (cap > 0 && planned + proposal.durationMinutes > cap) {
          return l10n.mentorScheduleCapExceeded(cap, planned);
        }
      } else {
        _logger.w(
          'Failed to read daily cap status while explaining a booking failure',
          capStatus.error,
        );
      }
      final reason = successResult.error?.trim() ?? '';
      if (reason.isNotEmpty) return l10n.mentorScheduleFailWithReason(reason);
    }
    return l10n.mentorScheduleFail;
  }

  DateTime _findNextFreeSlot(List<Session> existingLessons, int durationMinutes) {
    final now = _plannerService.now;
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

  // #2299 (architect redirect: shared-inflight-guard): a second concurrent
  // call for the same session awaits the first instead of recording another
  // pending action and another message.
  final InFlightGuard _rescheduleGuard = InFlightGuard();

  Future<Result<String>> suggestReschedule(String sessionId) {
    return _rescheduleGuard.run(
      'reschedule:$sessionId',
      () => _suggestRescheduleOnce(sessionId),
    );
  }

  Future<Result<String>> _suggestRescheduleOnce(String sessionId) async {
    try {
      return await _suggestRescheduleInner(sessionId);
    } catch (e) {
      // An unexpected failure is not "no free slot", and the session id is
      // not a topic title: report the generic failure instead (#2118).
      _logger.w('suggestReschedule failed for session $sessionId', e);
      final msg = lookupAppLocalizations(Locale(_localeName))
          .mentorRescheduleFail;
      await _memory.addSystemMessage(msg).logFailure(_logger, 'Failed to persist mentor schedule notice');
      return Result.failure(msg);
    }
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
        await _memory.addSystemMessage(msg).logFailure(_logger, 'Failed to persist mentor schedule notice');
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
    final otherLessons =
        existingLessons.where((l) => l.id != sessionId).toList();
    var nextFree = _findNextFreeSlot(otherLessons, durationMinutes);
    final availability = await _loadAvailability();
    if (availability != null) {
      nextFree = _nextAvailableSlot(
        nextFree,
        durationMinutes,
        availability,
        otherLessons,
      );
    }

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
      // A failed conflict read is not "no free slot" (#2118): the real
      // conflict branch below keeps the no-free-slot text with the topic.
      final msg =
          lookupAppLocalizations(Locale(_localeName)).mentorRescheduleFail;
      await _memory.addSystemMessage(msg).logFailure(_logger, 'Failed to persist mentor schedule notice');
      return Result.failure(msg);
    }

    if (hasConflictResult.data ?? false) {
      final msg = lookupAppLocalizations(Locale(_localeName)).mentorRescheduleNoFreeSlot(
        topicTitle,
      );
      await _memory.addSystemMessage(msg).logFailure(_logger, 'Failed to persist mentor schedule notice');
      return Result.failure(msg);
    }

    final studentId = _plannerService.studentId;
    final actionId = 'resched_$sessionId';
    await _pendingActionRepo.init();

    // #2299 (architect redirect: shared-inflight-guard): one pending
    // reschedule per session. The deterministic id makes a concurrent
    // second write an upsert instead of a duplicate action, and an action
    // that is still pending (or being executed) is reused as-is instead of
    // being overwritten.
    PendingActionModel? existing;
    final byIdResult = await _pendingActionRepo.get(actionId);
    if (byIdResult.isFailure) {
      _logger.w(
        'Failed to read pending action $actionId',
        byIdResult.error,
      );
    }
    final byId = byIdResult.data;
    if (byId != null && byId.status != 'completed' && byId.status != 'rejected') {
      existing = byId;
    }
    if (existing == null) {
      // Older builds minted timestamp ids, so a pending reschedule for this
      // session may exist under another id; never create a second one.
      final pendingResult = await _pendingActionRepo.getPending(studentId);
      if (pendingResult.isFailure) {
        _logger.w(
          'Failed to read pending actions before rescheduling $sessionId; '
          'falling back to the deterministic id',
          pendingResult.error,
        );
      }
      existing = pendingResult.data
          ?.where(
            (a) =>
                a.actionType == PendingActionType.reschedule.name &&
                a.sessionId == sessionId,
          )
          .firstOrNull;
    }
    if (existing != null) {
      // Report the reschedule that already exists; no second action, no
      // second system message.
      final existingTime =
          DateTime.tryParse(existing.payload['scheduledTime'] as String? ?? '');
      return Result.success(
        lookupAppLocalizations(Locale(_localeName)).mentorReschedulePending(
          existing.topicTitle,
          localizedDateTime(existingTime ?? nextFree, _localeName),
        ),
      );
    }

    final msg = lookupAppLocalizations(Locale(_localeName)).mentorReschedulePending(
      topicTitle,
      localizedDateTime(nextFree, _localeName),
    );

    final action = PendingActionModel(
      id: actionId,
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
    final createResult = await _pendingActionRepo.create(action);
    if (createResult.isFailure) {
      _logger.w(
        'Failed to record reschedule pending action for session $sessionId',
        createResult.error,
      );
      final msg =
          lookupAppLocalizations(Locale(_localeName)).mentorRescheduleFail;
      await _memory.addSystemMessage(msg).logFailure(_logger, 'Failed to persist mentor schedule notice');
      return Result.failure(msg);
    }

    await _memory.addSystemMessage(msg).logFailure(_logger, 'Failed to persist mentor schedule notice');
    return Result.success(msg);
  }
}
