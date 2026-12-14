import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/logger.dart';

class GetWeakTopicsTool extends AgentTool {
  static final Logger _logger = const Logger('GetWeakTopicsTool');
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
    final idResult = _studentIdService.getStudentId();
    if (idResult.isFailure) {
      _logger.w(
        'get_weak_topics failed to resolve student ID: ${idResult.error}',
        idResult.error,
      );
      return {
        'success': false,
        'error': idResult.error ?? 'Failed to resolve student ID',
      };
    }
    final studentId = idResult.data ?? '';
    if (studentId.isEmpty) {
      return {'success': false, 'error': 'No student ID available'};
    }
    final subjectId = AgentTool.stringArg(args, 'subjectId');
    final weakResult = await _masteryService.getWeakTopics(
      studentId,
      subjectId: subjectId != null && subjectId.isNotEmpty ? subjectId : null,
    );
    if (weakResult.isFailure) {
      _logger.w(
        'get_weak_topics failed to load weak topics: ${weakResult.error}',
        weakResult.error,
      );
      return {
        'success': false,
        'error': weakResult.error ?? 'Failed to load weak topics',
      };
    }
    final atRiskResult = await _masteryService.getAtRiskQuestions(studentId);
    if (atRiskResult.isFailure) {
      _logger.w(
        'get_weak_topics failed to load at-risk questions: '
        '${atRiskResult.error}',
        atRiskResult.error,
      );
      return {
        'success': false,
        'error': atRiskResult.error ?? 'Failed to load at-risk questions',
      };
    }

    final weakTopics = weakResult.data ?? [];
    final atRiskQuestions = atRiskResult.data ?? [];

    return {
      'weakTopicCount': weakTopics.length,
      'weakTopics': weakTopics
          .map((t) => {
        'topicId': t.topicId,
        'subjectId': t.subjectId,
        'accuracy': t.accuracy,
        'reviewUrgency': t.reviewUrgency,
        'readinessScore': t.readinessScore,
      })
          .toList(),
      'atRiskQuestionCount': atRiskQuestions.length,
    };
  }
}
