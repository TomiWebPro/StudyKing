import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/flashcards/data/models/concept_map_model.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/models/study_guide_model.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/study_guide_repository.dart';

/// Learning materials generated from one source or topic, captured before a
/// delete so the delete can be undone (#1201).
class GeneratedArtifacts {
  final List<Flashcard> flashcards;
  final List<StudyGuide> studyGuides;
  final List<ConceptMap> conceptMaps;

  const GeneratedArtifacts({
    this.flashcards = const [],
    this.studyGuides = const [],
    this.conceptMaps = const [],
  });

  bool get isEmpty =>
      flashcards.isEmpty && studyGuides.isEmpty && conceptMaps.isEmpty;
}

/// Cascades a source or topic delete onto the learning materials generated
/// from it (#1201): flashcards, study guides and concept maps must not
/// outlive their source and keep counting as due work.
///
/// [snapshotForSource] captures the records first so [restore] can put them
/// back when the deleted source is undone; [deleteForSource]/[deleteForTopic]
/// remove them after the parent record is gone.
class SourceArtifactService {
  static final Logger _logger = const Logger('SourceArtifactService');
  final FlashcardRepository _flashcardRepo;
  final StudyGuideRepository _studyGuideRepo;
  final ConceptMapRepository _conceptMapRepo;

  SourceArtifactService({
    required FlashcardRepository flashcardRepo,
    required StudyGuideRepository studyGuideRepo,
    required ConceptMapRepository conceptMapRepo,
  })  : _flashcardRepo = flashcardRepo,
        _studyGuideRepo = studyGuideRepo,
        _conceptMapRepo = conceptMapRepo;

  /// Reads every artifact attached to [sourceId] before the source is
  /// deleted. Fails without data when any store cannot be read.
  Future<Result<GeneratedArtifacts>> snapshotForSource(String sourceId) async {
    final cards = await _flashcardRepo.getBySource(sourceId);
    if (cards.isFailure) return Result.failure(cards.error);
    final guides = await _studyGuideRepo.getBySource(sourceId);
    if (guides.isFailure) return Result.failure(guides.error);
    final maps = await _conceptMapRepo.getBySource(sourceId);
    if (maps.isFailure) return Result.failure(maps.error);
    return Result.success(GeneratedArtifacts(
      flashcards: cards.data!,
      studyGuides: guides.data!,
      conceptMaps: maps.data!,
    ));
  }

  /// Deletes every artifact generated from [sourceId].
  Future<Result<void>> deleteForSource(String sourceId) async {
    final cards = await _flashcardRepo.deleteBySource(sourceId);
    if (cards.isFailure) return Result.failure(cards.error);
    final guides = await _studyGuideRepo.deleteBySource(sourceId);
    if (guides.isFailure) return Result.failure(guides.error);
    final maps = await _conceptMapRepo.deleteBySource(sourceId);
    if (maps.isFailure) return Result.failure(maps.error);
    _logger.d('Deleted generated artifacts for source $sourceId');
    return Result.success(null);
  }

  /// Deletes every artifact attached to [topicId].
  Future<Result<void>> deleteForTopic(String topicId) async {
    final cards = await _flashcardRepo.deleteByTopic(topicId);
    if (cards.isFailure) return Result.failure(cards.error);
    final guides = await _studyGuideRepo.deleteByTopic(topicId);
    if (guides.isFailure) return Result.failure(guides.error);
    final maps = await _conceptMapRepo.deleteByTopic(topicId);
    if (maps.isFailure) return Result.failure(maps.error);
    _logger.d('Deleted generated artifacts for topic $topicId');
    return Result.success(null);
  }

  /// Re-creates the artifacts captured by [snapshotForSource] after the
  /// source was restored through Undo. Every item is attempted; the first
  /// failure is returned after the rest were processed.
  Future<Result<void>> restore(GeneratedArtifacts artifacts) async {
    String? firstFailure;
    for (final card in artifacts.flashcards) {
      final result = await _flashcardRepo.create(card);
      if (result.isFailure) {
        firstFailure ??= result.error;
        _logger.w('Failed to restore flashcard ${card.id}', result.error);
      }
    }
    for (final guide in artifacts.studyGuides) {
      final result = await _studyGuideRepo.create(guide);
      if (result.isFailure) {
        firstFailure ??= result.error;
        _logger.w('Failed to restore study guide ${guide.id}', result.error);
      }
    }
    for (final map in artifacts.conceptMaps) {
      final result = await _conceptMapRepo.create(map);
      if (result.isFailure) {
        firstFailure ??= result.error;
        _logger.w('Failed to restore concept map ${map.id}', result.error);
      }
    }
    return firstFailure == null
        ? Result.success(null)
        : Result.failure(firstFailure);
  }
}
