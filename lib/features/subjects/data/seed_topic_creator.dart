import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'curriculum_seed_data.dart';

/// Creates the seed topics and subtopics of [entry] under [subjectId].
///
/// Returns the IDs of every seeded topic/subtopic in seed order.
///
/// [SeedTopic.subtopics] is recursive, so the hierarchy is created to any
/// depth. Each topic stores only its `parentId`: the hierarchy has exactly one
/// persisted source of truth and children are read back with
/// [TopicRepository.getByParent] (the `childTopicIds` mirror is deliberately
/// not written by seeding).
///
/// IDs are deterministic path ids: `topic_<subjectId>_<topicIndex>` for a
/// root topic, `topic_<subjectId>_<topicIndex>_<subtopicIndex>` for its
/// subtopics, and one more `_<index>` segment per deeper level. Seeding the
/// same curriculum twice for one subject therefore overwrites the same
/// records instead of duplicating the tree (the topics box size is unchanged
/// on a re-run), while different subjects keep distinct IDs. Display titles
/// are deliberately not part of the id: a rename or locale switch must not
/// re-duplicate the tree.
///
/// The whole tree is built in memory first and persisted through
/// [TopicRepository.saveAllWithHierarchy], so a failure at any record
/// leaves the topics box exactly as it was before the call, and the
/// `childTopicIds` mirror is derived from the `parentId` links instead of
/// being hand-maintained here.
///
/// Because ids are positional, editing or reordering a seed entry changes
/// the ids of the entries after it: their records are overwritten under
/// the new positions and records of removed entries linger in the box
/// until cleaned up by a migration.
Future<Result<List<String>>> createSeedTopics(
  TopicRepository topicRepo,
  String subjectId,
  CurriculumSeedEntry entry,
) async {
  final topics = <Topic>[];
  for (var topicIndex = 0; topicIndex < entry.topics.length; topicIndex++) {
    _collectSeedTopics(
      topics: topics,
      subjectId: subjectId,
      seedTopic: entry.topics[topicIndex],
      id: 'topic_${subjectId}_$topicIndex',
      parentId: null,
    );
  }

  if (topics.isEmpty) return Result.success(const <String>[]);

  final written = await topicRepo.saveAllWithHierarchy(topics);
  if (written.isFailure) {
    return Result.failure(
      'Failed to seed topics for subject "$subjectId": ${written.error}',
    );
  }
  return Result.success(topics.map((topic) => topic.id).toList());
}

/// Appends [seedTopic] and its whole subtree to [topics] in seed order.
///
/// [id] is the deterministic path id of this topic and [parentId] the id of
/// its parent topic (null for a root). Children get `[id]_<index>` ids, which
/// keeps re-runs idempotent at every depth.
void _collectSeedTopics({
  required List<Topic> topics,
  required String subjectId,
  required SeedTopic seedTopic,
  required String id,
  required String? parentId,
}) {
  topics.add(
    Topic(
      id: id,
      subjectId: subjectId,
      title: seedTopic.title,
      description: seedTopic.description,
      syllabusText: seedTopic.syllabusText,
      sortOrder: seedTopic.sortOrder,
      parentId: parentId,
    ),
  );

  for (var subIndex = 0; subIndex < seedTopic.subtopics.length; subIndex++) {
    _collectSeedTopics(
      topics: topics,
      subjectId: subjectId,
      seedTopic: seedTopic.subtopics[subIndex],
      id: '${id}_$subIndex',
      parentId: id,
    );
  }
}
