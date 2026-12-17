import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/flashcards/data/models/concept_map_model.dart';

class ConceptMapRepository extends Repository<ConceptMap> {
  static final Logger _logger = const Logger('ConceptMapRepository');

  ConceptMapRepository() : super(boxName: HiveBoxNames.conceptMaps);

  Future<Result<void>> init() async {
    try {
      await openBox(HiveBoxNames.conceptMaps);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to initialize ${HiveBoxNames.conceptMaps} box', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> create(ConceptMap map) async {
    return super.put(map.id, map);
  }

  Future<Result<List<ConceptMap>>> getBySource(String sourceId) async {
    return Result.captureSync(
      () => filterBy((m) => m.sourceId, sourceId),
      context: 'getBySource',
    );
  }

  Future<Result<List<ConceptMap>>> getByTopic(String topicId) async {
    return Result.captureSync(
      () => filterBy((m) => m.topicId, topicId),
      context: 'getByTopic',
    );
  }

  /// Deletes every concept map generated from [sourceId] and returns how many
  /// were removed (#1201): generated maps must not outlive their source.
  Future<Result<int>> deleteBySource(String sourceId) =>
      _deleteWhere((m) => m.sourceId == sourceId, 'source $sourceId');

  /// Deletes every concept map attached to [topicId] (#1201).
  Future<Result<int>> deleteByTopic(String topicId) =>
      _deleteWhere((m) => m.topicId == topicId, 'topic $topicId');

  Future<Result<int>> _deleteWhere(
    bool Function(ConceptMap) matches,
    String label,
  ) async {
    try {
      final box = this.box;
      final keys = box.keys.where((key) {
        final map = box.get(key);
        return map != null && matches(map);
      }).toList();
      for (final key in keys) {
        await box.delete(key);
      }
      _logger.d('Deleted ${keys.length} concept maps for $label');
      return Result.success(keys.length);
    } catch (e) {
      _logger.w('Failed to delete concept maps for $label', e);
      return Result.failure(e.toString());
    }
  }
}
