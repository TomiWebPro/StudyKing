import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/extraction/llm_ocr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';

class _FakeLlmService extends LlmService {
  final Future<Result<String>> Function()? onChat;

  String? lastImageDataUrl;
  String? lastMessage;
  String? lastModelId;
  bool chatCalled = false;

  _FakeLlmService({this.onChat})
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'fake-key',
          ),
        );

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async {
    chatCalled = true;
    return Result.success('text-only chat');
  }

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
    lastImageDataUrl = imageDataUrl;
    lastMessage = message;
    lastModelId = modelId;
    if (onChat != null) return onChat!();
    return Result.success('hello world');
  }

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    yield 'stream';
  }
}

void main() {
  group('LlmOcrEngine', () {
    test('exposes engine name and no native confidence support', () {
      final engine = LlmOcrEngine(
        llmService: _FakeLlmService(),
        modelId: 'm',
        localeName: 'en',
      );
      expect(engine.name, 'llm');
      expect(engine.supportsConfidence, isFalse);
    });

    test('returns extracted text without fabricating confidence', () async {
      final engine = LlmOcrEngine(
        llmService: _FakeLlmService(onChat: () async => Result.success('  Extracted line  ')),
        modelId: 'm',
        localeName: 'en',
      );
      final result = await engine.recognize(
        OcrImageInput(rawContent: 'x', bytes: [1, 2, 3]),
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.text, 'Extracted line');
      // LLM vision APIs expose no reliable confidence; the engine must not
      // masquerade a hardcoded value as measured confidence.
      expect(result.data!.confidence, isNull);
      expect(result.data!.segments, isEmpty);
    });

    test('returns success with empty text when LLM yields nothing', () async {
      final engine = LlmOcrEngine(
        llmService: _FakeLlmService(onChat: () async => Result.success('   ')),
        modelId: 'm',
        localeName: 'en',
      );
      final result = await engine.recognize(
        const OcrImageInput(rawContent: 'x', bytes: [1]),
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.hasText, isFalse);
      expect(result.data!.confidence, isNull);
    });

    test('returns failure when LLM chat fails', () async {
      final engine = LlmOcrEngine(
        llmService: _FakeLlmService(onChat: () async => Result.failure('api down')),
        modelId: 'm',
        localeName: 'en',
      );
      final result = await engine.recognize(
        const OcrImageInput(rawContent: 'x', bytes: [1]),
      );
      expect(result.isFailure, isTrue);
    });

    test('returns failure when no LLM service is configured', () async {
      final engine = LlmOcrEngine(modelId: 'm', localeName: 'en');
      final result = await engine.recognize(
        const OcrImageInput(rawContent: 'x', bytes: [1]),
      );
      expect(result.isFailure, isTrue);
    });

    test('sends actual image bytes as a data URL instead of base64 text',
        () async {
      final llm = _FakeLlmService(onChat: () async => Result.success('ok'));
      final engine = LlmOcrEngine(
        llmService: llm,
        modelId: 'vision-model',
        localeName: 'en',
      );
      final png = <int>[
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3,
      ];

      final result = await engine.recognize(
        OcrImageInput(rawContent: 'ignored', bytes: png),
      );

      expect(result.isSuccess, isTrue);
      expect(llm.lastModelId, 'vision-model');
      expect(llm.lastImageDataUrl, startsWith('data:image/png;base64,'));
      expect(llm.lastImageDataUrl, contains(base64Encode(png)));
      // The image must not be duplicated inside the text prompt.
      expect(llm.lastMessage, isNot(contains(base64Encode(png))));
    });

    test('passes remote image URLs through as the image source', () async {
      final llm = _FakeLlmService(onChat: () async => Result.success('ok'));
      final engine = LlmOcrEngine(
        llmService: llm,
        modelId: 'vision-model',
        localeName: 'en',
      );

      final result = await engine.recognize(
        const OcrImageInput(rawContent: 'https://example.com/a.png'),
      );

      expect(result.isSuccess, isTrue);
      expect(llm.lastImageDataUrl, 'https://example.com/a.png');
      expect(llm.lastMessage, contains('https://example.com/a.png'));
    });

    test('fails explicitly when no image data is available', () async {
      final llm = _FakeLlmService(onChat: () async => Result.success('ok'));
      final engine = LlmOcrEngine(
        llmService: llm,
        modelId: 'vision-model',
        localeName: 'en',
      );

      // A bare filesystem path (no bytes, not a URL/data URL) carries no
      // pixels: the prompt must not claim an attached image (#1398).
      final result = await engine.recognize(
        const OcrImageInput(rawContent: 'just/a/path.png'),
      );

      expect(result.isFailure, isTrue);
      expect(result.failure?.params['reason'], 'no_image_data');
      expect(llm.chatCalled, isFalse);
      expect(llm.lastImageDataUrl, isNull);
      expect(llm.lastMessage, isNull);
    });

    test('passes data: image URLs through unchanged', () async {
      final llm = _FakeLlmService(onChat: () async => Result.success('ok'));
      final engine = LlmOcrEngine(
        llmService: llm,
        modelId: 'vision-model',
        localeName: 'en',
      );
      const dataUrl = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUg==';

      final result = await engine.recognize(
        const OcrImageInput(rawContent: dataUrl),
      );

      expect(result.isSuccess, isTrue);
      expect(llm.lastImageDataUrl, dataUrl);
    });
  });
}
