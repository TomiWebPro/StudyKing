import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';

class _FakeLlmService extends LlmService {
  final Future<Result<String>> Function()? _onChat;

  /// Every chat message handed to this fake, so regressions can assert
  /// binary/base64 audio never reaches the text LLM (#1102).
  final List<String> capturedMessages = [];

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
    capturedMessages.add(message);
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

class _MockHttpClient extends http.BaseClient {
  final Future<http.Response> Function(Uri url) _onGet;

  _MockHttpClient(this._onGet);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) {
    return _onGet(url);
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    // The extractor reads every HTTP body through send() so it can bound it
    // (#3764); keep the existing get()-style fakes working by streaming the
    // canned response back.
    final response = await _onGet(request.url);
    return http.StreamedResponse(
      Stream.fromIterable([response.bodyBytes]),
      response.statusCode,
      contentLength: response.contentLength,
      headers: response.headers,
    );
  }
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

/// Whisper engine that records whether anything disposed it: the engine is
/// shared across consumers and owned by `whisperAsrEngineProvider`.
class _TrackingWhisperEngine extends WhisperApiAsrEngine {
  _TrackingWhisperEngine()
      : super(apiKey: 'sk-test-key', httpClient: _TrackingHttpClient());

  bool disposed = false;

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }
}

void main() {
  group('TranscriptionResult', () {
    test('isError returns true when a failure is set', () {
      const result = TranscriptionResult(
        text: '',
        extractionMethod: 'test',
        failure: TranscriptionFailure(TranscriptionErrorCode.llmFailed),
      );
      expect(result.isError, isTrue);
    });

    test('isError returns false when failure is null', () {
      const result = TranscriptionResult(
        text: 'hello',
        extractionMethod: 'test',
      );
      expect(result.isError, isFalse);
    });

    test('stores all properties', () {
      const result = TranscriptionResult(
        text: 'transcript',
        durationSeconds: 120,
        extractionMethod: 'youtube',
      );
      expect(result.text, 'transcript');
      expect(result.durationSeconds, 120);
      expect(result.extractionMethod, 'youtube');
      expect(result.failure, isNull);
    });
  });

  group('TranscriptionExtractor', () {
    group('constructor', () {
      test('accepts empty modelId without throwing', () {
        expect(
          () => TranscriptionExtractor(modelId: '', localeName: 'en'),
          returnsNormally,
        );
      });

      test('accepts custom http client', () {
        final mockClient = _MockHttpClient((_) async => http.Response('', 200));
        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        expect(extractor, isNotNull);
        extractor.dispose();
      });
    });

    group('transcribeAudio without LLM', () {
      late TranscriptionExtractor extractor;

      setUp(() {
        extractor = TranscriptionExtractor(modelId: 'test-model', localeName: 'en');
      });

      tearDown(() {
        extractor.dispose();
      });

      test('returns file_no_llm for file:// path without LLM, before touching file', () async {
        // No LLM short-circuits before any file read/exists check, so even
        // a nonexistent path reports file_no_llm (not file_not_found).
        final result = await extractor.transcribeAudio(
          rawContent: 'file:///path/to/audio.mp3',
          sourceUrl: null,
        );
        expect(result.text, '');
        expect(result.extractionMethod, 'file_no_llm');
      });

      test('returns empty for http URL without LLM', () async {
        final result = await extractor.transcribeAudio(
          rawContent: 'https://example.com/audio.mp3',
          sourceUrl: null,
        );
        expect(result.text, '');
        expect(result.extractionMethod, 'audio_url_no_llm');
      });

      test('returns empty for short content without LLM', () async {
        final result = await extractor.transcribeAudio(
          rawContent: 'short',
          sourceUrl: null,
        );
        expect(result.text, '');
        expect(result.extractionMethod, 'audio_no_content');
      });

      test('uses sourceUrl when rawContent is not a URL', () async {
        final result = await extractor.transcribeAudio(
          rawContent: 'some id',
          sourceUrl: 'https://example.com/audio.mp3',
        );
        expect(result.extractionMethod, 'audio_url_no_llm');
      });
    });

    group('transcribeAudio with LLM', () {
      test('successfully transcribes audio with LLM', () async {
        final llm = _FakeLlmService(
          onChat: () async => Result.success(jsonEncode({'transcript': 'audio transcript'})),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
        );

        final result = await extractor.transcribeAudio(
          rawContent: 'this is some audio content that is longer than 20 characters',
          sourceUrl: null,
        );

        expect(result.text, 'audio transcript');
        expect(result.extractionMethod, 'transcribed_llm');
        extractor.dispose();
      });

      test('returns empty when LLM returns empty text for audio', () async {
        final llm = _FakeLlmService(
          onChat: () async => Result.success('   '),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
        );

        final result = await extractor.transcribeAudio(
          rawContent: 'this is some audio content that is longer than 20 characters',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'transcription_empty');
        extractor.dispose();
      });

      test('returns error when LLM chat fails for audio', () async {
        final llm = _FakeLlmService(
          onChat: () async => Result.failure('API error'),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
        );

        final result = await extractor.transcribeAudio(
          rawContent: 'this is some audio content that is longer than 20 characters',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'transcription_llm_failed');
        extractor.dispose();
      });

      test('returns error when LLM throws during audio transcription', () async {
        final llm = _FakeLlmService(
          onChat: () async => throw Exception('Network error'),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
        );

        final result = await extractor.transcribeAudio(
          rawContent: 'this is some audio content that is longer than 20 characters',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'transcription_llm_failed');
        expect(result.failure?.code, TranscriptionErrorCode.extractorException);
        expect(result.failure?.technicalDetail, contains('Network error'));
        extractor.dispose();
      });

      test('returns model_id_empty with empty modelId', () async {
        final llm = _FakeLlmService(
          onChat: () async => Result.success('text'),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: '',
          localeName: 'en',
        );

        final result = await extractor.transcribeAudio(
          rawContent: 'this is some audio content that is longer than 20 characters',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'model_id_empty');
        extractor.dispose();
      });

      test('does not ask a text model to transcribe a bare audio URL', () async {
        final llm = _FakeLlmService(
          onChat: () async => Result.success('url transcription'),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
        );

        final result = await extractor.transcribeAudio(
          rawContent: 'https://example.com/audio.mp3',
          sourceUrl: null,
        );

        expect(result.text, isEmpty);
        expect(result.extractionMethod, 'audio_url_requires_download');
        extractor.dispose();
      });

      test('rejects a refusal expressed in the reason field, in any language '
          '(#1102)', () async {
        final llm = _FakeLlmService(
          onChat: () async =>
              Result.success('{"reason": "No puedo escuchar el audio."}'),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
        );

        final result = await extractor.transcribeAudio(
          rawContent: 'this is some audio content that is longer than 20 characters',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'transcription_llm_declined');
        expect(result.isError, isTrue);
        extractor.dispose();
      });

      test('rejects prose that does not follow the JSON contract, so a refusal '
          'can never be stored as a transcript (#1102)', () async {
        final llm = _FakeLlmService(
          onChat: () async =>
              Result.success("I can't access audio, so I cannot transcribe it."),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
        );

        final result = await extractor.transcribeAudio(
          rawContent: 'this is some audio content that is longer than 20 characters',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'transcription_invalid_reply');
        expect(result.isError, isTrue);
        extractor.dispose();
      });

      test('accepts a real transcript even when it contains a phrase that a '
          'keyword filter would treat as a refusal (#1102)', () async {
        const transcript = "I can't hear the audio in this clip, "
            'but the speaker explains the water cycle in Spanish.';
        final llm = _FakeLlmService(
          onChat: () async => Result.success(jsonEncode({'transcript': transcript})),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
        );

        final result = await extractor.transcribeAudio(
          rawContent: 'this is some audio content that is longer than 20 characters',
          sourceUrl: null,
        );

        expect(result.text, transcript);
        expect(result.extractionMethod, 'transcribed_llm');
        expect(result.isError, isFalse);
        extractor.dispose();
      });

      test('treats an empty structured transcript as no speech (#1102)', () async {
        final llm = _FakeLlmService(
          onChat: () async => Result.success('{"transcript": "   "}'),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
        );

        final result = await extractor.transcribeAudio(
          rawContent: 'this is some audio content that is longer than 20 characters',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'transcription_empty');
        expect(result.failure?.code, TranscriptionErrorCode.emptyResult);
        extractor.dispose();
      });

      test('never sends base64 audio to the text LLM (#1102)', () async {
        final base64Audio = base64Encode(
          List<int>.generate(90, (i) => (i * 7) % 256),
        );
        final llm = _FakeLlmService(
          onChat: () async => Result.success('fabricated transcript'),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
        );

        final result = await extractor.transcribeAudio(
          rawContent: base64Audio,
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'transcription_binary_rejected');
        expect(result.isError, isTrue);
        // Not a single chat message — let alone the base64 blob — was sent.
        expect(llm.capturedMessages, isEmpty);
        expect(llm.capturedMessages.join('\n'), isNot(contains(base64Audio)));
        extractor.dispose();
      });
    });

    group('transcribeAudio with file://', () {
      test('returns file_read_error when access to a local recording fails', () async {
        final dir = Directory.systemTemp.createTempSync('audio_perm_test_');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/restricted.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);
        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          localeName: 'en',
          asrEngine: _FakeAsrEngine(
            isAvailable: true,
            onTranscribeFile: (path) async =>
                throw FileSystemException('Access denied', path),
          ),
        );
        addTearDown(extractor.dispose);

        final result = await extractor.transcribeAudio(
          rawContent: 'file://${file.path}',
          sourceUrl: null,
        );
        expect(result.text, '');
        expect(result.extractionMethod, 'file_read_error');
      });

      test('returns file_no_llm for existing file without LLM', () async {
        final dir = Directory.systemTemp.createTempSync('audio_test_');
        try {
          final file = File('${dir.path}/test.mp3');
          await file.writeAsBytes([0xFF, 0xFB, 0x90]);

          final extractor = TranscriptionExtractor(modelId: 'test-model', localeName: 'en');
          final result = await extractor.transcribeAudio(
            rawContent: 'file://${file.path}',
            sourceUrl: null,
          );
          expect(result.text, '');
          expect(result.extractionMethod, 'file_no_llm');
          extractor.dispose();
        } finally {
          dir.deleteSync(recursive: true);
        }
      });

      test('returns file_no_llm (not file_read_error) for unreadable file without LLM', () async {
        // #698: with no LLM/ASR the recording must not be read at all.
        // An unreadable file would fail to read (file_read_error) if the
        // read were still attempted; the early return yields file_no_llm.
        final dir = Directory.systemTemp.createTempSync('audio_unreadable_test_');
        final file = File('${dir.path}/unreadable.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);
        if (Platform.isWindows) {
          // Windows has no chmod, but its file locks are mandatory: every
          // other handle fails to read while this one holds the lock.
          final lock = file.openSync(mode: FileMode.append)..lockSync();
          addTearDown(() {
            lock.closeSync();
            if (dir.existsSync()) dir.deleteSync(recursive: true);
          });
          expect(file.readAsBytesSync, throwsA(isA<FileSystemException>()));
        } else {
          await Process.run('chmod', ['000', file.path]);
          addTearDown(() async {
            await Process.run('chmod', ['600', file.path]);
            if (dir.existsSync()) dir.deleteSync(recursive: true);
          });
        }

        final extractor = TranscriptionExtractor(modelId: 'test-model', localeName: 'en');
        addTearDown(extractor.dispose);

        final result = await extractor.transcribeAudio(
          rawContent: 'file://${file.path}',
          sourceUrl: null,
        );
        expect(result.text, '');
        expect(result.extractionMethod, 'file_no_llm');
      });

      test('never sends existing file audio to the text LLM (#1102)', () async {
        final dir = Directory.systemTemp.createTempSync('audio_llm_test_');
        try {
          final file = File('${dir.path}/test.mp3');
          final bytes = [0xFF, 0xFB, 0x90, 0x00, 0x11, 0x22];
          await file.writeAsBytes(bytes);

          final llm = _FakeLlmService();
          final extractor = TranscriptionExtractor(
            llmService: llm,
            modelId: 'test-model',
            localeName: 'en',
          );
          final result = await extractor.transcribeAudio(
            rawContent: 'file://${file.path}',
            sourceUrl: null,
          );
          // Audio goes to the multimodal media API, never to the text chat:
          // a text model cannot hear it and its reply would be fabrication.
          expect(result.text, 'transcribed text');
          expect(result.extractionMethod, 'transcribed_llm');
          expect(llm.mediaFormat, 'mp3');
          expect(llm.capturedMessages, isEmpty);
          expect(
            llm.capturedMessages.join('\n'),
            isNot(contains(base64Encode(bytes))),
          );
          extractor.dispose();
        } finally {
          dir.deleteSync(recursive: true);
        }
      });
    });

    group('transcribeVideo without LLM', () {
      late TranscriptionExtractor extractor;

      setUp(() {
        extractor = TranscriptionExtractor(
          modelId: 'test-model',
          localeName: 'en',
          httpClient: _MockHttpClient((_) async => http.Response('', 404)),
        );
      });

      tearDown(() {
        extractor.dispose();
      });

      test('returns empty for YouTube URL without LLM', () async {
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );
        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
      });

      test('detects youtu.be short URLs without LLM', () async {
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtu.be/abc123',
          sourceUrl: null,
        );
        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
      });

      test('detects mixed-case YouTube hosts without LLM', () async {
        final result = await extractor.transcribeVideo(
          rawContent: 'https://www.YouTube.com/watch?v=abc123',
          sourceUrl: null,
        );
        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
      });

      test('detects youtube-nocookie.com URLs without LLM', () async {
        final result = await extractor.transcribeVideo(
          rawContent: 'https://www.youtube-nocookie.com/watch?v=abc123',
          sourceUrl: null,
        );
        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
      });

      test('fetches the same transcript for shorts/embed/live/nocookie forms',
          () async {
        const urls = [
          'https://www.youtube.com/watch?v=abc123',
          'https://www.youtube.com/shorts/abc123',
          'https://www.youtube.com/embed/abc123',
          'https://www.youtube.com/live/abc123',
          'https://www.youtube-nocookie.com/embed/abc123',
          'https://music.youtube.com/watch?v=abc123',
        ];

        for (final url in urls) {
          final requestedUrls = <Uri>[];
          final mockClient = _MockHttpClient((Uri uri) async {
            requestedUrls.add(uri);
            if (uri.toString().contains('youtubetranscript.com')) {
              return http.Response(
                jsonEncode([
                  {'text': 'Hello', 'start': 0.0, 'duration': 1.0},
                ]),
                200,
              );
            }
            return http.Response('', 404);
          });

          final extractor = TranscriptionExtractor(
            modelId: 'test-model',
            httpClient: mockClient,
            localeName: 'en',
          );
          final result = await extractor.transcribeVideo(
            rawContent: url,
            sourceUrl: null,
          );

          expect(result.text, 'Hello', reason: url);
          expect(
            result.extractionMethod,
            'youtube_transcript_fetched',
            reason: url,
          );
          expect(
            requestedUrls.any((uri) => uri.toString().contains('abc123')),
            isTrue,
            reason: 'video id must be resolved for $url',
          );
          extractor.dispose();
        }
      });

      test(
          'decodes a UTF-8 transcript served as text/plain without a charset '
          '(#2149)', () async {
        const transcript = 'transcripción de la clase de matemáticas';
        final mockClient = _MockHttpClient((Uri url) async {
          if (url.toString().contains('youtubetranscript.com')) {
            return http.Response.bytes(
              utf8.encode(jsonEncode([
                {'text': transcript, 'start': 0.0},
              ])),
              200,
              headers: {'content-type': 'text/plain'},
            );
          }
          return http.Response('', 404);
        });

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        expect(result.text, transcript);
        expect(result.extractionMethod, 'youtube_transcript_fetched');
        extractor.dispose();
      });

      test('does not treat a lookalike host as YouTube', () async {
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com.evil.example/watch?v=abc123',
          sourceUrl: null,
        );
        expect(result.text, '');
        expect(result.extractionMethod, 'video_url_no_llm');
      });

      test('returns empty for regular http URL without LLM', () async {
        final result = await extractor.transcribeVideo(
          rawContent: 'https://example.com/video.mp4',
          sourceUrl: null,
        );
        expect(result.text, '');
        expect(result.extractionMethod, 'video_url_no_llm');
      });

      test('returns file_no_llm for file path without LLM', () async {
        final result = await extractor.transcribeVideo(
          rawContent: 'file:///path/to/video.mp4',
          sourceUrl: null,
        );
        expect(result.text, '');
        expect(result.extractionMethod, 'file_no_llm');
      });

      test('returns empty for raw content without LLM', () async {
        final result = await extractor.transcribeVideo(
          rawContent: 'raw content here',
          sourceUrl: null,
        );
        expect(result.text, '');
        expect(result.extractionMethod, 'video_no_content');
      });

      test('uses sourceUrl for YouTube detection', () async {
        final result = await extractor.transcribeVideo(
          rawContent: 'some id',
          sourceUrl: 'https://youtube.com/watch?v=abc123',
        );
        expect(result.text, '');
      });
    });

    group('transcribeVideo with YouTube transcript API', () {
      test('fetches transcript from JSON API response', () async {
        final mockClient = _MockHttpClient((Uri url) async {
          if (url.toString().contains('youtubetranscript.com')) {
            return http.Response(
              jsonEncode([
                {'text': 'Hello', 'start': 0.0, 'duration': 1.0},
                {'text': 'world', 'start': 1.0, 'duration': 1.0},
              ]),
              200,
            );
          }
          return http.Response('', 404);
        });

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        expect(result.text, 'Hello world');
        expect(result.extractionMethod, 'youtube_transcript_fetched');
        extractor.dispose();
      });

      test('rejects a transcript body past the byte ceiling', () async {
        final mockClient = _MockHttpClient((Uri url) async {
          if (url.toString().contains('youtubetranscript')) {
            // Past the 10 MB ceiling: must never be ingested as a transcript.
            return http.Response('x' * (10 * 1024 * 1024 + 1), 200);
          }
          return http.Response('', 404);
        });

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        extractor.dispose();
      });

      test('rejects long HTTP 200 text and skips the watch page (#378)', () async {
        final requests = <Uri>[];
        final mockClient = _MockHttpClient((Uri url) async {
          requests.add(url);
          if (url.toString().contains('youtubetranscript.com')) {
            return http.Response(
              'This is a plain text transcript that is longer than 50 characters.',
              200,
            );
          }
          return http.Response('', 404);
        });

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        expect(result.text, isEmpty);
        expect(result.extractionMethod, 'youtube_no_transcript');
        expect(requests, hasLength(2));
        expect(requests.any((url) => url.path == '/watch'), isFalse);
        extractor.dispose();
      });

      test('skips short non-JSON body', () async {
        final mockClient = _MockHttpClient((Uri url) async {
          if (url.toString().contains('youtubetranscript.com')) {
            return http.Response('short', 200);
          }
          return http.Response('', 404);
        });

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        extractor.dispose();
      });

      test('does not persist a JSON error body as the transcript', () async {
        // Longer than 50 chars: the old plain-text fallback would have
        // returned this error object verbatim as the transcript.
        final errorBody = jsonEncode({
          'error': 'Video unavailable',
          'detail':
              'This video is private or has been removed by the uploader',
        });
        expect(errorBody.length, greaterThan(50));

        final mockClient = _MockHttpClient((Uri url) async {
          if (url.toString().contains('youtubetranscript.com')) {
            return http.Response(errorBody, 200);
          }
          return http.Response('', 404);
        });

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        extractor.dispose();
      });

      test('does not persist a JSON segment list without text', () async {
        final segmentBody = jsonEncode([
          {'start': 0.0, 'duration': 1.5, 'transcript': 'not a text field'},
        ]);
        expect(segmentBody.length, greaterThan(50));

        final mockClient = _MockHttpClient((Uri url) async {
          if (url.toString().contains('youtubetranscript.com')) {
            return http.Response(segmentBody, 200);
          }
          return http.Response('', 404);
        });

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        extractor.dispose();
      });

      test('handles invalid JSON in transcript response', () async {
        final mockClient = _MockHttpClient((Uri url) async {
          if (url.toString().contains('youtubetranscript.com')) {
            return http.Response('{invalid json}', 200);
          }
          return http.Response('', 404);
        });

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        extractor.dispose();
      });

      test('JSON error body is not returned as a transcript (#2323)',
          () async {
        final mockClient = _MockHttpClient((Uri url) async {
          if (url.toString().contains('youtubetranscript.com')) {
            return http.Response(
              jsonEncode({
                'error': 'No transcript available for this video',
              }),
              200,
            );
          }
          return http.Response('', 404);
        });

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        extractor.dispose();
      });

      test('JSON segments without text are not returned as a transcript (#2323)',
          () async {
        final mockClient = _MockHttpClient((Uri url) async {
          if (url.toString().contains('youtubetranscript.com')) {
            return http.Response(
              jsonEncode({
                'segments': [
                  {'start': 0.0, 'duration': 1.0},
                  {'start': 1.0, 'duration': 1.0},
                ],
              }),
              200,
            );
          }
          return http.Response('', 404);
        });

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        extractor.dispose();
      });

      test('reads the top-level text field of a JSON body (#2323)',
          () async {
        final mockClient = _MockHttpClient((Uri url) async {
          if (url.toString().contains('youtubetranscript.com')) {
            return http.Response(
              jsonEncode({'text': 'Transcript from the text field'}),
              200,
            );
          }
          return http.Response('', 404);
        });

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        expect(result.text, 'Transcript from the text field');
        expect(result.extractionMethod, 'youtube_transcript_fetched');
        extractor.dispose();
      });

      test('returns no transcript when API returns 404', () async {
        final mockClient = _MockHttpClient((_) async => http.Response('', 404));

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        extractor.dispose();
      });

      test('returns youtube_invalid_url for malformed URL', () async {
        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: _MockHttpClient((_) async => http.Response('', 404)),
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_invalid_url');
        extractor.dispose();
      });

      test('handles non-YouTube URL without LLM', () async {
        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: _MockHttpClient((_) async => http.Response('', 404)),
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://example.com/watch?v=abc123',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'video_url_no_llm');
        extractor.dispose();
      });
    });

    group('transcribeVideo with YouTube page content fallback', () {
      test('fetches title and description from YouTube page with LLM', () async {
        final mockClient = _MockHttpClient((Uri url) async {
          final urlStr = url.toString();
          if (urlStr.contains('youtubetranscript.com')) {
            return http.Response('', 404);
          }
          if (urlStr.contains('youtube.com/watch')) {
            return http.Response(
              '<html><head><title>Test Video</title>'
              '<meta name="description" content="A test video description">'
              '</head></html>',
              200,
            );
          }
          return http.Response('', 404);
        });

        final llm = _FakeLlmService(
          onChat: () async => Result.success('page based transcript'),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        // LLM hallucination fallback removed; YouTube without captions returns empty
        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        expect(result.failure?.code, TranscriptionErrorCode.youtubeNoCaptions);
        extractor.dispose();
      });

      test('uses LLM with just video ID when page fetch fails', () async {
        final mockClient = _MockHttpClient((_) async => http.Response('', 404));

        final llm = _FakeLlmService(
          onChat: () async => Result.success('id based transcript'),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        // LLM hallucination fallback removed; YouTube without captions returns empty
        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        expect(result.failure?.code, TranscriptionErrorCode.youtubeNoCaptions);
        extractor.dispose();
      });

      test('handles YouTube fetch exception with LLM fallback', () async {
        final mockClient = _MockHttpClient((Uri url) async {
          throw Exception('Network failure');
        });

        final llm = _FakeLlmService(
          onChat: () async => Result.success('fallback transcript'),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        // LLM hallucination fallback removed; network failure also returns no-transcript
        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        extractor.dispose();
      });

      test('returns youtube_no_transcript on exception without LLM', () async {
        final mockClient = _MockHttpClient((Uri url) async {
          throw Exception('Network failure');
        });

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );

        // Fetch exception and no-transcript converge to the same result
        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        extractor.dispose();
      });
    });

    group('YouTube fetches with stalled HTTP responses', () {
      test('stalled transcript GETs time out instead of hanging forever',
          () async {
        // Every GET stalls for 500ms; a 50ms HTTP timeout must cut each one
        // short and converge to the explicit no-transcript error.
        final mockClient = _MockHttpClient((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          return http.Response('', 404);
        });

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          localeName: 'en',
          httpClient: mockClient,
          httpTimeout: const Duration(milliseconds: 50),
        );
        addTearDown(extractor.dispose);

        final stopwatch = Stopwatch()..start();
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtube.com/watch?v=abc123',
          sourceUrl: null,
        );
        stopwatch.stop();

        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        expect(result.failure?.code, TranscriptionErrorCode.youtubeNoCaptions);
        // Two bounded GETs at 50ms each — far under the 3x500ms stall.
        expect(stopwatch.elapsed, lessThan(const Duration(seconds: 2)));
      });
    });

    group('transcribeVideo with raw content and LLM', () {
      test('transcribes raw content via LLM when length > 20', () async {
        final llm = _FakeLlmService(
          onChat: () async => Result.success(jsonEncode({'transcript': 'raw transcription'})),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
        );

        final result = await extractor.transcribeVideo(
          rawContent: 'this is some raw video content that is longer than 20 chars',
          sourceUrl: null,
        );

        expect(result.text, 'raw transcription');
        expect(result.extractionMethod, 'transcribed_llm');
        extractor.dispose();
      });
    });

    group('transcribeVideo with http URL and LLM', () {
      test('requires a guarded download for non-YouTube video URLs', () async {
        final llm = _FakeLlmService(
          onChat: () async => Result.success('video transcript'),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
        );

        final result = await extractor.transcribeVideo(
          rawContent: 'https://example.com/video.mp4',
          sourceUrl: null,
        );

        expect(result.text, isEmpty);
        expect(result.extractionMethod, 'video_url_requires_download');
        extractor.dispose();
      });
    });

    group('YouTube video ID extraction (via transcribeVideo)', () {
      test('extracts video ID from youtube.com/watch URL', () async {
        final mockClient = _MockHttpClient((_) async => http.Response('', 404));
        final llm = _FakeLlmService(
          onChat: () async => Result.success('transcript'),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          sourceUrl: null,
        );
        // LLM hallucination fallback removed; YouTube without captions returns empty
        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        expect(result.failure?.code, TranscriptionErrorCode.youtubeNoCaptions);
        extractor.dispose();
      });

      test('extracts video ID from youtu.be URL', () async {
        final mockClient = _MockHttpClient((_) async => http.Response('', 404));
        final llm = _FakeLlmService(
          onChat: () async => Result.success('transcript'),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtu.be/dQw4w9WgXcQ',
          sourceUrl: null,
        );
        // LLM hallucination fallback removed; YouTube without captions returns empty
        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        expect(result.failure?.code, TranscriptionErrorCode.youtubeNoCaptions);
        extractor.dispose();
      });

      test('extracts video ID from youtu.be with additional params', () async {
        final mockClient = _MockHttpClient((_) async => http.Response('', 404));
        final llm = _FakeLlmService(
          onChat: () async => Result.success('transcript'),
        );
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://youtu.be/dQw4w9WgXcQ?t=30',
          sourceUrl: null,
        );
        // LLM hallucination fallback removed; YouTube without captions returns empty
        expect(result.text, '');
        expect(result.extractionMethod, 'youtube_no_transcript');
        expect(result.failure?.code, TranscriptionErrorCode.youtubeNoCaptions);
        extractor.dispose();
      });

      test('extracts video ID from a mixed-case host URL', () async {
        final requested = <Uri>[];
        final mockClient = _MockHttpClient((Uri url) async {
          requested.add(url);
          if (url.toString().contains('youtubetranscript.com')) {
            return http.Response(
              jsonEncode([
                {'text': 'mixed-case transcript', 'start': 0.0, 'duration': 1.0},
              ]),
              200,
            );
          }
          return http.Response('', 404);
        });
        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://www.YouTube.COM/watch?v=dQw4w9WgXcQ',
          sourceUrl: null,
        );
        expect(result.text, 'mixed-case transcript');
        expect(result.extractionMethod, 'youtube_transcript_fetched');
        // The extracted ID (not a null/invalid one) reached the transcript API.
        expect(
          requested.any((uri) => uri.toString().contains('dQw4w9WgXcQ')),
          isTrue,
        );
        extractor.dispose();
      });

      test('extracts video ID from a youtube-nocookie.com URL', () async {
        final mockClient = _MockHttpClient((Uri url) async {
          if (url.toString().contains('youtubetranscript.com')) {
            return http.Response(
              jsonEncode([
                {'text': 'nocookie transcript', 'start': 0.0, 'duration': 1.0},
              ]),
              200,
            );
          }
          return http.Response('', 404);
        });
        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          httpClient: mockClient,
          localeName: 'en',
        );
        final result = await extractor.transcribeVideo(
          rawContent: 'https://www.youtube-nocookie.com/watch?v=dQw4w9WgXcQ',
          sourceUrl: null,
        );
        expect(result.text, 'nocookie transcript');
        expect(result.extractionMethod, 'youtube_transcript_fetched');
        extractor.dispose();
      });
    });

    group('transcribeWithLlm', () {
      test('returns llm_not_available when LLM is null', () async {
        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          localeName: 'en',
        );
        final result = await extractor.transcribeAudio(
          rawContent: 'this is some audio content that is longer than 20 characters',
          sourceUrl: null,
        );
        expect(result.text, '');
        expect(result.extractionMethod, 'audio_no_content');
        extractor.dispose();
      });
    });

    group('dispose', () {
      test('can be called without error', () {
        final extractor = TranscriptionExtractor(modelId: 'test-model', localeName: 'en');
        expect(() => extractor.dispose(), returnsNormally);
      });

      test('does not close an injected http client', () {
        final client = _TrackingHttpClient();
        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          localeName: 'en',
          httpClient: client,
        );

        extractor.dispose();

        expect(client.closed, isFalse);
      });

      test('does not dispose the shared ASR engine', () {
        final engine = _TrackingWhisperEngine();
        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          localeName: 'en',
          asrEngine: engine,
        );

        extractor.dispose();

        // The engine is owned by whisperAsrEngineProvider and shared with
        // the pipeline and the document extractor.
        expect(engine.disposed, isFalse);
      });
    });

    group('TranscriptionSegment', () {
      test('stores all properties', () {
        const segment = TranscriptionSegment(
          text: 'hello world',
          startSeconds: 0.0,
          endSeconds: 5.0,
          confidence: 0.95,
        );
        expect(segment.text, 'hello world');
        expect(segment.startSeconds, 0.0);
        expect(segment.endSeconds, 5.0);
        expect(segment.confidence, 0.95);
      });
    });

    group('TranscriptionResult with confidence and segments', () {
      test('stores confidence when provided', () {
        const result = TranscriptionResult(
          text: 'transcript',
          extractionMethod: 'whisper_api',
          confidence: 0.92,
        );
        expect(result.text, 'transcript');
        expect(result.confidence, 0.92);
        expect(result.segments, isNull);
      });

      test('stores segments when provided', () {
        const segments = [
          TranscriptionSegment(text: 'hello', startSeconds: 0.0, endSeconds: 1.0, confidence: 0.95),
          TranscriptionSegment(text: 'world', startSeconds: 1.0, endSeconds: 2.0, confidence: 0.90),
        ];
        const result = TranscriptionResult(
          text: 'hello world',
          extractionMethod: 'whisper_api',
          confidence: 0.925,
          segments: segments,
        );
        expect(result.segments, hasLength(2));
        expect(result.segments![0].text, 'hello');
        expect(result.segments![1].text, 'world');
      });
    });

    group('transcribeAudio with ASR engine', () {
      test('empty sourceUrl does not shadow file:// content (#1082)', () async {
        final dir = Directory.systemTemp.createTempSync('asr_empty_url_test_');
        try {
          final file = File('${dir.path}/test.mp3');
          await file.writeAsBytes([0xFF, 0xFB, 0x90]);

          var asrCalls = 0;
          final extractor = TranscriptionExtractor(
            modelId: 'test-model',
            localeName: 'en',
            asrEngine: _FakeAsrEngine(
              isAvailable: true,
              onTranscribeFile: (_) async {
                asrCalls++;
                return const TranscriptionResult(
                  text: 'asr transcribed text',
                  extractionMethod: 'whisper_api',
                );
              },
            ),
          );
          addTearDown(extractor.dispose);

          final emptyResult = await extractor.transcribeAudio(
            rawContent: 'file://${file.path}',
            sourceUrl: '',
          );
          final nullResult = await extractor.transcribeAudio(
            rawContent: 'file://${file.path}',
            sourceUrl: null,
          );

          expect(emptyResult.text, 'asr transcribed text');
          expect(nullResult.text, 'asr transcribed text');
          expect(asrCalls, 2);
        } finally {
          dir.deleteSync(recursive: true);
        }
      });

      test('uses ASR engine when available for file transcription', () async {
        final dir = Directory.systemTemp.createTempSync('asr_audio_test_');
        try {
          final file = File('${dir.path}/test.mp3');
          await file.writeAsBytes([0xFF, 0xFB, 0x90]);

          final asrEngine = _FakeAsrEngine(
            isAvailable: true,
            onTranscribeFile: (_) async => TranscriptionResult(
              text: 'asr transcribed text',
              extractionMethod: 'whisper_api',
              confidence: 0.95,
            ),
          );

          final extractor = TranscriptionExtractor(
            modelId: 'test-model',
            localeName: 'en',
            asrEngine: asrEngine,
          );

          final result = await extractor.transcribeAudio(
            rawContent: 'file://${file.path}',
            sourceUrl: null,
          );

          expect(result.text, 'asr transcribed text');
          expect(result.extractionMethod, 'whisper_api');
          expect(result.confidence, 0.95);
          extractor.dispose();
        } finally {
          dir.deleteSync(recursive: true);
        }
      });

      test('forwards the locale language hint to the ASR engine', () async {
        final dir = Directory.systemTemp.createTempSync('asr_lang_test_');
        try {
          final file = File('${dir.path}/test.mp3');
          await file.writeAsBytes([0xFF, 0xFB, 0x90]);

          final asrEngine = _FakeAsrEngine(
            isAvailable: true,
            onTranscribeFile: (_) async => const TranscriptionResult(
              text: 'transcrito',
              extractionMethod: 'whisper_api',
            ),
          );

          final extractor = TranscriptionExtractor(
            modelId: 'test-model',
            localeName: 'es',
            asrEngine: asrEngine,
          );

          await extractor.transcribeAudio(
            rawContent: 'file://${file.path}',
            sourceUrl: null,
          );

          // The student's locale must reach Whisper so 30 s chunks are not
          // auto-detected independently (mixing languages mid-lecture).
          expect(asrEngine.lastLanguage, 'es');
          extractor.dispose();
        } finally {
          dir.deleteSync(recursive: true);
        }
      });

      test('falls back to the multimodal media API, never the text LLM, when '
          'ASR returns empty (#1102)', () async {
        final dir = Directory.systemTemp.createTempSync('asr_fallback_test_');
        try {
          final file = File('${dir.path}/test.mp3');
          await file.writeAsBytes([0xFF, 0xFB, 0x90]);

          final asrEngine = _FakeAsrEngine(
            isAvailable: true,
            onTranscribeFile: (_) async => const TranscriptionResult(
              text: '',
              extractionMethod: 'whisper_api',
            ),
          );

          final llm = _FakeLlmService(
            onChat: () async => Result.success('llm fallback text'),
          );

          final extractor = TranscriptionExtractor(
            llmService: llm,
            modelId: 'test-model',
            localeName: 'en',
            asrEngine: asrEngine,
          );

          final result = await extractor.transcribeAudio(
            rawContent: 'file://${file.path}',
            sourceUrl: null,
          );

          // The recording is handed to the media API (the fake answers
          // through its media hook), and the text chat never sees it.
          expect(result.text, 'llm fallback text');
          expect(result.extractionMethod, 'transcribed_llm');
          expect(llm.mediaFormat, 'mp3');
          expect(llm.capturedMessages, isEmpty);
          extractor.dispose();
        } finally {
          dir.deleteSync(recursive: true);
        }
      });

      test('preserves ASR error instead of masking it behind LLM fallback',
          () async {
        final dir = Directory.systemTemp.createTempSync('asr_error_test_');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        var asrCalls = 0;
        var chatCalls = 0;
        final llm = _FakeLlmService(
          onChat: () async {
            chatCalls++;
            return Result.success('llm fallback text');
          },
        );

        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
          asrEngine: _FakeAsrEngine(
            isAvailable: true,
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
          ),
        );
        addTearDown(extractor.dispose);

        final result = await extractor.transcribeAudio(
          rawContent: 'file://${file.path}',
          sourceUrl: null,
        );

        // The ASR failure is returned verbatim: exactly one ASR call, and
        // the LLM is never consulted to mask it as an empty result.
        expect(result.text, '');
        expect(result.isError, isTrue);
        expect(result.extractionMethod, 'whisper_api_error');
        expect(result.failure?.code, TranscriptionErrorCode.asrHttpError);
        expect(result.failure?.params['statusCode'], 429);
        expect(asrCalls, 1);
        expect(chatCalls, 0);
      });

      test('transcribeFileWithLlm never touches the ASR engine', () async {
        final dir = Directory.systemTemp.createTempSync('asr_skip_test_');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        var asrCalls = 0;
        final llm = _FakeLlmService(
          onChat: () async => Result.success('direct llm text'),
        );

        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
          asrEngine: _FakeAsrEngine(
            isAvailable: true,
            onTranscribeFile: (_) async {
              asrCalls++;
              return const TranscriptionResult(
                text: 'asr text',
                extractionMethod: 'whisper_api',
              );
            },
          ),
        );
        addTearDown(extractor.dispose);

        final result = await extractor.transcribeFileWithLlm(file.path);

        expect(result.text, 'direct llm text');
        expect(result.extractionMethod, 'transcribed_llm');
        expect(asrCalls, 0);
      });

      test('unsupported LLM media formats fail typed before the service call',
          () async {
        final dir = Directory.systemTemp.createTempSync('llm_format_gate_');
        addTearDown(() => dir.delete(recursive: true));
        final llm = _FakeLlmService();
        final extractor = TranscriptionExtractor(
          llmService: llm,
          modelId: 'test-model',
          localeName: 'en',
        );
        addTearDown(extractor.dispose);

        // Valid for ASR, unsupported by the chat-completions media API.
        for (final ext in ['m4a', 'ogg', 'aac', 'flac', 'opus']) {
          final file = File('${dir.path}/recording.$ext');
          await file.writeAsBytes([1, 2, 3]);
          final result = await extractor.transcribeFileWithLlm(file.path);
          expect(result.text, '', reason: ext);
          expect(result.extractionMethod, 'transcription_llm_unsupported_format',
              reason: ext);
          expect(result.failure?.code,
              TranscriptionErrorCode.llmMediaFormatUnsupported,
              reason: ext);
          expect(result.failure?.params['format'], ext, reason: ext);
          expect(llm.mediaFormat, isNull,
              reason: '$ext must not reach the LLM service');
        }

        // The extension check is case-insensitive and supported formats still
        // go through.
        final upper = File('${dir.path}/recording.M4A');
        await upper.writeAsBytes([1, 2, 3]);
        final upperResult = await extractor.transcribeFileWithLlm(upper.path);
        expect(upperResult.failure?.params['format'], 'm4a');
        expect(llm.mediaFormat, isNull);

        final wav = File('${dir.path}/recording.wav');
        await wav.writeAsBytes([1, 2, 3]);
        final ok = await extractor.transcribeFileWithLlm(wav.path);
        expect(ok.text, 'transcribed text');
        expect(llm.mediaFormat, 'wav');
      });

      test('skips ASR engine when not available', () async {
        final asrEngine = _FakeAsrEngine(
          isAvailable: false,
          onTranscribeFile: (_) async => const TranscriptionResult(
            text: '',
            extractionMethod: 'whisper_api',
          ),
        );

        final extractor = TranscriptionExtractor(
          modelId: 'test-model',
          localeName: 'en',
          asrEngine: asrEngine,
        );

        final result = await extractor.transcribeAudio(
          rawContent: 'file:///nonexistent/file.mp3',
          sourceUrl: null,
        );

        expect(result.text, '');
        expect(result.extractionMethod, 'file_no_llm');
        extractor.dispose();
      });
    });
  });
}

class _FakeAsrEngine extends AsrEngine {
  @override
  final bool isAvailable;
  final Future<TranscriptionResult> Function(String filePath) onTranscribeFile;

  /// Language hint of the most recent [transcribeFile] call, so tests can
  /// assert the locale is forwarded.
  String? lastLanguage;

  _FakeAsrEngine({
    required this.isAvailable,
    required this.onTranscribeFile,
  });

  @override
  Future<TranscriptionResult> transcribeFile({
    required String filePath,
    String? language,
  }) {
    lastLanguage = language;
    return onTranscribeFile(filePath);
  }
}
