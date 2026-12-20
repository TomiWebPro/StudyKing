import '../errors/result.dart';
import '../utils/logger.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';

/// Kept as an initialization coordinator only.
/// Repositories should be injected individually where needed going forward.
class DatabaseService {
  static final Logger _logger = const Logger('DatabaseService');
  final TopicRepository topicRepository;
  final QuestionRepository questionRepository;
  final AttemptRepository attemptRepository;
  final LessonRepository lessonRepository;
  final SessionRepository sessionRepository;
  final SubjectRepository subjectRepository;
  final ConversationRepository conversationRepository;
  final TutorSessionRepository tutorSessionRepository;

  DatabaseService({
    required this.topicRepository,
    required this.questionRepository,
    required this.attemptRepository,
    required this.lessonRepository,
    required this.sessionRepository,
    required this.subjectRepository,
    required this.conversationRepository,
    required this.tutorSessionRepository,
  });

  Future<Result<void>> init() async {
    try {
      // Every repository reports open failures as a Result value; check
      // each one so a box that never opened is never reported as success.
      final repositories = <String, Future<Result<void>> Function()>{
        'TopicRepository': topicRepository.init,
        'QuestionRepository': questionRepository.init,
        'AttemptRepository': attemptRepository.init,
        'LessonRepository': lessonRepository.init,
        'SessionRepository': sessionRepository.init,
        'SubjectRepository': subjectRepository.init,
        'ConversationRepository': conversationRepository.init,
        'TutorSessionRepository': tutorSessionRepository.init,
      };
      for (final entry in repositories.entries) {
        final result = await entry.value();
        if (result.isFailure) {
          _logger.w('${entry.key}.init failed', result.error);
          return Result.failure(result.error);
        }
      }
      _logger.i('All repositories initialized successfully');
      return Result.success(null);
    } catch (e, st) {
      _logger.w('DatabaseService.init failed', e, st);
      return Result.failure(e.toString());
    }
  }
}
