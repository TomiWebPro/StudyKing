import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/practice/data/repositories/topic_dependency_repository.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/services/topic_deletion_service.dart';

class _Topics extends TopicRepository {
  final rows = <String, Topic>{};
  bool failRead = false;
  bool failDelete = false;

  @override
  Future<Result<List<Topic>>> getAll() async => failRead
      ? Result.failure('topics unreadable')
      : Result.success(rows.values.toList());

  @override
  Future<Result<void>> putAllAtomically(List<Topic> topics) async {
    rows.addAll({for (final topic in topics) topic.id: topic});
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (failDelete) return Result.failure('topic delete failed');
    rows.remove(key);
    return Result.success(null);
  }
}

class _Dependencies extends TopicDependencyRepository {
  final rows = <String, TopicDependency>{};
  bool failRead = false;
  bool throwOnDelete = false;

  /// Row whose next update fails once.
  String? failUpdateOnce;

  @override
  Future<Result<List<TopicDependency>>> getAllDependencies() async => failRead
      ? Result.failure('dependencies unreadable')
      : Result.success(rows.values.toList());

  @override
  Future<Result<void>> updateTopicDependency(TopicDependency row) async {
    if (failUpdateOnce == row.topicId) {
      failUpdateOnce = null;
      return Result.failure('update failed');
    }
    rows[row.topicId] = row;
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (throwOnDelete) throw StateError('box closed');
    rows.remove(key);
    return Result.success(null);
  }
}

class _Subjects extends SubjectRepository {
  final rows = <String, Subject>{};
  bool failUnlink = false;

  @override
  Future<Result<Subject?>> get(String key) async => Result.success(rows[key]);

  @override
  Future<Result<void>> removeTopicFromSubject(
    String subjectId,
    String topicId,
  ) async {
    if (failUnlink) return Result.failure('unlink failed');
    final subject = rows[subjectId]!;
    rows[subjectId] = subject.copyWith(
      topicIds: subject.topicIds.where((id) => id != topicId).toList(),
    );
    return Result.success(null);
  }
}

Topic _topic(String id, {String? parentId, List<String> children = const []}) =>
    Topic(
      id: id,
      subjectId: 'math',
      title: id,
      description: '',
      syllabusText: '',
      parentId: parentId,
      childTopicIds: children,
    );

void main() {
  late _Topics topics;
  late _Dependencies dependencies;
  late _Subjects subjects;

  // root > middle > leaf; later builds on middle.
  setUp(() {
    topics = _Topics()
      ..rows.addAll({
        'root': _topic('root', children: ['middle']),
        'middle': _topic('middle', parentId: 'root', children: ['leaf']),
        'leaf': _topic('leaf', parentId: 'middle'),
        'later': _topic('later'),
      });
    dependencies = _Dependencies()
      ..rows.addAll({
        'root': TopicDependency(topicId: 'root', downstreamTopics: ['middle']),
        'middle': TopicDependency(
          topicId: 'middle',
          parentTopicId: 'root',
          downstreamTopics: ['later'],
        ),
        'leaf': TopicDependency(topicId: 'leaf', parentTopicId: 'middle'),
        'later': TopicDependency(topicId: 'later', prerequisites: ['middle']),
      });
    subjects = _Subjects()
      ..rows['math'] = Subject(
        id: 'math',
        name: 'Math',
        topicIds: ['root', 'middle', 'leaf', 'later'],
      );
  });

  Future<Result<void>> delete() => TopicDeletionService(
        topics: topics,
        dependencies: dependencies,
        subjects: subjects,
      ).deleteTopic(topics.rows['middle']!, subjectId: 'math');

  // Everything the deletion may touch, as comparable text.
  Map<String, String> state() => {
        for (final topic in topics.rows.values)
          'topic ${topic.id}': '${topic.parentId} ${topic.childTopicIds}',
        for (final row in dependencies.rows.values)
          'row ${row.topicId}': '${row.parentTopicId} ${row.prerequisites} '
              '${row.downstreamTopics}',
        'subject': '${subjects.rows['math']?.topicIds}',
      };

  test('removes the topic from all three stores', () async {
    final result = await delete();

    expect(result.isSuccess, isTrue);
    expect(state(), {
      'topic root': 'null [leaf]',
      'topic leaf': 'root []',
      'topic later': 'null []',
      'row root': 'null [] []',
      'row leaf': 'root [] []',
      'row later': 'null [] []',
      'subject': '[root, leaf, later]',
    });
  });

  final failures = <String, void Function()>{
    'the subject unlink': () => subjects.failUnlink = true,
    'a dependent row': () => dependencies.failUpdateOnce = 'later',
    'the dependency row (thrown)': () => dependencies.throwOnDelete = true,
    'the topic itself': () => topics.failDelete = true,
    'the topic read': () => topics.failRead = true,
    'the dependency read': () => dependencies.failRead = true,
  };
  for (final MapEntry(key: name, value: arrange) in failures.entries) {
    test('restores everything when $name fails (#2245)', () async {
      final before = state();
      arrange();

      final result = await delete();

      expect(result.isFailure, isTrue);
      expect(state(), before);
    });
  }

  test('a topic of a missing subject can still be deleted', () async {
    subjects.rows.clear();

    final result = await delete();

    expect(result.isSuccess, isTrue);
    expect(topics.rows, isNot(contains('middle')));
  });
}
