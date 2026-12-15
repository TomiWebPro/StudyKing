import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show localeProvider, selectedModelProvider;
import 'package:studyking/core/providers/llm_providers.dart'
    show llmServiceProvider, taskModelConfigProvider;
import 'package:studyking/core/providers/service_providers.dart'
    show ocrHttpClientFactoryProvider, visionInterpretationServiceProvider;
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/model_router.dart'
    show TaskModelConfig;
import 'package:studyking/core/services/vision_interpretation_service.dart';

class _FakeLlmService extends LlmService {
  final String response;

  String? lastModelId;
  String? lastImageDataUrl;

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
    lastModelId = modelId;
    lastImageDataUrl = imageDataUrl;
    return Result.success(response);
  }
}

/// Hand-written fake: counts [close] calls so provider-lifecycle tests can
/// prove the previous OCR client is closed on rebuild/disposal (#1070).
class _CountingHttpClient extends http.BaseClient {
  int closeCount = 0;
  bool get closed => closeCount > 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(const Stream.empty(), 200);
  }

  @override
  void close() {
    closeCount++;
    super.close();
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

    test('closes the OCR http client when rebuilt and when disposed (#1070)',
        () async {
      final created = <_CountingHttpClient>[];
      final container = ProviderContainer(overrides: [
        llmServiceProvider.overrideWithValue(_FakeLlmService('y = 2x')),
        selectedModelProvider.overrideWith((ref) => 'text-only-model'),
        ocrHttpClientFactoryProvider.overrideWith(
          (ref) => () {
            final client = _CountingHttpClient();
            created.add(client);
            return client;
          },
        ),
      ]);

      final subscription = container.listen<VisionInterpretationService>(
        visionInterpretationServiceProvider,
        (_, __) {},
      );
      addTearDown(subscription.close);

      final firstService = container.read(visionInterpretationServiceProvider);
      expect(created, hasLength(1));
      expect(created.single.closed, isFalse);

      // The provider watches localeProvider, so a locale change rebuilds
      // it; the previous service (and its client) must be disposed.
      final otherLocale =
          container.read(localeProvider).languageCode == 'es'
              ? const Locale('en')
              : const Locale('es');
      container.read(localeProvider.notifier).state = otherLocale;

      final secondService = container.read(visionInterpretationServiceProvider);
      expect(identical(firstService, secondService), isFalse);
      expect(created, hasLength(2));
      expect(created[0].closed, isTrue,
          reason: 'previous OCR client must be closed on rebuild');
      expect(created[0].closeCount, 1);
      expect(created[1].closed, isFalse,
          reason: 'current OCR client must stay open');

      container.dispose();
      expect(created[1].closed, isTrue,
          reason: 'current OCR client must be closed on container dispose');
      expect(created[1].closeCount, 1);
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
