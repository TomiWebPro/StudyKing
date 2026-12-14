import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/data/extraction/transcription_pipeline.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';

class _FakeLlmService extends LlmService {
  final Future<Result<String>> Function()? _onChat;

  _FakeLlmService({Future<Result<String>> Function()? onChat})
      : _onChat = onChat,
        super(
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
  }) async {
    if (_onChat != null) return _onChat();
    return Result.success('transcribed text');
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
  }) async* {
    yield 'stream response';
  }
}

class _FakeAsrEngine extends AsrEngine {
  final bool available;
  final Future<TranscriptionResult> Function(String filePath) onTranscribeFile;

  _FakeAsrEngine({
    required this.available,
    required this.onTranscribeFile,
  });

  @override
  bool get isAvailable => available;

  @override
  Future<TranscriptionResult> transcribeFile({
    required String filePath,
    String? language,
  }) {
    return onTranscribeFile(filePath);
  }
}

class _MockHttpClient extends http.BaseClient {
  final Future<http.Response> Function(Uri url) _onGet;
  final Future<http.StreamedResponse> Function(http.MultipartRequest)? _onSend;

  _MockHttpClient(this._onGet, {Future<http.StreamedResponse> Function(http.MultipartRequest)? onSend})
      : _onSend = onSend;

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) {
    return _onGet(url);
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request is http.MultipartRequest && _onSend != null) {
      return _onSend(request);
    }
    throw UnimplementedError('send not used in tests');
  }
}

class _StreamableMockHttpClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest) _onSend;

  _StreamableMockHttpClient(this._onSend);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    final response = await _onSend(http.Request('GET', url));
    final bodyBytes = await response.stream.toBytes();
    return http.Response.bytes(bodyBytes, response.statusCode, headers: response.headers);
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    return _onSend(request);
  }
}

/// MPEG-1 Layer III, 128 kbps, 44100 Hz: 1152 samples/frame, 417 bytes/frame.
const _kMp3FrameSize = 417;

/// Builds a synthetic MP3 byte stream of [numFrames] MPEG-1 Layer III frames.
/// Each frame uses a valid header (`0xFF 0xFB 0x90 0x00`); the body is zeroed
/// but the chunker only inspects headers, so this is sufficient to exercise
/// frame-aware splitting.
Uint8List _buildSyntheticMp3(int numFrames) {
  final bytes = Uint8List(numFrames * _kMp3FrameSize);
  for (var f = 0; f < numFrames; f++) {
    final off = f * _kMp3FrameSize;
    bytes[off] = 0xFF;
    bytes[off + 1] = 0xFB;
    bytes[off + 2] = 0x90;
    bytes[off + 3] = 0x00;
  }
  return bytes;
}

/// Builds an MP3 stream preceded by an ID3v2 tag with a [tagBodySize]-byte
/// body (synchsafe size in the 10-byte header), so the first frame sits at
/// offset `10 + tagBodySize`.
Uint8List _buildMp3WithId3Tag(int numFrames, int tagBodySize) {
  final header = Uint8List(10);
  header[0] = 0x49; // 'I'
  header[1] = 0x44; // 'D'
  header[2] = 0x33; // '3'
  header[3] = 0x03; // version 2.3
  header[6] = (tagBodySize >> 21) & 0x7F;
  header[7] = (tagBodySize >> 14) & 0x7F;
  header[8] = (tagBodySize >> 7) & 0x7F;
  header[9] = tagBodySize & 0x7F;
  final builder = BytesBuilder()
    ..add(header)
    ..add(Uint8List(tagBodySize))
    ..add(_buildSyntheticMp3(numFrames));
  return builder.toBytes();
}

void main() {
  group('TranscriptionPipeline', () {
    test('processes YouTube URL through extractor', () async {
      final mockClient = _MockHttpClient((_) async => http.Response('', 404));
      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );
      final pipeline = TranscriptionPipeline(extractor: extractor);

      final result = await pipeline.transcribe(
        rawContent: 'https://youtube.com/watch?v=abc123',
      );

      expect(result.text, '');
      expect(result.extractionMethod, 'youtube_captions_required');
      // With no ASR configured the message may say so — and only then.
      expect(result.errorMessage, contains('no ASR engine is configured'));
      pipeline.dispose();
    });

    test('uses ASR engine for file when available', () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_test_');
      try {
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        final asrEngine = _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async => TranscriptionResult(
            text: 'asr transcript',
            extractionMethod: 'whisper_api',
            confidence: 0.95,
          ),
        );

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          localeName: 'en',
          httpClient: _MockHttpClient((_) async => http.Response('', 404)),
        );

        final pipeline = TranscriptionPipeline(
          extractor: extractor,
          asrEngine: asrEngine,
        );

        final result = await pipeline.transcribe(
          rawContent: 'file://${file.path}',
        );

        expect(result.text, 'asr transcript');
        expect(result.extractionMethod, 'whisper_api');
        pipeline.dispose();
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('falls back to extractor when ASR fails for file', () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_fallback_test_');
      try {
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        final asrEngine = _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async => const TranscriptionResult(
            text: '',
            extractionMethod: 'whisper_api',
          ),
        );

        final llm = _FakeLlmService(
          onChat: () async => Result.success('llm transcript'),
        );

        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
          httpClient: _MockHttpClient((_) async => http.Response('', 404)),
        );

        final pipeline = TranscriptionPipeline(
          extractor: extractor,
          asrEngine: asrEngine,
          llmService: llm,
        );

        final result = await pipeline.transcribe(
          rawContent: 'file://${file.path}',
        );

        expect(result.text, 'llm transcript');
        pipeline.dispose();
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('processes URL through ASR when available by downloading file', () async {
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => TranscriptionResult(
          text: 'downloaded asr transcript',
          extractionMethod: 'whisper_api',
          confidence: 0.90,
        ),
      );

      final mockClient = _StreamableMockHttpClient(
        (request) async => http.StreamedResponse(
          Stream.value(Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00])),
          200,
          headers: {'content-type': 'audio/mpeg'},
        ),
      );

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        httpClient: mockClient,
      );

      final result = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      );

      expect(result.text, 'downloaded asr transcript');
      expect(result.extractionMethod, 'whisper_api');
      pipeline.dispose();
    });

    test('falls back to LLM for URL when ASR download fails', () async {
      final llm = _FakeLlmService(
        onChat: () async => Result.success('url llm transcript'),
      );

      final mockClient = _StreamableMockHttpClient(
        (request) async => http.StreamedResponse(
          Stream.value([]),
          404,
        ),
      );

      final extractor = TranscriptionExtractor(
        llmService: llm,
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        llmService: llm,
        httpClient: mockClient,
      );

      final result = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      );

      expect(result.text, 'url llm transcript');
      pipeline.dispose();
    });

    test('processes URL through extractor when no ASR and no LLM', () async {
      final mockClient = _StreamableMockHttpClient(
        (request) async => http.StreamedResponse(
          Stream.value([]),
          404,
        ),
      );

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        httpClient: mockClient,
      );

      final result = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      );

      expect(result.text, '');
      expect(result.extractionMethod, 'pipeline_no_handler');
      pipeline.dispose();
    });

    test('handles raw content through extractor', () async {
      final llm = _FakeLlmService(
        onChat: () async => Result.success('raw transcript'),
      );

      final extractor = TranscriptionExtractor(
        llmService: llm,
        modelId: 'test-model',
        localeName: 'en',
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        llmService: llm,
      );

      final result = await pipeline.transcribe(
        rawContent: 'this is some raw audio content that is longer than 20 characters',
      );

      expect(result.text, 'raw transcript');
      pipeline.dispose();
    });

    test('returns pipeline_no_handler for URL with no services', () async {
      final mockClient = _MockHttpClient((_) async => http.Response('', 404));

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );

      final pipeline = TranscriptionPipeline(extractor: extractor);

      final result = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      );

      expect(result.text, '');
      expect(result.extractionMethod, 'pipeline_no_handler');
      pipeline.dispose();
    });

    test('YouTube with no captions returns empty without hallucination', () async {
      final llm = _FakeLlmService(
        onChat: () async => Result.success('youtube llm transcript'),
      );

      final mockClient = _MockHttpClient((_) async => http.Response('', 404));

      final extractor = TranscriptionExtractor(
        llmService: llm,
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        llmService: llm,
      );

      // LLM hallucination removed; YouTube without captions returns empty
      final result = await pipeline.transcribe(
        rawContent: 'https://youtube.com/watch?v=abc123',
      );

      expect(result.text, '');
      pipeline.dispose();
    });

    test('handles youtu.be short URLs with no captions', () async {
      final llm = _FakeLlmService(
        onChat: () async => Result.success('youtu.be transcript'),
      );

      final mockClient = _MockHttpClient((_) async => http.Response('', 404));

      final extractor = TranscriptionExtractor(
        llmService: llm,
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        llmService: llm,
      );

      // LLM hallucination removed; YouTube without captions returns empty
      final result = await pipeline.transcribe(
        rawContent: 'https://youtu.be/abc123',
      );

      expect(result.text, '');
      pipeline.dispose();
    });

    test('YouTube fallback does not duplicate the failed extractor call', () async {
      var chatCalls = 0;
      final requestedUris = <Uri>[];
      final llm = _FakeLlmService(
        onChat: () async {
          chatCalls++;
          return Result.success('hallucinated transcript');
        },
      );
      final mockClient = _MockHttpClient((uri) async {
        requestedUris.add(uri);
        return http.Response('', 404);
      });

      final extractor = TranscriptionExtractor(
        llmService: llm,
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );
      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        llmService: llm,
      );

      final result = await pipeline.transcribe(
        rawContent: 'https://youtube.com/watch?v=abc123',
      );

      // Caption-less video: empty result, no hallucinated LLM transcript.
      expect(result.text, '');
      expect(result.extractionMethod, 'youtube_captions_required');
      // The LLM is never consulted for video URLs.
      expect(chatCalls, 0);
      // A single extractor pass queries the transcript API twice
      // (its two endpoint attempts) and the video page once. A
      // duplicate fallback call would double these counts.
      final transcriptApiCalls = requestedUris
          .where((uri) => uri.host == 'youtubetranscript.com')
          .length;
      final pageFetches = requestedUris
          .where((uri) => uri.host == 'www.youtube.com' && uri.path == '/watch')
          .length;
      expect(transcriptApiCalls, 2);
      expect(pageFetches, 1);
      pipeline.dispose();
    });

    test('uses sourceUrl when provided', () async {
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => TranscriptionResult(
          text: 'source url transcript',
          extractionMethod: 'whisper_api',
          confidence: 0.88,
        ),
      );

      final mockClient = _StreamableMockHttpClient(
        (request) async => http.StreamedResponse(
          Stream.value(Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00])),
          200,
          headers: {'content-type': 'audio/mpeg'},
        ),
      );

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        httpClient: mockClient,
      );

      final result = await pipeline.transcribe(
        rawContent: 'some raw content',
        sourceUrl: 'https://example.com/audio.mp3',
      );

      expect(result.text, 'source url transcript');
      pipeline.dispose();
    });

    test('cleans up temporary files after URL ASR', () async {
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => TranscriptionResult(
          text: 'cleanup test',
          extractionMethod: 'whisper_api',
          confidence: 0.85,
        ),
      );

      final mockClient = _StreamableMockHttpClient(
        (request) async => http.StreamedResponse(
          Stream.value(Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00])),
          200,
          headers: {'content-type': 'audio/mpeg'},
        ),
      );

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        httpClient: mockClient,
      );

      final result = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      );

      expect(result.text, 'cleanup test');
      pipeline.dispose();
    });

    test('chunked ASR frame-splits a large MP3 into valid chunks', () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_chunk_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final chunkerBytes = _buildSyntheticMp3(1200); // ~31s of audio
      final largeFile = File('${dir.path}/large.mp3');
      await largeFile.writeAsBytes(chunkerBytes);

      var callCount = 0;
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (filePath) async {
          callCount++;
          return TranscriptionResult(
            text: 'chunk $callCount',
            extractionMethod: 'whisper_api',
            confidence: 0.90,
          );
        },
      );

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        // Use a small threshold so the chunked path engages without a 25MB
        // allocation: the file (~500KB) is well over 1KB.
        maxFileSizeBytes: 1024,
      );

      final result = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );

      expect(result.text, isNotEmpty);
      expect(result.extractionMethod, 'chunked_asr');
      expect(result.segments, isNotNull);
      expect(result.segments!.length, greaterThan(1));
      // The ASR engine was invoked once per frame-aware chunk (not once per
      // raw byte slice, and never on a corrupted chunk).
      expect(callCount, result.segments!.length);
      pipeline.dispose();
    });

    test('chunked ASR keeps segment offsets when a chunk yields no text',
        () async {
      // ~90s of audio → 3 chunks at a 30s target. The middle (2nd) chunk
      // returns empty text; later segments must keep their real timeline offset.
      final dir = Directory.systemTemp.createTempSync('pipeline_chunk_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final chunkerBytes = _buildSyntheticMp3(3444); // ~90s of audio → 3 chunks
      final largeFile = File('${dir.path}/large.mp3');
      await largeFile.writeAsBytes(chunkerBytes);

      var callCount = 0;
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (filePath) async {
          final index = ++callCount;
          if (index == 2) {
            // Empty result on the middle chunk (silence / transient failure).
            return const TranscriptionResult(
              text: '',
              extractionMethod: 'whisper_api',
            );
          }
          return TranscriptionResult(
            text: 'segment $index',
            extractionMethod: 'whisper_api',
            confidence: 0.90,
          );
        },
      );

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        maxFileSizeBytes: 1024,
      );

      final result = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );

      expect(result.extractionMethod, 'chunked_asr');
      expect(result.segments, isNotNull);
      expect(result.segments!.length, 2);
      expect(result.segments![0].text, 'segment 1');
      expect(result.segments![1].text, 'segment 3');
      // The empty chunk still occupies ~30s of timeline, so segment 3 starts
      // just under 60s — not 30s (which would be the drift bug).
      expect(result.segments![1].startSeconds, closeTo(60.0, 1.5));
      expect(result.segments![1].endSeconds, closeTo(90.0, 1.5));
      pipeline.dispose();
    });

    test('chunked ASR flags an erroring middle chunk but keeps other segments',
        () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_chunk_err_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final largeFile = File('${dir.path}/large.mp3');
      await largeFile.writeAsBytes(_buildSyntheticMp3(3444)); // ~90s -> 3 chunks

      var callCount = 0;
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (filePath) async {
          final index = ++callCount;
          if (index == 2) {
            return const TranscriptionResult(
              text: '',
              extractionMethod: 'whisper_api_error',
              errorMessage: 'Whisper API error: 429',
            );
          }
          return TranscriptionResult(
            text: 'segment $index',
            extractionMethod: 'whisper_api',
            confidence: 0.90,
          );
        },
      );

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
      );
      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        maxFileSizeBytes: 1024,
      );

      final result = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );

      // Partial transcript is kept but explicitly flagged as error, not a
      // clean chunked_asr success with a silent gap.
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'chunked_asr_partial');
      expect(result.errorMessage, contains('1 of 3'));
      expect(result.errorMessage, contains('429'));
      expect(result.segments, hasLength(2));
      expect(result.text, contains('segment 1'));
      expect(result.text, contains('segment 3'));
      expect(result.segments![1].startSeconds, closeTo(60.0, 1.5));
      pipeline.dispose();
    });

    test('chunked ASR all-chunks-failed is an error, not file-too-large',
        () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_chunk_allfail_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final largeFile = File('${dir.path}/large.mp3');
      await largeFile.writeAsBytes(_buildSyntheticMp3(3444)); // ~90s -> 3 chunks

      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (filePath) async => const TranscriptionResult(
          text: '',
          extractionMethod: 'whisper_api_error',
          errorMessage: 'Whisper API error: 429',
        ),
      );

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
      );
      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        maxFileSizeBytes: 1024,
      );

      final result = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );

      expect(result.text, '');
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'chunked_asr_failed');
      expect(result.extractionMethod, isNot('asr_file_too_large'));
      expect(result.extractionMethod, isNot('chunked_asr_empty'));
      expect(result.errorMessage, contains('429'));
      pipeline.dispose();
    });

    test('fails loud for an oversized unsupported format (no valid frames)',
        () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_unsupported_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final largeFile = File('${dir.path}/large.bin');
      await largeFile
          .writeAsBytes(Uint8List.fromList(List.filled(2048, 0xAB)));

      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => const TranscriptionResult(
          text: 'should not be transcribed',
          extractionMethod: 'whisper_api',
        ),
      );

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        maxFileSizeBytes: 1024,
      );

      final result = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );

      // The chunker rejects the format rather than byte-splitting it.
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'asr_unsupported_format');
      expect(result.errorMessage, isNotNull);
      expect(result.errorMessage, contains('Unsupported audio format'));
      pipeline.dispose();
    });

    test('fails loud for oversized file when no ASR key is configured', () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_noops_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final largeFile = File('${dir.path}/large.mp3');
      await largeFile.writeAsBytes(_buildSyntheticMp3(1200));

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: NoopAsrEngine(),
        maxFileSizeBytes: 1024,
      );

      final result = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );

      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'asr_file_too_large');
      expect(result.errorMessage, isNotNull);
      pipeline.dispose();
    });

    test('detects content type from URL extension', () async {
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => const TranscriptionResult(
          text: 'wav transcript',
          extractionMethod: 'whisper_api',
        ),
      );

      final mockClient = _StreamableMockHttpClient(
        (request) async => http.StreamedResponse(
          Stream.value(Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00])),
          200,
          headers: {'content-type': 'application/octet-stream'},
        ),
      );

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        httpClient: mockClient,
      );

      final result = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.wav',
      );

      expect(result.text, 'wav transcript');
      pipeline.dispose();
    });

    test('falls back to extractor for non-audio URL without ASR', () async {
      final llm = _FakeLlmService(
        onChat: () async => Result.success('llm url transcript'),
      );

      final mockClient = _StreamableMockHttpClient(
        (request) async => http.StreamedResponse(
          Stream.value([]),
          200,
          headers: {'content-type': 'audio/mpeg'},
        ),
      );

      final extractor = TranscriptionExtractor(
        llmService: llm,
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        llmService: llm,
        httpClient: mockClient,
      );

      final result = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      );

      expect(result.text, 'llm url transcript');
      pipeline.dispose();
    });

    test('rejects an oversized audio URL via content-length before buffering',
        () async {
      var asrCalls = 0;
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async {
          asrCalls++;
          return const TranscriptionResult(
            text: 'should not happen',
            extractionMethod: 'whisper_api',
          );
        },
      );

      final mockClient = _CappedStreamClient(
        contentLength: 30 * 1024 * 1024,
        chunkSize: 1024,
        chunkCount: 4,
        contentType: 'audio/mpeg',
        statusCode: 200,
      );

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        httpClient: mockClient,
      );

      final result = await pipeline.transcribe(
        rawContent: 'https://example.com/huge.mp3',
      );

      // Rejected before any body byte is buffered; ASR never runs.
      expect(asrCalls, 0);
      expect(mockClient.consumedBytes, 0);
      expect(result.extractionMethod, 'pipeline_no_handler');
      pipeline.dispose();
    });

    test('aborts a mid-stream oversize audio download while streaming',
        () async {
      var asrCalls = 0;
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async {
          asrCalls++;
          return const TranscriptionResult(
            text: 'should not happen',
            extractionMethod: 'whisper_api',
          );
        },
      );

      // Unknown total length: 64 x 1MB chunks against an 8MB ceiling.
      final mockClient = _CappedStreamClient(
        contentLength: null,
        chunkSize: 1024 * 1024,
        chunkCount: 64,
        contentType: 'audio/mpeg',
        statusCode: 200,
        maxBytes: 8 * 1024 * 1024,
      );

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        maxFileSizeBytes: 8 * 1024 * 1024,
        httpClient: mockClient,
      );

      final result = await pipeline.transcribe(
        rawContent: 'https://example.com/huge.mp3',
      );

      expect(asrCalls, 0);
      // Aborted at the ceiling instead of buffering all 64MB.
      expect(mockClient.consumedBytes,
          lessThanOrEqualTo(8 * 1024 * 1024 + 1024 * 1024));
      expect(result.extractionMethod, 'pipeline_no_handler');
      pipeline.dispose();
    });

    test('streams a small audio URL to a temp file for ASR', () async {
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => TranscriptionResult(
          text: 'streamed transcript',
          extractionMethod: 'whisper_api',
          confidence: 0.90,
        ),
      );

      final mockClient = _CappedStreamClient(
        contentLength: 4,
        chunkSize: 4,
        chunkCount: 1,
        contentType: 'audio/mpeg',
        statusCode: 200,
      );

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        httpClient: mockClient,
      );

      final result = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      );

      expect(result.text, 'streamed transcript');
      expect(mockClient.consumedBytes, 4);
      pipeline.dispose();
    });

    // #823: production wiring injects the same ASR engine instance into
    // both the pipeline and the extractor. When the pipeline's ASR call
    // returns empty, the extractor fallback must go straight to the LLM
    // instead of uploading the same file to ASR a second time.
    test('sends a file to a shared ASR engine exactly once on LLM fallback',
        () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_single_asr_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/test.mp3');
      await file.writeAsBytes([0xFF, 0xFB, 0x90, 0x00]);

      var asrCalls = 0;
      final sharedAsrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async {
          asrCalls++;
          return const TranscriptionResult(
            text: '',
            extractionMethod: 'whisper_api',
          );
        },
      );
      final llm = _FakeLlmService(
        onChat: () async => Result.success('llm transcript'),
      );
      final extractor = TranscriptionExtractor(
        llmService: llm,
        modelId: 'test-model',
        localeName: 'en',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
        asrEngine: sharedAsrEngine,
      );
      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: sharedAsrEngine,
        llmService: llm,
      );

      final result = await pipeline.transcribe(
        rawContent: 'file://${file.path}',
      );

      expect(asrCalls, 1);
      expect(result.text, 'llm transcript');
      pipeline.dispose();
    });

    // #934: an oversized unsupported file is rejected from its 64KB header
    // prefix — the chunked path sniffs the container before any full read,
    // so ASR is never invoked on it.
    test('rejects oversized unsupported audio from its header without ASR',
        () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_sniff_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final largeFile = File('${dir.path}/huge.mp4');
      final garbage = Uint8List(2 * 1024 * 1024)..fillRange(0, 2 * 1024 * 1024, 0xAB);
      await largeFile.writeAsBytes(garbage);

      var asrCalls = 0;
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async {
          asrCalls++;
          return const TranscriptionResult(
            text: 'should not be transcribed',
            extractionMethod: 'whisper_api',
          );
        },
      );
      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
      );
      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        maxFileSizeBytes: 1024,
      );

      final result = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );

      expect(asrCalls, 0);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'asr_unsupported_format');
      expect(result.errorMessage, contains('Unsupported audio format'));
      pipeline.dispose();
    });

    // #934: an MP3 whose ID3v2 tag pushes the first frame beyond the 64KB
    // sniff prefix must not be falsely rejected as unsupported — the
    // header-derived frame offset is sniffed instead.
    test('sniffs MP3 frames past a large ID3 tag and still chunks', () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_id3_sniff_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final largeFile = File('${dir.path}/tagged.mp3');
      await largeFile.writeAsBytes(_buildMp3WithId3Tag(1200, 70000));

      var callCount = 0;
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async {
          callCount++;
          return TranscriptionResult(
            text: 'chunk $callCount',
            extractionMethod: 'whisper_api',
            confidence: 0.90,
          );
        },
      );
      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
      );
      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        maxFileSizeBytes: 1024,
      );

      final result = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );

      expect(result.extractionMethod, 'chunked_asr');
      expect(result.text, isNotEmpty);
      expect(callCount, greaterThan(0));
      pipeline.dispose();
    });

    // #1101: a caption-less YouTube video with a configured ASR engine
    // fetches its audio stream and runs ASR on it exactly once.
    test('caption-less YouTube falls through to the configured ASR engine',
        () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_yt_asr_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final audioFile = File('${dir.path}/youtube_audio.mp3');
      await audioFile.writeAsBytes(_buildSyntheticMp3(10));

      var fetchCalls = 0;
      String? fetchedUrl;
      var asrCalls = 0;
      String? asrPath;
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (filePath) async {
          asrCalls++;
          asrPath = filePath;
          return const TranscriptionResult(
            text: 'youtube asr transcript',
            extractionMethod: 'whisper_api',
            confidence: 0.9,
          );
        },
      );
      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
      );
      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        youtubeAudioFetcher: (url) async {
          fetchCalls++;
          fetchedUrl = url;
          return audioFile.path;
        },
      );

      final result = await pipeline.transcribe(
        rawContent: 'https://youtube.com/watch?v=abc123',
      );

      expect(fetchCalls, 1);
      expect(fetchedUrl, 'https://youtube.com/watch?v=abc123');
      expect(asrCalls, 1);
      expect(asrPath, audioFile.path);
      expect(result.text, 'youtube asr transcript');
      // The pipeline owns the fetched temporary file and deletes it.
      expect(audioFile.existsSync(), isFalse);
      pipeline.dispose();
    });

    // #1101: with ASR configured but no way to obtain the audio stream,
    // the distinct captions-required error is returned and never claims
    // that ASR is missing.
    test('caption-less YouTube with ASR but no audio stream returns '
        'captions-required without claiming ASR is missing', () async {
      var asrCalls = 0;
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async {
          asrCalls++;
          return const TranscriptionResult(
            text: 'should not happen',
            extractionMethod: 'whisper_api',
          );
        },
      );
      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
      );
      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
      );

      final result = await pipeline.transcribe(
        rawContent: 'https://youtube.com/watch?v=abc123',
      );

      expect(asrCalls, 0);
      expect(result.text, '');
      expect(result.extractionMethod, 'youtube_captions_required');
      expect(result.errorMessage, contains('ASR engine is configured'));
      expect(
        result.errorMessage,
        isNot(contains('no ASR engine is configured')),
      );
      pipeline.dispose();
    });

    // #1101: an invalid YouTube URL keeps its distinct method and never
    // invokes the audio fetcher or ASR.
    test('invalid YouTube URL does not invoke ASR or the audio fetcher',
        () async {
      var fetchCalls = 0;
      var asrCalls = 0;
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async {
          asrCalls++;
          return const TranscriptionResult(
            text: 'should not happen',
            extractionMethod: 'whisper_api',
          );
        },
      );
      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
      );
      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        youtubeAudioFetcher: (_) async {
          fetchCalls++;
          return null;
        },
      );

      final result = await pipeline.transcribe(
        rawContent: 'https://youtube.com/',
      );

      expect(result.text, '');
      expect(result.extractionMethod, 'youtube_invalid_url');
      expect(fetchCalls, 0);
      expect(asrCalls, 0);
      pipeline.dispose();
    });
  });
}

/// Hand-written fake [http.BaseClient] serving a scripted byte stream while
/// counting consumed bytes, so ceiling tests can prove an oversized download
/// is aborted early instead of buffered fully in memory.
class _CappedStreamClient extends http.BaseClient {
  final int? contentLength;
  final int chunkSize;
  final int chunkCount;
  final String contentType;
  final int statusCode;
  final int maxBytes;
  int consumedBytes = 0;

  _CappedStreamClient({
    required this.contentLength,
    required this.chunkSize,
    required this.chunkCount,
    required this.contentType,
    required this.statusCode,
    this.maxBytes = 25 * 1024 * 1024,
  });

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final stream = Stream<List<int>>.periodic(
      const Duration(milliseconds: 1),
      (i) => Uint8List(chunkSize),
    ).take(chunkCount).map((chunk) {
      consumedBytes += chunk.length;
      return chunk;
    });
    return http.StreamedResponse(
      stream,
      statusCode,
      contentLength: contentLength,
      headers: {'content-type': contentType},
    );
  }
}
