import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/student_confirmed_tool.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';
import 'package:studyking/features/planner/services/pending_proposal_box.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Agent tool that proposes and then (after explicit student confirmation)
/// schedules a lesson.
///
/// Vision contract (`agent_must_read.md` §Mentor):
/// > "This mode should NOT silently alter schedules or commitments without
/// > explicit user confirmation when important changes are involved."
///
/// The tool never books on its own: it records the proposal as a
/// [PendingActionModel] and the student's explicit tap in the Planner UI
/// (Pending Actions) executes it through `ActionExecutor`. The tool result
/// never carries a consumable confirmation token, so a model-only loop cannot
/// confirm its own proposal (issue #166, same shape as `create_plan`).
///
/// Validation still happens before proposing: the topic must exist, belong to
/// the given subject and the scheduled time must be in the future, so the
/// student is never asked to confirm a request that could not be booked.
class ScheduleLessonTool extends AgentTool {
  static final Logger _logger = const Logger('ScheduleLessonTool');

  /// Tolerance for a scheduledTime that is "now": the model may propose the
  /// current minute and execution latency must not make it look past.
  static const Duration _pastGrace = Duration(minutes: 1);
  static const int minDurationMinutes = 1;
  static const int maxDurationMinutes = 240;

  final PlannerService _plannerService;
  final String _localeName;
  final Clock _clock;
  final PendingActionRepository _pendingActionRepo;

  ScheduleLessonTool({
    required PlannerService plannerService,
    required String localeName,
    Clock? clock,
    PendingActionRepository? pendingActionRepo,
  }) : _plannerService = plannerService,
       _localeName = localeName,
       _clock = clock ?? SystemClock(),
       _pendingActionRepo = pendingActionRepo ?? PendingActionRepository();

  @override
  String get name => 'schedule_lesson';

  @override
  String get description =>
      'Propose a lesson/session for a specific topic at a given time. '
      'Call this only when the student explicitly asks to book or schedule a '
      'lesson. Do NOT call it for mere mentions of lessons, questions about '
      'scheduling, negations ("don\'t schedule anything"), or hypotheticals — '
      'answer those in chat instead. '
      'IMPORTANT: this tool never books anything itself. It records the '
      'proposal as a pending action that the student must confirm themselves '
      'in the Planner UI (Pending Actions) — there is no token you can use to '
      'confirm it yourself. Present the proposed topic, time and duration to '
      'the student and tell them to confirm it in the Planner. Never claim a '
      'lesson is scheduled before the student confirms.';

  @override
  Map<String, dynamic> get parameters => {
    'type': 'object',
    'properties': {
      'topicId': {'type': 'string', 'description': 'Topic ID'},
      'topicTitle': {'type': 'string', 'description': 'Topic title'},
      'subjectId': {'type': 'string', 'description': 'Subject ID'},
      'scheduledTime': {
        'type': 'string',
        'description': 'ISO 8601 datetime for the lesson',
      },
      'durationMinutes': {
        'type': 'integer',
        'description': 'Duration in minutes (1-240)',
        'default': 30,
        'minimum': minDurationMinutes,
        'maximum': maxDurationMinutes,
      },
    },
    'required': ['topicId', 'topicTitle', 'subjectId', 'scheduledTime'],
  };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final l10n = lookupAppLocalizations(Locale(_localeName));

    // The LLM may emit relative or non-ISO date strings (e.g. "tomorrow
    // 5pm") despite the schema. Parse defensively and report a validation
    // failure instead of letting FormatException escape execute().
    final scheduledTimeRaw = args['scheduledTime'];
    DateTime? scheduledTime;
    var hasTimeOfDay = false;
    if (scheduledTimeRaw is String && scheduledTimeRaw.isNotEmpty) {
      // A date-only string ("2026-12-16") parses to 00:00 and would silently
      // book a midnight lesson; require an explicit time of day.
      hasTimeOfDay = scheduledTimeRaw.contains(':');
      try {
        // A `Z` or offset time belongs to the student's local day (#1586).
        scheduledTime = DateTime.parse(scheduledTimeRaw).toLocal();
      } catch (e) {
        _logger.w(
          'schedule_lesson received unparseable scheduledTime: '
          '$scheduledTimeRaw',
          e,
        );
      }
    } else {
      _logger.w('schedule_lesson called without a scheduledTime string');
    }

    if (scheduledTime == null) {
      return {'success': false, 'message': l10n.toolScheduleLessonInvalidTime};
    }

    // A past scheduledTime books an already-overdue session, arms a past
    // reminder and shows permanently overdue in adherence (#2029). Reject it
    // (with a small grace for "now") before any proposal or booking happens.
    final now = _clock.now();
    if (!hasTimeOfDay || scheduledTime.isBefore(now.subtract(_pastGrace))) {
      _logger.w(
        'schedule_lesson rejected scheduledTime=$scheduledTimeRaw '
        '(now=${now.toIso8601String()}, hasTimeOfDay=$hasTimeOfDay)',
      );
      return {'success': false, 'message': l10n.toolScheduleLessonPastTime};
    }

    final topicId = args['topicId']?.toString() ?? '';
    final topicTitle = args['topicTitle']?.toString() ?? '';
    final subjectId = args['subjectId']?.toString() ?? '';
    if (topicId.isEmpty || topicTitle.isEmpty || subjectId.isEmpty) {
      _logger.w(
        'schedule_lesson missing required fields: '
        'topicId=$topicId topicTitle=$topicTitle subjectId=$subjectId',
      );
      return {
        'success': false,
        'message': 'topicId, topicTitle and subjectId are required.',
      };
    }

    // The ids come from the model, so they may be hallucinated. Resolve the
    // topic before proposing: booking a session for a topic that does not
    // exist persists a phantom session that no getBySubject/getByTopic query
    // can ever link back to the syllabus (#2312).
    final topicResult = await _plannerService.topicRepository.get(topicId);
    if (topicResult.isFailure) {
      _logger.w(
        'schedule_lesson could not verify topicId=$topicId',
        topicResult.error,
      );
      return {
        'success': false,
        'message': 'Could not verify topic "$topicId"; no lesson has been '
            'booked. Retry, or ask the student to pick a topic from their '
            'syllabus.',
      };
    }
    final topic = topicResult.data;
    if (topic == null) {
      _logger.w('schedule_lesson rejected unknown topicId=$topicId');
      return {
        'success': false,
        'message': 'Unknown topicId "$topicId": no such topic exists. Use a '
            'topic id from the student\'s syllabus (for example via '
            'get_syllabus_structure) instead of inventing one.',
      };
    }
    if (topic.subjectId != subjectId) {
      _logger.w(
        'schedule_lesson rejected subject mismatch: topicId=$topicId belongs '
        'to subject ${topic.subjectId}, got subjectId=$subjectId',
      );
      return {
        'success': false,
        'message': 'subjectId "$subjectId" does not match topic "$topicId", '
            'which belongs to subject "${topic.subjectId}". Use the topic\'s '
            'actual subject id.',
      };
    }

    final durationMinutes = AgentTool.intArg(args, 'durationMinutes') ?? 30;
    if (durationMinutes < minDurationMinutes ||
        durationMinutes > maxDurationMinutes) {
      _logger.w(
        'schedule_lesson rejected durationMinutes=$durationMinutes '
        '(must be $minDurationMinutes-$maxDurationMinutes)',
      );
      return {
        'success': false,
        'message':
            'durationMinutes must be between $minDurationMinutes and '
            '$maxDurationMinutes minutes (got $durationMinutes).',
      };
    }
    final studentId = _plannerService.studentId;
    if (studentId.isEmpty) {
      _logger.w(
        'schedule_lesson could not resolve the student id; refusing to propose',
      );
      return {'success': false, 'message': l10n.toolScheduleLessonFail};
    }

    // The normalized proposal the student will confirm: exactly the values
    // ActionExecutor books when they tap Accept in the Planner UI.
    final proposalArgs = <String, dynamic>{
      'topicId': topicId,
      'topicTitle': topicTitle,
      'subjectId': subjectId,
      'scheduledTime': scheduledTime.toIso8601String(),
      'durationMinutes': durationMinutes,
    };

    final initResult = await _pendingActionRepo.init();
    if (initResult.isFailure) {
      _logger.w(
        'schedule_lesson could not open the pending-action store: '
        '${initResult.error}',
      );
      return {'success': false, 'message': l10n.toolScheduleLessonFail};
    }

    // Never queue the same proposal twice: a chatty model re-calling the tool
    // must not flood the student with duplicate pending actions.
    final pendingResult = await _pendingActionRepo.getPending(studentId);
    if (pendingResult.isFailure) {
      _logger.w(
        'schedule_lesson could not read pending actions: '
        '${pendingResult.error}',
      );
      return {'success': false, 'message': l10n.toolScheduleLessonFail};
    }
    PendingActionModel? action;
    for (final candidate
        in pendingResult.data ?? const <PendingActionModel>[]) {
      if (candidate.actionType == PendingActionType.schedule.name &&
          _sameProposal(candidate.payload, proposalArgs)) {
        action = candidate;
        break;
      }
    }

    if (action == null) {
      action = PendingActionModel(
        // Not a bare timestamp: two proposals in one clock tick would share
        // an id and the second would overwrite the first.
        id: IdGenerator.generate('schedule_lesson'),
        studentId: studentId,
        actionType: PendingActionType.schedule.name,
        topicTitle: topicTitle,
        payload: {'tool': name, ...proposalArgs},
      );
      final createResult = await _pendingActionRepo.create(action);
      if (createResult.isFailure) {
        _logger.w(
          'schedule_lesson failed to record the pending action: '
          '${createResult.error}',
        );
        return {'success': false, 'message': l10n.toolScheduleLessonFail};
      }
    }

    return {
      'success': false,
      'requiresConfirmation': true,
      'pendingActionId': action.id,
      'proposal': proposalArgs,
      // LLM-facing invariant English per AGENTS.md (prompts/tool notes may
      // stay in `en`); the model paraphrases this for the student.
      'message':
          'No lesson has been booked. The proposal was recorded as a pending '
          'action. Ask the student to open the Planner and confirm it under '
          'Pending Actions. You cannot confirm it yourself: there is no token '
          'to re-call this tool with. Never claim a lesson is scheduled '
          'before the student confirms.',
    };
  }

  /// Whether a stored pending-action payload describes the same booking as
  /// [proposal]. Payload values survive Hive round-trips as JSON scalars, so
  /// compare their string forms.
  static bool _sameProposal(Object? stored, Map<String, dynamic> proposal) {
    if (stored is! Map) return false;
    for (final entry in proposal.entries) {
      if (stored[entry.key]?.toString() != entry.value?.toString()) {
        return false;
      }
    }
    return true;
  }
}

const Map<String, dynamic> _sessionIdParameter = {
  'type': 'string',
  'description':
      'Id of the lesson, as listed with the upcoming lessons in your context. '
      'An unknown id is refused with the list of upcoming lessons; ask the '
      'student which one they mean instead of guessing.',
};

String _titleOf(Session lesson) =>
    lesson.tutorMetadata?.topicTitle ?? lesson.topicId ?? lesson.id;

/// The upcoming lesson the model named, or why it cannot be changed.
///
/// Only lessons of the signed-in student are ever found, and a lesson that is
/// running is left alone.
Future<({Session? lesson, Map<String, dynamic>? error})> _upcomingLesson(
  PlannerService planner,
  String tool,
  Map<String, dynamic> args,
) async {
  final (:value, :error) = AgentTool.readResult(
    await planner.getScheduledLessons(),
    tool: tool,
    context: 'reading the upcoming lessons',
  );
  if (value == null) return (lesson: null, error: error);

  final id = AgentTool.stringArg(args, 'sessionId')?.trim() ?? '';
  final lesson = value.where((s) => s.id == id).firstOrNull;
  if (lesson != null && lesson.status != SessionStatus.inProgress) {
    return (lesson: lesson, error: null);
  }
  return (
    lesson: null,
    error: {
      ...AgentTool.errorPayload(
        tool: tool,
        context: 'finding the lesson "$id"',
        error: lesson == null
            ? 'the student has no such upcoming lesson. Ask which lesson they '
                'mean; do not guess and do not book another one'
            : 'it is running right now',
      ),
      'upcomingLessons': [
        for (final other in value)
          {
            'sessionId': other.id,
            'topicTitle': _titleOf(other),
            'startTime': other.startTime.toLocal().toIso8601String(),
          },
      ],
    },
  );
}

/// Proposes to move a booked lesson (#4129).
///
/// It files the same reschedule action as the mentor's own rescheduling, which
/// moves the lesson in place on acceptance: there is never a second booking.
class RescheduleLessonTool extends AgentTool {
  static final Logger _logger = const Logger('RescheduleLessonTool');

  final PendingProposalBox _proposals;
  final PlannerService _plannerService;

  RescheduleLessonTool({
    required PendingProposalBox proposals,
    required PlannerService plannerService,
  })  : _proposals = proposals,
        _plannerService = plannerService;

  @override
  String get name => 'reschedule_lesson';

  @override
  String get description =>
      'Move an already booked lesson to another time. Call this only when the '
      'student explicitly asks to move a lesson. Never use schedule_lesson for '
      'that: it would book a second lesson and leave the old one in place. '
      '${StudentConfirmedTool.proposalRule}';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'sessionId': _sessionIdParameter,
          'newTime': {
            'type': 'string',
            'description': 'New start as an ISO 8601 datetime with a time of '
                'day, in the future.',
          },
          'durationMinutes': {
            'type': 'integer',
            'description': 'New duration in minutes; omit to keep it.',
            'minimum': ScheduleLessonTool.minDurationMinutes,
            'maximum': ScheduleLessonTool.maxDurationMinutes,
          },
        },
        'required': ['sessionId', 'newTime'],
      };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final (:lesson, :error) = await _upcomingLesson(_plannerService, name, args);
    if (lesson == null) return error!;

    final rawTime = AgentTool.stringArg(args, 'newTime') ?? '';
    // A date alone parses to midnight, which nobody asked for.
    final newTime =
        rawTime.contains(':') ? DateTime.tryParse(rawTime)?.toLocal() : null;
    if (newTime == null || !newTime.isAfter(_plannerService.now)) {
      return _refuse('newTime must be a future ISO 8601 date with a time of '
          'day (got "$rawTime")');
    }
    final duration = args['durationMinutes'] == null
        ? lesson.plannedDurationMinutes ?? 30
        : AgentTool.intArg(args, 'durationMinutes');
    if (duration == null ||
        duration < ScheduleLessonTool.minDurationMinutes ||
        duration > ScheduleLessonTool.maxDurationMinutes) {
      return _refuse('durationMinutes must be between '
          '${ScheduleLessonTool.minDurationMinutes} and '
          '${ScheduleLessonTool.maxDurationMinutes}');
    }
    final topicId = lesson.topicId ?? '';
    final subjectId = lesson.subjectId ?? '';
    if (topicId.isEmpty || subjectId.isEmpty) {
      return _refuse('this lesson has no topic; the student has to move it in '
          'the Planner');
    }

    final conflict = await _plannerService.hasSchedulingConflict(
      startTime: newTime,
      durationMinutes: duration,
      excludeSessionId: lesson.id,
    );
    if (conflict.isFailure) {
      return _refuse('the schedule could not be checked: ${conflict.error}');
    }
    if (conflict.requireData()) {
      return _refuse('another lesson is booked at that time');
    }

    final payload = {
      'sessionId': lesson.id,
      'topicId': topicId,
      'subjectId': subjectId,
      'scheduledTime': newTime.toIso8601String(),
      'durationMinutes': duration,
      'originalSessionStart': lesson.startTime.toIso8601String(),
    };
    return _proposals.propose(
      tool: name,
      type: PendingActionType.reschedule,
      title: _titleOf(lesson),
      payload: payload,
      proposal: payload,
      sessionId: lesson.id,
      // One open move per lesson, shared with the mentor's own rescheduling
      // (#2299): a newer wish replaces the older one.
      id: 'resched_${lesson.id}',
    );
  }

  Map<String, dynamic> _refuse(String reason) {
    _logger.w('reschedule_lesson refused: $reason');
    return {
      'success': false,
      'error': 'Nothing was proposed or changed: $reason.',
    };
  }
}

/// Proposes to cancel a booked lesson (#4129).
class CancelLessonTool extends StudentConfirmedTool {
  static final Logger _logger = const Logger('CancelLessonTool');

  final PlannerService _plannerService;
  final String _localeName;

  CancelLessonTool({
    required super.proposals,
    required PlannerService plannerService,
    required String localeName,
  })  : _plannerService = plannerService,
        _localeName = localeName;

  @override
  String get name => 'cancel_lesson';

  @override
  String get description =>
      'Cancel an already booked lesson. Call this only when the student '
      'explicitly asks to cancel a lesson; to move one, use reschedule_lesson. '
      '${StudentConfirmedTool.proposalRule}';

  @override
  Map<String, dynamic> get parameters => const {
        'type': 'object',
        'properties': {'sessionId': _sessionIdParameter},
        'required': ['sessionId'],
      };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final (:lesson, :error) = await _upcomingLesson(_plannerService, name, args);
    if (lesson == null) return error!;
    final start = lesson.startTime.toIso8601String();
    return propose(
      {
        'sessionId': lesson.id,
        'topicTitle': _titleOf(lesson),
        'scheduledTime': start,
        'durationMinutes': lesson.plannedDurationMinutes ?? 30,
      },
      title: _titleOf(lesson),
      boundTo: {'originalSessionStart': start},
      sessionId: lesson.id,
      id: 'cancel_${lesson.id}',
    );
  }

  @override
  Future<Map<String, dynamic>> applyConfirmed(Map<String, dynamic> args) async {
    final l10n = lookupAppLocalizations(Locale(_localeName));
    final (:lesson, :error) = await _upcomingLesson(_plannerService, name, args);
    if (lesson == null ||
        !lesson.startTime.isAtSameMomentAs(
          DateTime.parse(args['scheduledTime'] as String),
        )) {
      return {
        'success': false,
        'error': error?['error'] ?? 'the lesson was moved',
        'message': l10n.cancelChangedSinceProposal,
      };
    }
    final result = await _plannerService.cancelLesson(lesson.id);
    if (result.isFailure || result.data != true) {
      _logger.w('cancel_lesson failed: ${result.error}');
      return {
        'success': false,
        'error': result.error ?? 'the lesson was not found',
      };
    }
    return {'success': true, 'sessionId': lesson.id};
  }
}
