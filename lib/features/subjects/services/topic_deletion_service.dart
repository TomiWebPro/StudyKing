import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/practice/data/repositories/topic_dependency_repository.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';

/// Deletes a topic together with everything that names it: its children's
/// parent link, its dependency row, the rows of topics that depend on it and
/// the subject's topic list (#2245).
///
/// These live in three stores without a shared transaction. All of them are
/// read before the first write, and a failed step puts back what the earlier
/// steps changed, so the student never keeps a half-deleted topic.
class TopicDeletionService {
  static final Logger _logger = const Logger('TopicDeletionService');

  final TopicRepository _topics;
  final TopicDependencyRepository _dependencies;
  final SubjectRepository _subjects;

  TopicDeletionService({
    required TopicRepository topics,
    required TopicDependencyRepository dependencies,
    required SubjectRepository subjects,
  })  : _topics = topics,
        _dependencies = dependencies,
        _subjects = subjects;

  /// Deletes [topic] from [subjectId]. On failure the first error is
  /// returned and the stores hold what they held before.
  Future<Result<void>> deleteTopic(
    Topic topic, {
    required String subjectId,
  }) async {
    final topics = await _topics.getAll();
    if (topics.isFailure) return Result.propagate(topics);
    final dependencies = await _dependencies.getAllDependencies();
    if (dependencies.isFailure) return Result.propagate(dependencies);
    final subject = await _subjects.get(subjectId);
    if (subject.isFailure) return Result.propagate(subject);

    final children =
        topics.data!.where((other) => other.parentId == topic.id).toList();
    final undo = <Future<Result<void>> Function()>[
      () => _topics.saveAllWithHierarchy([topic, ...children]),
    ];
    var result = await _attempt(() => _topics.deleteWithHierarchy(topic));

    for (final row in dependencies.data!) {
      if (result.isFailure) break;
      final Future<Result<void>> Function() write;
      if (row.topicId == topic.id) {
        write = () => _dependencies.delete(topic.id);
      } else {
        final scrubbed = _without(row, topic);
        if (scrubbed == null) continue;
        write = () => _dependencies.updateTopicDependency(scrubbed);
      }
      undo.add(() => _dependencies.updateTopicDependency(row));
      result = await _attempt(write);
    }

    // The unlink comes last and either applies as a whole or not at all, so
    // it needs no undo step of its own.
    if (result.isSuccess && subject.data != null) {
      result = await _attempt(
        () => _subjects.removeTopicFromSubject(subjectId, topic.id),
      );
    }

    if (result.isFailure) {
      _logger.w(
        'Failed to delete topic ${topic.id}, restoring it: ${result.error}',
      );
      for (final step in undo.reversed) {
        final restored = await _attempt(step);
        if (restored.isFailure) {
          _logger.w(
            'Failed to restore part of topic ${topic.id}: ${restored.error}',
          );
        }
      }
    }
    return result;
  }

  /// Runs [step], turning a thrown error into a failure so that the steps
  /// before it are still undone.
  static Future<Result<void>> _attempt(
    Future<Result<void>> Function() step,
  ) async {
    try {
      return await step();
    } catch (e, stackTrace) {
      _logger.w('A topic deletion step threw', e, stackTrace);
      return Result.failure(e.toString());
    }
  }

  /// [row] without its references to [topic], or null when it has none.
  static TopicDependency? _without(TopicDependency row, Topic topic) {
    final isChild = row.parentTopicId == topic.id;
    if (!isChild &&
        !row.prerequisites.contains(topic.id) &&
        !row.downstreamTopics.contains(topic.id)) {
      return null;
    }
    return row.copyWith(
      prerequisites: row.prerequisites.where((id) => id != topic.id).toList(),
      downstreamTopics:
          row.downstreamTopics.where((id) => id != topic.id).toList(),
      parentTopicId: isChild ? topic.parentId : row.parentTopicId,
      clearParentTopicId: isChild && topic.parentId == null,
    );
  }
}
