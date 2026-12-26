import 'package:flutter/material.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Agent tool that sets wellbeing reminders (bedtime, break, pacing) so the
/// mentor can convert overwork / late-night context into a concrete,
/// persisted adjustment.
///
/// Vision Next-Term §3.1 (`scenario_overworked_student`):
/// > "I've set a bedtime reminder for 22:00 — confirm?"
///
/// Vision contract (`agent_must_read.md` §Mentor):
/// > "This mode should NOT silently alter schedules or commitments without
/// > explicit user confirmation when important changes are involved."
///
/// Changing a wellbeing reminder alters the student's schedule, so the tool
/// never persists on its first invocation:
///
/// 1. The first call validates the request and returns `requiresConfirmation`
///    plus a one-time `confirmationToken`. Nothing is persisted.
/// 2. The model presents the proposed reminder and asks the student to
///    confirm.
/// 3. Only a second call with the same arguments plus that token applies it.
///
/// The token is single-use and bound to the exact arguments, so a stale or
/// edited proposal can never be applied with an earlier token.
///
/// Follows the [SwitchProviderTool] callback pattern: the tool validates the
/// LLM-supplied arguments and delegates persistence to [onAdjust], keeping the
/// tool independent of Hive / Riverpod at test time.
class WellbeingAdjustScheduleTool extends AgentTool {
  static final Logger _logger = const Logger('WellbeingAdjustScheduleTool');

  /// Valid reminder-type keys accepted by the tool.
  static const Set<String> validReminderTypes = {
    'bedtime',
    'break',
    'pacing',
  };

  final String _localeName;
  final ConfirmationGate _gate;

  /// Callback that persists the wellbeing reminder. In production this is
  /// wired (via the provider) to [SettingsService.saveWellbeingReminder];
  /// in tests it is a recording stub.
  final Future<Result<void>> Function({
    required String reminderType,
    required String time,
    required bool enabled,
    String? note,
  }) onAdjust;

  WellbeingAdjustScheduleTool({
    required String localeName,
    required this.onAdjust,
    ConfirmationGate? confirmationGate,
  })  : _localeName = localeName,
        _gate = confirmationGate ?? ConfirmationGate();

  @override
  String get name => 'wellbeing_adjust_schedule';

  @override
  String get description =>
      'Set or toggle a wellbeing reminder (bedtime, break, pacing) for the '
      'student. Call this only when the student explicitly asks to set or '
      'change a wellbeing reminder; do NOT call it for mere mentions, '
      'questions, negations, or hypotheticals. '
      'IMPORTANT: the first call only creates a proposal and returns '
      'requiresConfirmation=true plus a confirmationToken; it does NOT change '
      'anything. Present the proposed reminder to the student and ask them to '
      'explicitly confirm. Only after the student agrees, call this tool again '
      'with the SAME arguments plus the returned confirmationToken. Never '
      'claim the reminder was set before the confirmation call succeeds.';

  @override
  Map<String, dynamic> get parameters => {
    'type': 'object',
    'properties': {
      'reminderType': {
        'type': 'string',
        'description':
            'Type of wellbeing reminder: bedtime, break, or pacing.',
        'enum': validReminderTypes.toList()..sort(),
      },
      'time': {
        'type': 'string',
        'description':
            'Time in HH:MM format (e.g. 22:00). Ignored when enabled is false.',
      },
      'enabled': {
        'type': 'boolean',
        'description':
            'Whether to enable (true) or disable (false) the reminder. '
            'Defaults to true.',
        'default': true,
      },
      'note': {
        'type': 'string',
        'description': 'Optional free-text note from the student.',
      },
      'confirmationToken': {
        'type': 'string',
        'description':
            'The confirmationToken returned by the first (proposal) call. '
            'Provide it only after the student has explicitly confirmed the '
            'exact proposal. Omit it to create a proposal.',
      },
    },
    'required': ['reminderType', 'time'],
  };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final l10n = lookupAppLocalizations(Locale(_localeName));

    final reminderTypeRaw = args['reminderType']?.toString() ?? '';
    final timeRaw = args['time']?.toString() ?? '';
    final enabled = AgentTool.boolArg(args, 'enabled') ?? true;
    final note = args['note']?.toString();

    // Validate reminderType — tolerate case/whitespace differences from the LLM.
    final reminderType = reminderTypeRaw.normalized;
    if (!validReminderTypes.contains(reminderType)) {
      _logger.w(
        'wellbeing_adjust_schedule received invalid reminderType: '
        '$reminderTypeRaw',
      );
      return {
        'success': false,
        'message': l10n.toolWellbeingReminderInvalidType,
      };
    }

    // Validate time format when the reminder is being enabled.
    if (enabled && !_isValidTime(timeRaw)) {
      _logger.w(
        'wellbeing_adjust_schedule received invalid time: $timeRaw',
      );
      return {
        'success': false,
        'message': l10n.toolWellbeingReminderInvalidTime,
      };
    }

    // Bind the confirmation to every argument that reaches persistence, so a
    // token proposed for one reminder can never apply an edited one.
    final proposal = <String, dynamic>{
      'reminderType': reminderType,
      'time': timeRaw,
      'enabled': enabled,
      if (note != null) 'note': note,
    };
    final token = args['confirmationToken']?.toString().trim() ?? '';

    if (token.isEmpty) {
      final newToken = _gate.propose(proposal);
      return {
        'success': false,
        'requiresConfirmation': true,
        'confirmationToken': newToken,
        'proposal': proposal,
        // LLM-facing invariant English per AGENTS.md (prompts/tool notes may
        // stay in `en`); the model paraphrases this for the student.
        'message':
            'No wellbeing reminder has been changed. Present this proposal to '
            'the student and ask them to explicitly confirm. Only after they '
            'agree, call wellbeing_adjust_schedule again with the same '
            'arguments plus confirmationToken "$newToken". In agent mode no '
            'automatic confirmation dialog appears, so the chat message '
            'itself must ask for confirmation.',
      };
    }

    if (!_gate.consume(token, proposal)) {
      return {
        'success': false,
        'requiresConfirmation': true,
        'message':
            'The confirmation token is unknown, expired, already used, or does '
            'not match these arguments. Nothing was changed. Present the '
            'proposal again (call wellbeing_adjust_schedule without a token) '
            'and ask the student to confirm.',
      };
    }

    final result = await onAdjust(
      reminderType: reminderType,
      time: timeRaw,
      enabled: enabled,
      note: note,
    );

    if (result.isFailure) {
      _logger.w(
        'wellbeing_adjust_schedule persistence failed: ${result.error}',
      );
      return {
        'success': false,
        'message': l10n.toolWellbeingReminderFail,
      };
    }

    if (!enabled) {
      return {
        'success': true,
        'message': l10n.toolWellbeingReminderDisabled(reminderType),
      };
    }

    return {
      'success': true,
      'reminderType': reminderType,
      'time': timeRaw,
      'message': l10n.toolWellbeingReminderResult(reminderType, timeRaw),
    };
  }

  /// Validates that [value] is a well-formed HH:MM time string (e.g. `22:00`).
  static bool _isValidTime(String value) {
    if (value.isEmpty) return false;
    final match = RegExp(r'^([01]?[0-9]|2[0-3]):[0-5][0-9]$').firstMatch(value);
    return match != null;
  }
}
