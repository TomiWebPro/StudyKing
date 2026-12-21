import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/string_extensions.dart';

class GetWeakTopicsTool extends AgentTool {
  final MasteryGraphService _masteryService;
  final StudentIdService _studentIdService;

  GetWeakTopicsTool({
    required MasteryGraphService masteryService,
    required StudentIdService studentIdService,
  })  : _masteryService = masteryService,
        _studentIdService = studentIdService;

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
        'description': 'Optional subject ID to scope weak topics to a single syllabus.',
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

    final (value: weakTopics, error: weakTopicsError) = AgentTool.readResult(
      await _masteryService.getWeakTopics(
        studentId!,
        subjectId: normalizedSubjectId.isEmpty ? null : normalizedSubjectId,
      ),
      tool: name,
      context: 'loading weak topics',
    );
    if (weakTopicsError != null) return weakTopicsError;

    final (value: atRiskQuestions, error: atRiskError) = AgentTool.readResult(
      await _masteryService.getAtRiskQuestions(studentId),
      tool: name,
      context: 'loading at-risk questions',
    );
    if (atRiskError != null) return atRiskError;

    final weak = weakTopics ?? const <MasteryState>[];
    final atRisk = atRiskQuestions ?? const <QuestionMasteryState>[];

    return {
      'success': true,
      'weakTopicCount': weak.length,
      'weakTopics': weak
          .map((t) => {
        'topicId': t.topicId,
        'subjectId': t.subjectId,
        'accuracy': t.accuracy,
        'reviewUrgency': t.reviewUrgency,
        'readinessScore': t.readinessScore,
      })
          .toList(),
      'atRiskQuestionCount': atRisk.length,
    };
  }
}
