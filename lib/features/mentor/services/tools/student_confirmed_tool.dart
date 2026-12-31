import 'dart:convert';

import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';
import 'package:studyking/features/planner/services/action_executor.dart';

/// Where agent tools file the changes they propose (#166).
///
/// Every proposal is a [PendingActionModel] of the signed-in student, which
/// only a tap in the Planner's Pending Actions can accept. What the model gets
/// back never contains anything it could use to confirm the proposal itself.
class PendingProposalBox {
  static final Logger _logger = const Logger('PendingProposalBox');

  final PendingActionRepository repository;

  /// Read on every call: tools outlive a change of the signed-in student.
  final String Function() studentId;

  PendingProposalBox({required this.repository, required this.studentId});

  /// Files a proposal of [tool] and returns the tool result for the model.
  ///
  /// An identical open proposal is reused, so a model that repeats itself does
  /// not flood the student. With a fixed [id] a newer proposal replaces the
  /// open one, but never one that is being executed or awaits a check.
  Future<Map<String, dynamic>> propose({
    required String tool,
    required PendingActionType type,
    required String title,
    required Map<String, dynamic> payload,
    required Map<String, dynamic> proposal,
    String? sessionId,
    String? id,
    String note = '',
  }) async {
    final filed = await _file(tool, type, title, payload, sessionId, id);
    if (filed.isFailure) {
      _logger.w('$tool could not file its proposal: ${filed.error}');
      return {
        'success': false,
        'error': 'The proposal could not be recorded, nothing was changed: '
            '${filed.error}',
      };
    }
    return {
      'success': false,
      'requiresConfirmation': true,
      'pendingActionId': filed.data,
      'proposal': proposal,
      // LLM-facing invariant English per AGENTS.md; the model paraphrases
      // this for the student.
      'message': 'Nothing has been changed. The proposal was recorded as a '
          'pending action. $note${note.isEmpty ? '' : ' '}Ask the student to '
          'open the Planner and confirm it under Pending Actions. You cannot '
          'confirm it yourself: there is no token to re-call this tool with. '
          'Never claim the change was made before the student confirms.',
    };
  }

  Future<Result<String>> _file(
    String tool,
    PendingActionType type,
    String title,
    Map<String, dynamic> payload,
    String? sessionId,
    String? id,
  ) async {
    final owner = studentId();
    if (owner.isEmpty) return Result.failure('the student is not known');
    final opened = await repository.init();
    if (opened.isFailure) return Result.failure(opened.error);

    final pending = await repository.getPending(owner);
    if (pending.isFailure) return Result.failure(pending.error);
    final encoded = jsonEncode(payload);
    for (final open in pending.requireData()) {
      if (open.actionType == type.name &&
          open.sessionId == sessionId &&
          jsonEncode(open.payload) == encoded) {
        return Result.success(open.id);
      }
    }

    if (id != null) {
      final existing = await repository.get(id);
      if (existing.isFailure) return Result.failure(existing.error);
      final status = existing.data?.status;
      if (status == 'executing' || status == 'executed-unconfirmed') {
        return Result.failure(
          'an earlier change of this lesson is still $status; the student has '
          'to check it under Pending Actions first',
        );
      }
    }
    final action = PendingActionModel(
      id: id ?? IdGenerator.generate(tool),
      studentId: owner,
      actionType: type.name,
      topicTitle: title,
      sessionId: sessionId,
      payload: payload,
    );
    final created = await repository.create(action);
    if (created.isFailure) return Result.failure(created.error);
    return Result.success(action.id);
  }
}

/// An agent tool whose change happens only after the student's tap (#166).
///
/// [execute] is all the agent loop can call, and it does no more than file a
/// proposal. [applyConfirmed] makes the change and is reached only through
/// [applyAccepted], from the accept button of the Planner.
abstract class StudentConfirmedTool extends AgentTool {
  static final Logger _logger = const Logger('StudentConfirmedTool');

  /// The part every description shares, so no tool words it more loosely.
  static const String proposalRule =
      'IMPORTANT: this tool never makes the change itself. It records the '
      'proposal as a pending action that the student must confirm themselves '
      'in the Planner UI (Pending Actions); there is no token you can use to '
      'confirm it yourself. Tell the student what you proposed and where to '
      'confirm it. Never claim the change was made before they did.';

  final PendingProposalBox proposals;

  StudentConfirmedTool({required this.proposals});

  /// Applies the [args] the student accepted.
  ///
  /// `success: true` means the change was made; `partialSuccess` or
  /// `unverified` that something may have been written and must not be run
  /// again. A `message` in a failure is shown to the student, so it has to be
  /// localized; `error` holds the technical reason.
  Future<Map<String, dynamic>> applyConfirmed(Map<String, dynamic> args);

  /// Files [args] as the change to apply when the student accepts.
  ///
  /// [boundTo] holds what the proposal was made for (the active plan, the
  /// start of a lesson); the planner refuses the change once that differs.
  Future<Map<String, dynamic>> propose(
    Map<String, dynamic> args, {
    required String title,
    Map<String, dynamic> boundTo = const {},
    String? sessionId,
    String? id,
    String note = '',
  }) =>
      proposals.propose(
        tool: name,
        type: PendingActionType.toolChange,
        title: title,
        payload: {'tool': name, 'args': args, ...boundTo},
        proposal: args,
        sessionId: sessionId,
        id: id,
        note: note,
      );

  /// Runs the tool change of an accepted [action].
  static Future<Result<ActionExecutionOutcome>> applyAccepted(
    List<AgentTool> tools,
    PendingActionModel action,
  ) async {
    final name = action.payload['tool'];
    final args = action.payload['args'];
    final tool = tools
        .whereType<StudentConfirmedTool>()
        .where((t) => t.name == name)
        .firstOrNull;
    if (tool == null || args is! Map) {
      _logger.w('Action ${action.id} names no applicable tool change: $name');
      return Result.failure(null);
    }
    final result = await tool.applyConfirmed(Map<String, dynamic>.from(args));
    if (result['success'] == true) {
      return Result.success(ActionExecutionOutcome.executed);
    }
    _logger.w('Accepted $name was not applied cleanly: '
        '${result['error'] ?? result['message']}');
    if (result['partialSuccess'] == true || result['unverified'] == true) {
      return Result.success(ActionExecutionOutcome.executedUnconfirmed);
    }
    return Result.failure(result['message'] as String?);
  }
}
