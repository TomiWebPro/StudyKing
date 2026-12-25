import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/atomic_box_batch.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/subjects/data/curriculum_seed_data.dart';
import 'package:studyking/features/subjects/data/seed_topic_creator.dart';

/// Hand-written fake that mirrors the Hive-backed topics box: records
/// saved by key overwrite each other (so duplicates are detectable
/// through the stored count), and [failWriteAt] makes the next batch
/// write throw after persisting that many records - the mid-batch Hive
/// write error the atomic batch must roll back.
class _FakeTopicRepository extends TopicRepository {
  final Map<String, Topic> storage = {};
  int? failWriteAt;

  _FakeTopicRepository({this.failWriteAt});

  @override
  AtomicBoxTarget get atomicTarget => _FakeTopicBoxTarget(this);

  @override
  Future<Result<List<Topic>>> getAll() async =>
      Result.success(storage.values.toList());
}

class _FakeTopicBoxTarget implements AtomicBoxTarget {
  _FakeTopicBoxTarget(this.repo);

  final _FakeTopicRepository repo;

  @override
  Map<dynamic, dynamic> readAll() => Map<dynamic, dynamic>.from(repo.storage);

  @override
  Future<void> writeAll(Map<dynamic, dynamic> records) async {
    var written = 0;
    for (final entry in records.entries) {
      if (repo.failWriteAt == written) {
        // Fail only once: the rollback write that follows must succeed.
        repo.failWriteAt = null;
        throw StateError('injected Hive write failure');
      }
      repo.storage[entry.key as String] = entry.value as Topic;
      written++;
    }
  }

  @override
  Future<void> deleteKeys(Iterable<dynamic> keys) async {
    for (final key in keys) {
      repo.storage.remove(key);
    }
  }
}

void main() {
  group('createSeedTopics', () {
    int recordCount(CurriculumSeedEntry entry) => entry.topics
        .fold(0, (sum, topic) => sum + 1 + topic.subtopics.length);

    test('creates every topic and subtopic of a multi-subtopic seed', () async {
      final repo = _FakeTopicRepository();
      final chemistry = findSeedEntry('IB Chemistry')!;

      final result = await createSeedTopics(repo, 'subject-chemistry', chemistry);

      expect(result.isSuccess, isTrue);
      final ids = result.data!;

      // Every seeded topic/subtopic is persisted exactly once.
      expect(ids, hasLength(recordCount(chemistry)));
      expect(repo.storage.length, recordCount(chemistry));
      expect(repo.storage.keys.toSet(), ids.toSet());

      // All generated IDs are distinct and topic-prefixed.
      expect(ids.toSet().length, ids.length);
      for (final id in ids) {
        expect(id.startsWith('topic_'), isTrue);
      }

      // Records are scoped to the subject they were seeded for.
      for (final id in ids) {
        expect(repo.storage[id]!.subjectId, 'subject-chemistry');
      }

      // Subtopics are linked to an existing parent topic of
      // the same subject.
      for (final topic in repo.storage.values) {
        if (topic.parentId != null) {
          expect(repo.storage[topic.parentId], isNotNull);
          expect(repo.storage[topic.parentId]!.subjectId, topic.subjectId);
        }
      }

      // Root topics match the seed titles, in seed order.
      final roots = repo.storage.values
          .where((t) => t.parentId == null)
          .toList()
            ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      expect(roots.map((t) => t.title), chemistry.topics.map((t) => t.title));
    });

    test('creates grandchildren and persists the parent chain at every level',
        () async {
      final repo = _FakeTopicRepository();
      const entry = CurriculumSeedEntry(
        curriculumName: 'Nested',
        topics: [
          SeedTopic(
            title: 'Root',
            subtopics: [
              SeedTopic(
                title: 'Child',
                subtopics: [SeedTopic(title: 'Grandchild')],
              ),
            ],
          ),
        ],
      );

      final result =
          await createSeedTopics(repo, 'subject-nested', entry);

      expect(result.isSuccess, isTrue);
      final ids = result.data!;
      expect(ids, hasLength(3));
      expect(repo.storage, hasLength(3));

      final root = repo.storage.values.singleWhere((t) => t.title == 'Root');
      final child = repo.storage.values.singleWhere((t) => t.title == 'Child');
      final grandchild =
          repo.storage.values.singleWhere((t) => t.title == 'Grandchild');

      // All three levels are persisted with the correct parent chain.
      expect(root.parentId, isNull);
      expect(child.parentId, root.id);
      expect(grandchild.parentId, child.id);

      // The hierarchy has one persisted source of truth (`parentId`); the
      // repository re-derives the childTopicIds mirror on save (#2477) so
      // stored records stay consistent with those links.
      expect(root.childTopicIds, [child.id]);
      expect(child.childTopicIds, [grandchild.id]);
      expect(grandchild.childTopicIds, isEmpty);
      expect(
        repo.storage.values
            .where((t) => t.parentId == root.id)
            .map((t) => t.id),
        [child.id],
      );
      expect(
        repo.storage.values
            .where((t) => t.parentId == child.id)
            .map((t) => t.id),
        [grandchild.id],
      );

      // Deterministic path ids, depth-first creation order from the root.
      expect(ids, [root.id, child.id, grandchild.id]);
      expect(root.id, 'topic_subject-nested_0');
      expect(child.id, 'topic_subject-nested_0_0');
      expect(grandchild.id, 'topic_subject-nested_0_0_0');
    });

    test('gives concurrently seeded subjects unique IDs', () async {
      final repo = _FakeTopicRepository();
      final entry = findSeedEntry('IB Physics')!;

      // Seed several subjects concurrently, the way two
      // subjects seeded back-to-back on a fast device run.
      // IDs embed the subject id, so records of different
      // subjects never overwrite each other even when the
      // clock does not move between the calls.
      const subjects = 10;
      final results = await Future.wait(
        List.generate(
          subjects,
          (i) => createSeedTopics(repo, 'subject-$i', entry),
        ),
      );

      for (final result in results) {
        expect(result.isSuccess, isTrue);
      }
      final allIds = results.expand((result) => result.data!).toList();
      final expectedTotal = subjects * recordCount(entry);

      // Every seeded record is persisted exactly once —
      // colliding IDs would have overwritten earlier records.
      expect(allIds, hasLength(expectedTotal));
      expect(repo.storage.length, expectedTotal);
      expect(repo.storage.keys.toSet(), allIds.toSet());

      // All generated IDs are distinct.
      expect(allIds.toSet().length, allIds.length);

      // Each subject's records are scoped to its own ID.
      for (var i = 0; i < subjects; i++) {
        final subjectIds = results[i].data!;
        expect(subjectIds, hasLength(recordCount(entry)));
        for (final id in subjectIds) {
          expect(repo.storage[id]!.subjectId, 'subject-$i');
        }
      }
    });

    test('seeding the same subject twice creates no duplicates', () async {
      final repo = _FakeTopicRepository();
      final chemistry = findSeedEntry('IB Chemistry')!;

      final first = await createSeedTopics(repo, 'subject-chemistry', chemistry);
      final boxAfterFirst = {
        for (final entry in repo.storage.entries) entry.key: entry.value.toJson(),
      };
      final second = await createSeedTopics(repo, 'subject-chemistry', chemistry);

      expect(first.isSuccess, isTrue);
      expect(second.isSuccess, isTrue);
      // Same deterministic IDs, so the second run is a pure overwrite.
      expect(second.data, first.data);
      expect(
        {for (final entry in repo.storage.entries) entry.key: entry.value.toJson()},
        boxAfterFirst,
      );
    });

    test('propagates failure and persists nothing when the first topic write fails', () async {
      final repo = _FakeTopicRepository(failWriteAt: 0);
      final chemistry = findSeedEntry('IB Chemistry')!;

      final result = await createSeedTopics(repo, 'subject-chemistry', chemistry);

      // The write failure is propagated, not masked as success.
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(repo.storage, isEmpty);
    });

    test('rolls back every topic when a subtopic write fails mid-batch', () async {
      // Fail on the second record: the root topic was already written
      // when the subtopic write throws.
      final repo = _FakeTopicRepository(failWriteAt: 1);
      final chemistry = findSeedEntry('IB Chemistry')!;

      final result = await createSeedTopics(repo, 'subject-chemistry', chemistry);

      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      // The batch rolled the partial write back: no orphan root topic.
      expect(repo.storage, isEmpty);
    });

    test('a failed re-seed restores the topics of the first successful run', () async {
      final repo = _FakeTopicRepository();
      final chemistry = findSeedEntry('IB Chemistry')!;
      final first = await createSeedTopics(repo, 'subject-chemistry', chemistry);
      expect(first.isSuccess, isTrue);
      // Sentinel titles prove the rollback restores content, not just keys:
      // the re-seed would overwrite them with the seed titles.
      for (final id in repo.storage.keys.toList()) {
        repo.storage[id] = repo.storage[id]!.copyWith(title: 'sentinel $id');
      }
      final before = {
        for (final entry in repo.storage.entries) entry.key: entry.value.toJson(),
      };

      // Re-seed (overwrite) and fail after two records were written.
      repo.failWriteAt = 2;
      final retry = await createSeedTopics(repo, 'subject-chemistry', chemistry);

      expect(retry.isFailure, isTrue);
      expect(
        {for (final entry in repo.storage.entries) entry.key: entry.value.toJson()},
        before,
      );
    });
  });
}
