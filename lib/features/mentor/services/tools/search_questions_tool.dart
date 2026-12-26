import 'package:studyking/core/services/text_retrieval.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';

class SearchQuestionsTool extends AgentTool {
  final QuestionRepository _questionRepo;

  SearchQuestionsTool({required QuestionRepository questionRepo})
      : _questionRepo = questionRepo;

  @override
  String get name => 'search_questions';

  @override
  String get description =>
      'Search for questions by subject, topic, or keyword.';

  @override
  Map<String, dynamic> get parameters => {
    'type': 'object',
    'properties': {
      'subjectId': {'type': 'string', 'description': 'Filter by subject ID'},
      'topicId': {'type': 'string', 'description': 'Filter by topic ID'},
      'keyword': {'type': 'string', 'description': 'Search keyword'},
      'limit': {
        'type': 'integer',
        'description': 'Max results',
        'default': 10,
      },
    },
    'required': [],
  };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final subjectId = args['subjectId'] as String?;
    final topicId = args['topicId'] as String?;
    final keyword = args['keyword'] as String?;
    final limit = AgentTool.boundedIntArg(
      args,
      'limit',
      fallback: 10,
      min: 1,
      max: 50,
    );

    final result = subjectId != null && subjectId.isNotEmpty
        ? await _questionRepo.getBySubject(subjectId)
        : await _questionRepo.getAll();
    if (result.isFailure) {
      // An unreadable question bank must not look like "0 questions found".
      return {
        'success': false,
        'error': result.error ?? 'Failed to search questions',
        'count': 0,
        'questions': <Map<String, dynamic>>[],
      };
    }
    List<Question> questions = result.data ?? [];

    if (topicId != null && topicId.isNotEmpty) {
      questions = questions.where((q) => q.topicId == topicId).toList();
    }
    if (keyword != null && keyword.isNotEmpty) {
      final normalized = TextRetrieval.normalizeQuery(keyword);
      questions = questions
          .where(
            (q) => TextRetrieval.matchesAny([q.text, q.topic ?? ''], normalized),
          )
          .toList();
    }

    questions = questions.take(limit).toList();
    return {
      'count': questions.length,
      'questions': questions.map((q) => {
        'id': q.id,
        'text': q.text,
        'type': q.type.name,
        'difficulty': q.difficulty,
        'topicId': q.topicId,
        'subjectId': q.subjectId,
      }).toList(),
    };
  }
}
