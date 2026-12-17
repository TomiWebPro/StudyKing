import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';

class GetLessonHistoryTool extends AgentTool {
  final LessonRepository _lessonRepository;
  final TutorSessionRepository _tutorSessionRepository;
  final StudentIdService _studentIdService;

  GetLessonHistoryTool({
    required LessonRepository lessonRepository,
    required TutorSessionRepository tutorSessionRepository,
    required StudentIdService studentIdService,
  })  : _lessonRepository = lessonRepository,
        _tutorSessionRepository = tutorSessionRepository,
        _studentIdService = studentIdService;

  @override
  String get name => 'get_lesson_history';

  @override
  String get description =>
      'Query past lesson records, content, and performance. '
      'Use this to answer questions like "What did we cover in the last lesson?", '
      '"Remind me about integration", or "Show me my calculus lessons".';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'subjectId': {
            'type': 'string',
            'description': 'Filter lessons by subject ID',
          },
          'topicId': {
            'type': 'string',
            'description': 'Filter lessons by topic ID',
          },
          'daysBack': {
            'type': 'integer',
            'default': 30,
            'description': 'How far back to look in days (default 30)',
          },
          'limit': {
            'type': 'integer',
            'default': 5,
            'description': 'Maximum number of lessons to return (default 5)',
          },
          'includeContent': {
            'type': 'boolean',
            'default': false,
            'description': 'Include full lesson block content (default false)',
          },
        },
        'required': [],
      };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    // Normalize once: empty/whitespace-only ids from the LLM mean
    // "no filter", not a filter for a nonexistent subject/topic.
    final normalizedSubjectId = (args['subjectId'] as String?)?.normalized;
    final subjectId =
        (normalizedSubjectId == null || normalizedSubjectId.isEmpty)
            ? null
            : normalizedSubjectId;
    final normalizedTopicId = (args['topicId'] as String?)?.normalized;
    final topicId = (normalizedTopicId == null || normalizedTopicId.isEmpty)
        ? null
        : normalizedTopicId;
    final daysBack = AgentTool.boundedIntArg(
      args,
      'daysBack',
      fallback: 30,
      min: 1,
      max: 365,
    );
    final limit = AgentTool.boundedIntArg(
      args,
      'limit',
      fallback: 5,
      min: 1,
      max: 50,
    );
    final includeContent = args['includeContent'] as bool? ?? false;

    final cutoff = DateTime.now().subtract(Duration(days: daysBack));

    // Every lesson read goes through the shared Result helper: a repository
    // failure must surface as a tool error, never as "No lessons found".
    final Future<Result<List<Lesson>>> Function() readLessons;
    final String readContext;
    if (subjectId != null && topicId != null) {
      readLessons = () => _lessonRepository.getBySubjectAndTopic(subjectId, topicId);
      readContext = 'loading lessons for subject "$subjectId" and topic "$topicId"';
    } else if (subjectId != null) {
      readLessons = () => _lessonRepository.getBySubject(subjectId);
      readContext = 'loading lessons for subject "$subjectId"';
    } else if (topicId != null) {
      readLessons = () => _lessonRepository.getByTopic(topicId);
      readContext = 'loading lessons for topic "$topicId"';
    } else {
      readLessons = _lessonRepository.getAll;
      readContext = 'loading lessons';
    }

    final (value: loadedLessons, error: lessonsError) = AgentTool.readResult(
      await readLessons(),
      tool: name,
      context: readContext,
    );
    if (lessonsError != null) return lessonsError;

    var lessons = loadedLessons ?? const <Lesson>[];
    lessons = lessons.where((l) => l.createdAt.isAfter(cutoff)).toList();
    lessons.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    // Count every match before paging: the returned page is not the total.
    final totalFound = lessons.length;
    lessons = lessons.take(limit).toList();

    if (lessons.isEmpty) {
      return {
        'success': true,
        'lessons': <Map<String, dynamic>>[],
        'totalFound': 0,
        'message': 'No lessons found matching the criteria.',
      };
    }

    // The session read is where performance data comes from: a failure here
    // must be surfaced, not silently stripped from otherwise-returned lessons.
    final (studentId: id, error: studentIdError) = AgentTool.readStudentId(
      _studentIdService.getStudentId(),
      tool: name,
    );
    if (studentIdError != null) return studentIdError;

    final (value: sessions, error: sessionsError) = AgentTool.readResult(
      await _tutorSessionRepository.getStudentSessions(id!),
      tool: name,
      context: 'loading tutor sessions for student "$id"',
    );
    if (sessionsError != null) return sessionsError;

    final allSessions = sessions ?? const <TutorSession>[];
    // Keep the newest session per lesson: a retaken lesson must report
    // its latest attempt, not whichever session the loop visited last.
    // Pick by max startTime explicitly so this does not depend on the
    // repository's sort order (#962).
    final sessionMap = <String, TutorSession>{};
    for (final session in allSessions) {
      final lessonId = session.lessonId;
      if (lessonId == null) continue;
      final existing = sessionMap[lessonId];
      if (existing == null ||
          session.startTime.isAfter(existing.startTime)) {
        sessionMap[lessonId] = session;
      }
    }

    final lessonData = lessons.map((lesson) {
      final session = sessionMap[lesson.id];
      final blockTypes =
          lesson.blocks.map((b) => b.type.name).toSet().toList();

      final data = <String, dynamic>{
        'id': lesson.id,
        'title': lesson.title,
        'subjectId': lesson.subjectId,
        'topicId': lesson.topicId,
        'date': lesson.createdAt.toIso8601String(),
        'blocksCount': lesson.blocks.length,
        'blockTypes': blockTypes,
        'difficulty': lesson.difficulty,
      };

      if (session != null) {
        data['performance'] = {
          'questionsAsked': session.questionsAsked,
          'questionsCorrect': session.questionsCorrect,
          'accuracy': session.accuracy,
          // Actual session length, not wall-clock age: elapsedMinutes on
          // the model is now-relative and grows forever for past sessions.
          'elapsedMinutes':
              session.endTime?.difference(session.startTime).inMinutes,
        };
        if (session.tutorNotes != null && session.tutorNotes!.isNotEmpty) {
          data['summary'] = session.tutorNotes;
        }
      }

      if (includeContent) {
        data['blocks'] = lesson.blocks.map((b) => {
              'id': b.id,
              'type': b.type.name,
              'content': b.content,
              'order': b.order,
            }).toList();
      }

      return data;
    }).toList();

    return {
      'success': true,
      'lessons': lessonData,
      'totalFound': totalFound,
    };
  }
}
