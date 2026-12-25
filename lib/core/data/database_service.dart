import '../errors/data_failure.dart';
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

  Future<Result<void>> _stepResult(
    String name,
    Future<Result<void>> future,
  ) async {
    try {
      final result = await future;
      if (result.isFailure) {
        _logger.w('DatabaseService.init.$name failed', result.error);
        return Result.propagate(result);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('DatabaseService.init.$name failed', e);
      return Result.dataFailure(
        DataFailure(DataFailureCode.storageInit, technicalDetail: e.toString()),
      );
    }
  }

  Future<Result<void>> _stepVoid(String name, Future<void> future) async {
    try {
      await future;
      return Result.success(null);
    } catch (e) {
      _logger.w('DatabaseService.init.$name failed', e);
      return Result.dataFailure(
        DataFailure(DataFailureCode.storageInit, technicalDetail: e.toString()),
      );
    }
  }

  Future<Result<void>> init() async {
    // Stop at the first failure: later repositories must not be
    // initialized on top of a broken earlier one.
    var result = await _stepResult('topic', topicRepository.init());
    if (result.isFailure) return result;
    result = await _stepResult('question', questionRepository.init());
    if (result.isFailure) return result;
    result = await _stepResult('attempt', attemptRepository.init());
    if (result.isFailure) return result;
    result = await _stepResult('lesson', lessonRepository.init());
    if (result.isFailure) return result;
    result = await _stepResult('session', sessionRepository.init());
    if (result.isFailure) return result;
    result = await _stepResult('subject', subjectRepository.init());
    if (result.isFailure) return result;
    result = await _stepVoid('conversation', conversationRepository.init());
    if (result.isFailure) return result;
    result = await _stepVoid('tutorSession', tutorSessionRepository.init());
    if (result.isFailure) return result;
    _logger.i('All repositories initialized successfully');
    return Result.success(null);
  }
}
