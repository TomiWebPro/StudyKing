import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/features/mentor/services/tools/get_syllabus_structure_tool.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'test_helpers.dart';

void main() {
  group('GetSyllabusStructureTool', () {
    late FakeStudentIdService studentIdService;
    late FakeSubjectRepository subjectRepo;
    late FakeTopicRepository topicRepo;
    late FakeMasteryGraphService mastery;
    late FakeTopicDependencyRepository dependencyRepo;

    setUp(() {
      studentIdService = FakeStudentIdService('student-1');
      mastery = FakeMasteryGraphService();
    });

    test('lists all subjects with topic counts and progress', () async {
      final subject = Subject(
        id: 's1',
        name: 'Math',
        topicIds: ['t1', 't2'],
      );
      final t1 = MasteryState.initial(studentId: 'student-1', topicId: 't1')
          .copyWith(readinessScore: 0.9);
      final t2 = MasteryState.initial(studentId: 'student-1', topicId: 't2')
          .copyWith(readinessScore: 0.5);
      mastery.allMastery = [t1, t2];
      subjectRepo = FakeSubjectRepository([subject]);
      topicRepo = FakeTopicRepository();
      dependencyRepo = FakeTopicDependencyRepository();

      final tool = GetSyllabusStructureTool(
        subjectRepo: subjectRepo,
        topicRepo: topicRepo,
        masteryService: mastery,
        dependencyRepo: dependencyRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      expect(result['subjectCount'], equals(1));
      final subjects = result['subjects'] as List;
      final first = subjects.first as Map<String, dynamic>;
      expect(first['id'], equals('s1'));
      expect(first['name'], equals('Math'));
      expect(first['topicCount'], equals(2));
      expect(first['completedTopics'], equals(1));
      expect(first['overallProgress'], equals(0.5));
    });

    test('returns topic details with mastery and prerequisites', () async {
      final subject = Subject(id: 's1', name: 'Math', topicIds: ['t1', 't2']);
      final topic = Topic(
        id: 't1',
        subjectId: 's1',
        title: 'Algebra',
        description: 'Desc',
        syllabusText: '',
      );
      final t1Mastery = MasteryState.initial(studentId: 'student-1', topicId: 't1')
          .copyWith(
        accuracy: 0.7,
        readinessScore: 0.9,
        reviewUrgency: 0.3,
        totalAttempts: 5,
        masteryLevel: MasteryLevel.proficient,
      );
      final t2 = MasteryState.initial(studentId: 'student-1', topicId: 't2')
          .copyWith(readinessScore: 0.5);
      mastery.allMastery = [t1Mastery, t2];
      mastery.topicMastery = t1Mastery;

      subjectRepo = FakeSubjectRepository([subject]);
      topicRepo = FakeTopicRepository([topic]);
      dependencyRepo = FakeTopicDependencyRepository(
        const [],
        TopicDependency(
          topicId: 't1',
          prerequisites: ['t0'],
          estimatedMinutes: 30,
        ),
      );

      final tool = GetSyllabusStructureTool(
        subjectRepo: subjectRepo,
        topicRepo: topicRepo,
        masteryService: mastery,
        dependencyRepo: dependencyRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'subjectId': 's1',
        'topicId': 't1',
      });

      expect(result['id'], equals('t1'));
      expect(result['name'], equals('Algebra'));
      expect(result['description'], equals('Desc'));
      expect(result['mastery'], equals('proficient'));
      expect(result['accuracy'], equals(0.7));
      expect(result['readinessScore'], equals(0.9));
      expect(result['prerequisites'], equals(['t0']));
      expect(result['isReady'], isFalse);
      expect(result['blockedBy'], equals(['t0']));
    });

    test('degrades gracefully when there are no subjects', () async {
      subjectRepo = FakeSubjectRepository();
      topicRepo = FakeTopicRepository();
      dependencyRepo = FakeTopicDependencyRepository();

      final tool = GetSyllabusStructureTool(
        subjectRepo: subjectRepo,
        topicRepo: topicRepo,
        masteryService: mastery,
        dependencyRepo: dependencyRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});
      expect(result['subjectCount'], equals(0));
      expect(result['subjects'], equals([]));
    });

    test(
        'suggests a dep-less unmastered topic when another topic has '
        'prerequisites, skipping mastered topics', () async {
      final subject = Subject(
        id: 's1',
        name: 'Math',
        topicIds: ['t-mastered', 't-blocked', 't-free'],
      );
      Topic topic(String id, String title) => Topic(
            id: id,
            subjectId: 's1',
            title: title,
            description: '',
            syllabusText: '',
          );
      mastery.allMastery = [
        MasteryState.initial(studentId: 'student-1', topicId: 't-mastered')
            .copyWith(readinessScore: 0.9),
      ];
      subjectRepo = FakeSubjectRepository([subject]);
      topicRepo = FakeTopicRepository([
        topic('t-mastered', 'Mastered'),
        topic('t-blocked', 'Blocked'),
        topic('t-free', 'Free'),
      ]);
      dependencyRepo = FakeTopicDependencyRepository([
        TopicDependency(topicId: 't-blocked', prerequisites: ['t0']),
      ]);

      final tool = GetSyllabusStructureTool(
        subjectRepo: subjectRepo,
        topicRepo: topicRepo,
        masteryService: mastery,
        dependencyRepo: dependencyRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'subjectId': 's1'});

      final topics = result['topics'] as List;
      final byId = {
        for (final t in topics)
          (t as Map<String, dynamic>)['id'] as String: t,
      };
      expect(byId['t-blocked']!['isReady'], isFalse);
      expect(byId['t-free']!['isReady'], isTrue);
      expect(result['suggestedNextTopic'], equals('t-free'));
    });

    test(
        'includeProgress:false does not mark a topic with a mastered '
        'prerequisite as blocked (#1045)', () async {
      final subject = Subject(
        id: 's1',
        name: 'Math',
        topicIds: ['t-prereq', 't-dependent'],
      );
      Topic topic(String id, String title) => Topic(
            id: id,
            subjectId: 's1',
            title: title,
            description: '',
            syllabusText: '',
          );
      mastery.allMastery = [
        MasteryState.initial(studentId: 'student-1', topicId: 't-prereq')
            .copyWith(readinessScore: 0.9),
      ];
      subjectRepo = FakeSubjectRepository([subject]);
      topicRepo = FakeTopicRepository([
        topic('t-prereq', 'Prereq'),
        topic('t-dependent', 'Dependent'),
      ]);
      dependencyRepo = FakeTopicDependencyRepository([
        TopicDependency(topicId: 't-dependent', prerequisites: ['t-prereq']),
      ]);

      final tool = GetSyllabusStructureTool(
        subjectRepo: subjectRepo,
        topicRepo: topicRepo,
        masteryService: mastery,
        dependencyRepo: dependencyRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'subjectId': 's1',
        'includeProgress': false,
        'includePrerequisites': true,
      });

      final topics = result['topics'] as List;
      final byId = {
        for (final t in topics)
          (t as Map<String, dynamic>)['id'] as String: t,
      };
      // Prerequisite is mastered, so the dependent topic is ready and
      // not blocked; progress fields themselves remain omitted.
      expect(byId['t-dependent']!['isReady'], isTrue);
      expect(byId['t-dependent']!.containsKey('blockedBy'), isFalse);
      expect(byId['t-dependent']!.containsKey('mastery'), isFalse);
      expect(result['suggestedNextTopic'], equals('t-dependent'));
    });

    test(
        'topic details with includeProgress:false evaluate readiness '
        'against mastered prerequisites (#1045)', () async {
      final subject = Subject(id: 's1', name: 'Math', topicIds: ['t-dependent']);
      final topic = Topic(
        id: 't-dependent',
        subjectId: 's1',
        title: 'Dependent',
        description: '',
        syllabusText: '',
      );
      mastery.allMastery = [
        MasteryState.initial(studentId: 'student-1', topicId: 't-prereq')
            .copyWith(readinessScore: 0.95),
      ];
      subjectRepo = FakeSubjectRepository([subject]);
      topicRepo = FakeTopicRepository([topic]);
      dependencyRepo = FakeTopicDependencyRepository(
        const [],
        TopicDependency(topicId: 't-dependent', prerequisites: ['t-prereq']),
      );

      final tool = GetSyllabusStructureTool(
        subjectRepo: subjectRepo,
        topicRepo: topicRepo,
        masteryService: mastery,
        dependencyRepo: dependencyRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'subjectId': 's1',
        'topicId': 't-dependent',
        'includeProgress': false,
        'includePrerequisites': true,
      });

      expect(result['isReady'], isTrue);
      expect(result.containsKey('blockedBy'), isFalse);
      expect(result.containsKey('mastery'), isFalse);
    });

    test(
        'list and tree report the same progress for the same subject '
        'by readiness (#2040)', () async {
      final subject = Subject(
        id: 's1',
        name: 'Math',
        topicIds: ['t1', 't2'],
      );
      Topic topic(String id) => Topic(
            id: id,
            subjectId: 's1',
            title: id,
            description: '',
            syllabusText: '',
          );
      // t1 is ready (>=0.8) but still novice-level: the readiness
      // criterion must count it in both calls, unlike masteryLevel.
      mastery.allMastery = [
        MasteryState.initial(studentId: 'student-1', topicId: 't1')
            .copyWith(readinessScore: 0.9, masteryLevel: MasteryLevel.novice),
        MasteryState.initial(studentId: 'student-1', topicId: 't2')
            .copyWith(readinessScore: 0.5),
      ];
      subjectRepo = FakeSubjectRepository([subject]);
      topicRepo = FakeTopicRepository([topic('t1'), topic('t2')]);
      dependencyRepo = FakeTopicDependencyRepository();

      final tool = GetSyllabusStructureTool(
        subjectRepo: subjectRepo,
        topicRepo: topicRepo,
        masteryService: mastery,
        dependencyRepo: dependencyRepo,
        studentIdService: studentIdService,
      );

      final list = await tool.execute({});
      final listEntry =
          (list['subjects'] as List).first as Map<String, dynamic>;
      final tree = await tool.execute({'subjectId': 's1'});

      expect(tree['completedTopics'], equals(listEntry['completedTopics']));
      expect(tree['overallProgress'], equals(listEntry['overallProgress']));
      expect(tree['completedTopics'], equals(1));
      expect(tree['overallProgress'], equals(0.5));
    });

    test(
        'includeProgress:false omits the progress summary instead of '
        'reporting zeroed progress (#2040)', () async {
      final subject = Subject(
        id: 's1',
        name: 'Math',
        topicIds: ['t1'],
      );
      final topic = Topic(
        id: 't1',
        subjectId: 's1',
        title: 'Algebra',
        description: '',
        syllabusText: '',
      );
      mastery.allMastery = [
        MasteryState.initial(studentId: 'student-1', topicId: 't1')
            .copyWith(readinessScore: 0.9),
      ];
      subjectRepo = FakeSubjectRepository([subject]);
      topicRepo = FakeTopicRepository([topic]);
      dependencyRepo = FakeTopicDependencyRepository();

      final tool = GetSyllabusStructureTool(
        subjectRepo: subjectRepo,
        topicRepo: topicRepo,
        masteryService: mastery,
        dependencyRepo: dependencyRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'subjectId': 's1',
        'includeProgress': false,
      });

      expect(result.containsKey('completedTopics'), isFalse);
      expect(result.containsKey('overallProgress'), isFalse);
      expect(result['topicCount'], equals(1));
    });

    test('returns an error entry for an unknown subject', () async {
      subjectRepo = FakeSubjectRepository();
      topicRepo = FakeTopicRepository();
      dependencyRepo = FakeTopicDependencyRepository();

      final tool = GetSyllabusStructureTool(
        subjectRepo: subjectRepo,
        topicRepo: topicRepo,
        masteryService: mastery,
        dependencyRepo: dependencyRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'subjectId': 'missing'});
      expect(result['error'], contains('Subject not found'));
    });
  });
}
