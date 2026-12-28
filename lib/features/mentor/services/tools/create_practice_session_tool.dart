import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/practice/services/readiness_scorer.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/practice/services/exam_session_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';

class CreatePracticeSessionTool extends AgentTool {
  static final Logger _logger = const Logger('CreatePracticeSessionTool');
  final QuestionRepository _questionRepo;
  final SpacedRepetitionService _srService;
  final MasteryGraphService _masteryService;
  final ReadinessScorer _scorer;
  final ExamSessionService _examSessionService;
  final StudentIdService _studentIdService;

  CreatePracticeSessionTool({
    required QuestionRepository questionRepo,
    required SpacedRepetitionService srService,
    required MasteryGraphService masteryService,
    required ReadinessScorer scorer,
    required ExamSessionService examSessionService,
    required StudentIdService studentIdService,
  })  : _questionRepo = questionRepo,
        _srService = srService,
        _masteryService = masteryService,
        _scorer = scorer,
        _examSessionService = examSessionService,
        _studentIdService = studentIdService;

  @override
  String get name => 'create_practice_session';

  @override
  String get description =>
      'Select practice questions for the student. '
      'Supports modes: spaced_repetition (due reviews), weak_areas (target weak topics), '
      'topic_focus (practice a specific topic), at_risk (questions about to lose mastery), '
      'and exam (timed exam with difficulty quotas). '
      'Returns the selected question IDs and the topics they cover so practice can be '
      'launched for them. This tool does not create or persist a session; do not '
      'promise the student a session id.';

  @override
  Map<String, dynamic> get parameters => {
    'type': 'object',
    'properties': {
      'mode': {
        'type': 'string',
        'enum': [
          'spaced_repetition',
          'weak_areas',
          'topic_focus',
          'at_risk',
          'exam',
        ],
        'description':
            'Type of practice session. spaced_repetition: review due questions. '
            'weak_areas: target the student\'s weakest topics. '
            'topic_focus: practice questions on a specific topic. '
            'at_risk: questions about to lose mastery. '
            'exam: timed exam with configurable difficulty.',
      },
      'subjectId': {
        'type': 'string',
        'description':
            'Subject ID. Required for spaced_repetition, weak_areas, '
            'topic_focus, and exam modes. For at_risk, when provided the '
            'session is scoped to this subject; otherwise all at-risk '
            'questions across subjects are returned.',
      },
      'topicId': {
        'type': 'string',
        'description': 'Topic ID. Used by topic_focus mode to filter to a specific topic.',
      },
      'questionCount': {
        'type': 'integer',
        'minimum': 1,
        'maximum': 50,
        'description': 'Maximum number of questions to include (1-50). Default: 10.',
      },
      'durationMinutes': {
        'type': 'integer',
        'minimum': 1,
        'maximum': 240,
        'description': 'Duration in minutes for exam mode (1-240). Default: 30.',
      },
      'easyCount': {
        'type': 'integer',
        'minimum': 0,
        'maximum': 50,
        'description': 'Number of easy questions for exam mode (0-50).',
      },
      'mediumCount': {
        'type': 'integer',
        'minimum': 0,
        'maximum': 50,
        'description': 'Number of medium questions for exam mode (0-50).',
      },
      'hardCount': {
        'type': 'integer',
        'minimum': 0,
        'maximum': 50,
        'description': 'Number of hard questions for exam mode (0-50).',
      },
    },
    'required': ['mode'],
  };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final mode = args['mode'] as String?;
    if (mode == null) {
      return {'success': false, 'error': 'mode parameter is required'};
    }

    // Normalize once: empty/whitespace-only ids mean "no filter" (or
    // "missing" for modes that require one), never a literal '' subject.
    final normalizedSubjectId = (args['subjectId'] as String?)?.normalized;
    final subjectId =
        (normalizedSubjectId == null || normalizedSubjectId.isEmpty)
            ? null
            : normalizedSubjectId;
    final normalizedTopicId = (args['topicId'] as String?)?.normalized;
    final topicId = (normalizedTopicId == null || normalizedTopicId.isEmpty)
        ? null
        : normalizedTopicId;
    final questionCount = AgentTool.intArg(args, 'questionCount') ?? 10;
    final durationMinutes = AgentTool.intArg(args, 'durationMinutes');
    final easyCount = AgentTool.intArg(args, 'easyCount');
    final mediumCount = AgentTool.intArg(args, 'mediumCount');
    final hardCount = AgentTool.intArg(args, 'hardCount');

    // LLM-emitted numbers are untrusted: a negative count makes
    // `Iterable.take` throw RangeError deep inside the services and a negative
    // duration would be echoed back as a valid exam length. Reject anything
    // out of range with a structured error before it reaches them.
    final countError =
        _rangeError('questionCount', questionCount, min: 1, max: 50);
    if (countError != null) return countError;

    try {
      switch (mode) {
        case 'spaced_repetition':
          return await _createSpacedRepetitionSession(
            subjectId: subjectId,
            questionCount: questionCount,
          );
        case 'weak_areas':
          return await _createWeakAreasSession(
            subjectId: subjectId,
            questionCount: questionCount,
          );
        case 'topic_focus':
          return await _createTopicFocusSession(
            subjectId: subjectId,
            topicId: topicId,
            questionCount: questionCount,
          );
        case 'at_risk':
          return await _createAtRiskSession(
            subjectId: subjectId,
            questionCount: questionCount,
          );
        case 'exam':
          final examError =
              _rangeError('durationMinutes', durationMinutes ?? 30,
                      min: 1, max: 240) ??
                  _rangeError('easyCount', easyCount, min: 0, max: 50) ??
                  _rangeError('mediumCount', mediumCount, min: 0, max: 50) ??
                  _rangeError('hardCount', hardCount, min: 0, max: 50);
          if (examError != null) return examError;
          return await _createExamSession(
            subjectId: subjectId,
            topicId: topicId,
            questionCount: questionCount,
            durationMinutes: durationMinutes ?? 30,
            easyCount: easyCount,
            mediumCount: mediumCount,
            hardCount: hardCount,
          );
        default:
          return {
            'success': false,
            'error': 'Unknown mode: $mode. Valid modes: spaced_repetition, weak_areas, topic_focus, at_risk, exam',
          };
      }
    } catch (e) {
      _logger.w('Error creating practice session', e);
      return {'success': false, 'error': e.toString()};
    }
  }

  /// Structured validation error for an out-of-range integer argument, or
  /// null when [value] is absent or within [min]..[max].
  static Map<String, dynamic>? _rangeError(
    String name,
    int? value, {
    required int min,
    required int max,
  }) {
    if (value == null) return null;
    if (value >= min && value <= max) return null;
    return {
      'success': false,
      'error': '$name must be between $min and $max (got $value)',
    };
  }

  Future<Map<String, dynamic>> _createSpacedRepetitionSession({
    String? subjectId,
    required int questionCount,
  }) async {
    if (subjectId == null || subjectId.isEmpty) {
      return {'success': false, 'error': 'subjectId is required for spaced_repetition mode'};
    }

    // An unreadable review queue must not look like "nothing due".
    final (value: loadedDue, error: dueError) = AgentTool.readResult(
      await _srService.getPracticeQuestions(subjectId),
      tool: name,
      context: 'loading due questions for subject "$subjectId"',
    );
    if (dueError != null) return dueError;
    final dueQuestions = loadedDue ?? const [];

    if (dueQuestions.isEmpty) {
      return {
        'success': true,
        'mode': 'spaced_repetition',
        'questionCount': 0,
        'message': 'No questions are due for review in this subject. Great job staying on top of your reviews!',
        'isSpacedRepetition': true,
        'questionIds': <String>[],
      };
    }

    dueQuestions.sort((a, b) =>
        (a.nextReview ?? DateTime.now()).compareTo(b.nextReview ?? DateTime.now()));
    final selected = dueQuestions.take(questionCount).toList();
    final questionIds = selected.map((q) => q.id).toList();
    final topics = selected.map((q) => q.topicId).toSet().toList();

    return {
      'success': true,
      'mode': 'spaced_repetition',
      'questionCount': questionIds.length,
      'topicsCovered': topics,
      'isSpacedRepetition': true,
      'questionIds': questionIds,
    };
  }

  Future<Map<String, dynamic>> _createWeakAreasSession({
    String? subjectId,
    required int questionCount,
  }) async {
    if (subjectId == null || subjectId.isEmpty) {
      return {'success': false, 'error': 'subjectId is required for weak_areas mode'};
    }

    // A failed/empty student id is an error, never a query id.
    final (:studentId, :error) = AgentTool.readStudentId(
      _studentIdService.getStudentId(),
      tool: name,
    );
    if (error != null) return error;
    await _masteryService.init();

    final (value: weakTopicData, error: weakError) = AgentTool.readResult(
      await _masteryService.getWeakTopics(
        studentId!,
        subjectId: subjectId,
      ),
      tool: name,
      context: 'loading weak topics for subject "$subjectId"',
    );
    // A failed mastery read must not look like "no weak areas".
    if (weakError != null) return weakError;
    final weakTopics = weakTopicData ?? const [];

    if (weakTopics.isEmpty) {
      return {
        'success': true,
        'mode': 'weak_areas',
        'questionCount': 0,
        'message': 'No weak areas detected. Keep up the great work!',
        'questionIds': <String>[],
      };
    }

    final weakTopicIds = weakTopics.map((t) => t.topicId).toSet();
    final (value: weakQuestionData, error: weakQuestionError) =
        AgentTool.readResult(
      await _questionRepo.getAll(),
      tool: name,
      context: 'loading questions for weak areas',
    );
    if (weakQuestionError != null) return weakQuestionError;
    final allQuestions = weakQuestionData ?? const [];
    final weakQuestions = allQuestions
        .where((q) =>
            weakTopicIds.contains(q.topicId) &&
            q.subjectId.normalized == subjectId)
        .toList();

    if (weakQuestions.isEmpty) {
      return {
        'success': true,
        'mode': 'weak_areas',
        'questionCount': 0,
        'message': 'No questions found for weak topics in this subject.',
        'questionIds': <String>[],
      };
    }

    final scoredResult = await _scorer.scoreQuestions(weakQuestions);
    if (scoredResult.isFailure) {
      _logger.w('Readiness scoring failed (weak-area)', scoredResult.error);
      return {
        'success': false,
        'error':
            'Could not load mastery data to order weak-area questions: ${scoredResult.error ?? 'unknown error'}',
      };
    }
    final scored = scoredResult.data!;
    final selected = scored.take(questionCount).toList();
    final questionIds = selected.map((s) => s.question.id).toList();
    final topics = selected.map((s) => s.question.topicId).toSet().toList();

    final topicsCovered = weakTopics
        .where((t) => topics.contains(t.topicId))
        .map((t) => t.topicId)
        .toList();

    return {
      'success': true,
      'mode': 'weak_areas',
      'questionCount': questionIds.length,
      'topicsCovered': topicsCovered.isNotEmpty ? topicsCovered : topics,
      'questionIds': questionIds,
    };
  }

  Future<Map<String, dynamic>> _createTopicFocusSession({
    String? subjectId,
    String? topicId,
    required int questionCount,
  }) async {
    if (subjectId == null || subjectId.isEmpty) {
      return {'success': false, 'error': 'subjectId is required for topic_focus mode'};
    }
    if (topicId == null || topicId.isEmpty) {
      return {'success': false, 'error': 'topicId is required for topic_focus mode'};
    }

    final (value: topicQuestionData, error: topicQuestionError) =
        AgentTool.readResult(
      await _questionRepo.getAll(),
      tool: name,
      context: 'loading questions for topic "$topicId"',
    );
    if (topicQuestionError != null) return topicQuestionError;
    final allQuestions = topicQuestionData ?? const [];
    final topicQuestions = allQuestions
        .where((q) =>
            q.topicId.normalized == topicId &&
            q.subjectId.normalized == subjectId)
        .toList();

    if (topicQuestions.isEmpty) {
      return {
        'success': true,
        'mode': 'topic_focus',
        'questionCount': 0,
        'message': 'No questions found for this topic.',
        'questionIds': <String>[],
      };
    }

    final scoredResult = await _scorer.scoreQuestions(topicQuestions);
    if (scoredResult.isFailure) {
      _logger.w('Readiness scoring failed (topic)', scoredResult.error);
      return {
        'success': false,
        'error':
            'Could not load mastery data to order topic questions: ${scoredResult.error ?? 'unknown error'}',
      };
    }
    final scored = scoredResult.data!;
    final selected = scored.take(questionCount).toList();
    final questionIds = selected.map((s) => s.question.id).toList();

    return {
      'success': true,
      'mode': 'topic_focus',
      'questionCount': questionIds.length,
      'topicsCovered': [topicId],
      'questionIds': questionIds,
    };
  }

  Future<Map<String, dynamic>> _createAtRiskSession({
    String? subjectId,
    required int questionCount,
  }) async {
    final (:studentId, :error) = AgentTool.readStudentId(
      _studentIdService.getStudentId(),
      tool: name,
    );
    if (error != null) return error;
    await _masteryService.init();

    final (value: atRiskQuestionsData, error: atRiskError) =
        AgentTool.readResult(
      await _masteryService.getAtRiskQuestions(studentId!),
      tool: name,
      context: 'loading at-risk questions',
    );
    // A failed mastery read must not look like "no at-risk questions".
    if (atRiskError != null) return atRiskError;
    final atRiskData = atRiskQuestionsData ?? const [];

    if (atRiskData.isEmpty) {
      return {
        'success': true,
        'mode': 'at_risk',
        'questionCount': 0,
        'message': 'No at-risk questions detected. Your mastery is looking solid!',
        'questionIds': <String>[],
      };
    }

    final atRiskIds = atRiskData.map((a) => a.questionId).toSet();
    final (value: atRiskQuestionData, error: atRiskQuestionError) =
        AgentTool.readResult(
      await _questionRepo.getAll(),
      tool: name,
      context: 'loading questions for at-risk session',
    );
    if (atRiskQuestionError != null) return atRiskQuestionError;
    final allQuestions = atRiskQuestionData ?? const [];
    final atRiskQuestions = allQuestions
        .where((q) =>
            atRiskIds.contains(q.id) &&
            (subjectId == null || q.subjectId.normalized == subjectId))
        .toList();

    if (atRiskQuestions.isEmpty) {
      return {
        'success': true,
        'mode': 'at_risk',
        'questionCount': 0,
        'message': 'At-risk questions detected but matching questions not found in the question bank.',
        'questionIds': <String>[],
      };
    }

    final scoredResult = await _scorer.scoreQuestions(atRiskQuestions);
    if (scoredResult.isFailure) {
      _logger.w('Readiness scoring failed (at-risk)', scoredResult.error);
      return {
        'success': false,
        'error':
            'Could not load mastery data to order at-risk questions: ${scoredResult.error ?? 'unknown error'}',
      };
    }
    final scored = scoredResult.data!;
    final selected = scored.take(questionCount).toList();
    final questionIds = selected.map((s) => s.question.id).toList();
    final topics = selected.map((s) => s.question.topicId).toSet().toList();

    return {
      'success': true,
      'mode': 'at_risk',
      'questionCount': questionIds.length,
      'topicsCovered': topics,
      'questionIds': questionIds,
    };
  }

  Future<Map<String, dynamic>> _createExamSession({
    String? subjectId,
    String? topicId,
    required int questionCount,
    required int durationMinutes,
    int? easyCount,
    int? mediumCount,
    int? hardCount,
  }) async {
    if (subjectId == null || subjectId.isEmpty) {
      return {'success': false, 'error': 'subjectId is required for exam mode'};
    }

    final (value: examQuestionData, error: examQuestionError) =
        AgentTool.readResult(
      await _questionRepo.getAll(),
      tool: name,
      context: 'loading questions for exam',
    );
    if (examQuestionError != null) return examQuestionError;
    final allQuestions = examQuestionData ?? const [];

    final config = ExamConfig(
      durationMinutes: durationMinutes,
      questionCount: questionCount,
      easyCount: easyCount,
      mediumCount: mediumCount,
      hardCount: hardCount,
      topicIds: topicId != null && topicId.isNotEmpty ? [topicId] : null,
      subjectId: subjectId,
    );

    final selected = _examSessionService.selectQuestions(
      pool: allQuestions,
      config: config,
    );

    if (selected.isEmpty) {
      return {
        'success': true,
        'mode': 'exam',
        'questionCount': 0,
        'message': 'No questions available for the specified exam criteria.',
        'questionIds': <String>[],
      };
    }

    final questionIds = selected.map((q) => q.id).toList();
    final topics = selected.map((q) => q.topicId).toSet().toList();

    final easySelected = selected.where((q) => q.difficulty <= 1).length;
    final mediumSelected = selected.where((q) => q.difficulty == 2).length;
    final hardSelected = selected.where((q) => q.difficulty >= 3).length;

    return {
      'success': true,
      'mode': 'exam',
      'questionCount': questionIds.length,
      'durationMinutes': durationMinutes,
      'topicsCovered': topics,
      'difficultyBreakdown': {
        'easy': easySelected,
        'medium': mediumSelected,
        'hard': hardSelected,
      },
      'questionIds': questionIds,
    };
  }
}
