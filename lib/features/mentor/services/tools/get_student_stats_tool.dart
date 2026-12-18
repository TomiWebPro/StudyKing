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
    final studentIdResult = _studentIdService.getStudentId();
    if (studentIdResult.isFailure) {
      _logger.w('Failed to resolve student id', studentIdResult.error);
      return {
        'success': false,
        'error': studentIdResult.error ?? 'Failed to resolve student id',
      };
    }
    final studentId = studentIdResult.data ?? '';
    final statsResult = await _progressTracker.getOverallStats(studentId);
    if (statsResult.isFailure) {
      // A failed stats read must not look like a student with zero activity.
      _logger.w('Failed to load overall stats', statsResult.error);
      return {
        'success': false,
        'error': statsResult.error ?? 'Failed to load student stats',
      };
    }
    final stats = statsResult.data ?? <String, dynamic>{};
    return {
      'totalAttempts': stats['totalAttempts'] ?? 0,
      'correctAttempts': stats['correctAttempts'] ?? 0,
      'accuracy': stats['accuracy'] ?? 0,
      'topicsStudied': stats['topicsStudied'] ?? 0,
      'weeklyActivity': stats['weeklyActivity'] ?? 0,
      'totalStudyTimeHours': stats['totalStudyTimeHours'] ?? 0,
    };
  }
}
