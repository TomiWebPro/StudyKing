import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

class TopicDependencyRepository {
  static final Logger _logger = const Logger('TopicDependencyRepository');
  late Box<TopicDependency> _box;

  Future<Result<void>> init() => Result.capture(() async {
    _box = await HiveInitializer.box<TopicDependency>(
      HiveBoxNames.topicDependencies,
    );
  }, context: 'TopicDependencyRepository.init');

  void attachBox(Box<TopicDependency> box) {
    _box = box;
  }

  Future<Result<TopicDependency>> getTopicDependency(String topicId) async {
    try {
      // Read-only: a missing dependency returns a transient default and
      // must not be persisted, otherwise every queried id becomes a
      // phantom row in getAllDependencies(). Explicit persistence goes
      // through updateTopicDependency().
      final dep = _box.get(topicId);
      return Result.success(dep ?? TopicDependency(topicId: topicId));
    } catch (e) {
      _logger.w('Error getting topic dependency', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> updateTopicDependency(TopicDependency dependency) async {
    try {
      await _box.put(dependency.topicId, dependency);
      return Result.success(null);
    } catch (e) {
      _logger.w('Error updating topic dependency', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> delete(String topicId) async {
    try {
      await _box.delete(topicId);
      return Result.success(null);
    } catch (e) {
      _logger.w('Error deleting topic dependency', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<TopicDependency>>> getAllDependencies() async {
    try {
      return Result.success(_box.values.toList());
    } catch (e) {
      _logger.w('Error getting all dependencies', e);
      return Result.failure(e.toString());
    }
  }
}
