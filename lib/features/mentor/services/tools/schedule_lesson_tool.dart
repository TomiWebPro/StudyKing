import 'package:flutter/material.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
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
/// 3. The student taps Confirm in the app UI, which calls [confirmProposal].
/// 4. Only then may the tool be called again with the same arguments plus
///    that token; only then is [PlannerService.scheduleLesson] invoked.
///
/// The token is single-use, bound to the exact topic/time/duration, and
/// unusable until the student confirms it in the UI — a token echoed back by
/// the model in the same agent turn commits nothing.
class ScheduleLessonTool extends AgentTool {
  static final Logger _logger = const Logger('ScheduleLessonTool');

  /// Pending proposals are short-lived and bounded so a chatty model cannot
  /// grow the in-memory store without limit.
  static const int _maxPendingProposals = 32;
  static const Duration _proposalTtl = Duration(minutes: 15);
  static const int minDurationMinutes = 1;
  static const int maxDurationMinutes = 240;

  final PlannerService _plannerService;
  final String _localeName;
  final Map<String, _ScheduleProposal> _pendingProposals = {};

  /// Tokens the student explicitly confirmed through the app UI (see
  /// [confirmProposal]). Model tool calls must never add to this set.
  final Set<String> _userConfirmed = {};

  ScheduleLessonTool({
    required PlannerService plannerService,
    required String localeName,
  }) : _plannerService = plannerService,
       _localeName = localeName;

  @override
  String get name => 'schedule_lesson';

  @override
  String get description =>
      'Propose a lesson/session for a specific topic at a given time. '
      'IMPORTANT: the first call only creates a proposal and returns '
      'requiresConfirmation=true plus a confirmationToken; it does NOT book '
      'anything. Show the proposed topic, time and duration to the student and '
      'ask them to explicitly confirm in the app UI. A token you echo back '
      'yourself never books anything: the student must tap Confirm first, and '
      'only then may this tool be called again with the SAME arguments plus '
      'the returned confirmationToken. '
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
            'It becomes usable only after the student taps Confirm in the '
            'app UI. Never pass a token the student has not confirmed; '
            'omit it to create a proposal.',
      },
    },
    'required': ['topicId', 'topicTitle', 'subjectId', 'scheduledTime'],
  };

  /// Records an explicit student confirmation performed OUTSIDE the agent
  /// loop (a UI tap on the proposal card). Returns `true` when [token] names
  /// a live pending proposal. Model tool calls must never invoke this; only
  /// the presentation layer calls it in response to a real user gesture.
  bool confirmProposal(String token) {
    final trimmed = token.trim();
    if (!_pendingProposals.containsKey(trimmed)) {
      _logger.w(
        'schedule_lesson confirmation attempt for unknown or expired token',
      );
      return false;
    }
    _userConfirmed.add(trimmed);
    return true;
  }

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final l10n = lookupAppLocalizations(Locale(_localeName));

    // The LLM may emit relative or non-ISO date strings (e.g. "tomorrow
    // 5pm") despite the schema. Parse defensively and report a validation
    // failure instead of letting FormatException escape execute().
    final scheduledTimeRaw = args['scheduledTime'];
    DateTime? scheduledTime;
    if (scheduledTimeRaw is String && scheduledTimeRaw.isNotEmpty) {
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

    if (token.isNotEmpty) {
      final pending = _pendingProposals[token];
      if (pending == null) {
        _logger.w(
          'schedule_lesson received unknown or expired confirmationToken',
        );
      } else if (!_userConfirmed.contains(token)) {
        _logger.w(
          'schedule_lesson token was never confirmed by the student in the '
          'UI; refusing to book the model-echoed proposal',
        );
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
        _userConfirmed.remove(token);
      } else {
        // Single-use: consume before scheduling so a retry cannot double-book.
        _pendingProposals.remove(token);
        _userConfirmed.remove(token);
        final successResult = await _plannerService.scheduleLesson(
          topicId: topicId,
          topicTitle: topicTitle,
          subjectId: subjectId,
          scheduledTime: scheduledTime,
          durationMinutes: durationMinutes,
        );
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
      createdAt: DateTime.now(),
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
      'message':
          'No lesson has been booked. Present this proposal to the '
          'student ("$topicTitle" on ${scheduledTime.toIso8601String()} for '
          '$durationMinutes minutes) and ask them to explicitly confirm in '
          'the app UI. A token you echo back yourself never books anything; '
          'only after the student taps Confirm may you call schedule_lesson '
          'again with the same arguments plus confirmationToken "$newToken".',
    };
  }

  void _prunePendingProposals() {
    final now = DateTime.now();
    _pendingProposals.removeWhere(
      (_, proposal) => now.difference(proposal.createdAt) > _proposalTtl,
    );
    _userConfirmed.removeWhere((token) => !_pendingProposals.containsKey(token));
    while (_pendingProposals.length > _maxPendingProposals) {
      final evicted = _pendingProposals.keys.first;
      _pendingProposals.remove(evicted);
      _userConfirmed.remove(evicted);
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
