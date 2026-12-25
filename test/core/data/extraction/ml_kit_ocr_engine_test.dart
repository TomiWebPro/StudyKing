import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/data_failure.dart';
import 'package:studyking/core/data/extraction/ml_kit_ocr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';

void main() {
  group('MlKitOcrEngine', () {
    final engine = MlKitOcrEngine();

    test('exposes engine name and confidence support', () {
      expect(engine.name, 'ml_kit');
      expect(engine.supportsConfidence, isTrue);
    });

    test('can be created where there is no file system', () async {
      // On the web this lookup throws; it used to take the whole ingestion
      // pipeline down, so not even pasted text could be saved.
      final result = await IOOverrides.runZoned(
        () => MlKitOcrEngine().recognize(
          const OcrImageInput(rawContent: 'aGVsbG8=', bytes: [1]),
        ),
        getSystemTempDirectory: () =>
            throw UnsupportedError('no file system'),
      );
      expect(result.failure?.code, DataFailureCode.ocrEngineUnavailable);
    });

    test('returns a failure result on unsupported platforms without throwing',
        () async {
      final result = await engine.recognize(
        const OcrImageInput(rawContent: 'file:///x.png', bytes: [1, 2, 3]),
      );
      expect(result.isFailure, isTrue);
      // On non-mobile hosts ML Kit cannot run, so the engine degrades
      // gracefully and lets the caller fall back to the LLM engine.
      expect(result.failure?.code, DataFailureCode.ocrEngineUnavailable);
    });

    test('deletes the materialised temp image after OCR completes (#1298)',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('ml_kit_ocr_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      // ML Kit itself cannot run in a unit test, but the platform channel is
      // reachable far enough to exercise the temp-image lifecycle: the call
      // fails there, and the finally must delete the image either way.
      final engine = MlKitOcrEngine(
        tempDirectory: tempDir,
        supportedOverride: true,
      );

      final result = await engine.recognize(
        const OcrImageInput(rawContent: 'aGVsbG8=', bytes: [1, 2, 3]),
      );

      expect(result.isFailure, isTrue,
          reason: 'no ML Kit platform channel in unit tests');
      expect(tempDir.listSync(), isEmpty,
          reason: 'no ocr_*.png may remain after the call');
    });

    test('file-path input writes no temp image (#1298)', () async {
      final tempDir = await Directory.systemTemp.createTemp('ml_kit_ocr_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final engine = MlKitOcrEngine(
        tempDirectory: tempDir,
        supportedOverride: true,
      );

      final result = await engine.recognize(
        const OcrImageInput(rawContent: '/x.png', filePath: '/x.png'),
      );

      expect(result.isFailure, isTrue);
      expect(tempDir.listSync(), isEmpty);
    });
  });
}
