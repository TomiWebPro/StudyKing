import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/atomic_box_batch.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/data_failure.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

class TopicRepository extends Repository<Topic> {
  static final Logger _logger = const Logger('TopicRepository');

  TopicRepository() : super(boxName: HiveBoxNames.topics);

  Future<Result<void>> init() async {
    try {
      await openBox(HiveBoxNames.topics);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to initialize topics box', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageInit,
        params: {'box': HiveBoxNames.topics},
        technicalDetail: e.toString(),
      ));
    }
  }

  Future<Result<void>> create(Topic topic) async {
    return super.put(topic.id, topic);
  }

  /// The topics box as an [AtomicBoxTarget] for all-or-nothing writes.
  ///
  /// Overridable so tests can inject a failing target and verify that a
  /// failed batch is rolled back instead of leaving a partial tree.
  @protected
  AtomicBoxTarget get atomicTarget => _TopicBoxTarget(box);

  /// Writes [topics] to the topics box as one atomic batch.
  ///
  /// Unlike [create] (one put at a time), a write failure restores the box
  /// to its state before the call, so a retry never observes a half-written
  /// set of topics. When the box is not open the state error is surfaced as
  /// [Result.failure] instead of escaping as an exception.
  Future<Result<void>> putAllAtomically(List<Topic> topics) async {
    try {
      final target = atomicTarget;
      final records = <String, Topic>{
        for (final topic in topics) topic.id: topic,
      };
      final failure = await runAtomicBoxBatch([
        AtomicBoxStep(
          HiveBoxNames.topics,
          target,
          () => target.writeAll(records),
        ),
      ]);
      if (failure != null) {
        // runAtomicBoxBatch already logged the underlying write error.
        return Result.dataFailure(DataFailure(
          DataFailureCode.storagePut,
          technicalDetail: failure.message,
        ));
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to prepare the topics box for an atomic write', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storagePut,
        technicalDetail: e.toString(),
      ));
    }
  }

  /// The stored [Topic.childTopicIds] lists that disagree with the
  /// `parentId` links of [topics], re-derived from those links.
  ///
  /// `parentId` is the single source of truth for the topic tree;
  /// `childTopicIds` is only a denormalized mirror kept for Hive
  /// compatibility and dependency mapping. Deriving the mirror in one place
  /// stops every writer (edit dialog, delete cleanup, seeding, ...) from
  /// hand-maintaining it and silently diverging.
  static List<Topic> _repairedHierarchy(Iterable<Topic> topics) {
    final byId = {for (final topic in topics) topic.id: topic};
    final childrenByParent = <String, List<Topic>>{};
    for (final topic in byId.values) {
      final parentId = topic.parentId;
      if (parentId == null || parentId.isEmpty) continue;
      childrenByParent.putIfAbsent(parentId, () => <Topic>[]).add(topic);
    }
    final repaired = <Topic>[];
    for (final topic in byId.values) {
      final children = childrenByParent[topic.id] ?? const <Topic>[];
      final desired = [for (final child in children) child.id]
        ..sort((a, b) {
          final bySortOrder =
              byId[a]!.sortOrder.compareTo(byId[b]!.sortOrder);
          return bySortOrder != 0 ? bySortOrder : a.compareTo(b);
        });
      if (listEquals(desired, topic.childTopicIds)) continue;
      repaired.add(topic.copyWith(childTopicIds: desired));
    }
    return repaired;
  }

  /// Persists [topic] and repairs the hierarchy mirror in one atomic batch.
  ///
  /// Callers may omit [Topic.childTopicIds] entirely: the mirror of every
  /// affected topic is re-derived from `parentId` instead of being trusted
  /// from the caller.
  Future<Result<void>> saveWithHierarchy(Topic topic) =>
      saveAllWithHierarchy([topic]);

  /// Persists [topics] as one atomic batch and repairs every stored
  /// hierarchy mirror that disagrees with the `parentId` links.
  Future<Result<void>> saveAllWithHierarchy(List<Topic> topics) async {
    final allResult = await getAll();
    if (allResult.isFailure) return Result.propagate(allResult);
    final merged = <String, Topic>{
      for (final topic in allResult.data ?? const <Topic>[]) topic.id: topic,
      for (final topic in topics) topic.id: topic,
    };
    final repaired = {for (final t in _repairedHierarchy(merged.values)) t.id: t};
    // Always persist the requested topics (using the repaired mirror when
    // one was computed) plus any stored topic whose mirror was repaired.
    final writes = <String, Topic>{
      for (final topic in topics) topic.id: repaired[topic.id] ?? topic,
      for (final entry in repaired.entries) entry.key: entry.value,
    };
    if (writes.isEmpty) return Result.success(null);
    return putAllAtomically(writes.values.toList());
  }

  /// Deletes [topic], re-parents its children onto its own parent and repairs
  /// the hierarchy mirror of every affected topic.
  ///
  /// The children are written before the delete so a failed delete can be
  /// retried without ever leaving a dangling `parentId`.
  Future<Result<void>> deleteWithHierarchy(Topic topic) async {
    final allResult = await getAll();
    if (allResult.isFailure) return Result.propagate(allResult);
    final remaining = <String, Topic>{};
    final writes = <String, Topic>{};
    for (final other in allResult.data ?? const <Topic>[]) {
      if (other.id == topic.id) continue;
      if (other.parentId == topic.id) {
        final reparented = other.copyWith(
          parentId: topic.parentId,
          clearParentId: topic.parentId == null,
        );
        remaining[other.id] = reparented;
        writes[other.id] = reparented;
      } else {
        remaining[other.id] = other;
      }
    }
    for (final repaired in _repairedHierarchy(remaining.values)) {
      writes[repaired.id] = repaired;
    }
    if (writes.isNotEmpty) {
      final writeResult = await putAllAtomically(writes.values.toList());
      if (writeResult.isFailure) return writeResult;
    }
    return delete(topic.id);
  }

  Future<Result<List<Topic>>> getBySubject(String subjectId) async {
    return Result.captureSync(
      () => filterBy((t) => t.subjectId, subjectId),
      context: 'getBySubject',
    );
  }

  Future<Result<List<Topic>>> getByParent(String parentId) async {
    return Result.captureSync(
      () => filterBy((t) => t.parentId, parentId),
      context: 'getByParent',
    );
  }

  Future<Result<List<Topic>>> getRootTopics() async {
    final getAllResult = await getAll();
    if (getAllResult.isFailure) {
      _logger.w(
        'Failed to load topics for root lookup (read failure, not an empty list)',
        getAllResult.error,
      );
      return Result.propagate(getAllResult);
    }
    final all = getAllResult.data ?? [];
    return Result.success(all.where((t) => t.parentId == null).toList());
  }

  Future<Result<void>> addParent(Topic topic, String parentId) async {
    try {
      final getResult = await get(parentId);
      if (getResult.isFailure) return Result.propagate(getResult);
      final parent = getResult.data;
      if (parent == null) {
        return Result.dataFailure(DataFailure(
          DataFailureCode.parentTopicNotFound,
          params: {'parentId': parentId},
        ));
      }
      return await create(
        topic.copyWith(parentId: parentId, subjectId: parent.subjectId),
      );
    } catch (e) {
      _logger.w('Failed to add parent $parentId to topic ${topic.id}', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageGet,
        technicalDetail: e.toString(),
      ));
    }
  }

  Future<Result<Map<String, List<String>>>> getDependencyGraph(
    List<String> topicIds,
    Map<String, List<String>> dependencies,
  ) async {
    return Result.captureSync(() {
      final graph = <String, List<String>>{};
      for (final id in topicIds) {
        graph[id] = dependencies[id] ?? [];
      }
      return graph;
    }, context: 'getDependencyGraph');
  }

  Future<Result<List<String>>> getTopologicalOrder(
    List<String> topicIds,
    Map<String, List<String>> dependencies,
  ) async {
    return Result.captureSync(() {
      final requested = <String>{...topicIds};
      final inDegree = <String, int>{};
      final adj = <String, List<String>>{};

      for (final id in requested) {
        inDegree[id] = 0;
        adj[id] = [];
      }

      for (final entry in dependencies.entries) {
        if (!requested.contains(entry.key)) continue;
        for (final prereq in entry.value) {
          if (!requested.contains(prereq)) continue;
          adj[prereq]!.add(entry.key);
          inDegree[entry.key] = (inDegree[entry.key] ?? 0) + 1;
        }
      }

      final queue = <String>[];
      for (final id in requested) {
        if ((inDegree[id] ?? 0) == 0) {
          queue.add(id);
        }
      }

      final order = <String>[];
      while (queue.isNotEmpty) {
        final node = queue.removeAt(0);
        order.add(node);
        for (final neighbor in adj[node] ?? []) {
          inDegree[neighbor] = (inDegree[neighbor] ?? 1) - 1;
          if ((inDegree[neighbor] ?? 0) == 0) {
            queue.add(neighbor);
          }
        }
      }

      return order;
    }, context: 'getTopologicalOrder');
  }

  Future<Result<List<String>>> getDownstreamTopicIds(
    String topicId,
    Map<String, List<String>> dependencies,
  ) async {
    return Result.captureSync(() {
      // Seed with the start topic so a dependency cycle back to it does not
      // report the start topic as its own downstream.
      final visited = <String>{topicId};
      final downstream = <String>[];

      void dfs(String current) {
        for (final entry in dependencies.entries) {
          if (entry.value.contains(current) && !visited.contains(entry.key)) {
            visited.add(entry.key);
            downstream.add(entry.key);
            dfs(entry.key);
          }
        }
      }

      dfs(topicId);
      return downstream;
    }, context: 'getDownstreamTopicIds');
  }
}

/// [AtomicBoxTarget] over the real topics box: the thin adapter
/// [runAtomicBoxBatch] needs to snapshot, restore and write Hive records.
class _TopicBoxTarget implements AtomicBoxTarget {
  const _TopicBoxTarget(this._box);

  final Box<Topic> _box;

  @override
  Map<dynamic, dynamic> readAll() => Map<dynamic, dynamic>.from(_box.toMap());

  @override
  Future<void> writeAll(Map<dynamic, dynamic> records) async {
    await _box.putAll(Map<dynamic, Topic>.from(records));
  }

  @override
  Future<void> deleteKeys(Iterable<dynamic> keys) async {
    await _box.deleteAll(keys.toList());
  }
}
