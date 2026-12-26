import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';

class TutorSessionRepository extends Repository<TutorSession> {
  static final Logger _logger = const Logger('TutorSessionRepository');

  /// Clock used by the stats fold so study-time totals are testable and do
  /// not silently depend on wall-clock time (#448).
  final Clock _clock;

  TutorSessionRepository({Clock? clock})
      : _clock = clock ?? SystemClock(),
        super(boxName: HiveBoxNames.tutorSessions);

  Future<Result<void>> init() async {
    final result = await Result.capture(
      () => openBox(HiveBoxNames.tutorSessions),
      context: 'TutorSessionRepository.init',
    );
    if (result.isFailure) {
      _logger.w('Failed to initialize tutor sessions box', result.error);
    }
    return result;
  }

  Future<Result<void>> create(TutorSession session) async {
    return super.put(session.id, session);
  }

  Future<Result<void>> saveSession(TutorSession session) async {
    return create(session);
  }

  Future<Result<TutorSession?>> getSession(String id) async {
    return super.get(id);
  }

  Future<Result<List<TutorSession>>> getAllSessions() async {
    final getAllResult = await getAll();
    if (getAllResult.isFailure) {
      _logger.w('Failed to load tutor sessions: ${getAllResult.error}');
      return Result.failure(
        getAllResult.error ?? 'Failed to load tutor sessions',
      );
    }
    final all = getAllResult.data ?? [];
    all.sort((a, b) => b.startTime.compareTo(a.startTime));
    return Result.success(all);
  }

  Future<Result<List<TutorSession>>> getStudentSessions(
      String studentId) async {
    return Result.capture(() async {
      final sessions = filterBy((s) => s.studentId, studentId);
      sessions.sort((a, b) => b.startTime.compareTo(a.startTime));
      return sessions;
    }, context: 'getStudentSessions');
  }

  Future<Result<List<TutorSession>>> getSubjectSessions(
    String studentId,
    String subjectId,
  ) async {
    return Result.capture(() async {
      final byStudent = filterBy((s) => s.studentId, studentId);
      return byStudent.where((s) => s.subjectId == subjectId).toList();
    }, context: 'getSubjectSessions');
  }

  /// In-progress tutor sessions for one [studentId], newest first.
  ///
  /// Student-scoped like its siblings ([getStudentSessions],
  /// [getSubjectSessions], [getCompletedSessions]): the box holds every
  /// profile's rows, and callers resume/cancel `.first`, so an unscoped,
  /// unsorted list could show, resume or cancel another student's session
  /// (#2659). Sorted by [TutorSession.startTime] descending so `.first` is
  /// the most recent active session deterministically.
  Future<Result<List<TutorSession>>> getActiveSessions(
      String studentId) async {
    return Result.capture(() async {
      final byStudent = filterBy((s) => s.studentId, studentId);
      final active = byStudent
          .where((s) => s.status == SessionStatus.inProgress)
          .toList()
        ..sort((a, b) => b.startTime.compareTo(a.startTime));
      return active;
    }, context: 'getActiveSessions');
  }

  Future<Result<List<TutorSession>>> getCompletedSessions(
      String studentId) async {
    return Result.capture(() async {
      final byStudent = filterBy((s) => s.studentId, studentId);
      return byStudent.where((s) => s.status == SessionStatus.completed).toList();
    }, context: 'getCompletedSessions');
  }

  Future<Result<void>> deleteSession(String id) async {
    return super.delete(id);
  }

  Future<Result<void>> clearAll() async {
    return Result.capture(() async {
      await box.clear();
    }, context: 'clearAll');
  }

  Future<Result<Map<String, dynamic>>> getSessionStats(
      String studentId) async {
    try {
      final sessionsResult = await getStudentSessions(studentId);
      if (sessionsResult.isFailure) {
        return Result.failure(sessionsResult.error);
      }
      final sessions = sessionsResult.data!;
      final completed =
          sessions.where((s) => s.status == SessionStatus.completed);
      // Explanation-only lessons (or sessions the student ended before
      // answering anything) have no accuracy to contribute: their
      // `accuracy` is a hard 0.0 by definition, so averaging them in drags
      // the mean down for every student who also did a graded lesson
      // (#1364). completedSessions still counts every completed session.
      final graded = completed.where((s) => s.questionsAsked > 0);
      final now = _clock.now();

      return Result.success({
        'totalSessions': sessions.length,
        'completedSessions': completed.length,
        'totalHours': completed.fold<double>(
            0,
            (sum, s) =>
                sum +
                (s.durationAt(now).inMilliseconds /
                    Duration.millisecondsPerHour)),
        'totalQuestions':
            completed.fold<int>(0, (sum, s) => sum + s.questionsAsked),
        'averageAccuracy': graded.isEmpty
            ? 0.0
            : graded.fold<double>(0, (sum, s) => sum + s.accuracy) /
                graded.length,
      });
    } catch (e, stackTrace) {
      _logger.w('Failed to get session stats', e, stackTrace);
      return Result.failure(e.toString());
    }
  }
}
