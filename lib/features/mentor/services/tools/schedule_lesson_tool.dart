import 'package:flutter/material.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:uuid/uuid.dart';

/// Agent tool that proposes and then (after explicit student confirmation)
/// schedules a lesson.
///
/// Vision contract (`agent_must_read.md` §Mentor):
/// > "This mode should NOT silently alter schedules or commitments without
/// > explicit user confirmation when important changes are involved."
///
/// The tool therefore never books on its first invocation:
///
/// 1. First call validates the request, stores it in memory, and returns
///    `requiresConfirmation: true` plus a one-time `confirmationToken`.
/// 2. The model must show the proposal to the student and ask them to confirm.
/// 3. Only after the student explicitly agrees does the model call the tool
///    again with the same arguments plus that token; only then is
///    [PlannerService.scheduleLesson] invoked.
///
/// The token is single-use and bound to the exact topic/time/duration, so a
/// stale or edited proposal can never be booked with an earlier token. The
/// TTL is also enforced at confirmation time (mirroring
/// `ConfirmationGate.consume`): an expired token is removed and never books,
/// even if no newer proposal has been created since it was issued.
class ScheduleLessonTool extends AgentTool {
  static final Logger _logger = const Logger('ScheduleLessonTool');

  /// Pending proposals are short-lived and bounded so a chatty model cannot
  /// grow the in-memory store without limit.
  static const int _maxPendingProposals = 32;
  static const Duration _proposalTtl = Duration(minutes: 15);

  /// Tolerance for a scheduledTime that is "now": the model may propose the
  /// current minute and execution latency must not make it look past.
  static const Duration _pastGrace = Duration(minutes: 1);
  static const int minDurationMinutes = 1;
  static const int maxDurationMinutes = 240;

  final PlannerService _plannerService;
  final String _localeName;
  final Clock _clock;
  final Map<String, _ScheduleProposal> _pendingProposals = {};

  ScheduleLessonTool({
    required PlannerService plannerService,
    required String localeName,
    Clock? clock,
  }) : _plannerService = plannerService,
       _localeName = localeName,
       _clock = clock ?? SystemClock();

  @override
  String get name => 'schedule_lesson';

  @override
  String get description =>
      'Propose a lesson/session for a specific topic at a given time. '
      'Call this only when the student explicitly asks to book or schedule a '
      'lesson. Do NOT call it for mere mentions of lessons, questions about '
      'scheduling, negations ("don\'t schedule anything"), or hypotheticals — '
      'answer those in chat instead. '
      'IMPORTANT: the first call only creates a proposal and returns '
      'requiresConfirmation=true plus a confirmationToken; it does NOT book '
      'anything. Show the proposed topic, time and duration to the student and '
      'ask them to explicitly confirm. Only after the student agrees, call this '
      'tool again with the SAME arguments plus the returned confirmationToken. '
      'Never claim a lesson is scheduled before the confirmation call succeeds.';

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
      'confirmationToken': {
        'type': 'string',
        'description':
            'The confirmationToken returned by the first (proposal) call. '
            'Provide it only after the student has explicitly confirmed the '
            'exact proposal. Omit it to create a proposal.',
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
        scheduledTime = DateTime.parse(scheduledTimeRaw);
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
    final token = args['confirmationToken']?.toString().trim() ?? '';
    var tokenExpired = false;

    if (token.isNotEmpty) {
      final pending = _pendingProposals[token];
      if (pending == null) {
        _logger.w(
          'schedule_lesson received unknown or expired confirmationToken',
        );
      } else if (_clock.now().difference(pending.createdAt) > _proposalTtl) {
        // Enforce the TTL here, not only when the next proposal is pruned:
        // an old token must never book, however long ago it was issued
        // (mirrors `ConfirmationGate.consume`, which checks expiry before
        // the fingerprint and discards the token either way).
        _logger.w(
          'schedule_lesson confirmationToken expired; refusing to book',
        );
        _pendingProposals.remove(token);
        tokenExpired = true;
      } else if (!pending.matches(
        topicId: topicId,
        subjectId: subjectId,
        scheduledTime: scheduledTime,
        durationMinutes: durationMinutes,
      )) {
        _logger.w(
          'schedule_lesson confirmationToken does not match the current '
          'proposal; refusing to book the edited request',
        );
        _pendingProposals.remove(token);
      } else {
        // Single-use: consume before scheduling so a retry cannot double-book.
        _pendingProposals.remove(token);
        final successResult = await _plannerService.scheduleLesson(
          topicId: topicId,
          topicTitle: topicTitle,
          subjectId: subjectId,
          scheduledTime: scheduledTime,
          durationMinutes: durationMinutes,
        );
        if (successResult.isFailure) {
          // Surface the planner's actionable reason (e.g. the daily-cap
          // explanation) to the model instead of discarding it behind a
          // generic failure, so it can propose a shorter lesson or another
          // day instead of retrying the identical request (#2025).
          _logger.w(
            'schedule_lesson failed to schedule "$topicTitle"',
            successResult.error,
          );
          final reason = successResult.error?.trim() ?? '';
          return {
            'success': false,
            'message': reason.isEmpty
                ? l10n.toolScheduleLessonFail
                : '${l10n.toolScheduleLessonFail} Reason: $reason',
          };
        }
        final success = successResult.data ?? false;
        return {
          'success': success,
          'message': success
              ? l10n.toolScheduleLessonResult(topicTitle)
              : l10n.toolScheduleLessonFail,
        };
      }
    }

    final newToken = const Uuid().v4();
    _pendingProposals[newToken] = _ScheduleProposal(
      topicId: topicId,
      subjectId: subjectId,
      scheduledTime: scheduledTime,
      durationMinutes: durationMinutes,
      createdAt: _clock.now(),
    );
    _prunePendingProposals();

    return {
      'success': false,
      'requiresConfirmation': true,
      'confirmationToken': newToken,
      'proposal': {
        'topicId': topicId,
        'topicTitle': topicTitle,
        'subjectId': subjectId,
        'scheduledTime': scheduledTime.toIso8601String(),
        'durationMinutes': durationMinutes,
      },
      // LLM-facing invariant English per AGENTS.md (prompts/tool notes may
      // stay in `en`); the model paraphrases this for the student.
      'message': tokenExpired
          ? 'The confirmation token has expired and is invalid. No lesson '
                'has been booked. Present this new proposal to the student '
                '("$topicTitle" on ${scheduledTime.toIso8601String()} for '
                '$durationMinutes minutes) and ask them to explicitly '
                'confirm. Only after they agree, call schedule_lesson again '
                'with the same arguments plus confirmationToken "$newToken".'
          : 'No lesson has been booked. Present this proposal to the '
                'student ("$topicTitle" on ${scheduledTime.toIso8601String()} '
                'for $durationMinutes minutes) and ask them to explicitly '
                'confirm. Only after they agree, call schedule_lesson again '
                'with the same arguments plus confirmationToken "$newToken".',
    };
  }

  void _prunePendingProposals() {
    final now = _clock.now();
    _pendingProposals.removeWhere(
      (_, proposal) => now.difference(proposal.createdAt) > _proposalTtl,
    );
    while (_pendingProposals.length > _maxPendingProposals) {
      _pendingProposals.remove(_pendingProposals.keys.first);
    }
  }
}

class _ScheduleProposal {
  final String topicId;
  final String subjectId;
  final DateTime scheduledTime;
  final int durationMinutes;
  final DateTime createdAt;

  const _ScheduleProposal({
    required this.topicId,
    required this.subjectId,
    required this.scheduledTime,
    required this.durationMinutes,
    required this.createdAt,
  });

  bool matches({
    required String topicId,
    required String subjectId,
    required DateTime scheduledTime,
    required int durationMinutes,
  }) {
    return this.topicId == topicId &&
        this.subjectId == subjectId &&
        this.scheduledTime.millisecondsSinceEpoch ==
            scheduledTime.millisecondsSinceEpoch &&
        this.durationMinutes == durationMinutes;
  }
}
