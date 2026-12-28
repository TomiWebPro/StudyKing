import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/token_estimator.dart';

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
        // Student scope comes from the session (StudentIdService), never
        // from LLM-supplied arguments (#2021).
        'properties': <String, dynamic>{},
        'required': [],
      };

  @override
  TokenEstimate estimateTokens(
    Map<String, dynamic> args, {
    Map<String, dynamic> context = const {},
  }) {
    // No LLM call: the tool only reads mastery data, so it declares a zero
    // token estimate. The IdleExecutor cap gate is skipped for zero-estimate
    // tasks (the master switch still applies) - otherwise an exhausted
    // background cap would defer this free task forever (#2027).
    return const TokenEstimate(input: 0, output: 0);
  }

  @override
  PrepCpuClass get cpuClass => PrepCpuClass.light;

  @override
  PrepCategory get prepCategory => PrepCategory.background;

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    // `args` is untrusted LLM JSON: an LLM-supplied studentId must never
    // select whose mastery data is read. Every other student-scoped tool
    // ignores it and so does this one (#2021).
    final requestedStudentId = args['studentId'];
    if (requestedStudentId is String && requestedStudentId.isNotEmpty) {
      _logger.w(
        'Ignoring LLM-supplied studentId in refresh_mastery; '
        'using the session student',
      );
    }
    // A failed/empty student id is an error, never a query id.
    final (studentId: id, error: readError) = AgentTool.readStudentId(
      _studentIdService.getStudentId(),
      tool: name,
    );
    if (readError != null) return readError;
    final studentId = id!;

    // Vision §4.2: consult the preparation budget. Light tasks (no LLM calls)
    // proceed even when a category cap is exhausted — the check is advisory
    // — but we log so the student can see budget pressure in the task manager.
    final budget = _budgetService;
    if (budget != null && !budget.canSpend(prepCategory, estimateTokens(args).total)) {
      _logger.d(
        'Mastery refresh proceeding despite budget pressure for '
        '${prepCategory.taskTypeKey} (light task, no LLM call)',
      );
    }

    try {
      // #405: one shared completion contract. Both mastery reads are checked:
      // a failed read fails the task instead of being rendered as an empty
      // result (failure-as-empty), and success settles the task with the
      // actual usage (0 for this light tool, which makes no LLM call).
      final refreshResult = await runPrepTask(
        taskManager: _taskManager,
        feature: 'mastery_refresh',
        modelId: 'background',
        body: () async {
          final weakResult = await _masteryService.getWeakTopics(studentId);
          if (weakResult.isFailure) {
            return Result.failure(
              weakResult.error ?? 'Failed to read weak topics',
            );
          }
          final atRiskResult = await _masteryService.getAtRiskQuestions(
            studentId,
          );
          if (atRiskResult.isFailure) {
            return Result.failure(
              atRiskResult.error ?? 'Failed to read at-risk questions',
            );
          }
          return Result.success((
            weakTopics: weakResult.data ?? const [],
            atRiskQuestions: atRiskResult.data ?? const [],
          ));
        },
      );

      if (refreshResult.isFailure) {
        return {'success': false, 'error': refreshResult.error};
      }
      final stats = refreshResult.data!;

      return {
        'success': true,
        'studentId': studentId,
        'weakTopicCount': stats.weakTopics.length,
        'atRiskQuestionCount': stats.atRiskQuestions.length,
      };
    } catch (e) {
      _logger.w('Mastery refresh failed: $e', e);
      return {'success': false, 'error': e.toString()};
    }
  }
}
