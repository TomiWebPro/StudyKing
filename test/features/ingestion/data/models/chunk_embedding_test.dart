import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/ingestion/data/models/chunk_embedding.dart';

void main() {
  group('ChunkEmbedding', () {
    test('keyFor combines sourceId and chunkIndex', () {
      expect(ChunkEmbedding.keyFor('src-1', 3), 'src-1:3');
    });

    test('key getter matches keyFor', () {
      final entry = ChunkEmbedding(
        sourceId: 'src-1',
        chunkIndex: 2,
        embedding: const [0.1, 0.2],
        modelId: 'm',
      );
      expect(entry.key, 'src-1:2');
    });

    test('toJson round-trips through tryFromJson', () {
      final entry = ChunkEmbedding(
        sourceId: 'src-1',
        chunkIndex: 0,
        embedding: const [1.0, 0.0, 0.5],
        modelId: 'test-model',
      );
      final parsed = ChunkEmbedding.tryFromJson(entry.toJson());
      expect(parsed, isNotNull);
      expect(parsed!.sourceId, 'src-1');
      expect(parsed.chunkIndex, 0);
      expect(parsed.embedding, [1.0, 0.0, 0.5]);
      expect(parsed.modelId, 'test-model');
    });

    test('tryFromJson returns null for malformed input instead of throwing',
        () {
      expect(ChunkEmbedding.tryFromJson({}), isNull);
      expect(
        ChunkEmbedding.tryFromJson({
          'sourceId': '',
          'chunkIndex': 0,
          'embedding': [1.0],
        }),
        isNull,
      );
      expect(
        ChunkEmbedding.tryFromJson({
          'sourceId': 's',
          'chunkIndex': 0,
          // Missing embedding.
        }),
        isNull,
      );
      expect(
        ChunkEmbedding.tryFromJson({
          'sourceId': 's',
          'chunkIndex': 0,
          'embedding': [],
        }),
        isNull,
      );
    });

    test('tryFromJson returns null instead of throwing on wrong-typed fields',
        () {
      // Wrong-typed values throw on cast inside the try block; the catch
      // logs and returns null so a corrupted row never blocks search.
      expect(
        ChunkEmbedding.tryFromJson({
          'sourceId': 42,
          'chunkIndex': 0,
          'embedding': [1.0],
        }),
        isNull,
      );
      expect(
        ChunkEmbedding.tryFromJson({
          'sourceId': 's',
          'chunkIndex': 'zero',
          'embedding': [1.0],
        }),
        isNull,
      );
      expect(
        ChunkEmbedding.tryFromJson({
          'sourceId': 's',
          'chunkIndex': 0,
          'embedding': ['x'],
        }),
        isNull,
      );
    });

    test('tryFromJson defaults missing modelId to empty string', () {
      final parsed = ChunkEmbedding.tryFromJson({
        'sourceId': 's',
        'chunkIndex': 1,
        'embedding': [0.5],
      });
      expect(parsed, isNotNull);
      expect(parsed!.modelId, isEmpty);
    });
  });
}
