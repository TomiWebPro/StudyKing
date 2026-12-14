import 'package:flutter/material.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class GenerateLessonBlocksTool extends AgentTool {
  static final Logger _logger = const Logger('GenerateLessonBlocksTool');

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
    final subjectId = AgentTool.stringArg(args, 'subjectId');
    final topicId = AgentTool.stringArg(args, 'topicId');
    final topicTitle = AgentTool.stringArg(args, 'topicTitle');
    final missing = <String>[
      if (subjectId == null || subjectId.isEmpty) 'subjectId',
      if (topicId == null || topicId.isEmpty) 'topicId',
      if (topicTitle == null || topicTitle.isEmpty) 'topicTitle',
    ];
    if (missing.isNotEmpty) {
      final error = 'Missing required argument(s): ${missing.join(', ')}';
      _logger.w('generate_lesson_blocks validation failed: $error');
      return {'success': false, 'error': error, 'message': error};
    }

    final lesson = await _lessonAgentService.generateLesson(
      subjectId: subjectId!,
      topicId: topicId!,
      topicTitle: topicTitle!,
      localeName: AgentTool.stringArg(args, 'localeName') ?? _localeName,
    );

    final l10n = lookupAppLocalizations(Locale(_localeName));

    if (lesson == null) {
      return {'success': false, 'message': l10n.toolGenerateBlocksFail};
    }

    return {
      'success': true,
      'lessonId': lesson.id,
      'blockCount': lesson.blocks.length,
      'title': lesson.title,
    };
  }
}
