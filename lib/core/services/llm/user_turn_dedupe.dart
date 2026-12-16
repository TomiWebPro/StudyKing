/// Removes the current user turn from a history snapshot that already
/// contains it.
///
/// Callers that persist the user message before building the history
/// (mentor, conversation, quick guide) pass both that history and the same
/// message to the LLM. Every request assembly appends the message after the
/// history entries, so without this the model receives the turn twice (extra
/// tokens, ambiguous turn structure).
///
/// The current turn is the most recent user entry, possibly followed only by
/// system notices (e.g. an exercise evaluation appended after the student
/// answer). Scans from the end past those notices and removes that entry when
/// its content equals [currentMessage]. Anything else stops the scan:
/// an identical message from an earlier turn is separated from the end by an
/// assistant reply, so it is never mistaken for the current one even when
/// this runs twice on nested seams (AgentLoop, then LlmService).
/// Removes at most one entry and never mutates [history].
List<Map<String, String>> withoutRepeatedUserTurn(
  List<Map<String, String>> history,
  String currentMessage,
) {
  final deduped = List<Map<String, String>>.from(history);
  for (var i = deduped.length - 1; i >= 0; i--) {
    final role = deduped[i]['role'];
    if (role == 'system') continue;
    if (role == 'user' && deduped[i]['content'] == currentMessage) {
      deduped.removeAt(i);
    }
    break;
  }
  return deduped;
}
