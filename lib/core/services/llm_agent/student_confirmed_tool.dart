import 'package:studyking/core/services/llm_agent/agent_tool.dart';

/// Files what a tool proposes for the student to accept (#166).
///
/// The planner implements it on its pending actions.
abstract interface class ProposalBox {
  /// Files a proposal of [tool] and returns the tool result for the model.
  ///
  /// A proposal under a fixed [id] replaces the open one of that id. [note] is
  /// added to what the model is told.
  Future<Map<String, dynamic>> propose({
    required String tool,
    required String title,
    required Map<String, dynamic> payload,
    required Map<String, dynamic> proposal,
    String? sessionId,
    String? id,
    String note = '',
  });
}

/// An agent tool whose change happens only after the student's tap (#166).
///
/// [execute] is all the agent loop can call, and it does no more than file a
/// proposal. [applyConfirmed] makes the change and is reached only from the
/// accept button of the Planner.
abstract class StudentConfirmedTool extends AgentTool {
  /// The part every description shares, so no tool words it more loosely.
  static const String proposalRule =
      'IMPORTANT: this tool never makes the change itself. It records the '
      'proposal as a pending action that the student must confirm themselves '
      'in the Planner UI (Pending Actions); there is no token you can use to '
      'confirm it yourself. Tell the student what you proposed and where to '
      'confirm it. Never claim the change was made before they did.';

  final ProposalBox proposals;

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
        title: title,
        payload: {'tool': name, 'args': args, ...boundTo},
        proposal: args,
        sessionId: sessionId,
        id: id,
        note: note,
      );
}
