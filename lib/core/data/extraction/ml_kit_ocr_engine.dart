import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/errors/data_failure.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

/// On-device OCR engine backed by Google ML Kit text recognition.
///
/// Runs fully offline, is fast (sub-second per page), works with any LLM
/// provider, and exposes per-line confidence scores. Only supported on Android
/// and iOS; on other platforms [recognize] returns a failure result so callers
/// can fall back to the LLM engine.
class MlKitOcrEngine implements OcrEngine {
  static final Logger _logger = const Logger('MlKitOcrEngine');

  /// Distinguishes temp files written within the same microsecond so
  /// concurrent OCR calls can never overwrite or leak each other's image.
  static int _tempFileSequence = 0;

  final TextRecognitionScript script;

  /// Directory the bytes-based input temp image is written to. Defaults to
  /// [Directory.systemTemp], looked up only when a file is written: the web has
  /// none, and asking for it there would keep the whole ingestion pipeline from
  /// being built. Tests inject their own directory so the leak assertion never
  /// touches the shared temp dir.
  final Directory? _tempDirectory;

  /// Overrides the platform-support check in tests. Null in production, where
  /// support is derived from [kIsWeb]/[Platform].
  final bool? _supportedOverride;

  MlKitOcrEngine({
    this.script = TextRecognitionScript.latin,
    @visibleForTesting Directory? tempDirectory,
    @visibleForTesting bool? supportedOverride,
  })  : _tempDirectory = tempDirectory,
        _supportedOverride = supportedOverride;

  @override
  String get name => 'ml_kit';

  @override
  bool get supportsConfidence => true;

  bool get _isSupported =>
      _supportedOverride ?? (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

  @override
  Future<Result<OcrEngineResult>> recognize(OcrImageInput input) async {
    if (!_isSupported) {
      return Result.dataFailure(DataFailure(
        DataFailureCode.ocrEngineUnavailable,
        params: {'engine': 'ml_kit'},
      ));
    }

    final recognizer = TextRecognizer(script: script);
    try {
      return await withInputImage(
        input,
        (inputImage) => _recognizeImage(recognizer, inputImage),
      );
    } catch (e) {
      _logger.w('ML Kit OCR failed: $e');
      return Result.dataFailure(DataFailure(
        DataFailureCode.ocrEngineFailed,
        params: {'engine': 'ml_kit'},
        technicalDetail: e.toString(),
      ));
    } finally {
      try {
        await recognizer.close();
      } catch (e) {
        _logger.w('Failed to close ML Kit recognizer: $e');
      }
    }
  }

  /// Materializes [input] as an [InputImage], runs [run] on it, and deletes
  /// any temporary image file afterwards - including when [run] throws - so a
  /// bytes-only OCR call never leaves a file behind (#2320). A file path
  /// supplied by the caller is never deleted: the caller owns it.
  @visibleForTesting
  Future<T> withInputImage<T>(
    OcrImageInput input,
    Future<T> Function(InputImage inputImage) run,
  ) async {
    final (inputImage, tempFilePath) = await _toInputImage(input);
    try {
      return await run(inputImage);
    } finally {
      if (tempFilePath != null) {
        try {
          await File(tempFilePath).delete();
        } catch (e) {
          _logger.w('Failed to delete OCR temp image $tempFilePath: $e');
        }
      }
    }
  }

  Future<Result<OcrEngineResult>> _recognizeImage(
    TextRecognizer recognizer,
    InputImage inputImage,
  ) async {
    final recognized = await recognizer.processImage(inputImage);

    final segments = <OcrSegment>[];
    var confidenceSum = 0.0;
    var confidenceCount = 0;

    for (final block in recognized.blocks) {
      for (final line in block.lines) {
        final conf = line.confidence;
        if (conf != null) {
          confidenceSum += conf;
          confidenceCount++;
          segments.add(OcrSegment(line.text, conf));
        } else {
          // ML Kit occasionally omits confidence; treat the line as
          // fully confident rather than discarding recognized text.
          segments.add(OcrSegment(line.text, 1.0));
        }
      }
    }

    final text = recognized.text;
    if (text.trim().isEmpty) {
      return Result.success(
        OcrEngineResult(
          text: '',
          confidence: null,
          segments: const [],
          engineName: name,
        ),
      );
    }

    final overall = confidenceCount > 0 ? confidenceSum / confidenceCount : null;

    return Result.success(
      OcrEngineResult(
        text: text,
        confidence: overall,
        segments: segments,
        engineName: name,
      ),
    );
  }

  /// Materializes [input] into an [InputImage] plus, for bytes-only inputs,
  /// the path of the temporary file that must be deleted once the image has
  /// been processed. Returns a null path when the caller supplied the file.
  Future<(InputImage, String?)> _toInputImage(OcrImageInput input) async {
    if (input.filePath != null) {
      return (InputImage.fromFilePath(input.filePath!), null);
    }
    if (input.bytes != null) {
      final temp = File(
        '${(_tempDirectory ?? Directory.systemTemp).path}/ocr_'
        '${DateTime.now().microsecondsSinceEpoch}_'
        '${_tempFileSequence++}.png',
      );
      try {
        await temp.writeAsBytes(input.bytes!);
      } catch (e) {
        // Clean up a partial write so a failed call still leaks nothing.
        try {
          await temp.delete();
        } catch (_) {}
        rethrow;
      }
      return (InputImage.fromFilePath(temp.path), temp.path);
    }
    throw const OcrInputException(
      'No readable image bytes or file path provided',
    );
  }
}

class OcrInputException implements Exception {
  final String message;
  const OcrInputException(this.message);
  @override
  String toString() => 'OcrInputException: $message';
}
