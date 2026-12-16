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

  /// Due counts per subject.
  ///
  /// Returns a failure instead of a silent `0` for a subject whose due-count
  /// read failed: "unknown" must never render as "nothing due".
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
          result.error ?? 'Failed to load due count for ${subject.name}',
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
      _logger.w('Failed to load topics with names', questionsResult.error);
      return Result.failure(questionsResult.error);
    }
    final questions = questionsResult.data ?? [];
    final topicMap = <String, String>{};
    for (final q in questions) {
      if (q.topicId.isNotEmpty && (q.topic?.isNotEmpty == true)) {
        topicMap.putIfAbsent(q.topicId, () => q.topic!);
      }
    }
    return Result.success(topicMap);
  }

  Future<Result<List<String>>> loadTopicIds(QuestionRepository questionRepo) async {
    final questionsResult = await questionRepo.getAll();
    if (questionsResult.isFailure) {
      _logger.w('Failed to load topic ids', questionsResult.error);
      return Result.failure(questionsResult.error);
    }
    final questions = questionsResult.data ?? [];
    return Result.success(
      questions
          .where((q) => q.topicId.isNotEmpty)
          .map((q) => q.topicId)
          .toSet()
          .toList(),
    );
  }

  Future<Result<List<Question>>> loadWeakAreaQuestions(
      MasteryGraphService masteryService) async {
    final studentIdResult = _studentIdService.getStudentId();
    final studentId = studentIdResult.data;
    if (studentIdResult.isFailure || studentId == null || studentId.isEmpty) {
      _logger.w(
        'Student id unavailable for weak-area questions',
        studentIdResult.error,
      );
      return Result.failure(studentIdResult.error ?? 'Student id unavailable');
    }
    final weakTopicsResult = await masteryService.getWeakTopics(studentId);
    if (weakTopicsResult.isFailure || weakTopicsResult.data == null) {
      _logger.w('Failed to load weak topics', weakTopicsResult.error);
      return Result.failure(weakTopicsResult.error);
    }
    final weakTopicIds =
        weakTopicsResult.data!.map((s) => s.topicId).toSet();
    if (weakTopicIds.isEmpty) return Result.success(<Question>[]);
    final allQuestionsResult = await _questionRepo.getAll();
    if (allQuestionsResult.isFailure) {
      _logger.w('Failed to load questions for weak areas', allQuestionsResult.error);
      return Result.failure(allQuestionsResult.error);
    }
    final allQuestions = allQuestionsResult.data ?? [];
    return Result.success(
      allQuestions.where((q) => weakTopicIds.contains(q.topicId)).toList(),
    );
  }
}
