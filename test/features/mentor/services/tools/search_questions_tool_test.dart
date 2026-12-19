import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/mentor/services/tools/search_questions_tool.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'test_helpers.dart';

/// A question repository whose reads always fail, like an unattached
/// repository when the question bank is closed.
class _FailingQuestionRepository extends QuestionRepository {
  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async =>
      Result.failure('Question_bank_not_open');

  @override
  Future<Result<List<Question>>> getAll() async =>
      Result.failure('Question_bank_not_open');
}

Question _q(String id, String text, String subjectId, String topicId,
    {String? topic}) {
  final now = DateTime.now();
  return Question(
    id: id,
    text: text,
    type: QuestionType.singleChoice,
    subjectId: subjectId,
    topicId: topicId,
    topic: topic,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('SearchQuestionsTool', () {
    late FakeQuestionRepository questionRepo;

    setUp(() => questionRepo = FakeQuestionRepository());

    test('returns all questions when no filters are provided', () async {
      questionRepo.setQuestions([
        _q('q1', 'What is integration?', 's1', 't1'),
        _q('q2', 'Differentiate x squared', 's1', 't2'),
      ]);

      final tool = SearchQuestionsTool(questionRepo: questionRepo);
      final result = await tool.execute({});

      expect(result['count'], equals(2));
      final questions = result['questions'] as List;
      expect(questions.length, equals(2));
      expect(questions[0]['id'], equals('q1'));
      expect(questions[0]['type'], equals('singleChoice'));
      expect(questions[0]['subjectId'], equals('s1'));
    });

    test('filters by subjectId', () async {
      questionRepo.setQuestions([
        _q('q1', 'Integration basics', 's1', 't1'),
        _q('q2', 'Integration advanced', 's2', 't1'),
      ]);

      final tool = SearchQuestionsTool(questionRepo: questionRepo);
      final result = await tool.execute({'subjectId': 's1'});

      expect(result['count'], equals(1));
      final questions = result['questions'] as List;
      expect(questions.first['id'], equals('q1'));
    });

    test('filters by topicId and keyword (normalized)', () async {
      questionRepo.setQuestions([
        _q('q1', 'Integration by parts', 's1', 't1', topic: 'Calculus'),
        _q('q2', 'ALGEBRA fundamentals', 's1', 't2', topic: 'Algebra'),
        _q('q3', 'Integration over surfaces', 's1', 't1', topic: 'Calculus'),
      ]);

      final tool = SearchQuestionsTool(questionRepo: questionRepo);
      final result = await tool.execute({
        'topicId': 't1',
        'keyword': 'INTEGRATION',
      });

      expect(result['count'], equals(2));
      final ids = (result['questions'] as List).map((q) => q['id']).toList();
      expect(ids, containsAll(['q1', 'q3']));
    });

    test('respects the limit argument', () async {
      questionRepo.setQuestions([
        _q('q1', 'a', 's1', 't1'),
        _q('q2', 'b', 's1', 't1'),
        _q('q3', 'c', 's1', 't1'),
      ]);

      final tool = SearchQuestionsTool(questionRepo: questionRepo);
      final result = await tool.execute({'limit': 2});

      expect(result['count'], equals(2));
    });

    test('parses a stringified limit argument without throwing',
        () async {
      questionRepo.setQuestions([
        _q('q1', 'a', 's1', 't1'),
        _q('q2', 'b', 's1', 't1'),
        _q('q3', 'c', 's1', 't1'),
      ]);

      final tool = SearchQuestionsTool(questionRepo: questionRepo);
      final result = await tool.execute({'limit': '2'});

      // The LLM emitted "2" as a string; it must cap results at 2.
      expect(result['count'], equals(2));
      final questions = result['questions'] as List;
      expect(questions.first['id'], equals('q1'));
    });

    test('falls back to the default limit when the argument is unparseable',
        () async {
      questionRepo.setQuestions([
        _q('q1', 'a', 's1', 't1'),
        _q('q2', 'b', 's1', 't1'),
      ]);

      final tool = SearchQuestionsTool(questionRepo: questionRepo);
      final result = await tool.execute({'limit': 'not-a-number'});

      // Unparseable limit falls back to the default (10), so both
      // questions are returned instead of the tool throwing.
      expect(result['count'], equals(2));
    });

    test('clamps limit -5 and 0 to 1 without throwing', () async {
      questionRepo.setQuestions([
        _q('q1', 'a', 's1', 't1'),
        _q('q2', 'b', 's1', 't1'),
        _q('q3', 'c', 's1', 't1'),
      ]);
      final tool = SearchQuestionsTool(questionRepo: questionRepo);
      for (final value in [-5, 0]) {
        final result = await tool.execute({'limit': value});
        expect(result['count'], equals(1), reason: 'limit=$value');
      }
    });

    test('clamps limit 10^6 to 50', () async {
      questionRepo.setQuestions([
        for (var i = 0; i < 60; i++) _q('q$i', 'q$i', 's1', 't1'),
      ]);
      final tool = SearchQuestionsTool(questionRepo: questionRepo);
      final result = await tool.execute({'limit': 1000000});
      expect(result['count'], equals(50));
    });

    test('uses default limit 10 when limit is absent', () async {
      questionRepo.setQuestions([
        for (var i = 0; i < 15; i++) _q('q$i', 'q$i', 's1', 't1'),
      ]);
      final tool = SearchQuestionsTool(questionRepo: questionRepo);
      final result = await tool.execute({});
      expect(result['count'], equals(10));
    });

    test('degrades gracefully with no matching questions', () async {
      questionRepo.setQuestions(const []);

      final tool = SearchQuestionsTool(questionRepo: questionRepo);
      final result = await tool.execute({});

      expect(result['count'], equals(0));
      expect(result['questions'], equals([]));
      expect(result['questions'], isA<List>());
    });

    test('surfaces a read failure instead of reporting 0 questions', () async {
      final tool =
          SearchQuestionsTool(questionRepo: _FailingQuestionRepository());

      final bySubject = await tool.execute({'subjectId': 's1'});
      expect(bySubject['success'], isFalse);
      expect(bySubject['error'], contains('Question_bank_not_open'));
      expect(bySubject['count'], equals(0));
      expect(bySubject['questions'], isEmpty);

      final all = await tool.execute({});
      expect(all['success'], isFalse);
      expect(all['error'], contains('Question_bank_not_open'));
    });
  });
}
