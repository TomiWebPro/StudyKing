# Seed topic/subtopic IDs collide when created in the same millisecond (Hive overwrite)
Status: claimed by opencode-agent at 2026-10-12T00:17:15Z

**Severity:** minor
**Affected area:** Subjects onboarding — `lib/features/subjects/presentation/subject_selection_screen.dart` (seed topic creation)
**Reported by:** codebase audit

## Description

Seed topics and subtopics are keyed by millisecond timestamp plus a counter that does not uniquely identify subtopics:

```dart
for (final seedTopic in seedEntry.topics) {
  final topicId = 'topic_${DateTime.now().millisecondsSinceEpoch}_${createdTopicIds.length}';
  ...
  createdTopicIds.add(topicId);
  for (var i = 0; i < seedTopic.subtopics.length; i++) {
    final sub = seedTopic.subtopics[i];
    final subId = 'topic_${DateTime.now().millisecondsSinceEpoch}_${createdTopicIds.length}';
```

Two defects:
1. The suffix `_${createdTopicIds.length}` resets to `_0` for each new subject, so two subjects seeded within the same millisecond produce identical topic IDs (`topic_<ts>_0`).
2. Subtopic IDs use `createdTopicIds.length` (the count of *topics*, not subtopics), so multiple subtopics created within the same millisecond all receive the **same** ID — e.g. one topic with three subtopics created in one millisecond yields `topic_<ts>_1`, `topic_<ts>_1`, `topic_<ts>_1`.

Because `TopicRepository.create` saves by ID (`save(topic.id, topic)`), colliding IDs silently overwrite previously created topics/subtopics — data loss on fast devices / seeds.

## Steps to reproduce

1. Create two subjects from seed templates in rapid succession (same millisecond), or a seed whose topic has ≥2 subtopics generated within one millisecond.
2. Inspect the topics box (`HiveBoxNames.topics`).

**Expected vs Actual**

- **Expected:** every created topic/subtopic gets a unique ID; the box contains one record per seeded topic/subtopic.
- **Actual:** same-millisecond creations share IDs; later `create` calls overwrite earlier records, losing topics/subtopics.

## Code analysis

- `lib/features/subjects/presentation/subject_selection_screen.dart:114` — topicId suffix `_${createdTopicIds.length}` resets per subject.
- `lib/features/subjects/presentation/subject_selection_screen.dart:128` — subId suffix reuses `createdTopicIds.length` (topic count) for every subtopic, so same-millisecond subtopics collide.
- `lib/core/data/repository.dart:84-90` (`save`) — Hive `put` by key: equal keys overwrite.
- Contrast with `lib/core/utils/id_generator.dart:4-7` (`IdGenerator.generate`) which appends a monotonic process-wide counter to guarantee uniqueness.

## Suggested approach

Use `IdGenerator.generate('topic')` for both topics and subtopics (or maintain a per-creation-loop subtopic counter appended to a per-topic prefix). Add a unit test that seeds two subjects and a multi-subtopic topic and asserts all generated IDs are distinct and the box contains every seeded record.
