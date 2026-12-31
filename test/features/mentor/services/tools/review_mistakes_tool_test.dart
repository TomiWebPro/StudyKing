import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/answer_validation_service.dart';
import 'package:studyking/features/mentor/services/syllabus_focus_service.dart';
import 'package:studyking/features/mentor/services/tools/review_mistakes_tool.dart';
import 'package:studyking/features/practice/services/mistake_review_service.dart';

import 'test_helpers.dart';

/// Hand-written fake that overrides the one method the tool calls
/// ([MistakeReviewService.getMistakesFromSession]) so we can control
/// the mistake data without any Hive I/O.
class FakeMistakeReviewService extends MistakeReviewService {
  List<MistakeEntry> mistakes = const [];
  bool shouldFail = false;

  /// The `after` cutoff from the most recent call, so tests can assert
  /// how daysBack was clamped (#2024).
  DateTime? lastAfter;
  bool lastCallSet = false;

  FakeMistakeReviewService()
      : super(
          attemptRepo: FakeAttemptRepository(),
          questionRepo: FakeQuestionRepository(),
        );

  @override
  Future<Result<List<MistakeEntry>>> getMistakesFromSession({
    required String studentId,
    required String subjectId,
    DateTime? after,
    Set<String>? questionIds,
  }) async {
    lastAfter = after;
    lastCallSet = true;
    if (shouldFail) {
      return Result.failure('Storage unavailable');
    }
    return Result.success(mistakes);
  }
}

Question _buildQuestion({
  String id = 'q1',
  String subjectId = 'math',
  String topicId = 'fractions',
  String text = 'What is 1/2 + 1/3?',
  String? topic,
  Markscheme? markscheme,
  String? explanation,
  int difficulty = 2,
}) {
  return Question(
    id: id,
    text: text,
    type: QuestionType.typedAnswer,
    subjectId: subjectId,
    topicId: topicId,
    difficulty: difficulty,
    markscheme: markscheme,
    explanation: explanation,
    topic: topic,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );
}

MistakeEntry _buildMistake({
  String questionId = 'q1',
  String subjectId = 'math',
  String topicId = 'fractions',
  String correctAnswer = '5/6',
  String? explanation,
  String userAnswer = '1/3',
}) {
  final question = _buildQuestion(
    id: questionId,
    subjectId: subjectId,
    topicId: topicId,
    markscheme: Markscheme(
      questionId: questionId,
      correctAnswer: correctAnswer,
      explanation: explanation,
    ),
  );
  final attempt = StudentAttempt(
    id: 'a1',
    studentId: 'student-1',
    questionId: questionId,
    subjectId: subjectId,
    isCorrect: false,
    timestamp: DateTime(2026, 1, 1),
    userAnswer: userAnswer,
  );
  return MistakeEntry(
    question: question,
    attempt: attempt,
    correctAnswer: correctAnswer,
    explanation: explanation,
  );
}

class _FixedClock implements Clock {
  _FixedClock(this._now);
  final DateTime _now;

  @override
  DateTime now() => _now;
}

void main() {
  group('ReviewMistakesTool', () {
    late FakeStudentIdService studentIdService;
    late FakeMistakeReviewService mistakeService;
    late SyllabusFocusService focusService;

    setUp(() {
      studentIdService = FakeStudentIdService('student-1');
      mistakeService = FakeMistakeReviewService();
      focusService = SyllabusFocusService();
    });

    ReviewMistakesTool buildTool({
      bool withFocus = false,
    }) {
      return ReviewMistakesTool(
        mistakeReviewService: mistakeService,
        studentIdService: studentIdService,
        focusService: withFocus ? focusService : null,
      );
    }

    // -----------------------------------------------------------------
    // Structure
    // -----------------------------------------------------------------
    test('tool name is review_mistakes', () {
      final tool = buildTool();
      expect(tool.name, 'review_mistakes');
    });

    test('description mentions mistakes, markscheme explanation, and concept',
        () {
      final tool = buildTool();
      expect(tool.description, contains('mistake'));
      expect(tool.description, contains('markscheme'));
      expect(tool.description, contains('concept'));
    });

    test('parameters include subjectId, daysBack, and limit', () {
      final tool = buildTool();
      final params = tool.parameters;
      expect(params['type'], 'object');
      expect(params['properties'], containsPair('subjectId', isA<Map>()));
      expect(params['properties'], containsPair('daysBack', isA<Map>()));
      expect(params['properties'], containsPair('limit', isA<Map>()));
      expect(params['required'], isEmpty);
    });

    test('daysBack and limit have defaults in the parameter schema', () {
      final tool = buildTool();
      final params = tool.parameters;
      final props = params['properties'] as Map<String, dynamic>;
      expect(props['daysBack']['default'], 7);
      expect(props['limit']['default'], 10);
    });

    // -----------------------------------------------------------------
    // Behavioural: returns wrong answers with markscheme explanations
    // and concept links (the core vision of this tool)
    // -----------------------------------------------------------------
    test(
        'returns wrong answers with markscheme explanations and concept links '
        'from a recent session', () async {
      mistakeService.mistakes = [
        _buildMistake(
          questionId: 'q1',
          subjectId: 'math',
          topicId: 'fractions',
          correctAnswer: '5/6',
          explanation: 'Add fractions by finding a common denominator.',
          userAnswer: '1/3',
        ),
      ];

      final tool = buildTool();
      final result = await tool.execute({'subjectId': 'math'});

      expect(result['success'], isTrue);
      expect(result['subjectId'], 'math');
      expect(result['totalFound'], 1);

      final mistakes = result['mistakes'] as List;
      expect(mistakes, hasLength(1));
      final m = mistakes.first as Map<String, dynamic>;
      expect(m['questionId'], 'q1');
      expect(m['questionText'], contains('1/2 + 1/3'));
      expect(m['concept'], 'fractions');
      expect(m['subjectId'], 'math');
      expect(m['userAnswer'], '1/3');
      expect(m['correctAnswer'], '5/6');
      expect(m['explanation'], contains('common denominator'));
      expect(m['markschemeExplanation'], contains('common denominator'));
      expect(m['difficulty'], 2);
    });

    test('returns multiple mistakes with distinct concepts', () async {
      mistakeService.mistakes = [
        _buildMistake(
          questionId: 'q1',
          subjectId: 'math',
          topicId: 'fractions',
          correctAnswer: '5/6',
          explanation: 'Common denominator explanation.',
          userAnswer: '1/3',
        ),
        _buildMistake(
          questionId: 'q2',
          subjectId: 'math',
          topicId: 'derivatives',
          correctAnswer: '2x + 3',
          explanation: 'Power rule explanation.',
          userAnswer: 'x^2',
        ),
      ];

      final tool = buildTool();
      final result = await tool.execute({'subjectId': 'math'});

      expect(result['success'], isTrue);
      expect(result['totalFound'], 2);
      final mistakes = result['mistakes'] as List;
      expect(mistakes[0]['concept'], 'fractions');
      expect(mistakes[1]['concept'], 'derivatives');
    });

    test('includes optional topic label and markscheme points when present',
        () async {
      final question = Question(
        id: 'q1',
        text: 'How many grams of CO2?',
        type: QuestionType.typedAnswer,
        subjectId: 'chem',
        topicId: 'stoichiometry',
        difficulty: 3,
        markscheme: Markscheme(
          questionId: 'q1',
          correctAnswer: '44.1g',
          explanation: 'Use molar mass.',
          markschemePoints: 4.0,
        ),
        topic: 'Chemistry',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      final attempt = StudentAttempt(
        id: 'a1',
        studentId: 'student-1',
        questionId: 'q1',
        subjectId: 'chem',
        isCorrect: false,
        timestamp: DateTime(2026, 1, 1),
        userAnswer: '22g',
      );
      mistakeService.mistakes = [
        MistakeEntry(
          question: question,
          attempt: attempt,
          correctAnswer: '44.1g',
          explanation: 'Use molar mass.',
        ),
      ];

      final tool = buildTool();
      final result = await tool.execute({'subjectId': 'chem'});

      expect(result['success'], isTrue);
      final m = (result['mistakes'] as List).first as Map;
      expect(m['topic'], 'Chemistry');
      expect(m['points'], 4.0);
    });

    test('returns no-mistakes message when session has none', () async {
      final tool = buildTool();
      final result = await tool.execute({'subjectId': 'math'});

      expect(result['success'], isTrue);
      expect(result['totalFound'], 0);
      expect(result['mistakes'], isEmpty);
      expect(result['message'], contains('No recent mistakes'));
    });

    // -----------------------------------------------------------------
    // Behavioural: focus fallback
    // -----------------------------------------------------------------
    test('falls back to syllabus focus when subjectId is omitted', () async {
      mistakeService.mistakes = [
        _buildMistake(
          questionId: 'q1',
          subjectId: 'math',
          topicId: 'fractions',
          correctAnswer: '5/6',
          explanation: 'Explanation.',
          userAnswer: '1/3',
        ),
      ];

      focusService.setFocus('math', subjectTitle: 'Math');
      final tool = buildTool(withFocus: true);

      final result = await tool.execute({});

      expect(result['success'], isTrue);
      expect(result['subjectId'], 'math');
      expect(result['totalFound'], 1);
    });

    test('normalises subjectId via .normalized (whitespace / case)', () async {
      mistakeService.mistakes = [
        _buildMistake(subjectId: 'math', topicId: 'fractions'),
      ];

      final tool = buildTool();
      final result = await tool.execute({'subjectId': '  MATH  '});

      expect(result['success'], isTrue);
      expect(result['subjectId'], 'math');
    });

    test('tolerates string-encoded integer args from the LLM', () async {
      mistakeService.mistakes = List.generate(
        5,
        (i) => _buildMistake(questionId: 'q${i + 1}', topicId: 't${i + 1}'),
      );

      final tool = buildTool();
      final result = await tool.execute({
        'subjectId': 'math',
        'daysBack': '30',
        'limit': '3',
      });

      expect(result['success'], isTrue);
      expect(result['totalFound'], 5,
          reason: 'totalFound is the pre-truncation count');
      expect(result['returned'], 3);
      expect(result['hasMore'], isTrue);
      expect(result['message'], contains('3 of 5'));
    });

    test('the lookback window opens at a calendar midnight (#1736)', () async {
      // Either side of midnight, and across the late-March DST change.
      for (final (now, after) in [
        (DateTime(2026, 3, 31, 23, 59), DateTime(2026, 3, 24)),
        (DateTime(2026, 4, 1, 0, 1), DateTime(2026, 3, 25)),
      ]) {
        await ReviewMistakesTool(
          mistakeReviewService: mistakeService,
          studentIdService: studentIdService,
          focusService: focusService,
          clock: _FixedClock(now),
        ).execute({'subjectId': 'math', 'daysBack': 7});

        expect(mistakeService.lastAfter, after, reason: '$now');
      }
    });

    test('omits daysBack when 0 means all-time lookback', () async {
      mistakeService.mistakes = [
        _buildMistake(questionId: 'q1', topicId: 'fractions'),
      ];

      final tool = buildTool();
      final result = await tool.execute({
        'subjectId': 'math',
        'daysBack': 0,
      });

      expect(result['success'], isTrue);
      expect(result['totalFound'], 1);
    });

    // -----------------------------------------------------------------
    // Behavioural: error handling
    // -----------------------------------------------------------------
    test('returns failure when studentId is empty', () async {
      studentIdService = FakeStudentIdService('');
      final tool = ReviewMistakesTool(
        mistakeReviewService: mistakeService,
        studentIdService: studentIdService,
        focusService: focusService,
      );

      final result = await tool.execute({'subjectId': 'math'});

      expect(result['success'], isFalse);
      expect(result['error'], contains('student id'));
      expect(mistakeService.lastCallSet, isFalse);
    });

    test('returns the id read error instead of reviewing as empty student',
        () async {
      studentIdService =
          FakeStudentIdService('student-1', 'student box unavailable');
      final tool = ReviewMistakesTool(
        mistakeReviewService: mistakeService,
        studentIdService: studentIdService,
        focusService: focusService,
      );

      final result = await tool.execute({'subjectId': 'math'});

      expect(result['success'], isFalse);
      expect(result['error'], contains('student box unavailable'));
      expect(mistakeService.lastCallSet, isFalse);
    });

    test('returns failure when subjectId is empty and no focus set', () async {
      final tool = buildTool();

      final result = await tool.execute({});

      expect(result['success'], isFalse);
      expect(result['error'], 'no_subject');
      expect(result['message'], contains('subjectId'));
    });

    test('returns failure when subjectId is whitespace-only and no focus',
        () async {
      final tool = buildTool();
      final result =
          await tool.execute({'subjectId': '   '});

      expect(result['success'], isFalse);
      expect(result['error'], 'no_subject');
    });

    test('propagates service failure result', () async {
      mistakeService.shouldFail = true;

      final tool = buildTool();
      final result = await tool.execute({'subjectId': 'math'});

      expect(result['success'], isFalse);
      expect(result['error'], 'Storage unavailable');
      expect(result['subjectId'], 'math');
    });

    test('limit caps the number of mistakes returned', () async {
      mistakeService.mistakes = List.generate(
        20,
        (i) => _buildMistake(questionId: 'q${i + 1}', topicId: 't${i + 1}'),
      );

      final tool = buildTool();
      final result = await tool.execute({
        'subjectId': 'math',
        'limit': 5,
      });

      expect(result['success'], isTrue);
      expect(result['totalFound'], 20,
          reason: 'the limit must not hide how many mistakes exist');
      expect(result['returned'], 5);
      expect(result['hasMore'], isTrue);
      expect((result['mistakes'] as List), hasLength(5));
    });

    // #2024/#2057: negative/zero/huge limit & daysBack must not throw,
    // must not bypass the cap, and negative daysBack must not silently
    // widen to all-time (only explicit 0 does).
    test('clamps limit -5 and 0 to 1 without throwing', () async {
      mistakeService.mistakes = List.generate(
        5,
        (i) => _buildMistake(questionId: 'q${i + 1}', topicId: 't${i + 1}'),
      );
      final tool = buildTool();
      for (final value in [-5, 0]) {
        final result =
            await tool.execute({'subjectId': 'math', 'limit': value});
        expect(result['success'], isTrue, reason: 'limit=$value');
        expect(result['totalFound'], 5, reason: 'limit=$value');
        expect(result['returned'], 1, reason: 'limit=$value');
        expect(result['hasMore'], isTrue, reason: 'limit=$value');
        expect((result['mistakes'] as List), hasLength(1),
            reason: 'limit=$value');
      }
    });

    test('clamps limit 10^6 to shared cap 50 and absent to 10', () async {
      mistakeService.mistakes = List.generate(
        60,
        (i) => _buildMistake(questionId: 'q${i + 1}', topicId: 't${i + 1}'),
      );
      final tool = buildTool();

      final huge =
          await tool.execute({'subjectId': 'math', 'limit': 1000000});
      expect(huge['success'], isTrue);
      expect(huge['totalFound'], 60);
      expect(huge['returned'], 50);
      expect(huge['hasMore'], isTrue);

      final absent = await tool.execute({'subjectId': 'math'});
      expect(absent['totalFound'], 60);
      expect(absent['returned'], 10);
      expect(absent['hasMore'], isTrue);
    });

    test('negative daysBack falls back to 7 days, not all-time (#2024)',
        () async {
      mistakeService.mistakes = [
        _buildMistake(questionId: 'q1', topicId: 'fractions'),
      ];
      final tool = buildTool();
      final before = DateTime.now();
      final result = await tool.execute({
        'subjectId': 'math',
        'daysBack': -1,
      });
      final afterCall = DateTime.now();

      expect(result['success'], isTrue);
      expect(mistakeService.lastCallSet, isTrue);
      expect(mistakeService.lastAfter, isNotNull,
          reason: 'negative daysBack must not become all-time (after=null)');
      final cutoff = mistakeService.lastAfter!;
      // Calendar days (#1736); two values in case midnight passes meanwhile.
      expect(cutoff, isIn([
        for (final t in [before, afterCall])
          DateTime(t.year, t.month, t.day - 7),
      ]));
    });

    test('huge daysBack clamps to 365 days', () async {
      mistakeService.mistakes = [
        _buildMistake(questionId: 'q1', topicId: 'fractions'),
      ];
      final tool = buildTool();
      final before = DateTime.now();
      final result = await tool.execute({
        'subjectId': 'math',
        'daysBack': 1000000,
      });
      final afterCall = DateTime.now();

      expect(result['success'], isTrue);
      expect(mistakeService.lastAfter, isNotNull);
      final cutoff = mistakeService.lastAfter!;
      // Calendar days (#1736); two values in case midnight passes meanwhile.
      expect(cutoff, isIn([
        for (final t in [before, afterCall])
          DateTime(t.year, t.month, t.day - 365),
      ]));
    });

    test('explicit daysBack 0 still means all-time (after is null)',
        () async {
      mistakeService.mistakes = [
        _buildMistake(questionId: 'q1', topicId: 'fractions'),
      ];
      final tool = buildTool();
      final result = await tool.execute({
        'subjectId': 'math',
        'daysBack': 0,
      });

      expect(result['success'], isTrue);
      expect(mistakeService.lastCallSet, isTrue);
      expect(mistakeService.lastAfter, isNull);
    });

    test('binary drawing answers are omitted from the tool JSON (#3798)',
        () async {
      final png = base64Encode([137, 80, 78, 71, 13, 10, 26, 10, 1, 2]);
      mistakeService.mistakes = [
        // Legacy row persisted before the history serializer existed.
        _buildMistake(questionId: 'q1', userAnswer: png),
        // New rows persist a compact descriptor.
        _buildMistake(
          questionId: 'q2',
          userAnswer: binaryAnswerDescriptor('image/png', 10),
        ),
        _buildMistake(questionId: 'q3', userAnswer: '1/3'),
      ];
      final result = await buildTool().execute({'subjectId': 'math'});

      final mistakes = result['mistakes'] as List;
      expect(jsonEncode(result), isNot(contains('iVBOR')));
      expect((mistakes[0] as Map).containsKey('userAnswer'), isFalse);
      expect((mistakes[1] as Map).containsKey('userAnswer'), isFalse);
      expect((mistakes[2] as Map)['userAnswer'], '1/3');
    });
  });
}
