import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_type.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';

class FocusPracticeService {
  static final Logger _logger = const Logger('FocusPracticeService');
  final SpacedRepetitionService _srService;
  final MasteryGraphService _masteryGraphService;
  final QuestionRepository _questionRepository;

  FocusPracticeService({
    required SpacedRepetitionService srService,
    required MasteryGraphService masteryGraphService,
    required QuestionRepository questionRepository,
  })  : _srService = srService,
        _masteryGraphService = masteryGraphService,
        _questionRepository = questionRepository;

  Future<Result<List<Question>>> getDueQuestions({
    required String studentId,
    List<String>? subjectIds,
    String? topicId,
    int limit = 20,
  }) async {
    try {
      final dueResult = await _loadDueForStudent(studentId);
      if (dueResult.isFailure) {
        _logger.w('Failed to get due questions: ${dueResult.error}');
        return Result.failure(dueResult.error);
      }

      var dueQuestions = dueResult.data!;

      if (subjectIds != null && subjectIds.isNotEmpty) {
        dueQuestions = dueQuestions.where((q) => subjectIds.contains(q.subjectId)).toList();
      }
      // Filter by topic BEFORE take(limit): filtering a truncated sample
      // afterwards can starve the requested topic (#2671).
      if (topicId != null && topicId.isNotEmpty) {
        dueQuestions = dueQuestions.where((q) => q.topicId == topicId).toList();
      }

      // Stable weak-topic partition: weak topics first, each group keeping
      // the most-overdue-first order from the per-student queue.
      final weakResult = await _masteryGraphService.getWeakTopics(studentId);
      if (weakResult.isFailure) {
        _logger.w('Failed to get weak topics for prioritization: ${weakResult.error}');
      } else if (weakResult.data != null && weakResult.data!.isNotEmpty) {
        final weakTopicIds = weakResult.data!.map((s) => s.topicId).toSet();
        final weakQuestions = dueQuestions.where((q) => weakTopicIds.contains(q.topicId)).toList();
        final otherQuestions = dueQuestions.where((q) => !weakTopicIds.contains(q.topicId)).toList();
        dueQuestions = [...weakQuestions, ...otherQuestions];
      }

      return Result.success(dueQuestions.take(limit).toList());
    } catch (e) {
      _logger.w('Failed to get due questions for focus practice', e);
      return Result.failure('FocusPracticeService.getDueQuestions: $e');
    }
  }

  /// Builds the due queue from this student's own question-mastery state so
  /// another student's attempts can never mark questions due here (#1369).
  /// Ordered most-overdue first, then by review urgency. The global
  /// spaced-repetition queue is only a fallback for a failed per-student
  /// lookup.
  Future<Result<List<Question>>> _loadDueForStudent(String studentId) async {
    final masteryDueResult =
        await _masteryGraphService.getQuestionsDueForReview(studentId);
    if (masteryDueResult.isSuccess && masteryDueResult.data != null) {
      final allResult = await _questionRepository.getAll();
      if (allResult.isFailure) {
        _logger.w(
            'Failed to load questions for the per-student review queue: ${allResult.error}');
        return Result.failure(allResult.error);
      }
      final byId = <String, Question>{
        for (final q in allResult.data ?? const <Question>[]) q.id: q,
      };
      final dueStates = [...masteryDueResult.data!]..sort((a, b) {
          final byNextReview = (a.nextReview?.millisecondsSinceEpoch ?? 0)
              .compareTo(b.nextReview?.millisecondsSinceEpoch ?? 0);
          if (byNextReview != 0) return byNextReview;
          return b.reviewUrgency.compareTo(a.reviewUrgency);
        });
      return Result.success([
        for (final state in dueStates)
          if (byId[state.questionId] != null) byId[state.questionId]!,
      ]);
    }

    _logger.w(
        'Per-student review queue unavailable, falling back to global spaced repetition: ${masteryDueResult.error}');
    final dueResult = await _srService.getQuestionsDueForReview();
    if (dueResult.isFailure) {
      _logger.w('Failed to get due questions: ${dueResult.error}');
      return Result.failure(dueResult.error);
    }
    if (dueResult.data == null) {
      _logger.w('Due questions data is null');
      return Result.failure('FocusPracticeService.getDueQuestions: data is null');
    }
    return Result.success(dueResult.data!);
  }

  /// Weak topics are defined once by
  /// `MasteryStateRepository.weakTopicAccuracyThreshold` (accuracy below
  /// 70%); this delegates to `MasteryGraphService.getWeakTopics`, which
  /// proxies that repository filter, so Focus Mode and the mastery
  /// snapshot agree on the same threshold (#1077).
  Future<Result<List<Question>>> getWeakAreaQuestions({
    required String studentId,
    List<String>? subjectIds,
    String? topicId,
    int limit = 20,
  }) async {
    try {
      final weakResult = await _masteryGraphService.getWeakTopics(studentId);
      if (weakResult.isFailure) {
        _logger.w('Failed to get weak topics: ${weakResult.error}');
        return Result.failure(weakResult.error);
      }
      if (weakResult.data == null || weakResult.data!.isEmpty) {
        return Result.success([]);
      }

      final weakTopicIds = weakResult.data!.map((s) => s.topicId).toSet();
      final allResult = await _questionRepository.getAll();
      if (allResult.isFailure) {
        _logger.w('Failed to get questions for weak areas: ${allResult.error}');
        return Result.failure(allResult.error);
      }
      final allQuestions = allResult.data ?? [];

      var filtered = allQuestions.where((q) => weakTopicIds.contains(q.topicId)).toList();
      if (subjectIds != null && subjectIds.isNotEmpty) {
        filtered = filtered.where((q) => subjectIds.contains(q.subjectId)).toList();
      }
      if (topicId != null && topicId.isNotEmpty) {
        filtered = filtered.where((q) => q.topicId == topicId).toList();
      }

      filtered.shuffle();
      return Result.success(filtered.take(limit).toList());
    } catch (e) {
      _logger.w('Failed to get weak area questions for focus practice', e);
      return Result.failure('FocusPracticeService.getWeakAreaQuestions: $e');
    }
  }

  Future<Result<List<Question>>> getQuestionsForSessionType({
    required FocusSessionType sessionType,
    required String studentId,
    List<String>? subjectIds,
    String? topicId,
    int limit = 20,
  }) async {
    try {
      switch (sessionType) {
        case FocusSessionType.quickPractice:
          final allResult = await _questionRepository.getAll();
          if (allResult.isFailure) {
            _logger.w('Failed to get questions for quick practice: ${allResult.error}');
            return Result.failure(allResult.error);
          }
          var all = allResult.data ?? [];
          if (subjectIds != null && subjectIds.isNotEmpty) {
            all = all.where((q) => subjectIds.contains(q.subjectId)).toList();
          }
          if (topicId != null && topicId.isNotEmpty) {
            all = all.where((q) => q.topicId == topicId).toList();
          }
          all.shuffle();
          return Result.success(all.take(limit).toList());
        case FocusSessionType.weakAreaAttack:
          return await getWeakAreaQuestions(
            studentId: studentId,
            subjectIds: subjectIds,
            topicId: topicId,
            limit: limit,
          );
        case FocusSessionType.spacedRepetition:
        case FocusSessionType.freeFocus:
          return await getDueQuestions(
            studentId: studentId,
            subjectIds: subjectIds,
            topicId: topicId,
            limit: limit,
          );
      }
    } catch (e) {
      _logger.w('Failed to get questions for session type', e);
      return Result.failure('FocusPracticeService.getQuestionsForSessionType: $e');
    }
  }

  Future<Result<Session>> startPracticeSession({
    required String studentId,
    List<String>? subjectIds,
    int durationMinutes = 25,
  }) async {
    try {
      final session = Session(
        id: 'focus_${DateTime.now().millisecondsSinceEpoch}',
        studentId: studentId,
        type: SessionType.focus,
        startTime: DateTime.now(),
        plannedDurationMinutes: durationMinutes,
        subjectId: subjectIds?.firstOrNull,
        // Started marker for EngagementScheduler's stale-session sweep
        // (see StudyTimerService.startSession).
        status: SessionStatus.inProgress,
      );
      final saveResult = await _sessionRepository.save(session.id, session);
      if (saveResult.isFailure) {
        _logger.w(
            'Failed to persist started practice session: ${saveResult.error}');
        return Result.failure(saveResult.error);
      }
      return Result.success(session);
    } catch (e) {
      _logger.w('Failed to start practice session', e);
      return Result.failure('FocusPracticeService.startPracticeSession: $e');
    }
  }

  Future<Result<void>> endPracticeSession(Session session, {int questionsAnswered = 0, int correctAnswers = 0}) async {
    try {
      final updated = session.copyWith(
        status: SessionStatus.completed,
        completed: true,
        endTime: DateTime.now(),
        questionsAnswered: questionsAnswered,
        correctAnswers: correctAnswers,
      );
      final saveResult = await _sessionRepository.save(updated.id, updated);
      if (saveResult.isFailure) {
        _logger.w('Failed to save ended practice session: ${saveResult.error}');
        return Result.failure(saveResult.error);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to end practice session', e);
      return Result.failure('FocusPracticeService.endPracticeSession: $e');
    }
  }

}
