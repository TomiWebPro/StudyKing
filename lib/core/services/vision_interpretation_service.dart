import 'dart:convert';
import 'dart:typed_data';

import 'package:studyking/core/data/extraction/ocr_extractor.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

/// Interprets an uploaded image of student work (handwritten or drawn) by
/// extracting its text with the OCR-based [OcrExtractor] and returns the
/// recognized text so it can be routed into the answer-validation pipeline.
///
/// The on-device ML Kit engine handles plain handwriting offline on mobile.
/// Elsewhere the LLM engine sends the actual image to a multimodal model
/// (see `LlmService.chatWithImage`), so handwritten math layout can be
/// transcribed. The prompt still asks for text, so a pure diagram with no
/// text may yield a failure; graph/diagram grading uses the separate
/// multimodal answer evaluator.
class VisionInterpretationService {
  static final Logger _logger = const Logger('VisionInterpretationService');

  final OcrExtractor _ocrExtractor;

  VisionInterpretationService({required OcrExtractor ocrExtractor})
      : _ocrExtractor = ocrExtractor;

  /// Closes the underlying [OcrExtractor]'s HTTP client when this service
  /// owns it (see `OcrExtractor.dispose`). Providers register this via
  /// `ref.onDispose` so a rebuild never leaks the previous client (#1070).
  void dispose() {
    _ocrExtractor.dispose();
  }

  Future<Result<String>> interpretImage(Uint8List image) async {
    if (image.isEmpty) {
      return Result.failure('Image is empty');
    }
    try {
      final result = await _ocrExtractor.extractText(
        rawContent: base64Encode(image),
        sourceUrl: null,
      );
      if (result.isError) {
        return Result.failure(result.errorMessage);
      }
      final text = result.text.trim();
      if (text.isEmpty) {
        return Result.failure('No text recognized in image');
      }
      return Result.success(text);
    } catch (e) {
      _logger.w('Vision interpretation failed', e);
      return Result.failure('Vision interpretation failed: $e');
    }
  }
}
