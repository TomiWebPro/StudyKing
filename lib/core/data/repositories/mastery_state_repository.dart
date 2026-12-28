import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/data/storage_key.dart';
import 'package:studyking/core/errors/data_failure.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

class MasteryStateRepository extends Repository<MasteryState> {
  MasteryStateRepository() : super(boxName: HiveBoxNames.masteryStates);

  /// Single source of truth for what counts as a weak topic: accuracy
  /// strictly below this threshold. Used by [getWeakTopics] (and, via
  /// MasteryGraphService, Focus Mode's weak-area selection) and by
  /// [getMasterySnapshot]'s weak-topic count, so a topic is weak
  /// everywhere or nowhere (#1077).
  static const double weakTopicAccuracyThreshold = 0.7;
  static final Logger _logger = const Logger('MasteryStateRepository');

  Future<Result<void>> init() async {
    return Result.capture(() async {
      await openBox(HiveBoxNames.masteryStates);
    }, context: 'MasteryStateRepository.init');
  }

  Future<Result<MasteryState>> getMasteryState(
    String studentId,
    String topicId, {
    String? subjectId,
  }) async {
    try {
      final key = buildStorageKey([studentId, topicId]);
      final stateResult = await get(key);
      if (stateResult.isFailure) {
        return Result.propagate(stateResult);
      }
      final state = stateResult.data;
      if (state != null) {
        // Backfill a missing subject once a caller knows it (#791); a failed
        // write must surface instead of silently keeping the unrepaired state.
        if ((subjectId ?? '').isNotEmpty && state.subjectId.isEmpty) {
          final repaired = state.copyWith(subjectId: subjectId);
          final saved = await save(key, repaired);
          if (saved.isFailure) {
            return Result.propagate(saved);
          }
          return Result.success(repaired);
        }
        return Result.success(state);
      }
      // A read miss must not materialize durable state (#793): callers that
      // want to keep the record go through updateMasteryState.
      return Result.success(
        MasteryState.initial(
          studentId: studentId,
          topicId: topicId,
          subjectId: subjectId ?? '',
        ),
      );
    } catch (e) {
      _logger.w('Error getting mastery state', e);
      return Result.dataFailure(
        DataFailure(DataFailureCode.storageGet, technicalDetail: e.toString()),
      );
    }
  }

  Future<Result<void>> updateMasteryState(MasteryState state) async {
    try {
      final key = buildStorageKey([state.studentId, state.topicId]);
      final saved = await save(key, state);
      return saved;
    } catch (e) {
      _logger.w('Error updating mastery state', e);
      return Result.dataFailure(
        DataFailure(DataFailureCode.storagePut, technicalDetail: e.toString()),
      );
    }
  }

  Future<Result<List<MasteryState>>> getAllMasteryStates(
    String studentId,
  ) async {
    try {
      final states = filterBy((s) => s.studentId, studentId);
      return Result.success(states);
    } catch (e) {
      _logger.w('Error getting all mastery states', e);
      return Result.dataFailure(
        DataFailure(
          DataFailureCode.storageGetAll,
          technicalDetail: e.toString(),
        ),
      );
    }
  }

  Future<Result<List<MasteryState>>> getTopicsNeedingReview(
    String studentId,
  ) async {
    try {
      final states = filterBy(
        (s) => s.studentId,
        studentId,
      ).where((s) => s.reviewUrgency > 0.5).toList();
      states.sort((a, b) => b.reviewUrgency.compareTo(a.reviewUrgency));
      return Result.success(states);
    } catch (e) {
      _logger.w('Error getting topics needing review', e);
      return Result.dataFailure(
        DataFailure(
          DataFailureCode.storageGetAll,
          technicalDetail: e.toString(),
        ),
      );
    }
  }

  Future<Result<List<MasteryState>>> getWeakTopics(
    String studentId, {
    String? subjectId,
  }) async {
    try {
      final states = filterBy((s) => s.studentId, studentId)
          .where(isWeakTopic)
          .where((s) => subjectId == null || s.subjectId == subjectId)
          .toList();
      states.sort((a, b) => a.accuracy.compareTo(b.accuracy));
      return Result.success(states);
    } catch (e) {
      _logger.w('Error getting weak topics', e);
      return Result.dataFailure(
        DataFailure(
          DataFailureCode.storageGetAll,
          technicalDetail: e.toString(),
        ),
      );
    }
  }

  /// A topic is weak only once it has been attempted (#792): a never-studied
  /// topic has accuracy 0.0 and would otherwise outrank genuinely struggling
  /// ones. Shared by [getWeakTopics] and [getMasterySnapshot] so both agree,
  /// and by presentation code (e.g. the dashboard weak-areas card) so the UI
  /// shows exactly the set the mentor and practice targeting consider weak.
  static bool isWeakTopic(MasteryState s) =>
      s.totalAttempts > 0 && s.accuracy < weakTopicAccuracyThreshold;

  Future<Result<Map<String, dynamic>>> getMasterySnapshot(
    String studentId,
  ) async {
    try {
      final statesResult = await getAllMasteryStates(studentId);
      if (statesResult.isFailure) return Result.propagate(statesResult);

      final topicStates = statesResult.data!;
      final avgAccuracy = topicStates.isEmpty
          ? 0.0
          : topicStates.map((s) => s.accuracy).reduce((a, b) => a + b) /
                topicStates.length;

      final masteredTopics =
          topicStates.where((s) => s.masteryLevel.index >= 3).length;
      final weakTopics = topicStates.where(isWeakTopic).length;
      final totalAttempts =
          topicStates.fold<int>(0, (sum, s) => sum + s.totalAttempts);
      // Derive the snapshot age from the states (#532): stamping DateTime.now()
      // here made every snapshot look fresh, so the stale-topic warning could
      // never fire. Null when there is nothing to report.
      DateTime? lastUpdated;
      for (final s in topicStates) {
        final stateUpdate = s.lastUpdated.isAfter(s.lastAttempt)
            ? s.lastUpdated
            : s.lastAttempt;
        if (lastUpdated == null || stateUpdate.isAfter(lastUpdated)) {
          lastUpdated = stateUpdate;
        }
      }

      return Result.success({
        'totalTopics': topicStates.length,
        'masteredTopics': masteredTopics,
        'weakTopics': weakTopics,
        'averageAccuracy': avgAccuracy,
        'totalAttempts': totalAttempts,
        'avgReadiness': topicStates.isEmpty
            ? 0.0
            : topicStates.map((s) => s.readinessScore).reduce((a, b) => a + b) /
                  topicStates.length,
        'avgReviewUrgency': topicStates.isEmpty
            ? 0.0
            : topicStates.map((s) => s.reviewUrgency).reduce((a, b) => a + b) /
                  topicStates.length,
        'lastUpdated': lastUpdated?.toIso8601String(),
      });
    } catch (e) {
      _logger.w('Error getting mastery snapshot', e);
      return Result.dataFailure(
        DataFailure(
          DataFailureCode.storageGetAll,
          technicalDetail: e.toString(),
        ),
      );
    }
  }
}
