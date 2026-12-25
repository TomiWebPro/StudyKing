import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';

class GetWeakTopicsTool extends AgentTool {
  final MasteryGraphService _masteryService;
  final StudentIdService _studentIdService;
  final QuestionRepository? _questionRepo;

  GetWeakTopicsTool({
    required MasteryGraphService masteryService,
    required StudentIdService studentIdService,
    QuestionRepository? questionRepo,
  })  : _masteryService = masteryService,
        _studentIdService = studentIdService,
        _questionRepo = questionRepo;

  @override
  String get name => 'get_weak_topics';

  @override
  String get description =>
      'Get weak or at-risk topics that need student attention.';

  @override
  Map<String, dynamic> get parameters => {
    'type': 'object',
    'properties': {
      'subjectId': {
        'type': 'string',
        'description': 'Optional subject ID to scope weak topics and '
            'at-risk questions to a single syllabus.',
      },
    },
    'required': [],
  };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    // A failed/empty student id is an error, never a query id: answering for
    // '' would silently report a nonexistent student as healthy (#2295).
    final (:studentId, :error) = AgentTool.readStudentId(
      _studentIdService.getStudentId(),
      tool: name,
    );
    if (error != null) return error;

    // Normalize so padded/case-variant ids (" math ", "Math") match the
    // exact-match repository filter; empty means all subjects.
    final normalizedSubjectId =
        (args['subjectId']?.toString() ?? '').normalized;
    final hasSubjectFilter = normalizedSubjectId.isNotEmpty;

    final (value: weakTopics, error: weakTopicsError) = AgentTool.readResult(
      await _masteryService.getWeakTopics(
        studentId!,
        subjectId: hasSubjectFilter ? normalizedSubjectId : null,
      ),
      tool: name,
      context: 'loading weak topics',
    );
    if (weakTopicsError != null) return weakTopicsError;

    final weak = weakTopics ?? const <MasteryState>[];

    // #2062: question mastery is keyed by question id only, so the at-risk
    // list cannot be scoped by itself. Resolve the requested subject's
    // questions once and keep only at-risk items that belong to it.
    var questionsById = const <String, Question>{};
    if (hasSubjectFilter) {
      final questionRepo = _questionRepo;
      if (questionRepo == null) {
        // Without the question bank an at-risk question's subject is
        // unknowable: drop the at-risk data instead of presenting a global
        // count as if it belonged to the requested subject.
        return {
          'success': true,
          'weakTopicCount': weak.length,
          'weakTopics': weak.map(_weakTopicJson).toList(),
          'atRiskScope': 'unavailable',
        };
      }
      final (value: questions, error: questionsError) = AgentTool.readResult(
        await questionRepo.getAll(),
        tool: name,
        context: 'loading questions for subject scoping',
      );
      if (questionsError != null) return questionsError;
      questionsById = {
        for (final question in questions ?? const <Question>[])
          if (question.subjectId.normalized == normalizedSubjectId)
            question.id: question,
      };
    }

    final (value: atRiskQuestions, error: atRiskError) = AgentTool.readResult(
      await _masteryService.getAtRiskQuestions(studentId),
      tool: name,
      context: 'loading at-risk questions',
    );
    if (atRiskError != null) return atRiskError;

    final atRisk = (atRiskQuestions ?? const <QuestionMasteryState>[])
        .where((state) =>
            !hasSubjectFilter || questionsById.containsKey(state.questionId))
        .toList();

    return {
      'success': true,
      'weakTopicCount': weak.length,
      'weakTopics': weak.map(_weakTopicJson).toList(),
      'atRiskQuestionCount': atRisk.length,
      'atRiskQuestions': atRisk.map((state) {
        final question = questionsById[state.questionId];
        return {
          'questionId': state.questionId,
          if (question != null) 'topicId': question.topicId,
          if (question != null) 'subjectId': question.subjectId,
          'masteryLevel': state.masteryLevel,
          'reviewUrgency': state.reviewUrgency,
        };
      }).toList(),
    };
  }

  Map<String, dynamic> _weakTopicJson(MasteryState topic) => {
        'topicId': topic.topicId,
        'subjectId': topic.subjectId,
        'accuracy': topic.accuracy,
        'reviewUrgency': topic.reviewUrgency,
        'readinessScore': topic.readinessScore,
      };
}
