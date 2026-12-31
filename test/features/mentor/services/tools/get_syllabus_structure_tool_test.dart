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

    test('returns an error, not zero progress, when the student id read fails',
        () async {
      subjectRepo = FakeSubjectRepository([
        Subject(id: 's1', name: 'Math', topicIds: ['t1']),
      ]);
      topicRepo = FakeTopicRepository();
      dependencyRepo = FakeTopicDependencyRepository();
      final tool = GetSyllabusStructureTool(
        subjectRepo: subjectRepo,
        topicRepo: topicRepo,
        masteryService: mastery,
        dependencyRepo: dependencyRepo,
        studentIdService:
            FakeStudentIdService('student-1', 'student box unavailable'),
      );

      final result = await tool.execute({});

      expect(result['success'], isFalse);
      expect(result['error'], contains('student box unavailable'));
      expect(result.containsKey('subjectCount'), isFalse);
      expect(result.containsKey('subjects'), isFalse);
      expect(mastery.allMasteryCallCount, 0);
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

    test('list and tree report the same progress for a subject, and neither '
        'invents one (#2040)', () async {
      // Readiness and mastery level are independent fields: t1 is ready but
      // only a developing level, t2 the other way round.
      mastery.allMastery = [
        MasteryState.initial(studentId: 'student-1', topicId: 't1').copyWith(
          readinessScore: 0.9,
          masteryLevel: MasteryLevel.developing,
        ),
        MasteryState.initial(studentId: 'student-1', topicId: 't2').copyWith(
          readinessScore: 0.5,
          masteryLevel: MasteryLevel.expert,
        ),
        MasteryState.initial(studentId: 'student-1', topicId: 't3').copyWith(
          readinessScore: 0.85,
          masteryLevel: MasteryLevel.novice,
        ),
      ];
      final tool = GetSyllabusStructureTool(
        subjectRepo: FakeSubjectRepository([
          Subject(id: 's1', name: 'Math', topicIds: ['t1', 't2', 't3', 't4']),
        ]),
        topicRepo: FakeTopicRepository([
          for (final id in ['t1', 't2', 't3', 't4'])
            Topic(
              id: id,
              subjectId: 's1',
              title: id,
              description: '',
              syllabusText: '',
            ),
        ]),
        masteryService: mastery,
        dependencyRepo: FakeTopicDependencyRepository(),
        studentIdService: studentIdService,
      );

      final list = await tool.execute({});
      final listed = (list['subjects'] as List).single as Map<String, dynamic>;
      final tree = await tool.execute({'subjectId': 's1'});
      final bare = await tool.execute({
        'subjectId': 's1',
        'includeProgress': false,
      });

      expect(listed['completedTopics'], 2);
      expect(listed['overallProgress'], 0.5);
      expect(tree['completedTopics'], listed['completedTopics']);
      expect(tree['overallProgress'], listed['overallProgress']);
      expect(tree['suggestedNextTopic'], 't2',
          reason: 'the suggestion skips exactly what counts as complete');
      expect(bare.containsKey('completedTopics'), isFalse);
      expect(bare.containsKey('overallProgress'), isFalse);
    });

    test('empty ids behave like omitted ones (#2140)', () async {
      subjectRepo = FakeSubjectRepository([Subject(id: 's1', name: 'Math')]);
      topicRepo = FakeTopicRepository();
      final tool = GetSyllabusStructureTool(
        subjectRepo: subjectRepo,
        topicRepo: topicRepo,
        masteryService: mastery,
        dependencyRepo: FakeTopicDependencyRepository(),
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'subjectId': '', 'topicId': ''});

      expect(result['error'], isNull);
      expect(result['subjectCount'], 1);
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

    GetSyllabusStructureTool buildTool() => GetSyllabusStructureTool(
          subjectRepo: subjectRepo,
          topicRepo: topicRepo,
          masteryService: mastery,
          dependencyRepo: dependencyRepo,
          studentIdService: studentIdService,
        );

    test('reads topic mastery at most once when listing subjects (#2065)',
        () async {
      final subjects = [
        for (var i = 0; i < 5; i++)
          Subject(id: 's$i', name: 'Subject $i', topicIds: ['t$i']),
      ];
      mastery.allMastery = [
        for (var i = 0; i < 5; i++)
          MasteryState.initial(studentId: 'student-1', topicId: 't$i')
              .copyWith(readinessScore: 0.9),
      ];
      subjectRepo = FakeSubjectRepository(subjects);
      topicRepo = FakeTopicRepository();
      dependencyRepo = FakeTopicDependencyRepository();

      final result = await buildTool().execute({});

      expect(mastery.allMasteryCallCount, equals(1));
      final entries = (result['subjects'] as List).cast<Map<String, dynamic>>();
      expect(entries, hasLength(5));
      for (final entry in entries) {
        expect(entry['completedTopics'], equals(1));
        expect(entry['overallProgress'], equals(1.0));
      }
    });

    test('does not read topic mastery when includeProgress is false (#2065)',
        () async {
      subjectRepo = FakeSubjectRepository([
        Subject(id: 's1', name: 'Math', topicIds: ['t1']),
      ]);
      topicRepo = FakeTopicRepository();
      dependencyRepo = FakeTopicDependencyRepository();

      final result = await buildTool().execute({'includeProgress': false});

        expect(mastery.allMasteryCallCount, equals(0));
      final first = (result['subjects'] as List).first as Map<String, dynamic>;
      expect(first.containsKey('completedTopics'), isFalse);
      expect(first.containsKey('overallProgress'), isFalse);
    });

    test('includeProgress:false still reads the student id when readiness '
        'needs mastery (#4082)', () async {
      subjectRepo = FakeSubjectRepository([
        Subject(id: 's1', name: 'Math', topicIds: ['t1']),
      ]);
      topicRepo = FakeTopicRepository();
      dependencyRepo = FakeTopicDependencyRepository();

      final tool = GetSyllabusStructureTool(
        subjectRepo: subjectRepo,
        topicRepo: topicRepo,
        masteryService: mastery,
        dependencyRepo: dependencyRepo,
        studentIdService: FakeStudentIdService(
          'student-1',
          'student box unavailable',
        ),
      );

      // includePrerequisites defaults to true, so readiness reads mastery
      // even though progress display is off: a failed id read must surface
      // as an error instead of querying mastery as the empty student.
      final result = await tool.execute({
        'subjectId': 's1',
        'includeProgress': false,
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('student box unavailable'));
      expect(result.containsKey('topics'), isFalse);
      expect(mastery.allMasteryCallCount, 0);
    });

    test('structure-only request needs no student id when prerequisites are '
        'off (#4082)', () async {
      subjectRepo = FakeSubjectRepository([
        Subject(id: 's1', name: 'Math', topicIds: ['t1']),
      ]);
      topicRepo = FakeTopicRepository([
        Topic(
          id: 't1',
          subjectId: 's1',
          title: 'Algebra',
          description: '',
          syllabusText: '',
        ),
      ]);
      dependencyRepo = FakeTopicDependencyRepository();

      final tool = GetSyllabusStructureTool(
        subjectRepo: subjectRepo,
        topicRepo: topicRepo,
        masteryService: mastery,
        dependencyRepo: dependencyRepo,
        studentIdService: FakeStudentIdService(
          'student-1',
          'student box unavailable',
        ),
      );

      // Neither progress nor readiness reads mastery here, so the broken id
      // service must not fail a pure structure query.
      final result = await tool.execute({
        'subjectId': 's1',
        'includeProgress': false,
        'includePrerequisites': false,
      });

      expect(result['subjectId'], equals('s1'));
      expect(result['topics'], hasLength(1));
      expect(mastery.allMasteryCallCount, 0);
    });

    test('reports a subject read failure instead of "Subject not found" '
        '(#2308)', () async {
      subjectRepo = FakeSubjectRepository([
        Subject(id: 's1', name: 'Math', topicIds: ['t1']),
      ])
        ..getFailure = 'subject box closed';
      topicRepo = FakeTopicRepository();
      dependencyRepo = FakeTopicDependencyRepository();

      final result = await buildTool().execute({'subjectId': 's1'});

      expect(result['error'], contains('Failed to load subject s1'));
      expect(result['error'], contains('subject box closed'));
      expect(result['error'], isNot(contains('Subject not found')));
    });

    test('reports a topics read failure instead of an empty topic tree '
        '(#2308)', () async {
      subjectRepo = FakeSubjectRepository([
        Subject(id: 's1', name: 'Math', topicIds: ['t1']),
      ]);
      topicRepo = FakeTopicRepository()
        ..getBySubjectFailure = 'topic box closed';
      dependencyRepo = FakeTopicDependencyRepository();

      final result = await buildTool().execute({'subjectId': 's1'});

      expect(result['error'], contains('Failed to load topics'));
      expect(result['error'], contains('topic box closed'));
      expect(result.containsKey('topics'), isFalse);
    });

    test('reports a mastery read failure instead of novice progress (#2308)',
        () async {
      subjectRepo = FakeSubjectRepository([
        Subject(id: 's1', name: 'Math', topicIds: ['t1']),
      ]);
      topicRepo = FakeTopicRepository([
        Topic(
          id: 't1',
          subjectId: 's1',
          title: 'Algebra',
          description: '',
          syllabusText: '',
        ),
      ]);
      dependencyRepo = FakeTopicDependencyRepository();
      mastery.allMasteryFailure = 'mastery scan failed';

      final result = await buildTool().execute({'subjectId': 's1'});

      expect(result['error'], contains('Failed to load topic mastery'));
      expect(result['error'], contains('mastery scan failed'));
      expect(result.containsKey('topics'), isFalse);
    });

    test('reports a dependency read failure instead of an unblocked tree '
        '(#2308)', () async {
      subjectRepo = FakeSubjectRepository([
        Subject(id: 's1', name: 'Math', topicIds: ['t1']),
      ]);
      topicRepo = FakeTopicRepository([
        Topic(
          id: 't1',
          subjectId: 's1',
          title: 'Algebra',
          description: '',
          syllabusText: '',
        ),
      ]);
      dependencyRepo = FakeTopicDependencyRepository()
        ..getAllFailure = 'deps unavailable';

      final result = await buildTool().execute({'subjectId': 's1'});

      expect(result['error'], contains('Failed to load topic dependencies'));
      expect(result['error'], contains('deps unavailable'));
    });

    test('reports a subject list read failure instead of an empty list '
        '(#2308)', () async {
      subjectRepo = FakeSubjectRepository()
        ..getAllFailure = 'subject list failed';
      topicRepo = FakeTopicRepository();
      dependencyRepo = FakeTopicDependencyRepository();

      final result = await buildTool().execute({});

      expect(result['error'], contains('Failed to list subjects'));
      expect(result['error'], contains('subject list failed'));
      expect(result.containsKey('subjects'), isFalse);
    });

    test('reports a topic-mastery read failure in topic details (#2308)',
        () async {
      subjectRepo = FakeSubjectRepository();
      topicRepo = FakeTopicRepository([
        Topic(
          id: 't1',
          subjectId: 's1',
          title: 'Algebra',
          description: '',
          syllabusText: '',
        ),
      ]);
      dependencyRepo = FakeTopicDependencyRepository();
      mastery.topicMasteryFailure = 'topic mastery failed';

      final result =
          await buildTool().execute({'subjectId': 's1', 'topicId': 't1'});

      expect(result['error'], contains('Failed to load mastery for topic t1'));
      expect(result['error'], contains('topic mastery failed'));
    });

    test('reports an all-mastery read failure in topic details (#2308)',
        () async {
      subjectRepo = FakeSubjectRepository();
      topicRepo = FakeTopicRepository([
        Topic(
          id: 't1',
          subjectId: 's1',
          title: 'Algebra',
          description: '',
          syllabusText: '',
        ),
      ]);
      dependencyRepo = FakeTopicDependencyRepository();
      mastery.allMasteryFailure = 'all mastery failed';

      final result =
          await buildTool().execute({'subjectId': 's1', 'topicId': 't1'});

      expect(result['error'], contains('Failed to load topic mastery'));
      expect(result['error'], contains('all mastery failed'));
    });

    test('reports a prerequisite read failure in topic details (#2308)',
        () async {
      subjectRepo = FakeSubjectRepository();
      topicRepo = FakeTopicRepository([
        Topic(
          id: 't1',
          subjectId: 's1',
          title: 'Algebra',
          description: '',
          syllabusText: '',
        ),
      ]);
      dependencyRepo = FakeTopicDependencyRepository()
        ..getTopicFailure = 'dep read failed';

      final result =
          await buildTool().execute({'subjectId': 's1', 'topicId': 't1'});

      expect(result['error'], contains('Failed to load prerequisites'));
      expect(result['error'], contains('dep read failed'));
    });

    group('arg coercion (#739)', () {
      test('accepts a numeric subjectId and string bool without throwing',
          () async {
        subjectRepo = FakeSubjectRepository();
        topicRepo = FakeTopicRepository();
        dependencyRepo = FakeTopicDependencyRepository();

        final result = await buildTool()
            .execute({'subjectId': 42, 'includeProgress': 'false'});

        // 42 coerces to "42": a structured not-found error, never a TypeError.
        expect(result['error'], contains('Subject not found: 42'));
      });

      test('coerced includeProgress=false omits progress fields', () async {
        subjectRepo = FakeSubjectRepository([
          Subject(id: 's1', name: 'Math', topicIds: ['t1']),
        ]);
        topicRepo = FakeTopicRepository();
        dependencyRepo = FakeTopicDependencyRepository();
        mastery.allMastery = [
          MasteryState.initial(studentId: 'student-1', topicId: 't1')
              .copyWith(readinessScore: 0.9),
        ];

        final result = await buildTool().execute({'includeProgress': '0'});

        final entry =
            (result['subjects'] as List).first as Map<String, dynamic>;
        expect(entry['topicCount'], equals(1));
        expect(entry.containsKey('overallProgress'), isFalse);
        expect(entry.containsKey('completedTopics'), isFalse);
        // includeProgress=false must also skip the mastery scan entirely.
        expect(mastery.allMasteryCallCount, equals(0));
      });
    });
  });
}
