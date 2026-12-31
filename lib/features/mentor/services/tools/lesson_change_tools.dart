import 'package:flutter/widgets.dart' show Locale;
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'schedule_lesson_tool.dart';
import 'student_confirmed_tool.dart';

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
    if (conflict.data ?? false) {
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
