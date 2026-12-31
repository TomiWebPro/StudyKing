import 'package:flutter/foundation.dart' show protected;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/serialized_write_queue.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';

/// What [SubjectRepository.deleteSubject] does with a subject's dependents.
enum SubjectDeletePolicy {
  /// Delete subject-owned content, unlink history from the subject, then
  /// delete the subject row.
  cascadeContent,

  /// Delete nothing; refuse with the dependent counts in the failure.
  block,
}

/// Rows that still reference one subject, counted per store.
class SubjectDependents {
  final int topics;
  final int lessons;
  final int questions;
  final int sources;
  final int masteryStates;
  final int sessions;
  final int attempts;

  const SubjectDependents({
    this.topics = 0,
    this.lessons = 0,
    this.questions = 0,
    this.sources = 0,
    this.masteryStates = 0,
    this.sessions = 0,
    this.attempts = 0,
  });

  /// Rows that would be deleted by a cascade delete.
  int get contentTotal => topics + lessons + questions + sources + masteryStates;

  /// Rows that are kept but unlinked from the subject by a cascade delete.
  int get historyTotal => sessions + attempts;

  int get total => contentTotal + historyTotal;

  bool get isEmpty => total == 0;

  @override
  String toString() =>
      'topics=$topics lessons=$lessons questions=$questions sources=$sources '
      'masteryStates=$masteryStates sessions=$sessions attempts=$attempts';
}

/// What a [SubjectRepository.deleteSubject] cascade actually did.
///
/// [failures] lists every store whose cleanup failed (with its error). A
/// non-empty list means the deletion was partial, never a silent success.
class SubjectDeletionReport {
  final int topicsDeleted;
  final int lessonsDeleted;
  final int questionsDeleted;
  final int sourcesDeleted;
  final int masteryStatesDeleted;
  final int sessionsUnlinked;
  final int attemptsUnlinked;
  final List<String> failures;

  const SubjectDeletionReport({
    this.topicsDeleted = 0,
    this.lessonsDeleted = 0,
    this.questionsDeleted = 0,
    this.sourcesDeleted = 0,
    this.masteryStatesDeleted = 0,
    this.sessionsUnlinked = 0,
    this.attemptsUnlinked = 0,
    this.failures = const [],
  });

  int get deletedTotal =>
      topicsDeleted +
      lessonsDeleted +
      questionsDeleted +
      sourcesDeleted +
      masteryStatesDeleted;

  int get unlinkedTotal => sessionsUnlinked + attemptsUnlinked;

  bool get hasFailures => failures.isNotEmpty;

  @override
  String toString() =>
      'deleted=$deletedTotal unlinked=$unlinkedTotal '
      'failures=${failures.length}';
}

class SubjectRepository extends Repository<Subject> {
  static final Logger _logger = const Logger('SubjectRepository');

  // Serializes the topicIds read-modify-write per subject so two concurrent
  // link/unlink calls cannot interleave and lose an update (#1129). Static:
  // production constructs several instances (subjectsRepositoryProvider vs
  // ContentPipeline's default), and the queue only prevents lost updates if
  // every writer shares it.
  static final SerializedWriteQueue _topicMutationQueue =
      SerializedWriteQueue();

  SubjectRepository() : super(boxName: HiveBoxNames.subjects);

  Future<Result<void>> init() async {
    return openBox(HiveBoxNames.subjects);
  }

  Future<Result<void>> create(Subject subject) async {
    return super.put(subject.id, subject);
  }

  Future<Result<List<Subject>>> getWithTopics(List<String> topicIds) async {
    try {
      final getAllResult = await getAll();
      if (getAllResult.isFailure) {
        _logger.w('Failed to get subjects with topics', getAllResult.error);
        return Result.failure(getAllResult.error);
      }
      final subjects = getAllResult.data ?? [];
      final filtered = subjects.where((s) {
        return s.topicIds.any((id) => topicIds.contains(id));
      }).toList();
      return Result.success(filtered);
    } catch (e, stackTrace) {
      _logger.w('Failed to get subjects with topics', e, stackTrace);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> addTopicToSubject(
      String subjectId, String topicId) {
    return _topicMutationQueue.run(subjectId, () async {
      try {
        final getResult = await get(subjectId);
        // #2350: a failed read must never be reported as a successful link -
        // callers branch on isFailure and would believe topicIds was updated.
        if (getResult.isFailure) {
          _logger.w(
            'Failed to read subject $subjectId before linking topic $topicId',
            getResult.error,
          );
          return Result.failure(getResult.error);
        }
        final subject = getResult.data;
        if (subject == null) {
          // #1519: an unknown subject is not a successful link - callers
          // branch on isFailure and would otherwise believe topicIds changed.
          _logger.w(
            'Subject $subjectId not found while linking topic $topicId',
            null,
          );
          return Result.failure('Subject_not_found: $subjectId');
        }

        // #165: `Topic.subjectId` is the read-side truth (`getBySubject`
        // filters on it), so the link stamps it before the list view. This
        // also repairs a duplicate link whose topic row points elsewhere.
        final topics = await openSubjectBox<Topic>(HiveBoxNames.topics);
        final topic = topics.get(topicId);
        final stamped = topic != null && topic.subjectId != subjectId;
        if (stamped) {
          await topics.put(topicId, topic.copyWith(subjectId: subjectId));
        }

        if (subject.topicIds.contains(topicId)) {
          return Result.success(null);
        }
        final updated = subject.copyWith(
          topicIds: [...subject.topicIds, topicId],
        );
        final saved = await super.put(subjectId, updated);
        // Put the topic row back so the two boxes still agree (#3952).
        if (saved.isFailure && stamped) await topics.put(topicId, topic);
        return saved;
      } catch (e, stackTrace) {
        _logger.w('Failed to add topic to subject', e, stackTrace);
        return Result.failure(e.toString());
      }
    });
  }

  Future<Result<void>> removeTopicFromSubject(
      String subjectId, String topicId) {
    return _topicMutationQueue.run(subjectId, () async {
      try {
        final getResult = await get(subjectId);
        // #2350: propagate a failed read instead of pretending the unlink
        // succeeded.
        if (getResult.isFailure) {
          _logger.w(
            'Failed to read subject $subjectId before unlinking topic $topicId',
            getResult.error,
          );
          return Result.failure(getResult.error);
        }
        final subject = getResult.data;
        if (subject == null) {
          // #1519: an unknown subject is not a successful unlink.
          _logger.w(
            'Subject $subjectId not found while unlinking topic $topicId',
            null,
          );
          return Result.failure('Subject_not_found: $subjectId');
        }

        // #165: clear the owning subjectId first - the read-side truth must
        // not keep listing a topic after it is unlinked from the subject.
        final topics = await openSubjectBox<Topic>(HiveBoxNames.topics);
        final topic = topics.get(topicId);
        final cleared = topic != null && topic.subjectId == subjectId;
        if (cleared) {
          await topics.put(topicId, topic.copyWith(subjectId: ''));
        }

        final updated = subject.copyWith(
          topicIds: subject.topicIds.where((id) => id != topicId).toList(),
        );
        final saved = await super.put(subjectId, updated);
        if (saved.isFailure && cleared) await topics.put(topicId, topic);
        return saved;
      } catch (e, stackTrace) {
        _logger.w('Failed to remove topic from subject', e, stackTrace);
        return Result.failure(e.toString());
      }
    });
  }

  Future<Result<Subject?>> getByCode(String code) async {
    try {
      final getAllResult = await getAll();
      if (getAllResult.isFailure) {
        _logger.w('Failed to get subject by code', getAllResult.error);
        return Result.failure(getAllResult.error);
      }
      final subjects = getAllResult.data ?? [];
      return Result.success(
          subjects.where((s) => s.code == code).firstOrNull);
    } catch (e, stackTrace) {
      _logger.w('Failed to get subject by code', e, stackTrace);
      return Result.failure(e.toString());
    }
  }

  /// Opens one of the boxes that hold this subject's dependents.
  ///
  /// Overridable so tests can drive the cleanup with plain Hive boxes (or
  /// inject an open failure) without the encrypted production initializer.
  @protected
  Future<Box<T>> openSubjectBox<T>(String boxName) {
    return HiveInitializer.box<T>(boxName);
  }

  /// Deletes every row of [box] matching [matches] and returns how many.
  ///
  /// Overridable so tests can inject a mid-cascade delete failure.
  @protected
  Future<int> deleteMatching<T>(
    Box<T> box,
    bool Function(T value) matches,
  ) async {
    var deleted = 0;
    for (final key in box.keys.toList()) {
      final value = box.get(key);
      if (value != null && matches(value)) {
        await box.delete(key);
        deleted++;
      }
    }
    return deleted;
  }

  /// Rewrites every row of [box] matching [matches] with [unlink] and
  /// returns how many rows were rewritten.
  ///
  /// Overridable so tests can inject a mid-cascade write failure.
  @protected
  Future<int> unlinkMatching<T>(
    Box<T> box,
    bool Function(T value) matches,
    T Function(T value) unlink,
  ) async {
    var unlinked = 0;
    for (final key in box.keys.toList()) {
      final value = box.get(key);
      if (value != null && matches(value)) {
        await box.put(key, unlink(value));
        unlinked++;
      }
    }
    return unlinked;
  }

  /// Counts the rows still referencing [subjectId] in every dependent store.
  ///
  /// Any failed box read is a [Result.failure] - a failed read is never
  /// reported as zero dependents.
  Future<Result<SubjectDependents>> getDependents(String subjectId) async {
    try {
      final topics = await openSubjectBox<Topic>(HiveBoxNames.topics);
      final lessons = await openSubjectBox<Lesson>(HiveBoxNames.lessons);
      final questions = await openSubjectBox<Question>(HiveBoxNames.questions);
      final sources = await openSubjectBox<Source>(HiveBoxNames.sources);
      final masteryStates =
          await openSubjectBox<MasteryState>(HiveBoxNames.masteryStates);
      final sessions =
          await openSubjectBox<Session>(HiveBoxNames.sessionsTyped);
      final attempts =
          await openSubjectBox<StudentAttempt>(HiveBoxNames.attempts);
      return Result.success(SubjectDependents(
        topics: topics.values.where((t) => t.subjectId == subjectId).length,
        lessons: lessons.values.where((l) => l.subjectId == subjectId).length,
        questions:
            questions.values.where((q) => q.subjectId == subjectId).length,
        sources: sources.values.where((s) => s.subjectId == subjectId).length,
        masteryStates: masteryStates.values
            .where((m) => m.subjectId == subjectId)
            .length,
        sessions:
            sessions.values.where((s) => s.subjectId == subjectId).length,
        attempts:
            attempts.values.where((a) => a.subjectId == subjectId).length,
      ));
    } catch (e, stackTrace) {
      _logger.w('Failed to read dependents of subject $subjectId', e, stackTrace);
      return Result.failure(e.toString());
    }
  }

  /// Deletes [subjectId], applying [policy] to its dependents.
  ///
  /// The subject row is deleted first: a failed parent delete aborts before
  /// any dependent is destroyed (#2602 ordering). Under
  /// [SubjectDeletePolicy.cascadeContent] subject-owned content is deleted
  /// and history (sessions, attempts) is kept with its subject link cleared;
  /// every store's failure is logged and listed in the report, never
  /// swallowed. Under [SubjectDeletePolicy.block] nothing is deleted and the
  /// failure carries the dependent counts.
  ///
  /// Runs in the same per-subject queue as the topic links (#4201): a link
  /// that had already read the subject would otherwise write it back after
  /// the delete.
  Future<Result<SubjectDeletionReport>> deleteSubject(
    String subjectId, {
    SubjectDeletePolicy policy = SubjectDeletePolicy.cascadeContent,
  }) {
    return _topicMutationQueue.run(
      subjectId,
      () => _deleteSubject(subjectId, policy),
    );
  }

  Future<Result<SubjectDeletionReport>> _deleteSubject(
    String subjectId,
    SubjectDeletePolicy policy,
  ) async {
    try {
      final dependentsResult = await getDependents(subjectId);
      if (dependentsResult.isFailure) {
        _logger.w(
          'Refusing to delete subject $subjectId: dependent read failed: '
          '${dependentsResult.error}',
        );
        return Result.failure(dependentsResult.error);
      }
      final dependents = dependentsResult.data!;
      if (policy == SubjectDeletePolicy.block) {
        _logger.w('Blocked delete of subject $subjectId: $dependents');
        return Result.failure('Subject_delete_blocked: $dependents');
      }

      final subjectDelete = await delete(subjectId);
      if (subjectDelete.isFailure) {
        _logger.w(
          'Failed to delete subject row $subjectId: ${subjectDelete.error}',
        );
        return Result.failure(subjectDelete.error);
      }

      final failures = <String>[];
      final topicsDeleted = await _deleteContent<Topic>(
          HiveBoxNames.topics, (t) => t.subjectId == subjectId, failures);
      final lessonsDeleted = await _deleteContent<Lesson>(
          HiveBoxNames.lessons, (l) => l.subjectId == subjectId, failures);
      final questionsDeleted = await _deleteContent<Question>(
          HiveBoxNames.questions, (q) => q.subjectId == subjectId, failures);
      final sourcesDeleted = await _deleteContent<Source>(
          HiveBoxNames.sources, (s) => s.subjectId == subjectId, failures);
      final masteryStatesDeleted = await _deleteContent<MasteryState>(
          HiveBoxNames.masteryStates,
          (m) => m.subjectId == subjectId,
          failures);
      final sessionsUnlinked = await _unlinkHistory<Session>(
        HiveBoxNames.sessionsTyped,
        (s) => s.subjectId == subjectId,
        (s) => s.copyWith(clearSubjectId: true),
        failures,
      );
      final attemptsUnlinked = await _unlinkHistory<StudentAttempt>(
        HiveBoxNames.attempts,
        (a) => a.subjectId == subjectId,
        (a) => a.copyWith(clearSubjectId: true),
        failures,
      );

      return Result.success(SubjectDeletionReport(
        topicsDeleted: topicsDeleted,
        lessonsDeleted: lessonsDeleted,
        questionsDeleted: questionsDeleted,
        sourcesDeleted: sourcesDeleted,
        masteryStatesDeleted: masteryStatesDeleted,
        sessionsUnlinked: sessionsUnlinked,
        attemptsUnlinked: attemptsUnlinked,
        failures: List.unmodifiable(failures),
      ));
    } catch (e, stackTrace) {
      _logger.w('Failed to delete subject $subjectId', e, stackTrace);
      return Result.failure(e.toString());
    }
  }

  Future<int> _deleteContent<T>(
    String boxName,
    bool Function(T value) matches,
    List<String> failures,
  ) async {
    try {
      final box = await openSubjectBox<T>(boxName);
      return await deleteMatching<T>(box, matches);
    } catch (e, stackTrace) {
      _logger.w('Failed to delete $boxName rows of a deleted subject', e,
          stackTrace);
      failures.add('$boxName: $e');
      return 0;
    }
  }

  Future<int> _unlinkHistory<T>(
    String boxName,
    bool Function(T value) matches,
    T Function(T value) unlink,
    List<String> failures,
  ) async {
    try {
      final box = await openSubjectBox<T>(boxName);
      return await unlinkMatching<T>(box, matches, unlink);
    } catch (e, stackTrace) {
      _logger.w('Failed to unlink $boxName rows of a deleted subject', e,
          stackTrace);
      failures.add('$boxName: $e');
      return 0;
    }
  }
}
