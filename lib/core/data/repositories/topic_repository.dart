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
    return Result.capture(() async {
      final getAllResult = await getAll();
      final all = getAllResult.data ?? [];
      return all.where((t) => t.parentId == null).toList();
    }, context: 'getRootTopics');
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
