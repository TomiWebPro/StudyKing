import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/mentor/services/tools/prep_tool.dart';

/// Refresh mastery analysis as an off-period prep task (Vision Next-Term
/// §4.1, §4.3).
///
/// Identifies weak topics and at-risk questions and reports their counts for
/// the mentor to review. This is a read-only summary: no readiness scores or
/// proposed actions are produced, and nothing is committed.
///
/// This tool is [PrepCpuClass.light] — it only reads existing data, no LLM
/// calls — so it proceeds immediately even under CPU pressure.
class RefreshMasteryTool extends PrepTool {
  static final Logger _logger = const Logger('RefreshMasteryTool');

  final MasteryGraphService _masteryService;
  final StudentIdService _studentIdService;
  final LlmTaskManager? _taskManager;
  // ignore: unused_field
  final LlmUsageMeter? _usageMeter;
  final PrepBudgetService? _budgetService;

  RefreshMasteryTool({
    required MasteryGraphService masteryService,
    required StudentIdService studentIdService,
    LlmTaskManager? taskManager,
    LlmUsageMeter? usageMeter,
    PrepBudgetService? budgetService,
  })  : _masteryService = masteryService,
        _studentIdService = studentIdService,
        _taskManager = taskManager,
        _usageMeter = usageMeter,
        _budgetService = budgetService;

  @override
  String get name => 'refresh_mastery';

  @override
  String get description =>
      'Summarize weak topics and at-risk questions for the mentor to review. '
      'Returns counts only (weakTopicCount, atRiskQuestionCount) - no '
      'readiness scores or proposed actions are produced.';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'studentId': {
            'type': 'string',
            'description': 'Student ID (uses StudentIdService if omitted)',
          },
        },
        'required': [],
      };

  // No LLM call: the tool only reads mastery data, so it declares a zero
  // token estimate. The IdleExecutor cap gate is skipped for zero-estimate
  // tasks (the master switch still applies) - otherwise an exhausted
  // background cap would defer this free task forever (#2027).
  @override
  int get estimatedInputTokens => 0;

  @override
  int get estimatedOutputTokens => 0;

  @override
  PrepCpuClass get cpuClass => PrepCpuClass.light;

  @override
  PrepCategory get prepCategory => PrepCategory.background;

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final explicitStudentId = args['studentId'] as String? ?? '';
    final studentId = explicitStudentId.isNotEmpty
        ? explicitStudentId
        : (_studentIdService.getStudentId().data ?? '');

    if (studentId.isEmpty) {
      return {'success': false, 'error': 'No student ID available'};
    }

    // Vision §4.2: consult the preparation budget. Light tasks (no LLM calls)
    // proceed even when a category cap is exhausted — the check is advisory
    // — but we log so the student can see budget pressure in the task manager.
    final budget = _budgetService;
    if (budget != null && !budget.canSpend(prepCategory, estimatedTotalTokens)) {
      _logger.d(
        'Mastery refresh proceeding despite budget pressure for '
        '${prepCategory.taskTypeKey} (light task, no LLM call)',
      );
    }

    final taskId = _taskManager?.createTask(
          feature: 'mastery_refresh',
          modelId: 'background',
          taskType: prepCategory.taskTypeKey,
        ) ??
        '';
    if (taskId.isNotEmpty) _taskManager?.startTask(taskId);

    try {
      final weakResult = await _masteryService.getWeakTopics(studentId);
      if (weakResult.isFailure) {
        return _failure(taskId, 'getWeakTopics', weakResult.error);
      }
      final atRiskResult =
          await _masteryService.getAtRiskQuestions(studentId);
      if (atRiskResult.isFailure) {
        return _failure(taskId, 'getAtRiskQuestions', atRiskResult.error);
      }

      final weakTopics = weakResult.data!;
      final atRiskQuestions = atRiskResult.data!;

      if (taskId.isNotEmpty) {
        _taskManager?.completeTask(
          taskId,
          tokensUsed: 0,
        );
      }

      return {
        'success': true,
        'studentId': studentId,
        'weakTopicCount': weakTopics.length,
        'atRiskQuestionCount': atRiskQuestions.length,
      };
    } catch (e) {
      _logger.w('Mastery refresh failed: $e', e);
      if (taskId.isNotEmpty) _taskManager?.failTask(taskId, e.toString());
      return {'success': false, 'error': e.toString()};
    }
  }

  /// Reports a failed mastery read as a failure: the parent task is marked
  /// failed and the tool returns `success: false` with the error, so the
  /// mentor never reads a masked failure as "nothing to review" (#2404).
  Map<String, dynamic> _failure(
    String taskId,
    String operation,
    String? error,
  ) {
    final message = '$operation failed: ${error ?? 'Unknown error'}';
    _logger.w('Mastery refresh failed: $message');
    if (taskId.isNotEmpty) _taskManager?.failTask(taskId, message);
    return {'success': false, 'error': message};
  }
}
