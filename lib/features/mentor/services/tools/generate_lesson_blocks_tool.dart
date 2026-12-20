import 'package:studyking/features/mentor/services/tools/pre_generate_lesson_tool.dart';

/// Mentor-facing name for lesson pre-generation.
///
/// #3750: this tool used to extend `AgentTool` and call the lesson agent
/// directly from the chat turn, bypassing the preparation budget, the
/// per-subject preparation opt-in and the IdleExecutor deferral that
/// [PreGenerateLessonTool] enforces. It is now the same prep tool under the
/// mentor-facing name, so every invocation is gated, priced and attributed
/// identically. The two names are kept because mentor prompts and tool
/// traces refer to `generate_lesson_blocks`.
class GenerateLessonBlocksTool extends PreGenerateLessonTool {
  final String _localeName;

  GenerateLessonBlocksTool({
    required super.lessonAgentService,
    required String localeName,
    super.taskManager,
    super.usageMeter,
    super.budgetService,
    super.notificationService,
  }) : _localeName = localeName;

  @override
  String get name => 'generate_lesson_blocks';

  @override
  String get description =>
      'Generate structured lesson blocks (slides, text, examples, exercises, quiz, summary) for a topic.';

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) =>
      super.execute({...args, 'localeName': args['localeName'] ?? _localeName});
}
