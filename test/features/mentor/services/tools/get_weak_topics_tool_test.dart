import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/features/mentor/services/tools/get_weak_topics_tool.dart';
import 'test_helpers.dart';

Question _q(String id, String subjectId, String topicId) {
  final now = DateTime.now();
  return Question(
    id: id,
    text: 'Q $id',
    type: QuestionType.singleChoice,
    subjectId: subjectId,
    topicId: topicId,
    createdAt: now,
    updatedAt: now,
  );
}

QuestionMasteryState _atRisk(String questionId, double masteryLevel) =>
    QuestionMasteryState.initial(
      studentId: 'student-1',
      questionId: questionId,
      now: DateTime.now(),
    ).copyWith(masteryLevel: masteryLevel);

void main() {
  group('GetWeakTopicsTool', () {
    late FakeStudentIdService studentIdService;

    setUp(() => studentIdService = FakeStudentIdService('student-1'));

    test('returns weak topics and at-risk counts from the mastery service',
        () async {
      final weak = <MasteryState>[
        MasteryState.initial(studentId: 'student-1', topicId: 't1')
            .copyWith(accuracy: 0.4, reviewUrgency: 0.8, readinessScore: 0.3),
        MasteryState.initial(studentId: 'student-1', topicId: 't2')
            .copyWith(accuracy: 0.2, reviewUrgency: 0.9, readinessScore: 0.1),
      ];
      final atRisk = <QuestionMasteryState>[
        QuestionMasteryState.initial(
          studentId: 'student-1',
          questionId: 'q1',
          now: DateTime.now(),
        ),
      ];

      final mastery = FakeMasteryGraphService(weakTopics: weak, atRisk: atRisk);
      final tool = GetWeakTopicsTool(
        masteryService: mastery,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      expect(result['weakTopicCount'], equals(2));
      expect(result['atRiskQuestionCount'], equals(1));
      final topics = result['weakTopics'] as List;
      expect(topics.length, equals(2));
      expect(topics[0]['topicId'], equals('t1'));
      expect(topics[0]['accuracy'], equals(0.4));
      expect(topics[0]['reviewUrgency'], equals(0.8));
      expect(topics[0]['readinessScore'], equals(0.3));
    });

    test('degrades gracefully with no weak topics or at-risk questions',
        () async {
      final mastery = FakeMasteryGraphService();
      final tool = GetWeakTopicsTool(
        masteryService: mastery,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      expect(result['weakTopicCount'], equals(0));
      expect(result['atRiskQuestionCount'], equals(0));
      expect(result['weakTopics'], equals([]));
      expect(result['weakTopics'], isA<List>());
    });

    test('forwards subjectId to scope weak topics to a single subject',
        () async {
      final mathState = MasteryState.initial(
        studentId: 'student-1',
        topicId: 't1',
        subjectId: 'math',
      ).copyWith(accuracy: 0.4, reviewUrgency: 0.8, readinessScore: 0.3);
      final chemState = MasteryState.initial(
        studentId: 'student-1',
        topicId: 't2',
        subjectId: 'chem',
      ).copyWith(accuracy: 0.2, reviewUrgency: 0.9, readinessScore: 0.1);

      final mastery = FakeMasteryGraphService(
        weakTopics: [mathState, chemState],
      );
      final tool = GetWeakTopicsTool(
        masteryService: mastery,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'subjectId': 'math'});

      expect(result['weakTopicCount'], equals(1));
      final topics = result['weakTopics'] as List;
      expect(topics.length, equals(1));
      expect(topics[0]['topicId'], equals('t1'));
      expect(topics[0]['subjectId'], equals('math'));
    });

    test('normalizes padded/case-variant subjectId before filtering (#1047)',
        () async {
      final mathState = MasteryState.initial(
        studentId: 'student-1',
        topicId: 't1',
        subjectId: 'math',
      ).copyWith(accuracy: 0.4, reviewUrgency: 0.8, readinessScore: 0.3);
      final chemState = MasteryState.initial(
        studentId: 'student-1',
        topicId: 't2',
        subjectId: 'chem',
      ).copyWith(accuracy: 0.2, reviewUrgency: 0.9, readinessScore: 0.1);
      final mastery = FakeMasteryGraphService(
        weakTopics: [mathState, chemState],
      );
      final tool = GetWeakTopicsTool(
        masteryService: mastery,
        studentIdService: studentIdService,
      );

      for (final value in [' math ', 'MATH', ' Math ']) {
        final result = await tool.execute({'subjectId': value});
        expect(result['weakTopicCount'], equals(1),
            reason: 'subjectId="$value" must scope like "math"');
        expect(
            ((result['weakTopics'] as List).first
                as Map<String, dynamic>)['topicId'],
            equals('t1'),
            reason: 'subjectId="$value"');
      }

      // Empty/omitted still means all subjects.
      for (final args in <Map<String, dynamic>>[
        {},
        {'subjectId': ''},
        {'subjectId': '   '},
      ]) {
        final result = await tool.execute(args);
        expect(result['weakTopicCount'], equals(2), reason: 'args=$args');
      }
    });

    test('declares subjectId in parameter schema', () {
      final mastery = FakeMasteryGraphService();
      final tool = GetWeakTopicsTool(
        masteryService: mastery,
        studentIdService: studentIdService,
      );
      final params = tool.parameters;
      expect(params['properties'], contains('subjectId'));
      expect(params['required'], isNot(contains('subjectId')));
    });

    test('returns a tool error when the student id read fails (#2295)',
        () async {
      final mastery = FakeMasteryGraphService();
      final tool = GetWeakTopicsTool(
        masteryService: mastery,
        studentIdService: FakeStudentIdService('student-1', 'id read failed'),
      );

      final result = await tool.execute({});

      expect(result['success'], isFalse);
      expect(result['error'], contains('student id'));
      expect(result['error'], contains('id read failed'));
      expect(result.containsKey('weakTopicCount'), isFalse);
      expect(mastery.weakTopicsCallCount, equals(0));
    });

    test('never queries mastery with an empty student id (#2295)', () async {
      final mastery = FakeMasteryGraphService();
      final tool = GetWeakTopicsTool(
        masteryService: mastery,
        studentIdService: FakeStudentIdService('   '),
      );

      final result = await tool.execute({});

      expect(result['success'], isFalse);
      expect(result['error'], contains('empty'));
      expect(mastery.weakTopicsCallCount, equals(0));
      expect(mastery.atRiskCallCount, equals(0));
    });

    test('returns a tool error when the weak-topics read fails (#2295)',
        () async {
      final mastery = FakeMasteryGraphService(
        weakTopicsFailure: 'mastery box corrupt',
      );
      final tool = GetWeakTopicsTool(
        masteryService: mastery,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      expect(result['success'], isFalse);
      expect(result['error'], contains('weak topics'));
      expect(result['error'], contains('mastery box corrupt'));
      expect(result.containsKey('weakTopicCount'), isFalse);
      // The at-risk read is not attempted after an earlier failure.
      expect(mastery.atRiskCallCount, equals(0));
    });

    test('returns a tool error when the at-risk read fails (#2295)',
        () async {
      final mastery = FakeMasteryGraphService(
        atRiskFailure: 'at-risk box corrupt',
      );
      final tool = GetWeakTopicsTool(
        masteryService: mastery,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      expect(result['success'], isFalse);
      expect(result['error'], contains('at-risk'));
      expect(result['error'], contains('at-risk box corrupt'));
      expect(result.containsKey('atRiskQuestionCount'), isFalse);
    });

    test('healthy reads still report success with real counts', () async {
      final mastery = FakeMasteryGraphService();
      final tool = GetWeakTopicsTool(
        masteryService: mastery,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      expect(result['success'], isTrue);
      expect(result['weakTopicCount'], equals(0));
      expect(result['atRiskQuestionCount'], equals(0));
    });

    test('scopes at-risk questions to the subject filter (#2062)', () async {
      final mastery = FakeMasteryGraphService(
        atRisk: [_atRisk('q-math', 0.2), _atRisk('q-hist', 0.3)],
      );
      final questionRepo = FakeQuestionRepository([
        _q('q-math', 'math', 't-math'),
        _q('q-hist', 'history', 't-hist'),
      ]);
      final tool = GetWeakTopicsTool(
        masteryService: mastery,
        studentIdService: studentIdService,
        questionRepo: questionRepo,
      );

      final result = await tool.execute({'subjectId': 'math'});

      expect(result['atRiskQuestionCount'], equals(1));
      final items = result['atRiskQuestions'] as List;
      expect(items.length, equals(1));
      expect(items[0]['questionId'], equals('q-math'));
      expect(items[0]['topicId'], equals('t-math'));
      expect(items[0]['subjectId'], equals('math'));
    });

    test('returns every at-risk item when no subject filter is given',
        () async {
      final mastery = FakeMasteryGraphService(
        atRisk: [_atRisk('q-math', 0.2), _atRisk('q-hist', 0.3)],
      );
      final tool = GetWeakTopicsTool(
        masteryService: mastery,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      expect(result['atRiskQuestionCount'], equals(2));
      expect(
        (result['atRiskQuestions'] as List)
            .map((item) => item['questionId'])
            .toList(),
        equals(['q-math', 'q-hist']),
      );
    });

    test('normalizes the subject before scoping at-risk questions (#2062)',
        () async {
      final mastery = FakeMasteryGraphService(
        atRisk: [_atRisk('q-math', 0.2), _atRisk('q-hist', 0.3)],
      );
      final questionRepo = FakeQuestionRepository([
        _q('q-math', 'math', 't-math'),
        _q('q-hist', 'history', 't-hist'),
      ]);
      final tool = GetWeakTopicsTool(
        masteryService: mastery,
        studentIdService: studentIdService,
        questionRepo: questionRepo,
      );

      for (final value in [' MATH ', 'Math']) {
        final result = await tool.execute({'subjectId': value});
        expect(result['atRiskQuestionCount'], equals(1),
            reason: 'subjectId="$value" must scope like "math"');
      }
    });

    test('drops the at-risk count when subject scoping has no question bank',
        () async {
      final mastery = FakeMasteryGraphService(atRisk: [_atRisk('q-math', 0.2)]);
      final tool = GetWeakTopicsTool(
        masteryService: mastery,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'subjectId': 'math'});

      expect(result['atRiskScope'], equals('unavailable'));
      expect(result.containsKey('atRiskQuestionCount'), isFalse,
          reason: 'a global count must never be labelled with a subject');
      expect(mastery.atRiskCallCount, equals(0));
    });

    test('returns a tool error when the question bank read fails', () async {
      final mastery = FakeMasteryGraphService(atRisk: [_atRisk('q-math', 0.2)]);
      final tool = GetWeakTopicsTool(
        masteryService: mastery,
        studentIdService: studentIdService,
        questionRepo: FakeQuestionRepository(const [])
          ..failure = 'question box corrupt',
      );

      final result = await tool.execute({'subjectId': 'math'});

      expect(result['success'], isFalse);
      expect(result['error'], contains('question box corrupt'));
      expect(result.containsKey('atRiskQuestionCount'), isFalse);
      expect(mastery.atRiskCallCount, equals(0));
    });
  });
}
