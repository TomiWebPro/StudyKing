import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'curriculum_seed_data.dart';

/// Creates the seed topics and subtopics of [entry] under [subjectId].
///
/// Returns the IDs of every created topic/subtopic in creation order.
///
/// [SeedTopic.subtopics] is recursive, so the hierarchy is created to any
/// depth: each subtopic becomes a [Topic] whose `parentId` is its parent,
/// and after its children exist the parent is written again with their IDs
/// in `childTopicIds` (the field would otherwise stay empty for every
/// seeded topic).
///
/// [TopicRepository.create] catches Hive write errors internally and
/// returns [Result.failure] instead of throwing, so every write result
/// is checked: the first failure aborts the seeding and is propagated
/// as [Result.failure] rather than being masked as success (which
/// would leave the subject referencing topics that were never
/// persisted).
///
/// IDs are generated with [IdGenerator], whose monotonic process-wide
/// counter guarantees uniqueness even when topics are created within
/// the same millisecond (e.g. two subjects seeded back-to-back).
/// Clock-based IDs would collide in that case and, because
/// [TopicRepository.create] saves by ID, silently overwrite each
/// other in the topics box.
Future<Result<List<String>>> createSeedTopics(
  TopicRepository topicRepo,
  String subjectId,
  CurriculumSeedEntry entry,
) async {
  final createdTopicIds = <String>[];
  for (final seedTopic in entry.topics) {
    final created = await _createSeedTopicTree(
      topicRepo: topicRepo,
      subjectId: subjectId,
      seedTopic: seedTopic,
      parentId: null,
    );
    if (created.isFailure) {
      return Result.failure(created.error);
    }
    createdTopicIds.addAll(created.data!);
  }
  return Result.success(createdTopicIds);
}

/// Creates [seedTopic] and its whole subtree, returning the IDs of the
/// created records with the root of the subtree first.
Future<Result<List<String>>> _createSeedTopicTree({
  required TopicRepository topicRepo,
  required String subjectId,
  required SeedTopic seedTopic,
  required String? parentId,
}) async {
  final topicId = IdGenerator.generate('topic');
  final topic = Topic(
    id: topicId,
    subjectId: subjectId,
    title: seedTopic.title,
    description: seedTopic.description,
    syllabusText: seedTopic.syllabusText,
    sortOrder: seedTopic.sortOrder,
    parentId: parentId,
  );
  final created = await topicRepo.create(topic);
  if (created.isFailure) {
    return Result.failure(
      'Failed to create seed topic "$topicId" for subject "$subjectId": ${created.error}',
    );
  }

  final createdIds = <String>[topicId];
  final childIds = <String>[];
  for (final sub in seedTopic.subtopics) {
    final createdSub = await _createSeedTopicTree(
      topicRepo: topicRepo,
      subjectId: subjectId,
      seedTopic: sub,
      parentId: topicId,
    );
    if (createdSub.isFailure) {
      return Result.failure(createdSub.error);
    }
    final subIds = createdSub.data!;
    // Only the direct child is linked from this parent; the deeper
    // descendants are reachable through that child.
    childIds.add(subIds.first);
    createdIds.addAll(subIds);
  }

  if (childIds.isNotEmpty) {
    final linked = await topicRepo.create(
      topic.copyWith(childTopicIds: childIds),
    );
    if (linked.isFailure) {
      return Result.failure(
        'Failed to link subtopics of seed topic "$topicId" for subject "$subjectId": ${linked.error}',
      );
    }
  }

  return Result.success(createdIds);
}
