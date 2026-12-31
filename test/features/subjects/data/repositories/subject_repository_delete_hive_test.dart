import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';

import '../../../../helpers/hive_test_utils.dart';

/// Drives the real cleanup against plain (unencrypted) Hive boxes and lets
/// each failure path be injected without a mocking package.
class _HiveSubjectRepository extends SubjectRepository {
  final Set<String> failToOpen = {};
  final Set<String> failToDelete = {};
  final Set<String> failToUnlink = {};
  bool failSubjectDelete = false;

  /// Holds the topics box back, so a link pauses between reading the subject
  /// and writing it.
  Completer<void>? topicsGate;

  @override
  Future<Box<T>> openSubjectBox<T>(String boxName) async {
    if (boxName == HiveBoxNames.topics) await topicsGate?.future;
    if (failToOpen.contains(boxName)) {
      throw StateError('cannot open $boxName');
    }
    if (Hive.isBoxOpen(boxName)) return Hive.box<T>(boxName);
    return Hive.openBox<T>(boxName);
  }

  @override
  Future<int> deleteMatching<T>(
    Box<T> box,
    bool Function(T value) matches,
  ) {
    if (failToDelete.contains(box.name)) {
      throw StateError('cannot delete in ${box.name}');
    }
    return super.deleteMatching<T>(box, matches);
  }

  @override
  Future<int> unlinkMatching<T>(
    Box<T> box,
    bool Function(T value) matches,
    T Function(T value) unlink,
  ) {
    if (failToUnlink.contains(box.name)) {
      throw StateError('cannot unlink in ${box.name}');
    }
    return super.unlinkMatching<T>(box, matches, unlink);
  }

  @override
  Future<Result<void>> delete(String key) {
    if (failSubjectDelete) {
      return Future.value(Result.failure('subjects box write failed'));
    }
    return super.delete(key);
  }
}

Subject _subject(String id) => Subject(id: id, name: 'Subject $id');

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
      topicId: 'topic-1',
      createdAt: DateTime(2026, 1, 1),
    );

Question _question(String id, String subjectId) => Question(
      id: id,
      text: 'Question $id',
      type: QuestionType.singleChoice,
      subjectId: subjectId,
      topicId: 'topic-1',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

Source _source(String id, String subjectId) => Source(
      id: id,
      title: 'Source $id',
      type: SourceType.pdf,
      subjectId: subjectId,
    );

MasteryState _mastery(String topicId, String subjectId) => MasteryState(
      studentId: 'student-1',
      topicId: topicId,
      subjectId: subjectId,
      lastAttempt: DateTime(2026, 1, 1),
      lastUpdated: DateTime(2026, 1, 1),
    );

Session _session(String id, String? subjectId) => Session(
      id: id,
      studentId: 'student-1',
      subjectId: subjectId,
      startTime: DateTime(2026, 1, 1),
    );

StudentAttempt _attempt(String id, String subjectId) => StudentAttempt(
      id: id,
      studentId: 'student-1',
      questionId: 'question-1',
      subjectId: subjectId,
      timestamp: DateTime(2026, 1, 1),
    );

void main() {
  late String hivePath;
  late _HiveSubjectRepository repository;
  late Box<Subject> subjects;
  late Box<Topic> topics;
  late Box<Lesson> lessons;
  late Box<Question> questions;
  late Box<Source> sources;
  late Box<MasteryState> masteryStates;
  late Box<Session> sessions;
  late Box<StudentAttempt> attempts;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    hivePath = await HiveTestHelper.initHive();
    HiveInitializer.registerAdapters();
  });

  tearDownAll(() async {
    await HiveTestHelper.cleanHive(hivePath);
  });

  setUp(() async {
    repository = _HiveSubjectRepository();
    subjects = await Hive.openBox<Subject>(HiveBoxNames.subjects);
    topics = await Hive.openBox<Topic>(HiveBoxNames.topics);
    lessons = await Hive.openBox<Lesson>(HiveBoxNames.lessons);
    questions = await Hive.openBox<Question>(HiveBoxNames.questions);
    sources = await Hive.openBox<Source>(HiveBoxNames.sources);
    masteryStates = await Hive.openBox<MasteryState>(HiveBoxNames.masteryStates);
    sessions = await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
    attempts = await Hive.openBox<StudentAttempt>(HiveBoxNames.attempts);
    for (final box in <Box<dynamic>>[
      subjects,
      topics,
      lessons,
      questions,
      sources,
      masteryStates,
      sessions,
      attempts,
    ]) {
      await box.clear();
    }
  });

  Future<void> seedSubjectWithDependents() async {
    await subjects.put('s1', _subject('s1'));
    await subjects.put('s2', _subject('s2'));
    await topics.put('t1', _topic('t1', 's1'));
    await topics.put('t2', _topic('t2', 's1'));
    await topics.put('t3', _topic('t3', 's2'));
    await lessons.put('l1', _lesson('l1', 's1'));
    await questions.put('q1', _question('q1', 's1'));
    await sources.put('src1', _source('src1', 's1'));
    await masteryStates.put('m1', _mastery('t1', 's1'));
    await sessions.put('sess1', _session('sess1', 's1'));
    await sessions.put('sess2', _session('sess2', 's2'));
    await sessions.put('sess3', _session('sess3', null));
    await attempts.put('a1', _attempt('a1', 's1'));
    await attempts.put('a2', _attempt('a2', 's2'));
  }

  group('getDependents', () {
    test('counts every store for the subject and ignores other subjects',
        () async {
      await seedSubjectWithDependents();

      final result = await repository.getDependents('s1');

      expect(result.isSuccess, isTrue, reason: result.error);
      final dependents = result.data!;
      expect(dependents.topics, 2);
      expect(dependents.lessons, 1);
      expect(dependents.questions, 1);
      expect(dependents.sources, 1);
      expect(dependents.masteryStates, 1);
      expect(dependents.sessions, 1);
      expect(dependents.attempts, 1);
      expect(dependents.contentTotal, 6);
      expect(dependents.historyTotal, 2);
      expect(dependents.total, 8);
    });

    test('returns zero counts for an unknown subject', () async {
      final result = await repository.getDependents('missing');

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(result.data!.isEmpty, isTrue);
    });

    test('a failed box read is a failure, never zero dependents', () async {
      repository.failToOpen.add(HiveBoxNames.lessons);

      final result = await repository.getDependents('s1');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('cannot open'));
    });
  });

  // Production has several repository instances: the pipeline links topics
  // while the subject screen deletes.
  group('deleting while a topic is linked (#4201)', () {
    test('a link in progress does not bring the subject back', () async {
      await seedSubjectWithDependents();
      await topics.put('new', _topic('new', ''));
      final pipeline = _HiveSubjectRepository();
      final gate = pipeline.topicsGate = Completer<void>();

      final link = pipeline.addTopicToSubject('s1', 'new');
      await pumpEventQueue();
      final delete = repository.deleteSubject('s1');
      await pumpEventQueue();
      gate.complete();
      await link;
      final deleted = await delete;

      expect(deleted.isSuccess, isTrue, reason: deleted.error);
      expect(subjects.get('s1'), isNull);
      expect(topics.values.where((t) => t.subjectId == 's1'), isEmpty);
    });

    test('a link queued behind the delete reports the missing subject',
        () async {
      await seedSubjectWithDependents();
      await topics.put('new', _topic('new', ''));

      final delete = repository.deleteSubject('s1');
      final linked = await _HiveSubjectRepository().addTopicToSubject(
        's1',
        'new',
      );
      await delete;

      expect(linked.isFailure, isTrue);
      expect(linked.error, contains('Subject_not_found'));
      expect(subjects.get('s1'), isNull);
      expect(topics.get('new')!.subjectId, isEmpty);
    });
  });

  group('deleteSubject(cascadeContent)', () {
    test('deletes subject content and unlinks history', () async {
      await seedSubjectWithDependents();

      final result = await repository.deleteSubject('s1');

      expect(result.isSuccess, isTrue, reason: result.error);
      final report = result.data!;
      expect(report.hasFailures, isFalse, reason: report.failures.join('; '));
      expect(report.topicsDeleted, 2);
      expect(report.lessonsDeleted, 1);
      expect(report.questionsDeleted, 1);
      expect(report.sourcesDeleted, 1);
      expect(report.masteryStatesDeleted, 1);
      expect(report.sessionsUnlinked, 1);
      expect(report.attemptsUnlinked, 1);
      expect(report.deletedTotal, 6);
      expect(report.unlinkedTotal, 2);

      // The subject row and every subject-owned content row are gone.
      expect(subjects.get('s1'), isNull);
      expect(topics.get('t1'), isNull);
      expect(topics.get('t2'), isNull);
      expect(lessons.get('l1'), isNull);
      expect(questions.get('q1'), isNull);
      expect(sources.get('src1'), isNull);
      expect(masteryStates.get('m1'), isNull);

      // Other subjects' rows are untouched.
      expect(subjects.get('s2'), isNotNull);
      expect(topics.get('t3'), isNotNull);
      expect(sessions.get('sess2')!.subjectId, 's2');
      expect(attempts.get('a2')!.subjectId, 's2');

      // History survives, only unlinked.
      expect(sessions.get('sess1'), isNotNull);
      expect(sessions.get('sess1')!.subjectId, isNull);
      expect(sessions.get('sess3'), isNotNull);
      expect(attempts.get('a1'), isNotNull);
      expect(attempts.get('a1')!.subjectId, isEmpty);
    });

    test('block policy deletes nothing and carries the counts', () async {
      await seedSubjectWithDependents();

      final result = await repository.deleteSubject(
        's1',
        policy: SubjectDeletePolicy.block,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Subject_delete_blocked'));
      expect(result.error, contains('topics=2'));
      expect(result.error, contains('sessions=1'));
      expect(subjects.get('s1'), isNotNull);
      expect(topics.length, 3);
      expect(lessons.length, 1);
      expect(questions.length, 1);
      expect(sources.length, 1);
      expect(masteryStates.length, 1);
      expect(sessions.get('sess1')!.subjectId, 's1');
      expect(attempts.get('a1')!.subjectId, 's1');
    });

    test('a failed dependent read aborts before deleting the subject',
        () async {
      await seedSubjectWithDependents();
      repository.failToOpen.add(HiveBoxNames.sources);

      final result = await repository.deleteSubject('s1');

      expect(result.isFailure, isTrue);
      expect(subjects.get('s1'), isNotNull);
      expect(topics.get('t1'), isNotNull);
    });

    test('a failed subject delete leaves every dependent untouched',
        () async {
      await seedSubjectWithDependents();
      repository.failSubjectDelete = true;

      final result = await repository.deleteSubject('s1');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('subjects box write failed'));
      expect(subjects.get('s1'), isNotNull);
      expect(topics.get('t1'), isNotNull);
      expect(sessions.get('sess1')!.subjectId, 's1');
      expect(attempts.get('a1')!.subjectId, 's1');
    });

    test('a cleanup failure is reported per store and never swallowed',
        () async {
      await seedSubjectWithDependents();
      repository.failToDelete.add(HiveBoxNames.topics);
      repository.failToUnlink.add(HiveBoxNames.attempts);

      final result = await repository.deleteSubject('s1');

      expect(result.isSuccess, isTrue, reason: result.error);
      final report = result.data!;
      expect(report.hasFailures, isTrue);
      expect(report.failures.length, 2);
      expect(
        report.failures.any((failure) => failure.startsWith(HiveBoxNames.topics)),
        isTrue,
        reason: report.failures.join('; '),
      );
      expect(
        report.failures.any((failure) => failure.startsWith(HiveBoxNames.attempts)),
        isTrue,
        reason: report.failures.join('; '),
      );

      // The subject row is gone, the failed stores kept their rows, and the
      // stores that did not fail were still cleaned up.
      expect(subjects.get('s1'), isNull);
      expect(topics.get('t1'), isNotNull);
      expect(lessons.get('l1'), isNull);
      expect(sessions.get('sess1')!.subjectId, isNull);
      expect(attempts.get('a1')!.subjectId, 's1');
    });
  });

  test('concurrent topic links keep every topic (#2612)', () async {
    await subjects.put('s-links', _subject('s-links'));

    final results = await Future.wait([
      repository.addTopicToSubject('s-links', 't1'),
      repository.addTopicToSubject('s-links', 't2'),
    ]);

    expect(results.every((r) => r.isSuccess), isTrue);
    expect(subjects.get('s-links')!.topicIds, ['t1', 't2']);
  });
}
