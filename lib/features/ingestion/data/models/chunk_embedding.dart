import 'package:studyking/core/utils/logger.dart';

/// A single persisted chunk embedding for semantic retrieval.
///
/// Stored in Hive ([HiveBoxNames.chunkEmbeddings]) as a plain JSON map via
/// [SemanticChunkIndex] (no generated `TypeAdapter` needed — the store holds
/// `Map<String, dynamic>` values mirroring `LlmTaskManager`'s persistence).
/// The storage key is `<sourceId>:<chunkIndex>` ([keyFor]).
class ChunkEmbedding {
  static final Logger _logger = const Logger('ChunkEmbedding');

  final String sourceId;
  final int chunkIndex;
  final List<double> embedding;
  final String modelId;

  ChunkEmbedding({
    required this.sourceId,
    required this.chunkIndex,
    required this.embedding,
    this.modelId = '',
  });

  /// Storage key for [sourceId]/[chunkIndex].
  static String keyFor(String sourceId, int chunkIndex) =>
      '$sourceId:$chunkIndex';

  /// Storage key for this entry.
  String get key => keyFor(sourceId, chunkIndex);

  Map<String, dynamic> toJson() => {
        'sourceId': sourceId,
        'chunkIndex': chunkIndex,
        'embedding': embedding,
        'modelId': modelId,
      };

  /// Parses a persisted map. Returns `null` (and logs) for malformed input
  /// instead of throwing, so a corrupted row never blocks search.
  static ChunkEmbedding? tryFromJson(Map<String, dynamic> json) {
    try {
      final sourceId = json['sourceId'] as String?;
      final chunkIndex = json['chunkIndex'] as num?;
      final rawEmbedding = json['embedding'] as List?;
      if (sourceId == null ||
          sourceId.isEmpty ||
          chunkIndex == null ||
          rawEmbedding == null) {
        return null;
      }
      final embedding =
          rawEmbedding.map((e) => (e as num).toDouble()).toList();
      if (embedding.isEmpty) return null;
      return ChunkEmbedding(
        sourceId: sourceId,
        chunkIndex: chunkIndex.toInt(),
        embedding: embedding,
        modelId: json['modelId'] as String? ?? '',
      );
    } catch (e, stack) {
      _logger.w('Failed to parse chunk embedding JSON', e, stack);
      return null;
    }
  }
}
