import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';

/// Removes the records that hang off a subject before the subject itself is
/// deleted, so `deleteSubjectConfirmation` ("also delete all associated
/// lessons and questions") is truthful and nothing is left orphaned behind
/// a dangling subject id.
abstract class SubjectDeletionService {
  /// Deletes every topic, lesson, question, source, mastery state and
  /// session belonging to [subject]. Returns [Result.failure] when any read
  /// or delete fails, so the caller can keep the subject and retry instead
  /// of reporting a half-deleted subject as done.
  Future<Result<void>> deleteDependents(Subject subject);
}

class HiveSubjectDeletionService implements SubjectDeletionService {
  static final Logger _logger = const Logger('HiveSubjectDeletionService');

  final TopicRepository _topicRepository;
  final LessonRepository _lessonRepository;
  final QuestionRepository _questionRepository;
  final SourceRepository _sourceRepository;
  final MasteryStateRepository _masteryStateRepository;
  final SessionRepository _sessionRepository;

  HiveSubjectDeletionService({
    required TopicRepository topicRepository,
    required LessonRepository lessonRepository,
    required QuestionRepository questionRepository,
    required SourceRepository sourceRepository,
    required MasteryStateRepository masteryStateRepository,
    required SessionRepository sessionRepository,
  })  : _topicRepository = topicRepository,
        _lessonRepository = lessonRepository,
        _questionRepository = questionRepository,
        _sourceRepository = sourceRepository,
        _masteryStateRepository = masteryStateRepository,
        _sessionRepository = sessionRepository;

  @override
  Future<Result<void>> deleteDependents(Subject subject) async {
    try {
      final outcomes = <_CascadeOutcome>[
        await _cascade<Topic>(
          label: 'topics',
          readAll: _topicRepository.getAll,
          belongsToSubject: (topic) => topic.subjectId == subject.id,
          idOf: (topic) => topic.id,
          deleteById: _topicRepository.delete,
        ),
        await _cascade<Lesson>(
          label: 'lessons',
          readAll: _lessonRepository.getAll,
          belongsToSubject: (lesson) => lesson.subjectId == subject.id,
          idOf: (lesson) => lesson.id,
          deleteById: _lessonRepository.delete,
        ),
        await _cascade<Question>(
          label: 'questions',
          readAll: _questionRepository.getAll,
          belongsToSubject: (question) => question.subjectId == subject.id,
          idOf: (question) => question.id,
          deleteById: _questionRepository.delete,
        ),
        await _cascade<Source>(
          label: 'sources',
          readAll: _sourceRepository.getAll,
          belongsToSubject: (source) => source.subjectId == subject.id,
          idOf: (source) => source.id,
          deleteById: _sourceRepository.delete,
        ),
        await _cascade<MasteryState>(
          label: 'mastery states',
          readAll: _masteryStateRepository.getAll,
          belongsToSubject: (state) => state.subjectId == subject.id,
          // Mastery states are keyed '<studentId>_<topicId>'.
          idOf: (state) => '${state.studentId}_${state.topicId}',
          deleteById: _masteryStateRepository.delete,
        ),
        await _cascade<Session>(
          label: 'sessions',
          readAll: _sessionRepository.getAll,
          belongsToSubject: (session) => session.subjectId == subject.id,
          idOf: (session) => session.id,
          deleteById: _sessionRepository.delete,
        ),
      ];

      final failures = outcomes.where((o) => o.hasFailure).toList();
      if (failures.isNotEmpty) {
        final detail = failures.map((o) => o.describeFailure()).join('; ');
        return Result.failure('Subject_delete_incomplete: $detail');
      }
      final deleted = outcomes.fold<int>(0, (sum, o) => sum + o.deleted);
      _logger.i('Deleted $deleted dependent record(s) of subject ${subject.id}');
      return Result.success(null);
    } catch (e) {
      _logger.w('Subject cascade delete failed for ${subject.id}', e);
      return Result.failure(e.toString());
    }
  }

  /// Reads [readAll], deletes every record that belongs to the subject and
  /// tallies what succeeded so one failing type never hides the others.
  Future<_CascadeOutcome> _cascade<T>({
    required String label,
    required Future<Result<List<T>>> Function() readAll,
    required bool Function(T item) belongsToSubject,
    required String Function(T item) idOf,
    required Future<Result<void>> Function(String id) deleteById,
  }) async {
    final outcome = _CascadeOutcome(label);
    final allResult = await readAll();
    if (allResult.isFailure) {
      _logger.w('Failed to read $label for subject cascade delete', allResult.error);
      outcome.readError = allResult.error;
      return outcome;
    }
    for (final item in (allResult.data ?? <T>[]).where(belongsToSubject)) {
      final id = idOf(item);
      final deleted = await deleteById(id);
      if (deleted.isFailure) {
        _logger.w(
          'Failed to delete $label $id during subject cascade delete',
          deleted.error,
        );
        outcome.failedIds.add(id);
      } else {
        outcome.deleted++;
      }
    }
    return outcome;
  }
}

class _CascadeOutcome {
  final String label;
  int deleted = 0;
  final List<String> failedIds = [];
  String? readError;

  _CascadeOutcome(this.label);

  bool get hasFailure => readError != null || failedIds.isNotEmpty;

  String describeFailure() {
    if (readError != null) return '$label: read failed ($readError)';
    return '$label: ${failedIds.length} delete(s) failed (${failedIds.join(', ')})';
  }
}
