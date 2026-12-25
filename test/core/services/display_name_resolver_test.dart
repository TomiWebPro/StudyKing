import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/display_name_resolver.dart';

/// Hand-written fake: an in-memory topic box with a switchable read failure.
class _FakeTopicRepository extends TopicRepository {
  final Map<String, Topic> topics = {};
  bool failGet = false;

  @override
  Future<Result<Topic?>> get(String key) async {
    if (failGet) {
      return Result.failure(
        'simulated topic box failure',
        errorKind: ResultErrorKind.network,
      );
    }
    return Result.success(topics[key]);
  }
}

Topic _topic(String id, String title) => Topic(
      id: id,
      subjectId: 'subject-1',
      title: title,
      description: '',
      syllabusText: '',
    );

void main() {
  late _FakeTopicRepository repo;
  late DisplayNameResolver resolver;

  setUp(() {
    repo = _FakeTopicRepository();
    resolver = DisplayNameResolver(topicRepository: repo);
  });

  group('topicTitle', () {
    test('returns the stored title for an existing topic', () async {
      repo.topics['topic-1'] = _topic('topic-1', 'Photosynthesis');

      final result = await resolver.topicTitle('topic-1');

      expect(result.isSuccess, isTrue);
      expect(result.data, 'Photosynthesis');
    });

    test('returns a successful null for a missing topic', () async {
      final result = await resolver.topicTitle('missing');

      expect(result.isSuccess, isTrue,
          reason: 'not found is a successful lookup, not a read failure');
      expect(result.data, isNull);
    });

    test('returns a successful null for a blank title', () async {
      repo.topics['topic-1'] = _topic('topic-1', '   ');

      final result = await resolver.topicTitle('topic-1');

      expect(result.isSuccess, isTrue);
      expect(result.data, isNull);
    });

    test('propagates a repository failure instead of reporting not found',
        () async {
      repo.failGet = true;

      final result = await resolver.topicTitle('topic-1');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('simulated topic box failure'));
      expect(result.errorKind, ResultErrorKind.network,
          reason: 'the structured kind is propagated, not flattened');
    });
  });
}
