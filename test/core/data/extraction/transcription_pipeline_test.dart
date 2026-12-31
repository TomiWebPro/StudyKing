import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/audio_chunker.dart';
import 'package:path/path.dart' as p;
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/utils/transcription_failure_message.dart';
import 'package:studyking/core/data/extraction/transcription_pipeline.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Future<List<InternetAddress>> _publicAudioHostResolver(String host) async =>
    [InternetAddress('93.184.216.34')];

class _FakeLlmService extends LlmService {
  int chatCalls = 0;
  final Future<Result<String>> Function()? _onChat;

  _FakeLlmService({Future<Result<String>> Function()? onChat})
      : _onChat = onChat,
        super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'fake-key',
          ),
        );

  String? mediaFormat;

  @override
  Future<Result<String>> transcribeMedia({
    required String modelId,
    required String format,
    required List<int> bytes,
  }) async {
    mediaFormat = format;
    if (_onChat != null) return _onChat();
    return Result.success('transcribed text');
  }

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
    chatCalls++;
    if (_onChat != null) return _onChat();
    return Result.success('{"transcript":"transcribed text"}');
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
    yield 'stream response';
  }
}

class _FakeAsrEngine extends AsrEngine {
  final bool available;
  final Future<TranscriptionResult> Function(String filePath) onTranscribeFile;

  /// Paths and language hints of every [transcribeFile] call, so tests can
  /// assert which files reached ASR (whole file vs. chunks) and with what
  /// language hint.
  final List<String> transcribedPaths = [];
  final List<String?> languages = [];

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
    transcribedPaths.add(filePath);
    languages.add(language);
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
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request is http.MultipartRequest && _onSend != null) {
      return _onSend(request);
    }
    // The extractor reads every HTTP body through send() so it can bound it
    // (#3764); keep the existing get()-style fakes working.
    final response = await _onGet(request.url);
    return http.StreamedResponse(
      Stream.fromIterable([response.bodyBytes]),
      response.statusCode,
      contentLength: response.contentLength,
      headers: response.headers,
    );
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

/// Records whether [close] was called, so ownership tests can assert that a
/// consumer never closes an injected client.
class _TrackingHttpClient extends http.BaseClient {
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(Stream.value(const <int>[]), 200);
  }

  @override
  void close() {
    closed = true;
  }
}

List<int> _le(int value, int width) =>
    List<int>.generate(width, (i) => (value >> (8 * i)) & 0xFF);

/// Builds a canonical PCM WAV whose `fmt ` chunk declares [byteRate] and whose
/// `data` chunk holds [dataBytes] bytes of silence.
Uint8List _buildWav({required int dataBytes, required int byteRate}) {
  final fmt = BytesBuilder()
    ..add(_le(1, 2)) // audioFormat = PCM
    ..add(_le(1, 2)) // channels
    ..add(_le(byteRate, 4)) // sampleRate (only byte rate is read)
    ..add(_le(byteRate, 4)) // byteRate
    ..add(_le(2, 2)) // blockAlign
    ..add(_le(16, 2)); // bitsPerSample
  final fmtBytes = fmt.toBytes();
  final bb = BytesBuilder()
    ..add(Uint8List.fromList('RIFF'.codeUnits))
    ..add(_le(4 + fmtBytes.length + 8 + dataBytes, 4))
    ..add(Uint8List.fromList('WAVE'.codeUnits))
    ..add(Uint8List.fromList('fmt '.codeUnits))
    ..add(_le(fmtBytes.length, 4))
    ..add(fmtBytes)
    ..add(Uint8List.fromList('data'.codeUnits))
    ..add(_le(dataBytes, 4))
    ..add(Uint8List(dataBytes));
  return Uint8List.fromList(bb.toBytes());
}

void main() {
  group('TranscriptionPipeline', () {
    test('dispose does not close an injected http client', () {
      final client = _TrackingHttpClient();
      final pipeline = TranscriptionPipeline(
        extractor: TranscriptionExtractor(modelId: 'test-model', localeName: 'en'),
        httpClient: client,
      );

      pipeline.dispose();

      expect(client.closed, isFalse);
    });

    test('sends video to a native model before speech-only ASR', () async {
      final dir = Directory.systemTemp.createTempSync('video_test_');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/lecture.mp4');
      await file.writeAsBytes([1, 2, 3]);
      final llm = _FakeLlmService(onChat: () async => Result.success('visible equation'));
      final extractor = TranscriptionExtractor(llmService: llm, modelId: 'video', localeName: 'en');
      addTearDown(extractor.dispose);
      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        llmService: llm,
        asrEngine: _FakeAsrEngine(available: true, onTranscribeFile: (_) => throw StateError('unexpected ASR')),
      );
      addTearDown(pipeline.dispose);
      final result = await _ok(pipeline.transcribe(rawContent: 'file://${file.path}'));
      expect(result.text, 'visible equation');
      expect(llm.mediaFormat, 'mp4');
    });

    test('processes YouTube URL through extractor', () async {
      final mockClient = _MockHttpClient((_) async => http.Response('', 404));
      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );
      final pipeline = TranscriptionPipeline(extractor: extractor);

      final outcome = await pipeline.transcribe(
        rawContent: 'https://youtube.com/watch?v=abc123',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      expect(result.text, '');
      // Every endpoint 404s: an outage, not a caption-less video (#1402).
      expect(result.extractionMethod, 'youtube_fetch_failed');
      pipeline.dispose();
    });

    // #1101: with a configured ASR engine the caption-less YouTube outcome is
    // distinct from the generic no-captions failure, and the engine is never
    // invoked on a YouTube URL (its audio stream is not fetched here).
    test('caption-less YouTube with a configured ASR engine is distinct',
        () async {
      final mockClient = _MockHttpClient((_) async => http.Response('', 404));
      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );
      var asrCalls = 0;
      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async {
            asrCalls++;
            return const TranscriptionResult(
              text: 'should not run',
              extractionMethod: 'whisper_api',
            );
          },
        ),
      );

      final result = await _ok(pipeline.transcribe(
        rawContent: 'https://youtube.com/watch?v=abc123',
      ));

      expect(result.text, '');
      expect(result.extractionMethod, 'youtube_captions_required');
      expect(result.failure?.code, TranscriptionErrorCode.youtubeNoCaptions);
      expect(asrCalls, 0);
      pipeline.dispose();
    });

    test('routes mixed-case YouTube URLs to the transcript path', () async {
      final mockClient = _MockHttpClient((_) async => http.Response('', 404));
      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );
      final pipeline = TranscriptionPipeline(extractor: extractor);

      final result = await _ok(pipeline.transcribe(
        rawContent: 'https://www.YouTube.com/watch?v=abc123',
      ));

      // The transcript path ran (and reports the outage); the download
      // path would have returned pipeline_no_handler (no ASR/LLM configured).
      expect(result.extractionMethod, 'youtube_fetch_failed');
      pipeline.dispose();
    });

    test('routes YouTube Shorts URLs to the transcript path', () async {
      final mockClient = _MockHttpClient((_) async => http.Response('', 404));
      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );
      final pipeline = TranscriptionPipeline(extractor: extractor);

      final result = await _ok(pipeline.transcribe(
        rawContent: 'https://www.youtube.com/shorts/abc123',
      ));

      // The transcript path ran (every endpoint 404s); the download path
      // would have returned pipeline_no_handler (no ASR/LLM configured).
      expect(result.extractionMethod, 'youtube_fetch_failed');
      pipeline.dispose();
    });

    test('routes youtube-nocookie.com URLs to the transcript path', () async {
      final mockClient = _MockHttpClient((_) async => http.Response('', 404));
      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );
      final pipeline = TranscriptionPipeline(extractor: extractor);

      final result = await _ok(pipeline.transcribe(
        rawContent: 'https://www.youtube-nocookie.com/watch?v=abc123',
      ));

      expect(result.extractionMethod, 'youtube_fetch_failed');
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

        final outcome = await pipeline.transcribe(
          rawContent: 'file://${file.path}',
        );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

        expect(result.text, 'asr transcript');
        expect(result.extractionMethod, 'whisper_api');
        pipeline.dispose();
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('surfaces failure instead of LLM fallback when ASR is empty for file (#1102)', () async {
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

        final outcome = await pipeline.transcribe(
          rawContent: 'file://${file.path}',
        );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

        // File audio goes to the multimodal media API, never the text
        // chat: a text model cannot hear it and its reply would be
        // fabrication.
        expect(result.text, 'llm transcript');
        expect(result.extractionMethod, 'transcribed_llm');
        expect(llm.mediaFormat, 'mp3');
        expect(llm.chatCalls, 0);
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

      final outcome = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      expect(result.text, 'downloaded asr transcript');
      expect(result.extractionMethod, 'whisper_api');
      pipeline.dispose();
    });

    test('URL ASR error is preserved as-is instead of LLM fallback', () async {
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => const TranscriptionResult(
          text: '',
          extractionMethod: 'whisper_api_error',
          failure: TranscriptionFailure(
            TranscriptionErrorCode.asrHttpError,
            params: {'statusCode': 500},
          ),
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

      final result = await _ok(pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      ));

      // The downloaded file's ASR failure is returned verbatim, not masked
      // behind an LLM retranscription.
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'whisper_api_error');
      expect(result.failure?.code, TranscriptionErrorCode.asrHttpError);
      expect(result.failure?.params['statusCode'], 500);
      pipeline.dispose();
    });

    test('failed download never asks a model to guess from a URL', () async {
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
        hostResolver: _publicAudioHostResolver,
        extractor: extractor,
        llmService: llm,
        httpClient: mockClient,
      );

      final outcome = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      expect(result.text, isEmpty);
      expect(result.isError, isTrue);
      expect(llm.mediaFormat, isNull);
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

      final outcome = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      expect(result.text, '');
      expect(result.extractionMethod, 'pipeline_no_handler');
      pipeline.dispose();
    });

    test('handles raw content through extractor', () async {
      final llm = _FakeLlmService(
        onChat: () async =>
            Result.success(jsonEncode({'transcript': 'raw transcript'})),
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

      final outcome = await pipeline.transcribe(
        rawContent: 'this is some raw audio content that is longer than 20 characters',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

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

      final outcome = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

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
      final outcome = await pipeline.transcribe(
        rawContent: 'https://youtube.com/watch?v=abc123',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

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
      final outcome = await pipeline.transcribe(
        rawContent: 'https://youtu.be/abc123',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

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

      final outcome = await pipeline.transcribe(
        rawContent: 'https://youtube.com/watch?v=abc123',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      // No captions available: empty result, no hallucinated LLM transcript.
      expect(result.text, '');
      expect(result.extractionMethod, 'youtube_fetch_failed');
      // The LLM is never consulted for video URLs.
      expect(chatCalls, 0);
      // A single extractor pass queries the transcript API twice (its two
      // endpoint attempts) and never fetches the unused watch page
      // (#378, #1402). A duplicate fallback call would double these counts.
      final transcriptApiCalls = requestedUris
          .where((uri) => uri.host == 'youtubetranscript.com')
          .length;
      final pageFetches = requestedUris
          .where((uri) => uri.host == 'www.youtube.com' && uri.path == '/watch')
          .length;
      expect(transcriptApiCalls, 2);
      expect(pageFetches, 0);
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

      final outcome = await pipeline.transcribe(
        rawContent: 'some raw content',
        sourceUrl: 'https://example.com/audio.mp3',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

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

      final outcome = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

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

      final outcome = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      expect(result.text, isNotEmpty);
      expect(result.extractionMethod, 'chunked_asr');
      expect(result.segments, isNotNull);
      expect(result.segments!.length, greaterThan(1));
      // The ASR engine was invoked once per frame-aware chunk (not once per
      // raw byte slice, and never on a corrupted chunk).
      expect(callCount, result.segments!.length);
      pipeline.dispose();
    });

    test('chunk cleanup failure does not replace the ASR result (#1852)',
        () async {
      final dir =
          Directory.systemTemp.createTempSync('pipeline_chunk_cleanup_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final largeFile = File('${dir.path}/large.mp3');
      await largeFile.writeAsBytes(_buildSyntheticMp3(1200)); // ~31s of audio

      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (filePath) async {
          // Simulate a failed/partial chunk write: a file in the chunk
          // directory that never made it into the pipeline's chunkPaths.
          // The old non-recursive chunkDir.delete() threw "Directory not
          // empty" from finally and masked the ASR result.
          await File('${File(filePath).parent.path}/stray.tmp')
              .writeAsBytes([0x00]);
          return TranscriptionResult(
            text: 'chunk transcript',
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

      final outcome = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      // The ASR result survives; the cleanup failure is only logged.
      expect(result.extractionMethod, 'chunked_asr');
      expect(result.text, contains('chunk transcript'));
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

      final outcome = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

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

    test('chunked ASR offsets each returned segment by the chunk timeline',
        () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_chunk_seg_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final largeFile = File('${dir.path}/large.mp3');
      await largeFile.writeAsBytes(_buildSyntheticMp3(1200)); // ~31s -> 2 chunks

      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => const TranscriptionResult(
          text: 'chunk text',
          extractionMethod: 'whisper_api',
          segments: [
            TranscriptionSegment(
              text: 'detailed segment',
              startSeconds: 1.0,
              endSeconds: 2.0,
              confidence: 0.8,
            ),
          ],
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

      final result = await _ok(pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      ));

      expect(result.extractionMethod, 'chunked_asr');
      expect(result.segments, hasLength(2));
      // First chunk segment keeps its in-chunk offset.
      expect(result.segments![0].startSeconds, closeTo(1.0, 0.001));
      // Second chunk's segment is shifted by the first chunk's duration.
      expect(result.segments![1].startSeconds, greaterThan(25.0));
      expect(
        result.segments![1].endSeconds,
        closeTo(result.segments![1].startSeconds + 1.0, 0.001),
      );
      expect(result.segments![1].confidence, 0.8);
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
              failure: TranscriptionFailure(
                TranscriptionErrorCode.asrHttpError,
                params: {'statusCode': 429},
              ),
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

      final outcome = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      // Partial transcript is kept but explicitly flagged as error, not a
      // clean chunked_asr success with a silent gap.
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'chunked_asr_partial');
      expect(result.failure?.code, TranscriptionErrorCode.chunkedAsrPartial);
      expect(result.failure?.params['failedChunks'], 1);
      expect(result.failure?.params['totalChunks'], 3);
      expect(
        result.failure?.params['chunkFailureCodes'],
        contains(TranscriptionErrorCode.asrHttpError),
      );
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
          failure: TranscriptionFailure(
            TranscriptionErrorCode.asrHttpError,
            params: {'statusCode': 429},
          ),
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

      final outcome = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      expect(result.text, '');
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'chunked_asr_failed');
      expect(result.extractionMethod, isNot('asr_file_too_large'));
      expect(result.extractionMethod, isNot('chunked_asr_empty'));
      expect(result.failure?.code, TranscriptionErrorCode.chunkedAsrFailed);
      expect(
        result.failure?.params['chunkFailureCodes'],
        contains(TranscriptionErrorCode.asrHttpError),
      );
      pipeline.dispose();
    });

    test('chunked ASR surfaces a timed-out chunk as a failure, not a hang',
        () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_chunk_timeout_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final largeFile = File('${dir.path}/large.mp3');
      await largeFile.writeAsBytes(_buildSyntheticMp3(3444)); // ~90s -> 3 chunks

      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (filePath) async => const TranscriptionResult(
          text: '',
          extractionMethod: 'whisper_timeout',
          failure: TranscriptionFailure(
            TranscriptionErrorCode.asrException,
            technicalDetail:
                'Whisper transcription timed out after 120s without a response',
          ),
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

      final outcome = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );

      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;
      expect(result.text, '');
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'chunked_asr_failed');
      expect(
        result.failure?.params['chunkFailureCodes'],
        contains(TranscriptionErrorCode.asrException),
      );
      pipeline.dispose();
    });

    test(
      'small-file ASR error is returned as-is: no retry, no LLM (#1634)',
      () async {
        final dir = Directory.systemTemp.createTempSync('pipeline_429_test_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90, 0x00]);

        var asrCalls = 0;
        var llmCalls = 0;
        final asrEngine = _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async {
            asrCalls++;
            return const TranscriptionResult(
              text: '',
              extractionMethod: 'whisper_api_error',
              failure: TranscriptionFailure(
                TranscriptionErrorCode.asrHttpError,
                params: {'statusCode': 429},
              ),
            );
          },
        );
        final llm = _FakeLlmService(
          onChat: () async {
            llmCalls++;
            return Result.success('llm hallucination');
          },
        );
        // Extractor shares the same ASR engine: a fall-through would cost a
        // second ASR call (and then the LLM) — both are asserted absent.
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
          asrEngine: asrEngine,
          httpClient: _MockHttpClient((_) async => http.Response('', 404)),
        );
        final pipeline = TranscriptionPipeline(
          extractor: extractor,
          asrEngine: asrEngine,
          llmService: llm,
        );
        addTearDown(pipeline.dispose);

        final result = await _ok(pipeline.transcribe(
          rawContent: 'file://${file.path}',
        ));

        expect(result.text, '');
        expect(result.isError, isTrue);
        expect(result.failure?.code, TranscriptionErrorCode.asrHttpError);
        expect(result.failure?.params['statusCode'], 429);
        expect(asrCalls, 1);
        expect(llmCalls, 0);
      },
    );

    test(
      'chunked ASR keeps text when segments list is empty (#1521)',
      () async {
        final dir = Directory.systemTemp.createTempSync(
          'pipeline_emptyseg_test_',
        );
        addTearDown(() => dir.deleteSync(recursive: true));
        final largeFile = File('${dir.path}/large.mp3');
        await largeFile.writeAsBytes(
          _buildSyntheticMp3(3444),
        ); // ~90s -> 3 chunks

        var callCount = 0;
        final asrEngine = _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async {
            final index = ++callCount;
            return TranscriptionResult(
              text: 'chunk text $index',
              extractionMethod: 'whisper_api',
              confidence: 0.90,
              segments: const [],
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
        addTearDown(pipeline.dispose);

        final result = await _ok(pipeline.transcribe(
          rawContent: 'file://${largeFile.path}',
        ));

        expect(result.extractionMethod, 'chunked_asr');
        expect(result.text, contains('chunk text 1'));
        expect(result.text, contains('chunk text 3'));
        expect(result.segments, hasLength(3));
        expect(result.segments!.first.text, 'chunk text 1');
        expect(result.segments!.last.text, 'chunk text 3');
      },
    );

    test(
      'silent oversized recording reports no speech, not size limit (#1640)',
      () async {
        final dir = Directory.systemTemp.createTempSync(
          'pipeline_silent_test_',
        );
        addTearDown(() => dir.deleteSync(recursive: true));
        final largeFile = File('${dir.path}/large.mp3');
        await largeFile.writeAsBytes(
          _buildSyntheticMp3(3444),
        ); // ~90s -> 3 chunks

        final asrEngine = _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async => const TranscriptionResult(
            text: '',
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
        addTearDown(pipeline.dispose);

        final result = await _ok(pipeline.transcribe(
          rawContent: 'file://${largeFile.path}',
        ));

        expect(result.text, '');
        expect(result.extractionMethod, 'chunked_asr_empty');
        expect(result.extractionMethod, isNot('asr_file_too_large'));
        expect(result.failure?.code, TranscriptionErrorCode.chunkedAsrEmpty);
      },
    );

    test(
      'chunked ASR deletes each chunk file before transcribing next (#1388)',
      () async {
        final dir = Directory.systemTemp.createTempSync('pipeline_lazy_test_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final largeFile = File('${dir.path}/large.mp3');
        await largeFile.writeAsBytes(
          _buildSyntheticMp3(3444),
        ); // ~90s -> 3 chunks
        final totalBytes = await largeFile.length();

        final previousDeletedAtCall = <bool>[];
        final chunkSizesAtCall = <int>[];
        String? previousPath;
        var callCount = 0;
        final asrEngine = _FakeAsrEngine(
          available: true,
          onTranscribeFile: (filePath) async {
            if (previousPath != null) {
              previousDeletedAtCall.add(!File(previousPath!).existsSync());
            }
            previousPath = filePath;
            final index = ++callCount;
            chunkSizesAtCall.add(await File(filePath).length());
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
        addTearDown(pipeline.dispose);

        final result = await _ok(pipeline.transcribe(
          rawContent: 'file://${largeFile.path}',
        ));

        expect(result.extractionMethod, 'chunked_asr');
        expect(callCount, 3);
        // Each chunk was dropped before the next was transcribed, so live
        // chunk files never exceed one (streaming, bounded — see also the
        // AudioChunker.forEachChunk laziness test).
        expect(previousDeletedAtCall, [true, true]);
        expect(chunkSizesAtCall, hasLength(3));
        for (final size in chunkSizesAtCall) {
          expect(size, lessThan(totalBytes));
        }
        // Chunk temp dir cleaned up afterwards.
        expect(File(previousPath!).parent.existsSync(), isFalse);
      },
    );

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

      final outcome = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      // The chunker rejects the format rather than byte-splitting it.
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'asr_unsupported_format');
      expect(result.failure?.code, TranscriptionErrorCode.audioChunkFailed);
      expect(
        result.failure?.params['chunkerCode'],
        AudioChunkErrorCode.unsupportedFormat,
      );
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

      final outcome = await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'asr_file_too_large');
      expect(result.failure?.code, TranscriptionErrorCode.fileTooLarge);
      pipeline.dispose();
    });

    test('oversized WAV estimate uses its real byte rate (#2153)',
        () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_est_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      // 9000 data bytes at 200 B/s = 45s of audio (the old format-blind
      // 128 kbps estimate read this as ~0.5s and rendered "0m").
      final wav = _buildWav(dataBytes: 9000, byteRate: 200);
      final largeFile = File('${dir.path}/large.wav');
      await largeFile.writeAsBytes(wav);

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

      final result = await _ok(pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      ));

      expect(result.extractionMethod, 'asr_file_too_large');
      expect(result.failure?.code, TranscriptionErrorCode.fileTooLarge);
      // 9044 total bytes at 200 B/s ≈ 45s — the WAV byte rate, not the
      // format-blind 128 kbps heuristic (~0.5s, previously rendered "0m").
      expect(
        result.failure?.params['estimatedDurationSeconds'],
        closeTo(45, 45 * 0.2),
      );
      pipeline.dispose();
    });

    test('oversized WAV estimate over an hour uses its byte rate (#2153)',
        () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_est_h_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      // 3900 data bytes at 1 B/s → 3944s ≈ 1h 5m.
      final wav = _buildWav(dataBytes: 3900, byteRate: 1);
      final largeFile = File('${dir.path}/long.wav');
      await largeFile.writeAsBytes(wav);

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

      final result = await _ok(pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      ));

      expect(result.extractionMethod, 'asr_file_too_large');
      expect(result.failure?.code, TranscriptionErrorCode.fileTooLarge);
      // 3944 total bytes at 1 B/s = 3944s ≈ 1h 5m.
      expect(
        result.failure?.params['estimatedDurationSeconds'],
        closeTo(3944, 3944 * 0.05),
      );
      pipeline.dispose();
    });

    test('renders the user-visible size limit with the caller\'s locale', () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_locale_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final largeFile = File('${dir.path}/large.mp3');
      // ~600 KB, above the 512 KiB ceiling below.
      await largeFile.writeAsBytes(_buildSyntheticMp3(1500));

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'es',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: NoopAsrEngine(),
        maxFileSizeBytes: 512 * 1024,
        localeName: 'es',
      );

      final result = (await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      ))
          .data!;

      expect(result.extractionMethod, 'asr_file_too_large');
      // 512 KiB = 0,5 MB with the Spanish decimal separator.
      final message = transcriptionFailureMessage(
        result.failure!,
        lookupAppLocalizations(const Locale('es')),
      );
      expect(message, contains('0,5'));
      expect(message, isNot(contains('0.5')));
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

      final outcome = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.wav',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      expect(result.text, 'wav transcript');
      pipeline.dispose();
    });

    test('sends downloaded bytes to a media model without ASR', () async {
      final llm = _FakeLlmService(
        onChat: () async => Result.success('llm url transcript'),
      );

      final mockClient = _StreamableMockHttpClient(
        (request) async => http.StreamedResponse(
          Stream.value([1, 2, 3]),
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
        hostResolver: _publicAudioHostResolver,
        extractor: extractor,
        llmService: llm,
        httpClient: mockClient,
      );

      final outcome = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      expect(result.text, 'llm url transcript');
      expect(llm.mediaFormat, 'mp3');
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
        // 1MB download ceiling: the declared 30MB content-length breaches it.
        maxDownloadBytes: 1024 * 1024,
      );

      final outcome = await pipeline.transcribe(
        rawContent: 'https://example.com/huge.mp3',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      // Rejected before any body byte is buffered; ASR never runs. The
      // oversized URL fails with an explicit size error instead of falling
      // through to the text-LLM extractor / pipeline_no_handler.
      expect(asrCalls, 0);
      expect(mockClient.consumedBytes, 0);
      expect(result.text, '');
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'audio_url_too_large');
      expect(result.failure?.code, TranscriptionErrorCode.downloadTooLarge);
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

      // Unknown total length: 64 x 1MB chunks against a 2MB download ceiling.
      final mockClient = _CappedStreamClient(
        contentLength: null,
        chunkSize: 1024 * 1024,
        chunkCount: 64,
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
        maxDownloadBytes: 2 * 1024 * 1024,
        httpClient: mockClient,
      );

      final outcome = await pipeline.transcribe(
        rawContent: 'https://example.com/huge.mp3',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      expect(asrCalls, 0);
      // Aborted at the download ceiling instead of buffering all 64MB, and
      // surfaced as an explicit size error (not pipeline_no_handler).
      expect(mockClient.consumedBytes,
          lessThanOrEqualTo(2 * 1024 * 1024 + 1024 * 1024));
      expect(result.text, '');
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'audio_url_too_large');
      pipeline.dispose();
    });

    test('aborts a slow-drip audio download at the wall-clock deadline',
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

      // One byte every millisecond: each gap is far below the per-chunk
      // timeout, so only the wall-clock deadline can stop the read.
      final mockClient = _CappedStreamClient(
        contentLength: null,
        chunkSize: 1,
        chunkCount: 10000,
        contentType: 'audio/mpeg',
        statusCode: 200,
      );

      final pipeline = TranscriptionPipeline(
        extractor: TranscriptionExtractor(
          modelId: 'test-model',
          localeName: 'en',
          httpClient: mockClient,
        ),
        asrEngine: asrEngine,
        httpClient: mockClient,
        downloadTimeout: const Duration(seconds: 1),
        downloadDeadline: const Duration(milliseconds: 50),
      );

      final stopwatch = Stopwatch()..start();
      final outcome = await pipeline.transcribe(
        rawContent: 'https://example.com/slow-drip.mp3',
      );
      stopwatch.stop();

      // The deadline path is a successful Result whose payload carries the
      // explicit download-timeout failure (transcription_pipeline.dart).
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      expect(asrCalls, 0);
      expect(result.isError, isTrue);
      expect(result.failure?.code, TranscriptionErrorCode.downloadTimeout);
      // Cut off long before the whole 10000-chunk body was consumed.
      expect(mockClient.consumedBytes, lessThan(10000));
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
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

      final outcome = await pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      expect(result.text, 'streamed transcript');
      expect(mockClient.consumedBytes, 4);
      pipeline.dispose();
    });

    test(
        'chunk-transcribes an oversized audio URL between the chunk '
        'threshold and the download ceiling', () async {
      // ~31s of synthetic MP3 (~500KB): above the small chunk threshold but
      // far below the default 200MB download ceiling, so the download
      // succeeds and the chunked branch actually runs (previously dead:
      // the download aborted at the same ceiling the branch checked).
      final mp3Bytes = _buildSyntheticMp3(1200);
      var asrCalls = 0;
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async {
          asrCalls++;
          return TranscriptionResult(
            text: 'url chunk $asrCalls',
            extractionMethod: 'whisper_api',
            confidence: 0.90,
          );
        },
      );

      final mockClient = _StreamableMockHttpClient(
        (request) async => http.StreamedResponse(
          Stream.value(mp3Bytes),
          200,
          contentLength: mp3Bytes.length,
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
        maxFileSizeBytes: 1024,
      );

      final result = await _ok(pipeline.transcribe(
        rawContent: 'https://example.com/lecture.mp3',
      ));

      expect(result.extractionMethod, 'chunked_asr');
      expect(result.text, contains('url chunk'));
      expect(result.segments, isNotNull);
      expect(result.segments!.length, greaterThan(1));
      // One ASR call per frame-aware chunk, never on the whole file.
      expect(asrCalls, result.segments!.length);
      pipeline.dispose();
    });

    test(
        'empty ASR result does not trigger a second ASR call through the '
        'extractor (shared engine instance)', () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_shared_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/test.mp3');
      await file.writeAsBytes([0xFF, 0xFB, 0x90]);

      var asrCalls = 0;
      var chatCalls = 0;
      // The SAME engine instance is shared by pipeline and extractor, as in
      // production (ingestion_providers wires whisperAsrEngineProvider into
      // both). Returning empty here must not make the extractor call it again.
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
        onChat: () async {
          chatCalls++;
          return Result.success('llm transcript');
        },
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

      final result = await _ok(pipeline.transcribe(
        rawContent: 'file://${file.path}',
      ));

      expect(result.text, 'llm transcript');
      expect(asrCalls, 1);
      expect(chatCalls, 1);
      pipeline.dispose();
    });

    test('ASR error is preserved instead of masked as empty behind LLM fallback',
        () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_asrerr_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/test.mp3');
      await file.writeAsBytes([0xFF, 0xFB, 0x90]);

      var asrCalls = 0;
      var chatCalls = 0;
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async {
          asrCalls++;
          return const TranscriptionResult(
            text: '',
            extractionMethod: 'whisper_api_error',
            failure: TranscriptionFailure(
              TranscriptionErrorCode.asrHttpError,
              params: {'statusCode': 429},
            ),
          );
        },
      );

      final llm = _FakeLlmService(
        onChat: () async {
          chatCalls++;
          return Result.success('llm transcript');
        },
      );

      final extractor = TranscriptionExtractor(
        llmService: llm,
        modelId: 'test-model',
        localeName: 'en',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
        asrEngine: asrEngine,
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        llmService: llm,
      );

      final result = await _ok(pipeline.transcribe(
        rawContent: 'file://${file.path}',
      ));

      // The Whisper 429 surfaces verbatim; no second ASR call, no LLM masking.
      expect(result.text, '');
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'whisper_api_error');
      expect(result.failure?.code, TranscriptionErrorCode.asrHttpError);
      expect(asrCalls, 1);
      expect(chatCalls, 0);
      pipeline.dispose();
    });

    test('stalled audio URL send fails with a timeout error instead of hanging',
        () async {
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => const TranscriptionResult(
          text: 'should not happen',
          extractionMethod: 'whisper_api',
        ),
      );

      // The server accepts the connection then stalls before responding.
      final mockClient = _StreamableMockHttpClient((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        return http.StreamedResponse(
          Stream.value(Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00])),
          200,
          headers: {'content-type': 'audio/mpeg'},
        );
      });

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        httpClient: mockClient,
        downloadTimeout: const Duration(milliseconds: 50),
      );

      final result = await _ok(pipeline.transcribe(
        rawContent: 'https://example.com/stalled.mp3',
      ));

      expect(result.text, '');
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'audio_download_timeout');
      expect(result.failure?.code, TranscriptionErrorCode.downloadTimeout);
      pipeline.dispose();
    });

    test('stalled audio URL byte stream fails with a timeout error', () async {
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => const TranscriptionResult(
          text: 'should not happen',
          extractionMethod: 'whisper_api',
        ),
      );

      // Responds immediately, emits one chunk, then stalls mid-stream.
      Stream<List<int>> stalledStream() async* {
        yield Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00]);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        yield Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00]);
      }

      final mockClient = _StreamableMockHttpClient(
        (request) async => http.StreamedResponse(
          stalledStream(),
          200,
          headers: {'content-type': 'audio/mpeg'},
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
        httpClient: mockClient,
        downloadTimeout: const Duration(milliseconds: 50),
      );

      final result = await _ok(pipeline.transcribe(
        rawContent: 'https://example.com/trickle.mp3',
      ));

      expect(result.text, '');
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'audio_download_timeout');
      pipeline.dispose();
    });

    test('failed URL download reports a download error, not pipeline_no_handler',
        () async {
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => const TranscriptionResult(
          text: 'should not happen',
          extractionMethod: 'whisper_api',
        ),
      );

      final mockClient = _StreamableMockHttpClient(
        (request) async => http.StreamedResponse(Stream.value([]), 404),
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

      final result = await _ok(pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      ));

      expect(result.text, '');
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'audio_download_failed');
      expect(result.extractionMethod, isNot('pipeline_no_handler'));
      expect(result.failure?.code, TranscriptionErrorCode.downloadFailed);
      expect(result.failure?.params['statusCode'], 404);
      pipeline.dispose();
    });

    test('network failure during a URL download reports downloadFailed',
        () async {
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => const TranscriptionResult(
          text: 'should not happen',
          extractionMethod: 'whisper_api',
        ),
      );

      final mockClient = _StreamableMockHttpClient(
        (request) async => throw Exception('connection reset'),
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

      final result = await _ok(pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      ));

      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'audio_download_failed');
      expect(result.failure?.code, TranscriptionErrorCode.downloadFailed);
      expect(result.failure?.params['statusCode'], isNull);
      expect(result.failure?.technicalDetail, contains('connection reset'));
      pipeline.dispose();
    });

    test('an ASR exception inside the chunk loop reports chunkedAsrException',
        () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_chunk_throw_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final largeFile = File('${dir.path}/large.mp3');
      await largeFile.writeAsBytes(_buildSyntheticMp3(3444));

      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => throw Exception('asr exploded'),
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

      final result = await _ok(pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      ));

      expect(result.text, '');
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'chunked_asr_failed');
      expect(result.failure?.code, TranscriptionErrorCode.chunkedAsrException);
      expect(result.failure?.technicalDetail, contains('asr exploded'));
      pipeline.dispose();
    });

    test('all-empty chunked ASR reports chunked_asr_empty, not file-too-large',
        () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_chunk_empty_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final largeFile = File('${dir.path}/large.mp3');
      await largeFile.writeAsBytes(_buildSyntheticMp3(1200)); // ~31s -> 2 chunks

      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => const TranscriptionResult(
          text: '',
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

      final result = await _ok(pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      ));

      expect(result.text, '');
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'chunked_asr_empty');
      expect(result.extractionMethod, isNot('asr_file_too_large'));
      expect(result.failure?.code, TranscriptionErrorCode.chunkedAsrEmpty);
      pipeline.dispose();
    });

    test(
        'all-empty chunked URL ASR reports chunked_asr_empty, not file-too-large',
        () async {
      final mp3Bytes = _buildSyntheticMp3(1200); // ~31s -> 2 chunks
      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => const TranscriptionResult(
          text: '',
          extractionMethod: 'whisper_api',
        ),
      );

      final mockClient = _StreamableMockHttpClient(
        (request) async => http.StreamedResponse(
          Stream.value(mp3Bytes),
          200,
          contentLength: mp3Bytes.length,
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
        maxFileSizeBytes: 1024,
      );

      final result = await _ok(pipeline.transcribe(
        rawContent: 'https://example.com/lecture.mp3',
      ));

      expect(result.extractionMethod, 'chunked_asr_empty');
      expect(result.extractionMethod, isNot('asr_file_too_large'));
      expect(result.isError, isTrue);
      pipeline.dispose();
    });
  });

  group('empty sourceUrl routing and audio URL SSRF guard (#1082, #1084)', () {
    test('empty sourceUrl does not shadow file:// content (#1082)', () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_empty_url_test_');
      try {
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        var asrCalls = 0;
        final asrEngine = _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async {
            asrCalls++;
            return TranscriptionResult(
              text: 'asr transcript',
              extractionMethod: 'whisper_api',
              confidence: 0.95,
            );
          },
        );
        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          localeName: 'en',
          httpClient: _MockHttpClient((_) async => http.Response('', 404)),
        );
        final pipeline = TranscriptionPipeline(
          hostResolver: _publicAudioHostResolver,
          extractor: extractor,
          asrEngine: asrEngine,
        );

        // '' (upload screen, URL input off) behaves exactly like null:
        // both reach ASR via the file:// branch.
        final emptyResult = await _ok(pipeline.transcribe(
          rawContent: 'file://${file.path}',
          sourceUrl: '',
        ));
        final nullResult = await _ok(pipeline.transcribe(
          rawContent: 'file://${file.path}',
          sourceUrl: null,
        ));

        expect(emptyResult.text, 'asr transcript');
        expect(nullResult.text, 'asr transcript');
        expect(emptyResult.extractionMethod, 'whisper_api');
        expect(asrCalls, 2);
        pipeline.dispose();
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('blocks private/loopback/non-https audio URLs before any request (#1084)',
        () async {
      const blockedUrls = [
        'http://127.0.0.1/a.mp3',
        'https://127.0.0.1/a.mp3',
        'https://[::1]/a.mp3',
        'https://10.0.0.5/a.mp3',
        'https://172.16.0.5/a.mp3',
        'https://192.168.1.5/a.mp3',
        'https://169.254.169.254/latest/meta-data',
        'https://[fe80::1]/a.mp3',
        'https://[fd00::1]/a.mp3',
        'https://localhost/a.mp3',
        'https://printer.local/a.mp3',
        'https://user:pass@example.com/a.mp3',
        'http://example.com/a.mp3',
        'https://2130706433/a.mp3',
      ];

      for (final url in blockedUrls) {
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
        final client = _ScriptedHttpClient(
          (request) async => http.StreamedResponse(
            Stream.value(Uint8List.fromList([0xFF, 0xFB, 0x90])),
            200,
            headers: {'content-type': 'audio/mpeg'},
          ),
        );
        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          localeName: 'en',
          httpClient: client,
        );
        final pipeline = TranscriptionPipeline(
          hostResolver: _publicAudioHostResolver,
          extractor: extractor,
          asrEngine: asrEngine,
          httpClient: client,
        );

        final result = await _ok(pipeline.transcribe(rawContent: url));

        expect(client.requestCount, 0, reason: 'no request sent for $url');
        expect(asrCalls, 0, reason: 'ASR not called for $url');
        expect(result.text, '', reason: url);
        pipeline.dispose();
      }
    });

    test('blocks a hostname resolving to any private address (#1084)', () async {
      for (final answers in [
        [InternetAddress('10.0.0.5')],
        [InternetAddress('93.184.216.34'), InternetAddress('127.0.0.1')],
      ]) {
        var asrCalls = 0;
        final client = _ScriptedHttpClient(
          (request) async => http.StreamedResponse(
            Stream.value(Uint8List.fromList([0xFF, 0xFB, 0x90])),
            200,
            headers: {'content-type': 'audio/mpeg'},
          ),
        );
        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          localeName: 'en',
          httpClient: client,
        );
        final pipeline = TranscriptionPipeline(
          hostResolver: (host) async => answers,
          extractor: extractor,
          asrEngine: _FakeAsrEngine(
            available: true,
            onTranscribeFile: (_) async {
              asrCalls++;
              return const TranscriptionResult(
                text: 'should not happen',
                extractionMethod: 'whisper_api',
              );
            },
          ),
          httpClient: client,
        );

        final result = await _ok(pipeline.transcribe(
          rawContent: 'https://evil.example.com/a.mp3',
        ));

        expect(client.requestCount, 0);
        expect(asrCalls, 0);
        expect(result.text, '');
        pipeline.dispose();
      }
    });

    test('rejects a public-to-private redirect before the second request (#1084)',
        () async {
      var asrCalls = 0;
      final client = _ScriptedHttpClient(
        (request) async => http.StreamedResponse(
          Stream.value([]),
          302,
          headers: {'location': 'https://169.254.169.254/secret.mp3'},
        ),
      );
      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: client,
      );
      final pipeline = TranscriptionPipeline(
        hostResolver: _publicAudioHostResolver,
        extractor: extractor,
        asrEngine: _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async {
            asrCalls++;
            return const TranscriptionResult(
              text: 'should not happen',
              extractionMethod: 'whisper_api',
            );
          },
        ),
        httpClient: client,
      );

      final result = await _ok(pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      ));

      // Exactly the initial request; the redirect hop is never fetched.
      expect(client.requestCount, 1);
      expect(client.followRedirectsSeen, [false]);
      expect(asrCalls, 0);
      expect(result.text, '');
      pipeline.dispose();
    });

    test('follows a public-to-public redirect and still transcribes (#1084)',
        () async {
      var asrCalls = 0;
      final client = _ScriptedHttpClient(
        (request) async {
          if (request.url.host == 'example.com') {
            return http.StreamedResponse(
              Stream.value([]),
              302,
              headers: {'location': 'https://cdn.example.com/audio.mp3'},
            );
          }
          return http.StreamedResponse(
            Stream.value(Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00])),
            200,
            headers: {'content-type': 'audio/mpeg'},
          );
        },
      );
      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: client,
      );
      final pipeline = TranscriptionPipeline(
        hostResolver: _publicAudioHostResolver,
        extractor: extractor,
        asrEngine: _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async {
            asrCalls++;
            return const TranscriptionResult(
              text: 'redirected transcript',
              extractionMethod: 'whisper_api',
            );
          },
        ),
        httpClient: client,
      );

      final result = await _ok(pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      ));

      expect(client.requestCount, 2);
      expect(client.followRedirectsSeen, [false, false]);
      expect(asrCalls, 1);
      expect(result.text, 'redirected transcript');
      pipeline.dispose();
    });

    test('rejects a non-media content type before handing bytes to ASR (#1084)',
        () async {
      var asrCalls = 0;
      final client = _ScriptedHttpClient(
        (request) async => http.StreamedResponse(
          Stream.value(Uint8List.fromList('<html>not audio</html>'.codeUnits)),
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        ),
      );
      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: client,
      );
      final pipeline = TranscriptionPipeline(
        hostResolver: _publicAudioHostResolver,
        extractor: extractor,
        asrEngine: _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async {
            asrCalls++;
            return const TranscriptionResult(
              text: 'should not happen',
              extractionMethod: 'whisper_api',
            );
          },
        ),
        httpClient: client,
      );

      final result = await _ok(pipeline.transcribe(
        rawContent: 'https://example.com/audio.mp3',
      ));

      expect(client.requestCount, 1);
      expect(asrCalls, 0);
      expect(result.text, '');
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
      final garbage = Uint8List(2 * 1024 * 1024)
        ..fillRange(0, 2 * 1024 * 1024, 0xAB);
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

      final result = (await pipeline.transcribe(
        rawContent: 'file://${largeFile.path}',
      )).data!;

      expect(asrCalls, 0);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'asr_unsupported_format');
      expect(result.failure?.code, TranscriptionErrorCode.audioChunkFailed);
      expect(
        result.failure?.params['chunkerCode'],
        AudioChunkErrorCode.unsupportedFormat,
      );
      pipeline.dispose();
    });

    // #934: an MP3 whose ID3v2 tag pushes the first frame beyond the 64KB
    // sniff prefix must not be falsely rejected as unsupported — the
    // header-derived frame offset is sniffed instead.
    // #4185: the same holds when the tag ends inside the 64 KB prefix but the
    // first 417-byte frame crosses its end.
    const prefixBytes = 64 * 1024;
    const exactFit = prefixBytes - 10 - 417;
    for (final tagBody in [exactFit, exactFit + 1, prefixBytes - 200, 70000]) {
      test('sniffs MP3 frames past a $tagBody byte ID3 tag and still chunks', () async {
        final dir = Directory.systemTemp.createTempSync('pipeline_id3_sniff_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final largeFile = File('${dir.path}/tagged.mp3');
        await largeFile.writeAsBytes(_buildMp3WithId3Tag(1200, tagBody));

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

        final result = (await pipeline.transcribe(
          rawContent: 'file://${largeFile.path}',
        )).data!;

        expect(result.extractionMethod, 'chunked_asr');
        expect(result.text, isNotEmpty);
        expect(callCount, greaterThan(0));
        pipeline.dispose();
      });
    }

    test('an ID3 tag without audio frames behind it is still rejected', () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_id3_sniff_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/tagged.mp3');
      await file.writeAsBytes([
        ..._buildMp3WithId3Tag(0, exactFit + 1),
        ...List.filled(2000, 0x20),
      ]);
      var callCount = 0;
      final pipeline = TranscriptionPipeline(
        extractor: TranscriptionExtractor(
          modelId: 'test-model',
          localeName: 'en',
          httpClient: _MockHttpClient((_) async => http.Response('', 404)),
        ),
        asrEngine: _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async {
            callCount++;
            return const TranscriptionResult(
              text: 'never',
              extractionMethod: 'whisper_api',
            );
          },
        ),
        maxFileSizeBytes: 1024,
      );

      final result = (await pipeline.transcribe(
        rawContent: 'file://${file.path}',
      )).data!;

      expect(result.extractionMethod, 'asr_unsupported_format');
      expect(callCount, 0);
      pipeline.dispose();
    });
  });
  group('TranscriptionPipeline - Result contract', () {
    test('transcribe returns failure only on unexpected exception, sentinel stays success', () async {
      final mockClient = _MockHttpClient((_) async => http.Response('', 404));
      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'en',
        httpClient: mockClient,
      );
      final pipeline = TranscriptionPipeline(extractor: extractor);
      // YouTube without transcript is an expected sentinel, not a failure.
      // Every endpoint 404s here, so under #1402 this is the fetch-failure
      // sentinel rather than "no captions" — still a successful outcome.
      final outcome = await pipeline.transcribe(
        rawContent: 'https://youtube.com/watch?v=abc123',
      );
      expect(outcome.isSuccess, isTrue);
      expect(outcome.data, isNotNull);
      expect(outcome.data!.extractionMethod, 'youtube_fetch_failed');
      pipeline.dispose();
    });
  });

    test('forwards the locale language hint to every ASR call', () async {
      final dir = Directory.systemTemp.createTempSync('pipeline_lang_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final largeFile = File('${dir.path}/large.mp3');
      await largeFile.writeAsBytes(_buildSyntheticMp3(1200)); // ~31s -> 2 chunks

      final asrEngine = _FakeAsrEngine(
        available: true,
        onTranscribeFile: (_) async => const TranscriptionResult(
          text: 'chunk text',
          extractionMethod: 'whisper_api',
        ),
      );

      final extractor = TranscriptionExtractor(
        modelId: 'test-model',
        localeName: 'de',
        httpClient: _MockHttpClient((_) async => http.Response('', 404)),
      );

      final pipeline = TranscriptionPipeline(
        extractor: extractor,
        asrEngine: asrEngine,
        localeName: 'de',
        maxFileSizeBytes: 1024,
      );

      await _ok(pipeline.transcribe(rawContent: 'file://${largeFile.path}'));

      // Every chunk must carry the student's language so Whisper does not
      // auto-detect each 30 s slice independently.
      expect(asrEngine.languages, isNotEmpty);
      expect(asrEngine.languages, everyElement('de'));
      pipeline.dispose();
    });

    group('downloaded file extension matches the content type', () {
      Future<String> downloadedExtension(
        String contentType, {
        String url = 'https://example.com/media',
      }) async {
        final asrEngine = _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async => const TranscriptionResult(
            text: 'ok',
            extractionMethod: 'whisper_api',
          ),
        );
        final mockClient = _StreamableMockHttpClient(
          (request) async => http.StreamedResponse(
            Stream.value(Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00])),
            200,
            headers: {'content-type': contentType},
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

        await _ok(pipeline.transcribe(rawContent: url));
        pipeline.dispose();
        return p.extension(asrEngine.transcribedPaths.single);
      }

      final cases = <String, String>{
        'audio/mpeg': '.mp3',
        'audio/mp3': '.mp3',
        'audio/wav': '.wav',
        'audio/x-wav': '.wav',
        'audio/ogg': '.ogg',
        'application/ogg': '.ogg',
        'video/ogg': '.ogg',
        'audio/mp4': '.m4a',
        'audio/m4a': '.m4a',
        'audio/aac': '.aac',
        'audio/flac': '.flac',
        'audio/webm': '.webm',
        'video/mp4': '.mp4',
        'video/webm': '.webm',
        'video/quicktime': '.mov',
        'audio/mpeg; charset=binary': '.mp3',
      };
      for (final entry in cases.entries) {
        test('${entry.key} is saved as ${entry.value}', () async {
          expect(await downloadedExtension(entry.key), entry.value);
        });
      }

      test('an unknown content type falls back to the URL extension',
          () async {
        expect(
          await downloadedExtension(
            'application/octet-stream',
            url: 'https://example.com/lecture.ogg',
          ),
          '.ogg',
        );
      });
    });

    group('oversized unsplittable containers', () {
      Uint8List buildMp4({required int padding}) {
        final bb = BytesBuilder()
          ..add([0x00, 0x00, 0x00, 0x18]) // ftyp box size
          ..add('ftyp'.codeUnits)
          ..add('M4A '.codeUnits) // major brand
          ..add([0x00, 0x00, 0x00, 0x00]) // minor version
          ..add('M4A isom'.codeUnits) // compatible brands
          ..add(Uint8List(padding));
        return Uint8List.fromList(bb.toBytes());
      }

      Uint8List buildWebm({required int padding}) {
        // EBML header magic + a zero padding element.
        final bb = BytesBuilder()
          ..add([0x1A, 0x45, 0xDF, 0xA3, 0x80])
          ..add(Uint8List(padding));
        return Uint8List.fromList(bb.toBytes());
      }

      test('sends an oversized M4A whole to ASR when it cannot be chunked',
          () async {
        final dir = Directory.systemTemp.createTempSync('pipeline_m4a_test_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/lecture.m4a');
        await file.writeAsBytes(buildMp4(padding: 4096));

        final asrEngine = _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async => const TranscriptionResult(
            text: 'whole m4a transcript',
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

        final result = await _ok(pipeline.transcribe(
          rawContent: 'file://${file.path}',
        ));

        // MP4 cannot be cut without a demuxer, so the only way to a
        // transcript is one whole-file ASR call on the original file.
        expect(result.text, 'whole m4a transcript');
        expect(asrEngine.transcribedPaths, [file.path]);
        pipeline.dispose();
      });

      test('oversized M4A rejected by ASR yields a specific actionable error',
          () async {
        final dir = Directory.systemTemp.createTempSync('pipeline_m4a_err_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/lecture.m4a');
        await file.writeAsBytes(buildMp4(padding: 4096));

        final asrEngine = _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async => const TranscriptionResult(
            text: '',
            extractionMethod: 'whisper_api_error',
            failure: TranscriptionFailure(
              TranscriptionErrorCode.asrHttpError,
              params: {'statusCode': 413},
              technicalDetail: 'Whisper API error: 413',
            ),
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

        final result = await _ok(pipeline.transcribe(
          rawContent: 'file://${file.path}',
        ));

        expect(result.text, isEmpty);
        expect(result.isError, isTrue);
        expect(result.extractionMethod, 'asr_container_unsupported');
        expect(result.failure?.code, TranscriptionErrorCode.audioChunkFailed);
        // The ASR rejection stays available for diagnostics ...
        expect(result.failure?.technicalDetail, contains('413'));
        // ... while the student still gets the actionable format guidance.
        expect(
          transcriptionFailureMessage(result.failure!, null),
          contains('Convert the recording to MP3 or WAV'),
        );
        pipeline.dispose();
      });

      test('oversized WebM also takes the whole-file ASR path', () async {
        final dir = Directory.systemTemp.createTempSync('pipeline_webm_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/lecture.webm');
        await file.writeAsBytes(buildWebm(padding: 4096));

        final asrEngine = _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async => const TranscriptionResult(
            text: 'whole webm transcript',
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

        final result = await _ok(pipeline.transcribe(
          rawContent: 'file://${file.path}',
        ));

        expect(result.text, 'whole webm transcript');
        expect(asrEngine.transcribedPaths, [file.path]);
        pipeline.dispose();
      });

      test('does not attempt whole-file ASR above the attempt ceiling',
          () async {
        final dir = Directory.systemTemp.createTempSync('pipeline_m4a_cap_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/lecture.m4a');
        await file.writeAsBytes(buildMp4(padding: 8192));

        final asrEngine = _FakeAsrEngine(
          available: true,
          onTranscribeFile: (_) async => const TranscriptionResult(
            text: 'should not happen',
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
          maxWholeFileAttemptBytes: 2048,
        );

        final result = await _ok(pipeline.transcribe(
          rawContent: 'file://${file.path}',
        ));

        expect(asrEngine.transcribedPaths, isEmpty);
        expect(result.extractionMethod, 'asr_unsupported_format');
        expect(result.failure?.code, TranscriptionErrorCode.fileTooLarge);
        expect(result.failure?.params['maxFileSizeBytes'], 2048);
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
  int consumedBytes = 0;

  _CappedStreamClient({
    required this.contentLength,
    required this.chunkSize,
    required this.chunkCount,
    required this.contentType,
    required this.statusCode,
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

/// Hand-written fake [http.BaseClient] that records how many requests were
/// sent (and whether automatic redirects were disabled), so SSRF tests can
/// prove blocked hops never reach the wire.
class _ScriptedHttpClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest request) _onSend;
  int requestCount = 0;
  final List<bool> followRedirectsSeen = [];

  _ScriptedHttpClient(this._onSend);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requestCount++;
    followRedirectsSeen.add(request.followRedirects);
    return _onSend(request);
  }
}

/// Unwraps a `transcribe` Result for tests that assert on the
/// [TranscriptionResult] payload: the pipeline returns `Result` so failures
/// must never be silently treated as an empty transcript.
Future<TranscriptionResult> _ok(
  Future<Result<TranscriptionResult>> call,
) async {
  final outcome = await call;
  expect(
    outcome.isSuccess,
    isTrue,
    reason: 'expected a successful transcription, got: ${outcome.error}',
  );
  return outcome.data!;
}
