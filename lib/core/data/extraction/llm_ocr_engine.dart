import 'dart:convert';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/errors/data_failure.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// OCR engine that delegates to an LLM's vision capability.
///
/// Used as the fallback for complex/low-confidence cases or when on-device OCR
/// is unavailable. LLM vision APIs do not expose a reliable confidence score,
/// so this engine reports no confidence at all: `supportsConfidence` is false
/// and successful results carry `confidence: null` with no segments, rather
/// than a fabricated value that could masquerade as measured confidence.
class LlmOcrEngine implements OcrEngine {
  static final Logger _logger = const Logger('LlmOcrEngine');

  final LlmService? _llmService;
  final String _modelId;
  final String _localeName;

  LlmOcrEngine({
    LlmService? llmService,
    required String modelId,
    required String localeName,
  })  : _llmService = llmService,
        _modelId = modelId,
        _localeName = localeName {
    if (modelId.isEmpty) {
      _logger.w('LlmOcrEngine created with empty modelId - LLM OCR will fail');
    }
  }

  @override
  String get name => 'llm';

  @override
  bool get supportsConfidence => false;

  @override
  Future<Result<OcrEngineResult>> recognize(OcrImageInput input) async {
    if (_llmService == null) {
      return Result.dataFailure(DataFailure(
        DataFailureCode.llmUnavailable,
        params: {'reason': 'no_llm_service'},
      ));
    }
    if (_modelId.isEmpty) {
      const errorMsg =
          'No vision-capable model configured. Please select a model in Settings.';
      _logger.w(errorMsg);
      return Result.dataFailure(DataFailure(
        DataFailureCode.llmUnavailable,
        params: {'reason': 'no_vision_model'},
      ));
    }

    final imageDataUrl = _imageDataUrl(input);
    if (imageDataUrl == null) {
      // Without pixels there is nothing to recognize (#1398): the prompt
      // must never claim an "attached image" that the text-only path cannot
      // send, so fail explicitly instead of asking the model to read
      // phantom pixels.
      _logger.w(
        'No image data available for LLM OCR input '
        '(raw content is not a URL/data URL and no bytes were provided)',
      );
      return Result.dataFailure(DataFailure(
        DataFailureCode.ocrEngineFailed,
        params: {'reason': 'no_image_data'},
      ));
    }

    try {
      final l10n = lookupAppLocalizations(Locale(_localeName));
      // Keep the text prompt small and point the model at the attached image;
      // the pixels travel in a real multimodal content part (see
      // [LlmService.chatWithImage]) instead of a base64 blob in the prompt.
      final reference = imageDataUrl.startsWith('http://') ||
              imageDataUrl.startsWith('https://')
          ? imageDataUrl
          : 'attached image';
      final prompt = l10n.ocrUserPrompt(reference);

      final result = await _llmService.chatWithImage(
        message: prompt,
        modelId: _modelId,
        imageDataUrl: imageDataUrl,
        systemPrompt: l10n.ocrSystemPrompt,
        feature: 'ocr_extraction',
      );

      if (result.isFailure) {
        return Result.propagate(result);
      }

      final response = result.data;
      if (response == null || response.trim().isEmpty) {
        _logger.w('LLM OCR returned empty text');
        return Result.success(
          OcrEngineResult(
            text: '',
            confidence: null,
            segments: const [],
            engineName: name,
          ),
        );
      }

      return Result.success(
        OcrEngineResult(
          text: response.trim(),
          confidence: null,
          segments: const [],
          engineName: name,
        ),
      );
    } catch (e) {
      _logger.w('LLM OCR failed: $e');
      return Result.dataFailure(DataFailure(
        DataFailureCode.llmFailed,
        technicalDetail: e.toString(),
      ));
    }
  }

  /// Builds a data URL (or passes through a remote URL) that multimodal
  /// providers can fetch. Returns `null` when no image bytes are available.
  String? _imageDataUrl(OcrImageInput input) {
    final raw = input.rawContent;
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      return raw;
    }
    if (raw.startsWith('data:')) {
      return raw;
    }
    final bytes = input.bytes;
    if (bytes == null || bytes.isEmpty) return null;
    return 'data:${_mimeTypeFor(bytes)};base64,${base64Encode(bytes)}';
  }

  /// Sniffs common image signatures so the data URL advertises a MIME type
  /// the provider will accept. Falls back to JPEG, the usual camera format.
  static String _mimeTypeFor(List<int> bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46) {
      return 'image/gif';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    return 'image/jpeg';
  }
}
