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
      // Result-returning repositories report failures as values, so
      // check each one; discarding them (or the old capture-only flow)
      // reported success for a box that never opened.
      final topicResult = await topicRepository.init();
      if (topicResult.isFailure) {
        _logger.w('TopicRepository.init failed', topicResult.error);
        return Result.failure(topicResult.error);
      }
      await questionRepository.init();
      final attemptResult = await attemptRepository.init();
      if (attemptResult.isFailure) {
        _logger.w('AttemptRepository.init failed', attemptResult.error);
        return Result.failure(attemptResult.error);
      }
      await lessonRepository.init();
      final sessionResult = await sessionRepository.init();
      if (sessionResult.isFailure) {
        _logger.w('SessionRepository.init failed', sessionResult.error);
        return Result.failure(sessionResult.error);
      }
      await subjectRepository.init();
      final conversationResult = await conversationRepository.init();
      if (conversationResult.isFailure) {
        _logger.w('ConversationRepository.init failed', conversationResult.error);
        return Result.failure(conversationResult.error);
      }
      final tutorSessionResult = await tutorSessionRepository.init();
      if (tutorSessionResult.isFailure) {
        _logger.w('TutorSessionRepository.init failed', tutorSessionResult.error);
        return Result.failure(tutorSessionResult.error);
      }
      _logger.i('All repositories initialized successfully');
      return Result.success(null);
    } catch (e, st) {
      _logger.w('DatabaseService.init failed', e, st);
      return Result.failure(e.toString());
    }
  }
}
