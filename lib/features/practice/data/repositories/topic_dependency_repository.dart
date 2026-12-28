import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/core/errors/result.dart';

/// Persistence for topic prerequisites.
///
/// Extends [Repository] so it attaches lazily to an already-open
/// `topic_dependencies` Hive box (like every other repository) instead of
/// requiring an explicit [init] before any read. Callers such as
/// `SyllabusResolver` construct their dependencies and read immediately;
/// with a `late Box` that read deterministically failed (#2441).
class TopicDependencyRepository extends Repository<TopicDependency> {
  TopicDependencyRepository() : super(boxName: HiveBoxNames.topicDependencies);

  Future<Result<void>> init() => Result.capture(() async {
    await openBox(HiveBoxNames.topicDependencies);
  }, context: 'TopicDependencyRepository.init');

  Future<Result<TopicDependency>> getTopicDependency(String topicId) async {
    // Read-only: a missing dependency returns a transient default and
    // must not be persisted, otherwise every queried id becomes a
    // phantom row in getAllDependencies(). Explicit persistence goes
    // through updateTopicDependency().
    final depResult = await get(topicId);
    if (depResult.isFailure) {
      return Result.failure(depResult.error, errorKind: depResult.errorKind);
    }
    final dep = depResult.data;
    return Result.success(dep ?? TopicDependency(topicId: topicId));
  }

  Future<Result<void>> updateTopicDependency(TopicDependency dependency) =>
      put(dependency.topicId, dependency);

  Future<Result<List<TopicDependency>>> getAllDependencies() => getAll();
}
