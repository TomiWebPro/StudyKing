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
/// > "I've set a bedtime reminder for 22:00 — confirm?" — confirmation is
/// > explicit: the first call only proposes, the student taps Confirm in the
/// > app UI (see [confirmProposal]), and only a second call with the same
/// > arguments plus the confirmed token persists the adjustment (see
/// > `agent_must_read.md` §Mentor: no silent schedule changes).
///
/// Follows the [SwitchProviderTool] callback pattern: the tool validates the
/// LLM-supplied arguments and delegates persistence to [onAdjust], keeping the
/// tool independent of Hive / Riverpod at test time. A token echoed back by
/// the model in the same agent turn commits nothing.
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
      'Propose a wellbeing reminder (bedtime, break, pacing) for the '
      "student. IMPORTANT: the first call only creates a proposal and returns "
      'requiresConfirmation=true plus a confirmationToken; it does NOT change '
      'anything. Present the proposed reminder to the student and ask them to '
      'explicitly confirm in the app UI. A token you echo back yourself never '
      'changes anything: the student must tap Confirm first, and only then '
      'may this tool be called again with the SAME arguments plus the '
      'returned confirmationToken. Never claim the reminder was set before '
      'the confirmation call succeeds.';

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
            'It becomes usable only after the student taps Confirm in the '
            'app UI. Never pass a token the student has not confirmed; '
            'omit it to create a proposal.',
      },
    },
    'required': ['reminderType', 'time'],
  };

  /// Records an explicit student confirmation performed OUTSIDE the agent
  /// loop (a UI tap on the proposal card). Returns `true` when [token] names
  /// a live pending proposal. Model tool calls must never invoke this; only
  /// the presentation layer calls it in response to a real user gesture.
  bool confirmProposal(String token) => _gate.confirm(token.trim());

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final l10n = lookupAppLocalizations(Locale(_localeName));

    final reminderTypeRaw = args['reminderType']?.toString() ?? '';
    final timeRaw = args['time']?.toString() ?? '';
    final enabled = args['enabled'] as bool? ?? true;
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
        // LLM-facing invariant English per AGENTS.md; the model paraphrases
        // this for the student.
        'message':
            'No wellbeing reminder has been set. Present this proposal to the '
            'student ("$reminderType" reminder at "$timeRaw") and ask them to '
            'explicitly confirm in the app UI. A token you echo back yourself '
            'never changes anything; only after the student taps Confirm may '
            'you call wellbeing_adjust_schedule again with the same arguments '
            'plus confirmationToken "$newToken".',
      };
    }

    if (!_gate.consume(token, proposal)) {
      return {
        'success': false,
        'requiresConfirmation': true,
        'message':
            'The confirmation token is unknown, expired, already used, does '
            'not match these arguments, or was never confirmed by the student '
            'in the app UI. Nothing was changed. Present the proposal again '
            '(call wellbeing_adjust_schedule without a token) and ask the '
            'student to confirm in the app UI.',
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
