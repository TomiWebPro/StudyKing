import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/data/storage_key.dart';
import 'package:studyking/core/errors/data_failure.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

class MasteryStateRepository extends Repository<MasteryState> {
  MasteryStateRepository() : super(boxName: HiveBoxNames.masteryStates);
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
        return Result.success(state);
      }
      final newState = MasteryState.initial(
        studentId: studentId,
        topicId: topicId,
        subjectId: subjectId ?? '',
      );
      final saved = await save(key, newState);
      if (saved.isFailure) {
        return Result.propagate(saved);
      }
      return Result.success(newState);
    } catch (e) {
      _logger.w('Error getting mastery state', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageGet,
        technicalDetail: e.toString(),
      ));
    }
  }

  Future<Result<void>> updateMasteryState(MasteryState state) async {
    try {
      final key = buildStorageKey([state.studentId, state.topicId]);
      final saved = await save(key, state);
      return saved;
    } catch (e) {
      _logger.w('Error updating mastery state', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storagePut,
        technicalDetail: e.toString(),
      ));
    }
  }

  Future<Result<List<MasteryState>>> getAllMasteryStates(
      String studentId) async {
    try {
      final states = filterBy((s) => s.studentId, studentId);
      return Result.success(states);
    } catch (e) {
      _logger.w('Error getting all mastery states', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageGetAll,
        technicalDetail: e.toString(),
      ));
    }
  }

  Future<Result<List<MasteryState>>> getTopicsNeedingReview(
      String studentId) async {
    try {
      final states = filterBy((s) => s.studentId, studentId)
          .where((s) => s.reviewUrgency > 0.5)
          .toList();
      states.sort((a, b) => b.reviewUrgency.compareTo(a.reviewUrgency));
      return Result.success(states);
    } catch (e) {
      _logger.w('Error getting topics needing review', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageGetAll,
        technicalDetail: e.toString(),
      ));
    }
  }

  Future<Result<List<MasteryState>>> getWeakTopics(
    String studentId, {
    String? subjectId,
  }) async {
    try {
      final states = filterBy((s) => s.studentId, studentId)
          .where((s) => s.accuracy < 0.7)
          .where((s) => subjectId == null || s.subjectId == subjectId)
          .toList();
      states.sort((a, b) => a.accuracy.compareTo(b.accuracy));
      return Result.success(states);
    } catch (e) {
      _logger.w('Error getting weak topics', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageGetAll,
        technicalDetail: e.toString(),
      ));
    }
  }

  Future<Result<Map<String, dynamic>>> getMasterySnapshot(
      String studentId) async {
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
      final weakTopics =
          topicStates.where((s) => s.accuracy < 0.6).length;
      final totalAttempts =
          topicStates.fold<int>(0, (sum, s) => sum + s.totalAttempts);

      return Result.success({
        'totalTopics': topicStates.length,
        'masteredTopics': masteredTopics,
        'weakTopics': weakTopics,
        'averageAccuracy': avgAccuracy,
        'totalAttempts': totalAttempts,
        'avgReadiness': topicStates.isEmpty
            ? 0.0
            : topicStates
                    .map((s) => s.readinessScore)
                    .reduce((a, b) => a + b) /
                topicStates.length,
        'avgReviewUrgency': topicStates.isEmpty
            ? 0.0
            : topicStates
                    .map((s) => s.reviewUrgency)
                    .reduce((a, b) => a + b) /
                topicStates.length,
        'lastUpdated': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      _logger.w('Error getting mastery snapshot', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageGetAll,
        technicalDetail: e.toString(),
      ));
    }
  }
}
