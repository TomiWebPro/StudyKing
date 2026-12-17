import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show selectedModelProvider;
import 'package:studyking/core/data/extraction/ocr_engine.dart'
    show OcrMode;
import 'package:studyking/core/providers/llm_providers.dart'
    show llmServiceProvider, taskModelConfigProvider;
import 'package:studyking/core/providers/ocr_provider.dart'
    show ocrModeProvider;
import 'package:studyking/core/providers/service_providers.dart'
    show visionInterpretationServiceProvider;
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/model_router.dart'
    show TaskModelConfig;
import 'package:studyking/core/services/vision_interpretation_service.dart';

class _FakeLlmService extends LlmService {
  final String response;

  String? lastModelId;
  String? lastImageDataUrl;
  int callCount = 0;

  _FakeLlmService(this.response)
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'fake-key',
            backupModel: 'm',
          ),
        );

  @override
  Future<Result<String>> chatWithImage({
    required String message,
    required String modelId,
    required String imageDataUrl,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) async {
    callCount++;
    lastModelId = modelId;
    lastImageDataUrl = imageDataUrl;
    return Result.success(response);
  }
}

void main() {
  group('visionInterpretationServiceProvider', () {
    test('routes images to the configured multimodal model as a data URL',
        () async {
      final llm = _FakeLlmService('y = 2x');
      final container = ProviderContainer(overrides: [
        llmServiceProvider.overrideWithValue(llm),
        selectedModelProvider.overrideWith((ref) => 'text-only-model'),
        taskModelConfigProvider.overrideWith(
          (ref) => const TaskModelConfig(transcriptionModelId: 'vision-ocr'),
        ),
      ]);
      addTearDown(container.dispose);

      final service = container.read(visionInterpretationServiceProvider);
      expect(service, isA<VisionInterpretationService>());

      final pngBytes = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        ...List<int>.filled(120, 0),
      ]);
      final result = await service.interpretImage(pngBytes);

      expect(result.isSuccess, isTrue);
      expect(result.data, 'y = 2x');
      // Behavioral assertion: the router's vision model wins over the
      // text-only selected model, and the pixels are sent as image content.
      expect(llm.lastModelId, 'vision-ocr');
      expect(llm.lastImageDataUrl, startsWith('data:image/png;base64,'));
      expect(llm.lastImageDataUrl, contains(base64Encode(pngBytes)));
    });

    test(
        'fast OCR mode falls back to the LLM when on-device is unavailable '
        '(#1515)', () async {
      final llm = _FakeLlmService('y = 2x');
      final container = ProviderContainer(overrides: [
        llmServiceProvider.overrideWithValue(llm),
        selectedModelProvider.overrideWith((ref) => 'fake-model'),
        ocrModeProvider.overrideWith((ref) => OcrMode.fast),
      ]);
      addTearDown(container.dispose);

      final service = container.read(visionInterpretationServiceProvider);
      final pngBytes = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        ...List<int>.filled(120, 0),
      ]);
      final result = await service.interpretImage(pngBytes);

      // Behavioral assertion: on this non-mobile host ML Kit is unavailable,
      // so fast mode's documented "fall back to the LLM only when the
      // on-device engine is unavailable" promise must reach the LLM once
      // (#1515 supersedes the #1071 no-fallback strictness).
      expect(llm.callCount, 1);
      expect(result.isSuccess, isTrue);
      expect(result.data, 'y = 2x');
    });

    test('reports failure when the vision model returns empty text', () async {
      final container = ProviderContainer(overrides: [
        llmServiceProvider.overrideWithValue(_FakeLlmService('   ')),
        selectedModelProvider.overrideWith((ref) => 'fake-model'),
      ]);
      addTearDown(container.dispose);

      final service = container.read(visionInterpretationServiceProvider);
      final result = await service.interpretImage(
        Uint8List.fromList([
          0x89, 0x50, 0x4E, 0x47,
          ...List<int>.filled(120, 0),
        ]),
      );

      expect(result.isFailure, isTrue);
    });
  });
}
