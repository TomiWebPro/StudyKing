import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';

/// Read-only prerequisite graph used to refuse dependency cycles before a
/// [TopicDependency] row is persisted.
///
/// Edges are collected from both sides of every row (`prerequisites` and the
/// mirrored `downstreamTopics`) so a half-written row can never hide a cycle.
/// A row `A.prerequisites = [B]` and a row `B.downstreamTopics = [A]` both
/// mean "A depends on B".
class TopicDependencyGraph {
  final Map<String, Set<String>> _dependsOn;

  TopicDependencyGraph(Iterable<TopicDependency> dependencies)
      : _dependsOn = _buildEdges(dependencies);

  static Map<String, Set<String>> _buildEdges(
      Iterable<TopicDependency> dependencies) {
    final edges = <String, Set<String>>{};
    for (final dependency in dependencies) {
      for (final prerequisite in dependency.prerequisites) {
        edges
            .putIfAbsent(dependency.topicId, () => <String>{})
            .add(prerequisite);
      }
      for (final downstream in dependency.downstreamTopics) {
        // `downstream` is listed under this topic, so it depends on it.
        edges
            .putIfAbsent(downstream, () => <String>{})
            .add(dependency.topicId);
      }
    }
    return edges;
  }

  /// Every id [topicId] transitively depends on.
  Set<String> dependenciesOf(String topicId) {
    final visited = <String>{};
    final pending = <String>[...?_dependsOn[topicId]];
    while (pending.isNotEmpty) {
      final id = pending.removeLast();
      if (!visited.add(id)) continue;
      pending.addAll(_dependsOn[id] ?? const <String>{});
    }
    return visited;
  }

  /// The subset of [candidateIds] that would close a cycle if made
  /// prerequisites of [topicId], i.e. the ones that already depend on it
  /// directly or transitively. [topicId] itself is always included.
  Set<String> cycleClosingPrerequisites(
      String topicId, Iterable<String> candidateIds) {
    return {
      for (final candidate in candidateIds)
        if (candidate == topicId ||
            dependenciesOf(candidate).contains(topicId))
          candidate,
    };
  }
}
