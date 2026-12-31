import 'dart:io' show Directory;
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart' show Box, Hive;
import 'package:http/http.dart' as http;
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/repositories/question_mastery_state_repository.dart';
import 'package:studyking/features/practice/data/repositories/topic_dependency_repository.dart';
import 'package:studyking/features/practice/data/repositories/question_evaluation_repository.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/practice/services/exam_session_service.dart';
import 'package:studyking/features/practice/services/mistake_review_service.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/providers/question_providers.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import '../../../helpers/fakes.dart';

void main() {
  group('PracticeProviders', () {
    test('spacedRepetitionServiceProvider can be overridden', () {
      final fakeService = SpacedRepetitionService(
        questionRepo: QuestionRepository(),
        attemptRepo: FakeAttemptRepository(),
      );
      final container = ProviderContainer(
        overrides: [
          spacedRepetitionServiceProvider.overrideWithValue(fakeService),
        ],
      );
      addTearDown(container.dispose);

      final result = container.read(spacedRepetitionServiceProvider);
      expect(result, same(fakeService));
    });

    test('questionRepositoryProvider can be overridden', () {
      final fakeRepo = QuestionRepository();
      final container = ProviderContainer(
        overrides: [
          questionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final result = container.read(questionRepositoryProvider);
      expect(result, same(fakeRepo));
    });

    test('masteryGraphServiceProvider can be overridden', () {
      final fakeService = FakeMasteryGraphService();
      final container = ProviderContainer(
        overrides: [
          masteryGraphServiceProvider.overrideWithValue(fakeService),
        ],
      );
      addTearDown(container.dispose);

      final result = container.read(masteryGraphServiceProvider);
      expect(result, same(fakeService));
    });

    test('sessionRepositoryProvider can be overridden', () {
      final fakeRepo = SessionRepository();
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final result = container.read(sessionRepositoryProvider);
      expect(result, same(fakeRepo));
    });

    test('subjectRepositoryProvider can be overridden', () {
      final fakeRepo = SubjectRepository();
      final container = ProviderContainer(
        overrides: [
          subjectRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final result = container.read(subjectRepositoryProvider);
      expect(result, same(fakeRepo));
    });

    test('attemptRepositoryProvider can be overridden', () {
      final fakeRepo = FakeAttemptRepository();
      final container = ProviderContainer(
        overrides: [
          attemptRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final result = container.read(attemptRepositoryProvider);
      expect(result, same(fakeRepo));
    });

    test('masteryStateRepositoryProvider can be overridden', () {
      final fakeRepo = FakeMasteryStateRepository();
      final container = ProviderContainer(
        overrides: [
          masteryStateRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final result = container.read(masteryStateRepositoryProvider);
      expect(result, same(fakeRepo));
    });

    test('questionMasteryStateRepositoryProvider can be overridden', () {
      final fakeRepo = FakeQuestionMasteryStateRepository();
      final container = ProviderContainer(
        overrides: [
          questionMasteryStateRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final result = container.read(questionMasteryStateRepositoryProvider);
      expect(result, same(fakeRepo));
    });

    test('topicDependencyRepositoryProvider can be overridden', () {
      final fakeRepo = FakeTopicDependencyRepository();
      final container = ProviderContainer(
        overrides: [
          topicDependencyRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final result = container.read(topicDependencyRepositoryProvider);
      expect(result, same(fakeRepo));
    });

    test('questionEvaluationRepositoryProvider can be overridden', () {
      final fakeRepo = FakeQuestionEvaluationRepository();
      final container = ProviderContainer(
        overrides: [
          questionEvaluationRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);

      final result = container.read(questionEvaluationRepositoryProvider);
      expect(result, same(fakeRepo));
    });

    test('masteryGraphServiceProvider is wired to masteryStateRepositoryProvider', () async {
      final container = ProviderContainer(
        overrides: [
          masteryStateRepositoryProvider
              .overrideWithValue(_FailingMasteryStateRepository()),
        ],
      );
      addTearDown(container.dispose);

      final mastery = await container
          .read(masteryGraphServiceProvider)
          .getTopicMastery('student-1', 'topic-1');
      expect(mastery.error, 'overridden mastery repo');
    });

    test('masteryRecorderProvider uses overridden attemptRepositoryProvider for recording', () async {
      final container = ProviderContainer(
        overrides: [
          attemptRepositoryProvider
              .overrideWithValue(_FailingDuplicateCheckRepository()),
        ],
      );
      addTearDown(container.dispose);

      final recorded =
          await container.read(masteryRecorderProvider).recordAttempt(
                studentId: 'student-1',
                questionId: 'q1',
                subjectId: 'sub-1',
                topicId: 't-1',
                isCorrect: true,
                timeSpentMs: 1000,
                confidence: 3,
                userAnswer: 'yes',
                attemptId: 'attempt-1',
              );
      expect(recorded.error, 'overridden attempt repo');
    });

    test('spacedRepetitionEngineProvider is singleton', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final a = container.read(spacedRepetitionEngineProvider);
      final b = container.read(spacedRepetitionEngineProvider);
      expect(a, same(b));
    });

    test('readinessScorerProvider is singleton', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final a = container.read(readinessScorerProvider);
      final b = container.read(readinessScorerProvider);
      expect(a, same(b));
    });

    test('examSessionServiceProvider can be overridden', () {
      final fakeService = FakeExamSessionService();
      final container = ProviderContainer(
        overrides: [
          examSessionServiceProvider.overrideWithValue(fakeService),
        ],
      );
      addTearDown(container.dispose);

      final result = container.read(examSessionServiceProvider);
      expect(result, same(fakeService));
    });

    test('examSessionServiceProvider is singleton', () {
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
          studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
        ],
      );
      addTearDown(container.dispose);

      final a = container.read(examSessionServiceProvider);
      final b = container.read(examSessionServiceProvider);
      expect(a, same(b));
    });

  });

  group('PracticeProviders behavioral assertions', () {
    test('attemptRepositoryProvider with seeded data returns attempts', () async {
      final attempts = [
        StudentAttempt(
          id: 'a1',
          studentId: 'student-1',
          questionId: 'q1',
          subjectId: 'sub-1',
          isCorrect: true,
          timestamp: DateTime(2026, 5, 1),
        ),
        StudentAttempt(
          id: 'a2',
          studentId: 'student-1',
          questionId: 'q2',
          subjectId: 'sub-1',
          isCorrect: false,
          timestamp: DateTime(2026, 5, 1),
        ),
      ];
      final seededRepo = FakeAttemptRepositoryWithSeed(attempts);

      final container = ProviderContainer(
        overrides: [
          attemptRepositoryProvider.overrideWithValue(seededRepo),
        ],
      );
      addTearDown(container.dispose);

      final repo = container.read(attemptRepositoryProvider);
      final allResult = await repo.getAll();
      expect(allResult.isSuccess, isTrue);
      expect(allResult.data!.length, 2);
    });

    test('mistakeReviewServiceProvider uses overridden attemptRepo to find mistakes', () async {
      final attempts = [
        StudentAttempt(
          id: 'a1',
          studentId: 'student-1',
          questionId: 'q1',
          subjectId: 'sub-1',
          isCorrect: false,
          timestamp: DateTime(2026, 5, 1, 10, 0),
        ),
      ];
      final seededRepo = FakeAttemptRepositoryWithSeed(attempts);
      final fakeQuestionRepo = _FakeQuestionRepo([]);

      final container = ProviderContainer(
        overrides: [
          attemptRepositoryProvider.overrideWithValue(seededRepo),
          questionRepositoryProvider.overrideWithValue(fakeQuestionRepo),
        ],
      );
      addTearDown(container.dispose);

      final mistakeService = container.read(mistakeReviewServiceProvider);
      final mistakesResult = await mistakeService.getMistakesFromSession(
        studentId: 'student-1',
        subjectId: 'sub-1',
        after: DateTime(2026, 5, 1, 9, 0),
      );
      expect(mistakesResult.isSuccess, isTrue);
      expect(mistakesResult.data, isA<List>());
    });

    test('masteryGraphServiceProvider handles error-state when repo fails', () async {
      final throwingRepo = _FailingMasteryStateRepo();

      final container = ProviderContainer(
        overrides: [
          masteryStateRepositoryProvider.overrideWithValue(throwingRepo),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(masteryGraphServiceProvider);
      final result = await service.getAllTopicMastery('student-1');
      expect(result.isFailure, isTrue);
    });

    test('spacedRepetitionServiceProvider is a singleton per container', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final first = container.read(spacedRepetitionServiceProvider);
      final second = container.read(spacedRepetitionServiceProvider);
      expect(second, same(first));
    });

    test('spacedRepetitionServiceProvider uses the overridden questionRepo', () async {
      final container = ProviderContainer(
        overrides: [
          questionRepositoryProvider.overrideWithValue(_FailingQuestionRepo()),
          attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
        ],
      );
      addTearDown(container.dispose);

      final srService = container.read(spacedRepetitionServiceProvider);
      final result = await srService.getQuestionsDueForReview();
      expect(result.isFailure, isTrue);
      expect(result.error, contains('Question repo failure'));
    });

    test('mistakeReviewServiceProvider handles error-state when attemptRepo fails', () async {
      final failingAttemptRepo = _FailingAttemptRepository();
      final questionRepo = _FakeQuestionRepo([]);

      final container = ProviderContainer(
        overrides: [
          attemptRepositoryProvider.overrideWithValue(failingAttemptRepo),
          questionRepositoryProvider.overrideWithValue(questionRepo),
        ],
      );
      addTearDown(container.dispose);

      final mistakeService = container.read(mistakeReviewServiceProvider);
      final mistakesResult = await mistakeService.getMistakesFromSession(
        studentId: 'student-1',
        subjectId: 'sub-1',
      );
      expect(mistakesResult.isFailure, isTrue);
    });

    test('examSessionServiceProvider saves the exam through the overridden dependencies', () async {
      final dir = await Directory.systemTemp.createTemp('exam_provider_');
      Hive.init(dir.path);
      addTearDown(() async {
        await Hive.close();
        await dir.delete(recursive: true);
      });
      final fakeSessionRepo = FakeSessionRepository();
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(fakeSessionRepo),
          studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
        ],
      );
      addTearDown(container.dispose);

      final finished =
          await container.read(examSessionServiceProvider).finishExam(
                config: ExamConfig(
                    subjectId: 'sub-1', durationMinutes: 60, questionCount: 1),
                questionResults: const [],
              );

      expect(finished.isSuccess, isTrue, reason: '${finished.error}');
      expect(fakeSessionRepo.sessions.single.studentId, 'test-student');
      expect(fakeSessionRepo.sessions.single.subjectId, 'sub-1');
    });

    test('examSessionServiceProvider selectQuestions filters by subject and respects count', () {
      final now = DateTime(2026, 5, 1);
      final questions = [
        Question(id: 'q1', subjectId: 'sub-1', topicId: 't-1', text: 'q1', type: QuestionType.typedAnswer, difficulty: 2, markscheme: Markscheme(correctAnswer: 'yes'), createdAt: now, updatedAt: now),
        Question(id: 'q2', subjectId: 'sub-2', topicId: 't-2', text: 'q2', type: QuestionType.typedAnswer, difficulty: 3, markscheme: Markscheme(correctAnswer: 'yes'), createdAt: now, updatedAt: now),
        Question(id: 'q3', subjectId: 'sub-1', topicId: 't-1', text: 'q3', type: QuestionType.typedAnswer, difficulty: 4, markscheme: Markscheme(correctAnswer: 'yes'), createdAt: now, updatedAt: now),
      ];
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
          studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
        ],
      );
      addTearDown(container.dispose);

      final examService = container.read(examSessionServiceProvider);
      final config = ExamConfig(subjectId: 'sub-1', durationMinutes: 60, questionCount: 2);
      final selected = examService.selectQuestions(pool: questions, config: config);

      expect(selected.length, 2);
      expect(selected.every((q) => q.subjectId == 'sub-1'), isTrue);
    });

    test('examSessionServiceProvider selectQuestions respects topicIds filter', () {
      final now = DateTime(2026, 5, 1);
      final questions = [
        Question(id: 'q1', subjectId: 'sub-1', topicId: 't-1', text: 'q1', type: QuestionType.typedAnswer, difficulty: 2, markscheme: Markscheme(correctAnswer: 'yes'), createdAt: now, updatedAt: now),
        Question(id: 'q2', subjectId: 'sub-1', topicId: 't-2', text: 'q2', type: QuestionType.typedAnswer, difficulty: 3, markscheme: Markscheme(correctAnswer: 'yes'), createdAt: now, updatedAt: now),
        Question(id: 'q3', subjectId: 'sub-1', topicId: 't-3', text: 'q3', type: QuestionType.typedAnswer, difficulty: 4, markscheme: Markscheme(correctAnswer: 'yes'), createdAt: now, updatedAt: now),
      ];
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
          studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
        ],
      );
      addTearDown(container.dispose);

      final examService = container.read(examSessionServiceProvider);
      final config = ExamConfig(subjectId: 'sub-1', durationMinutes: 60, questionCount: 3, topicIds: ['t-1', 't-3']);
      final selected = examService.selectQuestions(pool: questions, config: config);

      expect(selected.length, 2);
      expect(selected.every((q) => q.topicId == 't-1' || q.topicId == 't-3'), isTrue);
    });

    test('examSessionServiceProvider selectQuestions handles difficulty distribution', () {
      final now = DateTime(2026, 5, 1);
      final questions = [
        Question(id: 'q1', subjectId: 'sub-1', topicId: 't-1', text: 'q1', type: QuestionType.typedAnswer, difficulty: 1, markscheme: Markscheme(correctAnswer: 'yes'), createdAt: now, updatedAt: now),
        Question(id: 'q2', subjectId: 'sub-1', topicId: 't-1', text: 'q2', type: QuestionType.typedAnswer, difficulty: 1, markscheme: Markscheme(correctAnswer: 'yes'), createdAt: now, updatedAt: now),
        Question(id: 'q3', subjectId: 'sub-1', topicId: 't-1', text: 'q3', type: QuestionType.typedAnswer, difficulty: 2, markscheme: Markscheme(correctAnswer: 'yes'), createdAt: now, updatedAt: now),
        Question(id: 'q4', subjectId: 'sub-1', topicId: 't-1', text: 'q4', type: QuestionType.typedAnswer, difficulty: 3, markscheme: Markscheme(correctAnswer: 'yes'), createdAt: now, updatedAt: now),
      ];
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
          studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
        ],
      );
      addTearDown(container.dispose);

      final examService = container.read(examSessionServiceProvider);
      final config = ExamConfig(subjectId: 'sub-1', durationMinutes: 60, questionCount: 3, easyCount: 1, mediumCount: 1, hardCount: 1);
      final selected = examService.selectQuestions(pool: questions, config: config);

      expect(selected.length, 3);
      // Behavioral: the requested 1/1/1 distribution maps onto the
      // canonical 1–3 difficulty scale (easy=1, medium=2, hard=3).
      final difficulties = selected.map((q) => q.difficulty).toList()
        ..sort();
      expect(difficulties, [1, 2, 3]);
    });

    test('examSessionServiceProvider startExam activates and cancelExam deactivates', () {
      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
          studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
        ],
      );
      addTearDown(container.dispose);

      final examService = container.read(examSessionServiceProvider);

      expect(examService.isActive, isFalse);
      expect(examService.examActiveNotifier.value, isFalse);

      examService.startExam(ExamConfig(subjectId: 'sub-1', durationMinutes: 60, questionCount: 1));

      expect(examService.isActive, isTrue);
      expect(examService.examActiveNotifier.value, isTrue);

      examService.cancelExam();

      expect(examService.isActive, isFalse);
      expect(examService.examActiveNotifier.value, isFalse);
      expect(examService.timeRemainingNotifier.value, Duration.zero);
    });

    test('examSessionServiceProvider finishExam saves session to repository', () async {
      final fakeSessionRepo = FakeSessionRepository();
      final fakeStudentId = FakeStudentIdService();
      await fakeStudentId.setStudentId('test-student');
      final now = DateTime(2026, 5, 1);

      final container = ProviderContainer(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(fakeSessionRepo),
          studentIdServiceProvider.overrideWithValue(fakeStudentId),
        ],
      );
      addTearDown(container.dispose);

      final examService = container.read(examSessionServiceProvider);
      examService.startExam(ExamConfig(subjectId: 'sub-1', durationMinutes: 60, questionCount: 1));

      final question = Question(id: 'q1', subjectId: 'sub-1', topicId: 't-1', text: 'q1', type: QuestionType.typedAnswer, difficulty: 2, markscheme: Markscheme(correctAnswer: 'yes'), createdAt: now, updatedAt: now);
      final config = ExamConfig(subjectId: 'sub-1', durationMinutes: 60, questionCount: 1);
      final questionResults = [
        ExamQuestionResult(question: question, isCorrect: true, timeSpentMs: 5000),
      ];

      final result = await examService.finishExam(config: config, questionResults: questionResults);

      expect(result.isSuccess, isTrue);
      expect(result.data!.accuracy, 1.0);
      expect(result.data!.totalCorrect, 1);
      expect(result.data!.questionResults.length, 1);

      final allSessionsResult = await fakeSessionRepo.getAll();
      expect(allSessionsResult.isSuccess, isTrue);
      expect(allSessionsResult.data!.length, 1);
      expect(allSessionsResult.data!.first.subjectId, 'sub-1');
      expect(allSessionsResult.data!.first.completed, isTrue);
    });

    test('readinessScorerProvider scoreQuestions uses seeded mastery data', () async {
      final now = DateTime(2026, 5, 1);
      final topicMastery = MasteryState.initial(studentId: 'test-student', topicId: 't-1');
      final questionMastery = QuestionMasteryState.initial(
        studentId: 'test-student',
        questionId: 'q1',
        now: now,
      );
      final seededService = _SeededMasteryGraphService(
        topicMastery: [topicMastery],
        questionMastery: [questionMastery],
      );

      final container = ProviderContainer(
        overrides: [
          masteryGraphServiceProvider.overrideWithValue(seededService),
          studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
          attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
        ],
      );
      addTearDown(container.dispose);

      final scorer = container.read(readinessScorerProvider);
      final question = Question(id: 'q1', subjectId: 'sub-1', topicId: 't-1', text: 'q1', type: QuestionType.typedAnswer, difficulty: 2, markscheme: Markscheme(correctAnswer: 'yes'), createdAt: now, updatedAt: now);

      final scored = (await scorer.scoreQuestions([question])).data!;

      expect(scored.length, 1);
      expect(scored.first.question.id, 'q1');
      expect(scored.first.score, greaterThanOrEqualTo(0.0));
      expect(scored.first.score, lessThanOrEqualTo(1.0));
    });

    test(
        'readinessScorerProvider wires VariantMasteryRules concept mastery (#2768)',
        () async {
      final now = DateTime(2026, 5, 1);
      QuestionMasteryState seeded(String questionId, int correct, double level) =>
          QuestionMasteryState(
            studentId: 'test-student',
            questionId: questionId,
            correctCount: correct,
            lastAttempt: now,
            masteryLevel: level,
            confidenceHistory: const [5],
          );
      final seededService = _SeededMasteryGraphService(
        questionMastery: [
          seeded('base', 2, 1.0),
          seeded('variant', 1, 0.5),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          masteryGraphServiceProvider.overrideWithValue(seededService),
          studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
        ],
      );
      addTearDown(container.dispose);

      final scorer = container.read(readinessScorerProvider);
      Question familyQuestion(String id, String otherId) => Question(
            id: id,
            subjectId: 'sub-1',
            topicId: 't-1',
            text: 'q',
            type: QuestionType.typedAnswer,
            difficulty: 2,
            variantGroupId: 'g1',
            variantIds: [otherId],
            createdAt: now,
            updatedAt: now,
          );
      final scored = (await scorer.scoreQuestions([
        familyQuestion('base', 'variant'),
        familyQuestion('variant', 'base'),
      ])).data!;

      // The provider-built scorer runs the production mastery-rules path:
      // the family is deduplicated and reported concept-mastered.
      expect(scored.length, 1);
      expect(scored.first.conceptMastered, isTrue);
      expect(scored.first.conceptMasteryLevel, closeTo(0.75, 1e-9));
      expect(scored.first.score, inInclusiveRange(0.0, 1.0));
    });

    test('readinessScorerProvider boosts a variant of a seeded wrong question',
        () async {
      final now = DateTime(2026, 5, 1);
      final attemptRepo = FakeAttemptRepository()
        ..addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 'test-student',
          questionId: 'wrong',
          subjectId: 'sub-1',
          isCorrect: false,
          timestamp: now,
        ));

      final container = ProviderContainer(
        overrides: [
          masteryGraphServiceProvider
              .overrideWithValue(_SeededMasteryGraphService()),
          studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
          attemptRepositoryProvider.overrideWithValue(attemptRepo),
        ],
      );
      addTearDown(container.dispose);

      final scorer = container.read(readinessScorerProvider);
      final variantOfWrong = Question(
        id: 'variant',
        subjectId: 'sub-1',
        topicId: 't-1',
        text: 'variant of the wrong question',
        type: QuestionType.singleChoice,
        difficulty: 2,
        variantIds: ['wrong'],
        createdAt: now,
        updatedAt: now,
      );
      final unrelated = Question(
        id: 'unrelated',
        subjectId: 'sub-1',
        topicId: 't-1',
        text: 'unrelated question',
        type: QuestionType.singleChoice,
        difficulty: 2,
        createdAt: now,
        updatedAt: now,
      );

      final scored =
          (await scorer.scoreQuestions([variantOfWrong, unrelated])).data!;

      final variantScore =
          scored.firstWhere((s) => s.question.id == 'variant').score;
      final unrelatedScore =
          scored.firstWhere((s) => s.question.id == 'unrelated').score;
      // The production provider wires the attempt repo, so a variant of a
      // recently-wrong concept carries the wrong-variant boost.
      expect(variantScore, greaterThan(unrelatedScore));
    });

    test('spacedRepetitionEngineProvider maps confidence to grade correctly', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final engine = container.read(spacedRepetitionEngineProvider);

      expect(engine.mapConfidenceToGrade(isCorrect: true, confidence: 5), 5);
      expect(engine.mapConfidenceToGrade(isCorrect: true, confidence: 1), 3);
      expect(engine.mapConfidenceToGrade(isCorrect: false, confidence: 0), 0);
      expect(engine.mapConfidenceToGrade(isCorrect: false, confidence: 5), 2);
    });

    test('spacedRepetitionEngineProvider scheduleReview computes correct intervals', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final engine = container.read(spacedRepetitionEngineProvider);
      final now = DateTime(2026, 5, 1);

      final result = engine.scheduleReview(
        questionId: 'q1',
        grade: 5,
        now: now,
      );

      expect(result.nextReview, now.add(const Duration(days: 1)));
      expect(result.updatedData.repetitions, 1);
      expect(result.updatedData.easeFactor, greaterThan(2.5));
    });

    test('llmAnswerEvaluatorProvider auto-grades graph drawings through the configured LLM service', () async {
      final httpClient = _FakeChatHttpClient(
        responseBody: jsonEncode({
          'choices': [
            {
              'message': {
                'content': jsonEncode({
                  'isCorrect': true,
                  'score': 0.9,
                  'feedback': 'Slope and intercept are correct',
                  'confidence': 0.95,
                }),
              },
            },
          ],
          'usage': {'prompt_tokens': 10, 'completion_tokens': 5},
        }),
      );
      final llmService = LlmService(
        config: LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'test-key',
        ),
        httpClient: httpClient,
      );
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(llmService),
          whisperAsrEngineProvider.overrideWithValue(_FakeAsrEngine(
            available: false,
            result: const TranscriptionResult(
              text: '',
              extractionMethod: 'noop',
            ),
          )),
        ],
      );
      addTearDown(container.dispose);

      final evaluator = container.read(llmAnswerEvaluatorProvider);
      final result = await evaluator.evaluateGraphDrawing(
        'base64png',
        Markscheme(questionId: 'q1', correctAnswer: 'y=2x'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.needsManualReview, isFalse);
      expect(result.data!.feedback, 'Slope and intercept are correct');
    });

    test('llmAnswerEvaluatorProvider requires a model verdict even for exact Whisper matches', () async {
      final client = _FakeChatHttpClient(responseBody: '{}');
      final asrEngine = _FakeAsrEngine(
        result: const TranscriptionResult(
          text: ' photosynthesis ',
          extractionMethod: 'whisper_api',
        ),
      );
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(LlmService(
            config: LlmConfiguration(
              provider: LlmProvider.openRouter,
              apiKey: 'unused',
            ),
            httpClient: client,
          )),
          whisperAsrEngineProvider.overrideWithValue(asrEngine),
        ],
      );
      addTearDown(container.dispose);

      final evaluator = container.read(llmAnswerEvaluatorProvider);
      final result = await evaluator.evaluateAudioRecording(
        '/tmp/recording.m4a',
        Markscheme(questionId: 'q1', correctAnswer: 'photosynthesis'),
      );

      expect(result.isSuccess, isTrue);
      expect(client.calls, 1);
      expect(result.data!.isCorrect, isFalse);
      expect(result.data!.needsManualReview, isTrue);
      expect(asrEngine.lastFilePath, '/tmp/recording.m4a');
    });

    test('llmAnswerEvaluatorProvider grades a paraphrased audio transcript with the LLM', () async {
      final httpClient = _FakeChatHttpClient(
        responseBody: jsonEncode({
          'choices': [
            {
              'message': {
                'content': jsonEncode({
                  'isCorrect': true,
                  'score': 0.9,
                  'feedback': 'Paraphrase accepted',
                  'confidence': 0.9,
                }),
              },
            },
          ],
          'usage': {'prompt_tokens': 10, 'completion_tokens': 5},
        }),
      );
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(LlmService(
            config: LlmConfiguration(
              provider: LlmProvider.openRouter,
              apiKey: 'test-key',
            ),
            httpClient: httpClient,
          )),
          whisperAsrEngineProvider.overrideWithValue(_FakeAsrEngine(
            result: const TranscriptionResult(
              text: 'the slope is two',
              extractionMethod: 'whisper_api',
            ),
          )),
        ],
      );
      addTearDown(container.dispose);

      final evaluator = container.read(llmAnswerEvaluatorProvider);
      final result = await evaluator.evaluateAudioRecording(
        '/tmp/recording.m4a',
        Markscheme(questionId: 'q1', correctAnswer: '2'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.needsManualReview, isFalse);
      expect(result.data!.feedback, 'Paraphrase accepted');
    });

    test('llmAnswerEvaluatorProvider flags manual review when no LLM key is configured', () async {
      final container = ProviderContainer(
        overrides: [
          llmServiceProvider.overrideWithValue(LlmService(
            config: LlmConfiguration(
              provider: LlmProvider.openRouter,
              apiKey: '',
            ),
            httpClient: _FakeChatHttpClient(responseBody: '{}'),
          )),
          whisperAsrEngineProvider.overrideWithValue(_FakeAsrEngine(
            available: false,
            result: const TranscriptionResult(
              text: '',
              extractionMethod: 'noop',
            ),
          )),
        ],
      );
      addTearDown(container.dispose);

      final evaluator = container.read(llmAnswerEvaluatorProvider);
      final result = await evaluator.evaluateGraphDrawing(
        'base64png',
        Markscheme(questionId: 'q1', correctAnswer: 'y=2x'),
      );

      // Graceful degradation: an unconfigured provider degrades to
      // manual review, never a silent auto-grade.
      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
    });
  });
}

class _FakeQuestionRepo extends QuestionRepository {
  final List<Question> _questions;

  _FakeQuestionRepo([this._questions = const []]);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getAll() async => Result.success(_questions);

  @override
  Future<Result<Question?>> get(String key) async =>
      Result.success(_questions.where((q) => q.id == key).firstOrNull);

  @override
  Future<Result<void>> save(String key, Question item) async {
    _questions.removeWhere((q) => q.id == key);
    _questions.add(item);
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    _questions.removeWhere((q) => q.id == key);
    return Result.success(null);
  }
}

class _FailingQuestionRepo extends QuestionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Box<Question> get box => throw StateError('Question repo failure');

  @override
  Future<Result<Question?>> get(String key) async =>
      Result.failure('Question repo failure');

  @override
  Future<Result<List<Question>>> getAll() async =>
      Result.failure('Question repo failure');
}

class _FailingMasteryStateRepo extends MasteryStateRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAll() async => Result.failure('Repo failure');

  Future<Result<List<MasteryState>>> getBySubject(String subjectId) async =>
      Result.failure('Repo failure');
}

class FakeMasteryStateRepository extends MasteryStateRepository {
  FakeMasteryStateRepository();
}

class _FailingMasteryStateRepository extends MasteryStateRepository {
  @override
  Future<Result<MasteryState>> getMasteryState(
          String studentId, String topicId, {String? subjectId}) async =>
      Result.failure('overridden mastery repo');
}

class _FailingDuplicateCheckRepository extends AttemptRepository {
  @override
  Future<Result<List<StudentAttempt>>> getByQuestion(String questionId) async =>
      Result.failure('overridden attempt repo');
}

class FakeQuestionMasteryStateRepository extends QuestionMasteryStateRepository {
  FakeQuestionMasteryStateRepository();
}

class FakeTopicDependencyRepository extends TopicDependencyRepository {
  FakeTopicDependencyRepository();
}

class FakeQuestionEvaluationRepository extends QuestionEvaluationRepository {
  FakeQuestionEvaluationRepository();
}

class FakeAttemptRepository extends AttemptRepository {
  final List<StudentAttempt> _attempts = [];

  FakeAttemptRepository();

  void addAttempt(StudentAttempt attempt) => _attempts.add(attempt);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async =>
      Result.success(
        _attempts.where((a) => a.studentId == studentId).toList(),
      );
}

class FakeMasteryGraphService extends MasteryGraphService {
  FakeMasteryGraphService();
}

class FakeMasteryRecorder extends MasteryRecorder {
  FakeMasteryRecorder()
      : super(
          masteryGraphService: MasteryGraphService(),
          srEngine: SpacedRepetitionEngine(),
          attemptRepo: AttemptRepository(),
          questionRepo: QuestionRepository(),
        );
}

class FakeExamSessionService extends ExamSessionService {
  FakeExamSessionService()
      : super(
          sessionRepo: SessionRepository(),
          studentIdService: FakeStudentIdService(),
        );
}

class FakeMistakeReviewService extends MistakeReviewService {
  FakeMistakeReviewService()
      : super(
          attemptRepo: AttemptRepository(),
          questionRepo: QuestionRepository(),
        );
}

class _SeededMasteryGraphService extends MasteryGraphService {
  final List<MasteryState> _topicMastery;
  final List<QuestionMasteryState> _questionMastery;

  _SeededMasteryGraphService({
    List<MasteryState>? topicMastery,
    List<QuestionMasteryState>? questionMastery,
  })  : _topicMastery = topicMastery ?? [],
        _questionMastery = questionMastery ?? [],
        super();

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async {
    return Result.success(_topicMastery);
  }

  @override
  Future<Result<List<QuestionMasteryState>>> getAllQuestionMastery(
      String studentId) async {
    return Result.success(_questionMastery);
  }
}

class _FailingAttemptRepository extends AttemptRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getAll() async =>
      Result.failure('Attempt repo failure');

  @override
  Future<Result<StudentAttempt?>> get(String key) async =>
      Result.failure('Attempt repo failure');

  @override
  Future<Result<void>> save(String key, StudentAttempt item) async =>
      Result.failure('Attempt repo failure');

  @override
  Future<Result<void>> delete(String key) async =>
      Result.failure('Attempt repo failure');

  @override
  Future<Result<List<StudentAttempt>>> getByStudentAndSubject(
      String studentId, String subjectId) async {
    return Result.failure('Attempt repo failure');
  }
}

class FakeAttemptRepositoryWithSeed extends AttemptRepository {
  final List<StudentAttempt> _attempts;
  FakeAttemptRepositoryWithSeed(this._attempts);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getAll() async => Result.success(_attempts);

  @override
  Future<Result<StudentAttempt?>> get(String key) async =>
      Result.success(_attempts.where((a) => a.id == key).firstOrNull);

  @override
  Future<Result<void>> save(String key, StudentAttempt item) async => Result.success(null);

  @override
  Future<Result<void>> delete(String key) async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getByStudentAndSubject(
      String studentId, String subjectId) async {
    return Result.success(_attempts);
  }
}

class _FakeChatHttpClient extends http.BaseClient {
  final String responseBody;
  int calls = 0;

  _FakeChatHttpClient({required this.responseBody});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    return http.StreamedResponse(
      Stream.value(utf8.encode(responseBody)),
      200,
    );
  }
}

class _FakeAsrEngine extends AsrEngine {
  final bool available;
  final TranscriptionResult result;

  int callCount = 0;
  String? lastFilePath;

  _FakeAsrEngine({
    this.available = true,
    required this.result,
  });

  @override
  bool get isAvailable => available;

  @override
  Future<TranscriptionResult> transcribeFile({
    required String filePath,
    String? language,
  }) async {
    callCount++;
    lastFilePath = filePath;
    return result;
  }
}
