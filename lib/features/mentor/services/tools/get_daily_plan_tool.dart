import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';

/// Read-only agent tool exposing the active study plan's schedule.
///
/// Before this tool the mentor could only mutate the plan (`modify_plan`) or
/// read past adherence aggregates, so "what's on my plan today?" was answered
/// blind to the plan it manages (#1480). This tool reads the active plan and
/// returns bounded per-day topics/targets plus the plan summary totals; it
/// never writes anything (verification is a plain read of
/// [PlannerService.loadExistingPlan]).
class GetDailyPlanTool extends AgentTool {
  static const int _defaultDays = 3;
  static const int _maxDays = 14;
  static const int _maxTopicsPerDay = 10;

  final PlannerService _plannerService;

  GetDailyPlanTool({required PlannerService plannerService})
      : _plannerService = plannerService;

  @override
  String get name => 'get_daily_plan';

  @override
  String get description =>
      "Read the active study plan's schedule without changing it: per-day "
      'topics, question/minute targets, rest days and the plan summary for '
      'today and the next days. Use it to answer "what is planned today?", '
      '"can I fit this today?" or to inspect the current schedule BEFORE '
      'proposing changes with modify_plan. This tool never modifies the plan.';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'days': {
            'type': 'integer',
            'description':
                'How many days to return starting today (default $_defaultDays, max $_maxDays).',
            'minimum': 1,
            'maximum': _maxDays,
          },
        },
        'required': <String>[],
      };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final requestedDays = AgentTool.boundedIntArg(
      args,
      'days',
      fallback: _defaultDays,
      min: 1,
      max: _maxDays,
    );

    final planResult = await _plannerService.loadExistingPlan();
    if (planResult.isFailure) {
      return AgentTool.errorPayload(
        tool: name,
        context: 'loading the active study plan',
        error: planResult.error,
      );
    }
    final plan = planResult.data;
    if (plan == null) {
      return {
        'success': false,
        'message':
            'No active study plan found. Use create_plan first to establish one.',
      };
    }

    final today = DateTime.now().dateOnly;
    final horizon = today.add(Duration(days: requestedDays - 1));
    final days = plan.dailyPlans
        .where((day) {
          final date = day.date.dateOnly;
          return !date.isBefore(today) && !date.isAfter(horizon);
        })
        .take(requestedDays)
        .map(_dayToJson)
        .toList();

    final summary = plan.summary;
    return {
      'success': true,
      'planId': plan.planId,
      'planName': plan.name,
      'targetMinutesPerDay': plan.targetMinutesPerDay,
      'targetQuestionsPerDay': plan.targetQuestionsPerDay,
      'totalPlanDays': plan.dailyPlans.length,
      'summary': {
        'totalQuestions': summary.totalQuestions,
        'totalMinutes': summary.totalMinutes,
        'newTopics': summary.newTopics,
        'reviewTopics': summary.reviewTopics,
        'estimatedCoverage': summary.estimatedCoverage,
        'focusAreas': summary.focusAreas,
      },
      'days': days,
      if (days.isEmpty)
        'message':
            'The active plan does not cover today or the next '
            '${requestedDays - 1} day(s); it runs from '
            '${_formatPlanDate(plan.generatedAt)} over '
            '${plan.dailyPlans.length} day(s).',
    };
  }

  /// Bounded projection of one plan day: enough for the model to reason about
  /// the schedule without flooding the context with review/stretch question
  /// id lists.
  static Map<String, dynamic> _dayToJson(DailyPlan day) {
    final topics = day.priorityTopics.take(_maxTopicsPerDay).map((topic) {
      return {
        'topicId': topic.topicId,
        'topicTitle': topic.topicTitle,
        'subjectId': topic.subjectId,
        'estimatedMinutes': topic.estimatedMinutes,
        'estimatedQuestions': topic.estimatedQuestions,
      };
    }).toList();
    return {
      'date': _formatPlanDate(day.date),
      'dayNumber': day.dayNumber,
      'isRestDay': day.isRestDay,
      'isCompleted': day.isCompleted,
      'focus': day.focus,
      'targetQuestions': day.targetQuestions,
      'targetMinutes': day.targetMinutes,
      'priorityTopics': topics,
      'reviewQuestionCount': day.reviewQuestionIds.length,
      'stretchGoalQuestionCount': day.stretchGoalQuestionIds.length,
    };
  }

  /// Locale-neutral ISO date for LLM-facing tool output.
  static String _formatPlanDate(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }
}
