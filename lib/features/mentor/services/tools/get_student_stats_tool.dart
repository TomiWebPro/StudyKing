import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/logger.dart';

class GetStudentStatsTool extends AgentTool {
  static final Logger _logger = const Logger('GetStudentStatsTool');

  final StudyProgressTracker _progressTracker;
  final StudentIdService _studentIdService;

  GetStudentStatsTool({
    required StudyProgressTracker progressTracker,
    required StudentIdService studentIdService,
  })  : _progressTracker = progressTracker,
        _studentIdService = studentIdService;

  @override
  String get name => 'get_student_stats';

  @override
  String get description =>
      'Get overall student performance statistics and study data.';

  @override
  Map<String, dynamic> get parameters => {
    'type': 'object',
    'properties': {},
    'required': [],
  };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final studentId = _studentIdService.getStudentId().data ?? '';
    final statsResult = await _progressTracker.getOverallStats(studentId);
    if (statsResult.isFailure) {
      _logger.w(
        'get_student_stats failed for student $studentId: ${statsResult.error}',
      );
      return {
        'success': false,
        // LLM-facing invariant English per AGENTS.md; the model paraphrases
        // this for the student. Zeros are never returned here: a read failure
        // must not masquerade as "the student has not studied yet".
        'error':
            'Could not read study statistics: ${statsResult.error ?? 'unknown error'}. '
            'Do not treat this as zero activity.',
      };
    }
    final stats = statsResult.data ?? <String, dynamic>{};
    return {
      'success': true,
      'totalAttempts': stats['totalAttempts'] ?? 0,
      'correctAttempts': stats['correctAttempts'] ?? 0,
      'accuracy': stats['accuracy'] ?? 0,
      'topicsStudied': stats['topicsStudied'] ?? 0,
      'weeklyActivity': stats['weeklyActivity'] ?? 0,
      'totalStudyTimeHours': stats['totalStudyTimeHours'] ?? 0,
    };
  }
}
