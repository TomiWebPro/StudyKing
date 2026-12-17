import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/services/subject_deletion_service.dart';

class _FakeTopicRepository extends TopicRepository {
  final Map<String, Topic> stored;
  bool failOnGetAll = false;
  bool failOnDelete = false;

  _FakeTopicRepository(this.stored);

  @override
  Future<Result<List<Topic>>> getAll() async {
    if (failOnGetAll) return Result.failure('Hive read failed');
    return Result.success(stored.values.toList());
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (failOnDelete) return Result.failure('Hive write failed');
    stored.remove(key);
    return Result.success(null);
  }
}

class _FakeLessonRepository extends LessonRepository {
  final Map<String, Lesson> stored;
  bool failOnGetAll = false;
  bool failOnDelete = false;

  _FakeLessonRepository(this.stored);

  @override
  Future<Result<List<Lesson>>> getAll() async {
    if (failOnGetAll) return Result.failure('Hive read failed');
    return Result.success(stored.values.toList());
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (failOnDelete) return Result.failure('Hive write failed');
    stored.remove(key);
    return Result.success(null);
  }
}

class _FakeQuestionRepository extends QuestionRepository {
  final Map<String, Question> stored;
  bool failOnGetAll = false;
  bool failOnDelete = false;

  _FakeQuestionRepository(this.stored);

  @override
  Future<Result<List<Question>>> getAll() async {
    if (failOnGetAll) return Result.failure('Hive read failed');
    return Result.success(stored.values.toList());
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (failOnDelete) return Result.failure('Hive write failed');
    stored.remove(key);
    return Result.success(null);
  }
}

class _FakeSourceRepository extends SourceRepository {
  final Map<String, Source> stored;
  bool failOnGetAll = false;
  bool failOnDelete = false;

  _FakeSourceRepository(this.stored);

  @override
  Future<Result<List<Source>>> getAll() async {
    if (failOnGetAll) return Result.failure('Hive read failed');
    return Result.success(stored.values.toList());
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (failOnDelete) return Result.failure('Hive write failed');
    stored.remove(key);
    return Result.success(null);
  }
}

class _FakeMasteryStateRepository extends MasteryStateRepository {
  final Map<String, MasteryState> stored;
  bool failOnGetAll = false;
  bool failOnDelete = false;

  _FakeMasteryStateRepository(this.stored);

  @override
  Future<Result<List<MasteryState>>> getAll() async {
    if (failOnGetAll) return Result.failure('Hive read failed');
    return Result.success(stored.values.toList());
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (failOnDelete) return Result.failure('Hive write failed');
    stored.remove(key);
    return Result.success(null);
  }
}

class _FakeSessionRepository extends SessionRepository {
  final Map<String, Session> stored;
  bool failOnGetAll = false;
  bool failOnDelete = false;

  _FakeSessionRepository(this.stored);

  @override
  Future<Result<List<Session>>> getAll() async {
    if (failOnGetAll) return Result.failure('Hive read failed');
    return Result.success(stored.values.toList());
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (failOnDelete) return Result.failure('Hive write failed');
    stored.remove(key);
    return Result.success(null);
  }
}

Subject _subject(String id) => Subject(
      id: id,
      name: 'Subject $id',
      color: '#2196F3',
      createdAt: DateTime(2024, 1, 1),
    );

Topic _topic(String id, String subjectId) => Topic(
      id: id,
      subjectId: subjectId,
      title: 'Topic $id',
      description: '',
      syllabusText: '',
    );

Lesson _lesson(String id, String subjectId) => Lesson(
      id: id,
      subjectId: subjectId,
      title: 'Lesson $id',
      topicId: 'topic-$subjectId',
      createdAt: DateTime(2024, 1, 1),
    );

Question _question(String id, String subjectId) => Question(
      id: id,
      text: 'Question $id',
      type: QuestionType.singleChoice,
      subjectId: subjectId,
      topicId: 'topic-$subjectId',
      createdAt: DateTime(2024, 1, 1),
      updatedAt: DateTime(2024, 1, 1),
    );

Source _source(String id, String subjectId) => Source(
      id: id,
      title: 'Source $id',
      type: SourceType.pdf,
      subjectId: subjectId,
    );

MasteryState _mastery(String topicId, String subjectId) =>
    MasteryState.initial(studentId: 'stu', topicId: topicId, subjectId: subjectId);

Session _session(String id, String subjectId) => Session(
      id: id,
      studentId: 'stu',
      subjectId: subjectId,
      startTime: DateTime(2024, 1, 1),
    );

void main() {
  late Map<String, Topic> topics;
  late Map<String, Lesson> lessons;
  late Map<String, Question> questions;
  late Map<String, Source> sources;
  late Map<String, MasteryState> masteryStates;
  late Map<String, Session> sessions;
  late _FakeTopicRepository topicRepo;
  late _FakeLessonRepository lessonRepo;
  late _FakeQuestionRepository questionRepo;
  late _FakeSourceRepository sourceRepo;
  late _FakeMasteryStateRepository masteryRepo;
  late _FakeSessionRepository sessionRepo;
  late HiveSubjectDeletionService service;

  setUp(() {
    topics = {'t1': _topic('t1', 's1'), 't2': _topic('t2', 's2')};
    lessons = {'l1': _lesson('l1', 's1'), 'l2': _lesson('l2', 's2')};
    questions = {'q1': _question('q1', 's1'), 'q2': _question('q2', 's2')};
    sources = {'src1': _source('src1', 's1'), 'src2': _source('src2', 's2')};
    masteryStates = {
      'stu_t1': _mastery('t1', 's1'),
      'stu_t2': _mastery('t2', 's2'),
    };
    sessions = {'sess1': _session('sess1', 's1'), 'sess2': _session('sess2', 's2')};
    topicRepo = _FakeTopicRepository(topics);
    lessonRepo = _FakeLessonRepository(lessons);
    questionRepo = _FakeQuestionRepository(questions);
    sourceRepo = _FakeSourceRepository(sources);
    masteryRepo = _FakeMasteryStateRepository(masteryStates);
    sessionRepo = _FakeSessionRepository(sessions);
    service = HiveSubjectDeletionService(
      topicRepository: topicRepo,
      lessonRepository: lessonRepo,
      questionRepository: questionRepo,
      sourceRepository: sourceRepo,
      masteryStateRepository: masteryRepo,
      sessionRepository: sessionRepo,
    );
  });

  group('HiveSubjectDeletionService', () {
    test('deletes every dependent record of the subject and keeps others',
        () async {
      final result = await service.deleteDependents(_subject('s1'));

      expect(result.isSuccess, isTrue);
      expect(topics.keys, ['t2']);
      expect(lessons.keys, ['l2']);
      expect(questions.keys, ['q2']);
      expect(sources.keys, ['src2']);
      expect(masteryStates.keys, ['stu_t2']);
      expect(sessions.keys, ['sess2']);
    });

    test('keeps cleaning other types but reports a failed delete', () async {
      lessonRepo.failOnDelete = true;

      final result = await service.deleteDependents(_subject('s1'));

      expect(result.isFailure, isTrue);
      expect(result.error, contains('lessons'));
      // The failing type keeps its record; every other type is still cleaned.
      expect(lessons.keys, ['l1', 'l2']);
      expect(topics.keys, ['t2']);
      expect(questions.keys, ['q2']);
      expect(sessions.keys, ['sess2']);
    });

    test('reports a failed read instead of treating it as nothing to delete',
        () async {
      sourceRepo.failOnGetAll = true;

      final result = await service.deleteDependents(_subject('s1'));

      expect(result.isFailure, isTrue);
      expect(result.error, contains('sources'));
      // The unreadable type is left untouched, the readable ones are cleaned.
      expect(sources.keys, ['src1', 'src2']);
      expect(topics.keys, ['t2']);
    });

    test('nothing to delete is a success', () async {
      topics.clear();
      lessons.clear();
      questions.clear();
      sources.clear();
      masteryStates.clear();
      sessions.clear();

      final result = await service.deleteDependents(_subject('s1'));

      expect(result.isSuccess, isTrue);
    });
  });
}
