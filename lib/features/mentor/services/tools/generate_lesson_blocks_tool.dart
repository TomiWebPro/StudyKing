import 'package:flutter/material.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class GenerateLessonBlocksTool extends AgentTool {
  final LessonAgentService _lessonAgentService;
  final String _localeName;

  GenerateLessonBlocksTool({required LessonAgentService lessonAgentService, required String localeName})
      : _lessonAgentService = lessonAgentService,
        _localeName = localeName;

  @override
  String get name => 'generate_lesson_blocks';

  @override
  String get description =>
      'Generate structured lesson blocks (slides, text, examples, exercises, quiz, summary) for a topic.';

  @override
  Map<String, dynamic> get parameters => {
    'type': 'object',
    'properties': {
      'subjectId': {'type': 'string', 'description': 'Subject ID'},
      'topicId': {'type': 'string', 'description': 'Topic ID'},
      'topicTitle': {'type': 'string', 'description': 'Topic title'},
      'localeName': {
        'type': 'string',
        'description': 'Locale for content',
        'default': 'en',
      },
    },
    'required': ['subjectId', 'topicId', 'topicTitle'],
  };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final l10n = lookupAppLocalizations(Locale(_localeName));
    final subjectId = args['subjectId']?.toString().trim() ?? '';
    final topicId = args['topicId']?.toString().trim() ?? '';
    final topicTitle = args['topicTitle']?.toString().trim() ?? '';

    // The Lesson is persisted under these ids and only reachable again
    // through getBySubject/getByTopic: empty ids would save an orphaned,
    // unreachable Lesson while reporting success.
    if (subjectId.isEmpty || topicId.isEmpty) {
      return {
        'success': false,
        'message': l10n.toolGenerateBlocksFail,
        'error': 'subjectId and topicId are required and must be non-empty',
      };
    }

    final lessonResult = await _lessonAgentService.generateLesson(
      subjectId: subjectId,
      topicId: topicId,
      topicTitle: topicTitle,
      localeName: (args['localeName'] as String?) ?? _localeName,
    );

    if (lessonResult.isFailure || lessonResult.data == null) {
      return {
        'success': false,
        'message': l10n.toolGenerateBlocksFail,
        'error': lessonResult.error,
      };
    }
    final lesson = lessonResult.data!;

    return {
      'success': true,
      'lessonId': lesson.id,
      'blockCount': lesson.blocks.length,
      'title': lesson.title,
    };
  }
}
