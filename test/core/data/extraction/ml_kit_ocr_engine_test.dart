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
    group('temp image lifecycle (#2320)', () {
      test('deletes the temp file after a bytes-based call', () async {
        String? captured;
        await engine.withInputImage(
          const OcrImageInput(rawContent: 'raw-image', bytes: [1, 2, 3]),
          (inputImage) async {
            captured = inputImage.filePath;
            expect(captured, isNotNull);
            expect(
              File(captured!).existsSync(),
              isTrue,
              reason: 'the image must exist while the engine processes it',
            );
          },
        );
        expect(
          File(captured!).existsSync(),
          isFalse,
          reason: 'the temp file must be deleted after processing',
        );
      });

      test('deletes the temp file even when processing throws', () async {
        String? captured;
        await expectLater(
          engine.withInputImage(
            const OcrImageInput(rawContent: 'raw-image', bytes: [1, 2, 3]),
            (inputImage) async {
              captured = inputImage.filePath;
              throw StateError('recognition blew up');
            },
          ),
          throwsA(isA<StateError>()),
        );
        expect(captured, isNotNull);
        expect(File(captured!).existsSync(), isFalse);
      });

      test('never deletes a caller-provided file', () async {
        final dir = Directory.systemTemp.createTempSync('mlkit_ocr_test_');
        try {
          final file = File('${dir.path}/student.png');
          await file.writeAsBytes([9, 8, 7]);
          await engine.withInputImage(
            OcrImageInput(rawContent: file.path, filePath: file.path),
            (_) async {},
          );
          expect(
            file.existsSync(),
            isTrue,
            reason: 'the caller owns the file and must keep it',
          );
        } finally {
          dir.deleteSync(recursive: true);
        }
      });

      test('two concurrent bytes-based calls use distinct temp files', () async {
        final paths = <String>[];
        Future<void> run() => engine.withInputImage(
          const OcrImageInput(rawContent: 'raw-image', bytes: [1]),
          (inputImage) async {
            paths.add(inputImage.filePath!);
          },
        );
        await Future.wait([run(), run()]);
        expect(paths.toSet(), hasLength(2));
      });
    });
  });
}
