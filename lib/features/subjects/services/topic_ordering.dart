import 'package:studyking/core/data/models/topic_model.dart';

/// Pure ordering helpers for the subject topics list (#2472).
///
/// The list renders as parent-then-descendants groups, so sibling groups can
/// never interleave, and a drag only changes the order *within* one
/// [Topic.parentId] group. Persisting a per-group `sortOrder` then round-trips
/// across reloads; a flat sort/assignment silently discarded cross-group
/// drags and interleaved groups (root A, child A1, root B, child A2 rendered
/// as A, A1, B, A2).
class TopicOrdering {
  const TopicOrdering._();

  /// The group [topic] is ordered in: its parent id, or `null` (root) when it
  /// has no parent or the parent is not present in [knownIds]. A dangling or
  /// cyclic parent reference must never hide a topic from the list.
  static String? groupOf(Topic topic, Set<String> knownIds) {
    final parentId = topic.parentId;
    return parentId != null && knownIds.contains(parentId) ? parentId : null;
  }

  /// Stable sort of one sibling group by persisted [Topic.sortOrder],
  /// preserving the incoming order for ties.
  static List<Topic> sortedSiblings(List<Topic> siblings) {
    final indexed = [
      for (var i = 0; i < siblings.length; i++) (i, siblings[i]),
    ];
    indexed.sort((a, b) {
      final byOrder = a.$2.sortOrder.compareTo(b.$2.sortOrder);
      return byOrder != 0 ? byOrder : a.$1.compareTo(b.$1);
    });
    return [for (final entry in indexed) entry.$2];
  }

  /// Rebuilds [topics] as parent-then-descendants groups.
  ///
  /// With [honourPersistedOrder] (the load path) each sibling group is sorted
  /// by [Topic.sortOrder]. Without it (the post-drag path) the current list
  /// order is kept, so the drop position decides the sibling order.
  static List<Topic> group(
    List<Topic> topics, {
    bool honourPersistedOrder = true,
  }) {
    final knownIds = {for (final topic in topics) topic.id};
    final childrenByGroup = <String?, List<Topic>>{};
    for (final topic in topics) {
      childrenByGroup
          .putIfAbsent(groupOf(topic, knownIds), () => [])
          .add(topic);
    }

    final ordered = <Topic>[];
    void visit(String? groupId) {
      final children = childrenByGroup[groupId];
      if (children == null) return;
      final siblings =
          honourPersistedOrder ? sortedSiblings(children) : children;
      for (final child in siblings) {
        ordered.add(child);
        visit(child.id);
      }
    }

    visit(null);
    // Cycle safety: topics reachable only through a parent cycle are never
    // visited from the roots; append them in their current order instead of
    // dropping them from the list.
    if (ordered.length < topics.length) {
      final emitted = {for (final topic in ordered) topic.id};
      ordered.addAll(topics.where((topic) => !emitted.contains(topic.id)));
    }
    return ordered;
  }

  /// Per-topic `sortOrder` for [ordered]: the index within each
  /// raw-[Topic.parentId] group, so every sibling group is numbered
  /// independently. Keying by the raw parent id (not [groupOf]) preserves
  /// the established per-parent numbering (#716): a topic whose parent is
  /// missing keeps its own numbering group even though [group] displays
  /// it among the roots so it is never hidden.
  static Map<String, int> sortOrdersFor(List<Topic> ordered) {
    final counters = <String?, int>{};
    final orders = <String, int>{};
    for (final topic in ordered) {
      final order = counters[topic.parentId] ?? 0;
      counters[topic.parentId] = order + 1;
      orders[topic.id] = order;
    }
    return orders;
  }
}
