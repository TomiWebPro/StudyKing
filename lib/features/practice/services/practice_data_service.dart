import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';

class PracticeDataService {
  static final Logger _logger = const Logger('PracticeDataService');
  final SpacedRepetitionService _srService;
  final QuestionRepository _questionRepo;
  final SubjectRepository _subjectRepo;
  final StudentIdService _studentIdService;

  PracticeDataService({
    required SpacedRepetitionService srService,
    required QuestionRepository questionRepo,
    required SubjectRepository subjectRepo,
    required StudentIdService studentIdService,
  })  : _srService = srService,
        _questionRepo = questionRepo,
        _subjectRepo = subjectRepo,
        _studentIdService = studentIdService;

  Future<Result<List<Subject>>> fetchSubjects() async {
    final result = await _subjectRepo.getAll();
    if (result.isFailure) {
      _logger.w('Failed to fetch subjects', result.error);
      return Result.failure(result.error);
    }
    return Result.success(result.data ?? []);
  }

  /// Reads the whole question bank. A failed read is propagated as a
  /// [Result.failure] so callers cannot mistake it for an empty bank
  /// (#1350, #2113, #2574).
  Future<Result<List<Question>>> fetchAllQuestions() async {
    final result = await _questionRepo.getAll();
    if (result.isFailure) {
      _logger.w('Failed to load questions', result.error);
      return Result.failure(result.error);
    }
    return Result.success(result.data ?? const []);
  }

  /// Reads the due count of every subject. A failed read is a failure of the
  /// whole call: storing 0 for it would mask the error and show "nothing due"
  /// for a subject whose box is closed.
  Future<Result<Map<String, int>>> loadDueCounts(List<Subject> subjects) async {
    final dueCounts = <String, int>{};
    for (final subject in subjects) {
      final result = await _srService.getSubjectDueCount(subject.id);
      if (result.isFailure || result.data == null) {
        _logger.w(
          'Failed to load due count for subject ${subject.id}',
          result.error,
        );
        return Result.failure(
          result.error ?? 'Due count unavailable for ${subject.id}',
        );
      }
      dueCounts[subject.id] = result.data!;
    }
    return Result.success(dueCounts);
  }

  Future<Result<Map<String, String>>> loadTopicsWithNames(
      QuestionRepository questionRepo) async {
    final questionsResult = await questionRepo.getAll();
    if (questionsResult.isFailure) {
      _logger.w('Failed to load topics', questionsResult.error);
      return Result.failure(questionsResult.error);
    }
    final questions = questionsResult.data ?? const <Question>[];
    if (questions.isEmpty) return Result.success({});
    final topicMap = <String, String>{};
    for (final q in questions) {
      if (q.topicId.isEmpty) continue;
      // `Question.topic` is a denormalized display name that ingestion and
      // the question bank never populate; only `topicId` is guaranteed.
      // Fall back to the id so an ingested bank still lists topics (#2444).
      final label = q.topic?.isNotEmpty == true ? q.topic! : q.topicId;
      topicMap.putIfAbsent(q.topicId, () => label);
    }
    return Result.success(topicMap);
  }

  Future<Result<List<String>>> loadTopicIds(
      QuestionRepository questionRepo) async {
    final questionsResult = await questionRepo.getAll();
    if (questionsResult.isFailure) {
      _logger.w('Failed to load topic ids', questionsResult.error);
      return Result.failure(questionsResult.error);
    }
    final questions = questionsResult.data ?? const <Question>[];
    if (questions.isEmpty) return Result.success([]);
    return Result.success(questions
        .where((q) => q.topicId.isNotEmpty)
        .map((q) => q.topicId)
        .toSet()
        .toList());
  }

  Future<Result<List<Question>>> loadWeakAreaQuestions(
      MasteryGraphService masteryService) async {
    final studentIdResult = _studentIdService.getStudentId();
    if (studentIdResult.isFailure || studentIdResult.data == null) {
      _logger.w(
        'Failed to resolve student id for weak areas',
        studentIdResult.error,
      );
      return Result.failure(studentIdResult.error ?? 'Student id unavailable');
    }
    final studentId = studentIdResult.data!;
    final weakTopicsResult = await masteryService.getWeakTopics(studentId);
    if (weakTopicsResult.isFailure) {
      _logger.w('Failed to load weak topics', weakTopicsResult.error);
      return Result.failure(weakTopicsResult.error);
    }
    final weakTopics = weakTopicsResult.data ?? const [];
    if (weakTopics.isEmpty) return Result.success(const []);
    final weakTopicIds = weakTopics.map((s) => s.topicId).toSet();
    final allQuestionsResult = await _questionRepo.getAll();
    if (allQuestionsResult.isFailure) {
      _logger.w(
        'Failed to load questions for weak areas',
        allQuestionsResult.error,
      );
      return Result.failure(allQuestionsResult.error);
    }
    final allQuestions = allQuestionsResult.data ?? const <Question>[];
    return Result.success(
      allQuestions.where((q) => weakTopicIds.contains(q.topicId)).toList(),
    );
  }
}
