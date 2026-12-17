import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/flashcards/data/models/study_guide_model.dart';

class StudyGuideRepository extends Repository<StudyGuide> {
  static final Logger _logger = const Logger('StudyGuideRepository');

  StudyGuideRepository() : super(boxName: HiveBoxNames.studyGuides);

  Future<Result<void>> init() async {
    try {
      await openBox(HiveBoxNames.studyGuides);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to initialize ${HiveBoxNames.studyGuides} box', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> create(StudyGuide guide) async {
    return super.put(guide.id, guide);
  }

  Future<Result<List<StudyGuide>>> getBySource(String sourceId) async {
    return Result.captureSync(
      () => filterBy((g) => g.sourceId, sourceId),
      context: 'getBySource',
    );
  }

  Future<Result<List<StudyGuide>>> getByTopic(String topicId) async {
    return Result.captureSync(
      () => filterBy((g) => g.topicId, topicId),
      context: 'getByTopic',
    );
  }

  /// Deletes every study guide generated from [sourceId] and returns how many
  /// were removed (#1201): generated guides must not outlive their source.
  Future<Result<int>> deleteBySource(String sourceId) =>
      _deleteWhere((g) => g.sourceId == sourceId, 'source $sourceId');

  /// Deletes every study guide attached to [topicId] (#1201).
  Future<Result<int>> deleteByTopic(String topicId) =>
      _deleteWhere((g) => g.topicId == topicId, 'topic $topicId');

  Future<Result<int>> _deleteWhere(
    bool Function(StudyGuide) matches,
    String label,
  ) async {
    try {
      final box = this.box;
      final keys = box.keys.where((key) {
        final guide = box.get(key);
        return guide != null && matches(guide);
      }).toList();
      for (final key in keys) {
        await box.delete(key);
      }
      _logger.d('Deleted ${keys.length} study guides for $label');
      return Result.success(keys.length);
    } catch (e) {
      _logger.w('Failed to delete study guides for $label', e);
      return Result.failure(e.toString());
    }
  }
}
