import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';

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

void main() {
  group('NoopAsrEngine', () {
    test('isAvailable returns false', () {
      final engine = NoopAsrEngine();
      expect(engine.isAvailable, isFalse);
    });

    test('transcribeFile returns empty result', () async {
      final engine = NoopAsrEngine();
      final result = await engine.transcribeFile(filePath: '/test/file.mp3');
      expect(result.text, '');
      expect(result.extractionMethod, 'no_asr_engine');
    });
  });

  group('WhisperApiAsrEngine', () {
    test('isAvailable returns false when no API key', () {
      final engine = WhisperApiAsrEngine(apiKey: null);
      expect(engine.isAvailable, isFalse);
    });

    test('isAvailable returns false when API key is empty', () {
      final engine = WhisperApiAsrEngine(apiKey: '');
      expect(engine.isAvailable, isFalse);
    });

    test('isAvailable returns true when API key is set', () {
      final engine = WhisperApiAsrEngine(apiKey: 'sk-test-key');
      expect(engine.isAvailable, isTrue);
    });

    test('dispose does not close an injected http client', () {
      final client = _TrackingHttpClient();
      final engine = WhisperApiAsrEngine(
        apiKey: 'sk-test-key',
        httpClient: client,
      );

      engine.dispose();

      expect(client.closed, isFalse);
    });

    test('returns whisper_no_api_key when no API key configured', () async {
      final engine = WhisperApiAsrEngine(apiKey: null);
      final result = await engine.transcribeFile(filePath: '/test/file.mp3');
      expect(result.text, '');
      expect(result.extractionMethod, 'whisper_no_api_key');
      // A missing key is a failure, not a clean empty transcript (#1397).
      expect(result.failure?.code, TranscriptionErrorCode.asrNotConfigured);
      expect(result.isError, isTrue);
    });

    test('returns whisper_file_not_found for non-existent file', () async {
      final engine = WhisperApiAsrEngine(apiKey: 'sk-test-key');
      final result = await engine.transcribeFile(filePath: '/nonexistent/file.mp3');
      expect(result.text, '');
      expect(result.extractionMethod, 'whisper_file_not_found');
      // A missing input file is a failure, not a clean empty transcript (#1397).
      expect(result.failure?.code, TranscriptionErrorCode.audioFileNotFound);
      expect(result.isError, isTrue);
    });

    Future<Map<String, String>> captureFields({
      String? model,
      String? language,
    }) async {
      final dir = Directory.systemTemp.createTempSync('whisper_fields_test_');
      try {
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        late Map<String, String> capturedFields;
        final mockClient = _MockHttpClient(
          (_) async => http.Response('', 404),
          onSend: (request) async {
            capturedFields = Map.of(request.fields);
            return http.StreamedResponse(
              Stream.value(utf8.encode('{"text": "ok"}')),
              200,
            );
          },
        );

        final engine = WhisperApiAsrEngine(
          apiKey: 'sk-test-key',
          model: model,
          httpClient: mockClient,
        );
        await engine.transcribeFile(filePath: file.path, language: language);
        engine.dispose();
        return capturedFields;
      } finally {
        dir.deleteSync(recursive: true);
      }
    }

    group('usage (#3974)', () {
      late LlmUsageMeter meter;
      setUp(() => meter = LlmUsageMeter());

      Future<TranscriptionResult> transcribe(
        String body, {
        int status = 200,
        String? baseUrl,
      }) async {
        final dir = Directory.systemTemp.createTempSync('whisper_usage_test_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);
        final engine = WhisperApiAsrEngine(
          apiKey: 'sk-test-key',
          baseUrl: baseUrl,
          usageMeter: meter,
          httpClient: _MockHttpClient(
            (_) async => http.Response('', 404),
            onSend: (_) async => http.StreamedResponse(
              Stream.value(utf8.encode(body)),
              status,
            ),
          ),
        );
        return engine.transcribeFile(filePath: file.path);
      }

      test('a transcription is entered once, by the minute', () async {
        await transcribe('{"text": "ok", "duration": 90}');
        final record = meter.getRecords().single;
        expect(record.feature, 'transcription_asr');
        expect(record.modelId, 'whisper-1');
        expect(record.totalTokens, 0);
        expect(record.cost, closeTo(0.009, 1e-9));
      });

      test('a server of one\'s own costs nothing', () async {
        await transcribe(
          '{"text": "ok", "duration": 90}',
          baseUrl: 'http://localhost:8000/v1',
        );
        expect(meter.getRecords().single.cost, 0);
      });

      test('no duration or no transcript, no record', () async {
        await transcribe('{"text": "ok"}');
        await transcribe('{"error": "no"}', status: 500);
        expect(meter.getRecords(), isEmpty);
      });
    });

    test('sends the default whisper-1 model in the multipart request',
        () async {
      final fields = await captureFields();
      expect(fields['model'], WhisperApiAsrEngine.defaultModel);
      expect(fields['model'], 'whisper-1');
    });

    test('sends a custom model name for self-hosted ASR servers', () async {
      // Self-hosted OpenAI-compatible servers (e.g. vLLM) validate the model
      // field and reject the hardcoded whisper-1.
      final fields = await captureFields(model: 'whisper-large-v3');
      expect(fields['model'], 'whisper-large-v3');
    });

    test('blank model name falls back to whisper-1', () async {
      final fields = await captureFields(model: '   ');
      expect(fields['model'], 'whisper-1');
    });

    test('includes the language hint when provided', () async {
      final fields = await captureFields(language: 'es');
      expect(fields['language'], 'es');
    });

    test('omits the language field when no hint is provided', () async {
      final fields = await captureFields();
      expect(fields.containsKey('language'), isFalse);
    });

    test('parses verbose JSON response correctly', () async {
      final dir = Directory.systemTemp.createTempSync('whisper_test_');
      try {
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        final mockClient = _MockHttpClient(
          (_) async => http.Response('', 404),
          onSend: (request) async {
            final response = http.StreamedResponse(
              Stream.value(utf8.encode(jsonEncode({
                'text': 'Hello world',
                'duration': 5.0,
                'segments': [
                  {
                    'text': ' Hello',
                    'start': 0.0,
                    'end': 2.0,
                    'avg_logprob': -0.1,
                    'no_speech_prob': 0.01,
                    'confidence': 0.95,
                  },
                  {
                    'text': ' world',
                    'start': 2.0,
                    'end': 5.0,
                    'avg_logprob': -0.2,
                    'no_speech_prob': 0.02,
                    'confidence': 0.90,
                  },
                ],
              }))),
              200,
            );
            return response;
          },
        );

        final engine = WhisperApiAsrEngine(
          apiKey: 'sk-test-key',
          httpClient: mockClient,
        );

        final result = await engine.transcribeFile(filePath: file.path);

        expect(result.text, 'Hello world');
        expect(result.extractionMethod, 'whisper_api');
        expect(result.durationSeconds, 5);
        expect(result.confidence, greaterThan(0.0));
        expect(result.segments, isNotNull);
        expect(result.segments, hasLength(2));
        expect(result.segments![0].text, 'Hello');
        expect(result.segments![1].text, 'world');
        engine.dispose();
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('rejects a response body past the byte ceiling', () async {
      final dir = Directory.systemTemp.createTempSync('whisper_oversize_test_');
      try {
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        var cancelled = false;
        final source = StreamController<List<int>>(
          onCancel: () => cancelled = true,
        );
        addTearDown(source.close);

        final mockClient = _MockHttpClient(
          (_) async => http.Response('', 404),
          onSend: (request) async {
            // Six 2 MB chunks: 12 MB, past the 10 MB ceiling.
            for (var i = 0; i < 6; i++) {
              source.add(List<int>.filled(2 * 1024 * 1024, 0x20));
            }
            return http.StreamedResponse(source.stream, 200);
          },
        );
        final engine = WhisperApiAsrEngine(
          apiKey: 'sk-test-key',
          httpClient: mockClient,
        );

        final result = await engine.transcribeFile(filePath: file.path);

        expect(result.isError, isTrue);
        expect(result.failure!.technicalDetail, contains('exceeds'));
        expect(cancelled, isTrue);
        engine.dispose();
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test(
        'decodes a UTF-8 response served without a declared charset (#2149)',
        () async {
      final dir = Directory.systemTemp.createTempSync('whisper_utf8_test_');
      try {
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        final mockClient = _MockHttpClient(
          (_) async => http.Response('', 404),
          onSend: (request) async => http.StreamedResponse(
            Stream.value(
              utf8.encode(jsonEncode({'text': 'transcripción'})),
            ),
            200,
            headers: {'content-type': 'text/plain'},
          ),
        );
        final engine = WhisperApiAsrEngine(
          apiKey: 'sk-test-key',
          httpClient: mockClient,
        );

        final result = await engine.transcribeFile(filePath: file.path);

        expect(result.text, 'transcripción');
        expect(result.extractionMethod, 'whisper_api');
        engine.dispose();
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('handles API error response', () async {
      final dir = Directory.systemTemp.createTempSync('whisper_error_test_');
      try {
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        final mockClient = _MockHttpClient(
          (_) async => http.Response('', 404),
          onSend: (request) async {
            final response = http.StreamedResponse(
              Stream.value(utf8.encode('{"error": "invalid request"}')),
              400,
            );
            return response;
          },
        );

        final engine = WhisperApiAsrEngine(
          apiKey: 'sk-test-key',
          httpClient: mockClient,
        );

        final result = await engine.transcribeFile(filePath: file.path);

        expect(result.text, '');
        expect(result.extractionMethod, 'whisper_api_error');
        expect(result.failure?.code, TranscriptionErrorCode.asrHttpError);
        expect(result.failure?.params['statusCode'], 400);
        engine.dispose();
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('logs warning when response is not valid JSON at all', () async {
      final dir = Directory.systemTemp.createTempSync('whisper_parsefail_test_');
      try {
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        final mockClient = _MockHttpClient(
          (_) async => http.Response('', 404),
          onSend: (request) async {
            final response = http.StreamedResponse(
              Stream.value(utf8.encode('totally not json :::')),
              200,
            );
            return response;
          },
        );

        final records = <String>[];
        final originalPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) => records.add(message ?? '');

        final engine = WhisperApiAsrEngine(
          apiKey: 'sk-test-key',
          httpClient: mockClient,
        );

        final result = await engine.transcribeFile(filePath: file.path);

        debugPrint = originalPrint;

        expect(result.text, '');
        expect(result.extractionMethod, 'whisper_parse_failed');
        expect(
          records.any((r) => r.contains('Failed to extract fallback text')),
          isTrue,
          reason: 'expected a warning to be logged for the parse failure',
        );
        engine.dispose();
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('segments without avg_logprob do not report 1.0 confidence', () async {
      final dir = Directory.systemTemp.createTempSync('whisper_conf_test_');
      try {
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        final mockClient = _MockHttpClient(
          (_) async => http.Response('', 404),
          onSend: (request) async {
            return http.StreamedResponse(
              Stream.value(utf8.encode(jsonEncode({
                'text': 'one two',
                'segments': [
                  {
                    'text': ' one',
                    'start': 0.0,
                    'end': 1.0,
                    'avg_logprob': -0.5,
                  },
                  {'text': ' two', 'start': 1.0, 'end': 2.0},
                ],
              }))),
              200,
            );
          },
        );

        final engine = WhisperApiAsrEngine(
          apiKey: 'sk-test-key',
          httpClient: mockClient,
        );
        final result = await engine.transcribeFile(filePath: file.path);

        expect(result.segments, hasLength(2));
        expect(result.segments![0].confidence, closeTo(math.exp(-0.5), 1e-9));
        // A missing avg_logprob is unknown confidence, never exp(0) == 1.0.
        expect(result.segments![1].confidence, isNull);
        // The average only covers segments that carried a confidence.
        expect(result.confidence, closeTo(math.exp(-0.5), 1e-9));
        engine.dispose();
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('overall confidence is null when no segment carries avg_logprob',
        () async {
      final dir = Directory.systemTemp.createTempSync('whisper_noconf_test_');
      try {
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        final mockClient = _MockHttpClient(
          (_) async => http.Response('', 404),
          onSend: (request) async {
            return http.StreamedResponse(
              Stream.value(utf8.encode(jsonEncode({
                'text': 'no confidence',
                'segments': [
                  {'text': ' no', 'start': 0.0, 'end': 1.0},
                  {'text': ' confidence', 'start': 1.0, 'end': 2.0},
                ],
              }))),
              200,
            );
          },
        );

        final engine = WhisperApiAsrEngine(
          apiKey: 'sk-test-key',
          httpClient: mockClient,
        );
        final result = await engine.transcribeFile(filePath: file.path);

        expect(result.segments, hasLength(2));
        expect(result.segments!.every((s) => s.confidence == null), isTrue);
        expect(result.confidence, isNull);
        engine.dispose();
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('falls back to simple text parse when segments missing', () async {
      final dir = Directory.systemTemp.createTempSync('whisper_simple_test_');
      try {
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        final mockClient = _MockHttpClient(
          (_) async => http.Response('', 404),
          onSend: (request) async {
            final response = http.StreamedResponse(
              Stream.value(utf8.encode(jsonEncode({
                'text': 'Simple transcript without segments',
              }))),
              200,
            );
            return response;
          },
        );

        final engine = WhisperApiAsrEngine(
          apiKey: 'sk-test-key',
          httpClient: mockClient,
        );

        final result = await engine.transcribeFile(filePath: file.path);

        expect(result.text, 'Simple transcript without segments');
        expect(result.extractionMethod, 'whisper_api');
        expect(result.segments, isNull);
        engine.dispose();
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    Future<Uri?> captureRequestUrl(String? baseUrl,
        {bool allowLocalHttp = true}) async {
      final dir = Directory.systemTemp.createTempSync('whisper_url_test_');
      try {
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        Uri? capturedUrl;
        final mockClient = _MockHttpClient(
          (_) async => http.Response('', 404),
          onSend: (request) async {
            capturedUrl = request.url;
            return http.StreamedResponse(
              Stream.value(utf8.encode('{"text": "ok"}')),
              200,
            );
          },
        );

        final engine = WhisperApiAsrEngine(
          apiKey: 'sk-test-key',
          baseUrl: baseUrl,
          httpClient: mockClient,
          allowLocalHttp: allowLocalHttp,
        );

        await engine.transcribeFile(filePath: file.path);
        engine.dispose();
        return capturedUrl;
      } finally {
        dir.deleteSync(recursive: true);
      }
    }

    test('defaults to the OpenAI API base URL', () async {
      final url = await captureRequestUrl(null);
      expect(
        url.toString(),
        'https://api.openai.com/v1/audio/transcriptions',
      );
    });

    test('honors a custom OpenAI-compatible base URL', () async {
      final url = await captureRequestUrl('https://localhost:8080/v1');
      expect(
        url.toString(),
        'https://localhost:8080/v1/audio/transcriptions',
      );
    });

    test('normalizes a trailing slash on the base URL', () async {
      final url = await captureRequestUrl('https://localhost:8080/v1/');
      expect(
        url.toString(),
        'https://localhost:8080/v1/audio/transcriptions',
      );
    });

    test('accepts a self-hosted plain-HTTP localhost base URL', () async {
      final url = await captureRequestUrl('http://localhost:8080/v1');
      expect(
        url.toString(),
        'http://localhost:8080/v1/audio/transcriptions',
      );
    });

    test('accepts a self-hosted plain-HTTP LAN base URL', () async {
      final url = await captureRequestUrl('http://192.168.1.20:8080/v1');
      expect(
        url.toString(),
        'http://192.168.1.20:8080/v1/audio/transcriptions',
      );
    });

    test('keeps a cloud key off a plain-HTTP LAN endpoint (#3955)', () async {
      final url = await captureRequestUrl('http://192.168.1.10:8000',
          allowLocalHttp: false);
      expect(url, isNull);
    });

    test('rejects a public plain-HTTP base URL', () async {
      final url = await captureRequestUrl('http://api.example.com/v1');
      expect(url, isNull);
    });

    /// Drives [WhisperApiAsrEngine.transcribeFile] under [FakeAsync] until
    /// [reached] turns true, then advances the fake clock past the request
    /// timeout and asserts the timeout is surfaced. The file read is real
    /// I/O, so its continuation is queued as a microtask in the fake zone:
    /// pump real time, then flush.
    Future<TranscriptionResult> driveTimeoutResult(
      WhisperApiAsrEngine engine,
      String filePath,
      bool Function() reached,
    ) async {
      final async = FakeAsync();
      late Future<TranscriptionResult> future;
      async.run((_) {
        future = engine.transcribeFile(filePath: filePath);
      });
      for (var i = 0; i < 200 && !reached(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        async.flushMicrotasks();
      }
      expect(reached(), isTrue);
      async.elapse(Timeouts.asrRequest + Timeouts.second);
      return future.timeout(const Duration(seconds: 5));
    }

    test('times out when the Whisper endpoint never responds', () async {
      final dir = Directory.systemTemp.createTempSync('whisper_timeout_test_');
      try {
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        var sendCalled = false;
        final mockClient = _MockHttpClient(
          (_) async => http.Response('', 404),
          onSend: (request) {
            sendCalled = true;
            return Completer<http.StreamedResponse>().future;
          },
        );
        final engine = WhisperApiAsrEngine(
          apiKey: 'sk-test-key',
          httpClient: mockClient,
        );

        final result = await driveTimeoutResult(
          engine,
          file.path,
          () => sendCalled,
        );
        engine.dispose();
        expect(result.text, '');
        expect(result.extractionMethod, 'whisper_timeout');
        expect(result.failure?.code, TranscriptionErrorCode.asrException);
        expect(result.failure?.technicalDetail, contains('timed out'));
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('times out when the response stream stalls', () async {
      final dir = Directory.systemTemp.createTempSync(
        'whisper_stream_timeout_test_',
      );
      final controller = StreamController<List<int>>();
      try {
        final file = File('${dir.path}/test.mp3');
        await file.writeAsBytes([0xFF, 0xFB, 0x90]);

        var streamRequested = false;
        final mockClient = _MockHttpClient(
          (_) async => http.Response('', 404),
          onSend: (request) async {
            streamRequested = true;
            // Sends headers but never emits body bytes or closes.
            return http.StreamedResponse(controller.stream, 200);
          },
        );
        final engine = WhisperApiAsrEngine(
          apiKey: 'sk-test-key',
          httpClient: mockClient,
        );

        final result = await driveTimeoutResult(
          engine,
          file.path,
          () => streamRequested,
        );
        engine.dispose();
        expect(result.text, '');
        expect(result.extractionMethod, 'whisper_timeout');
        expect(result.failure?.code, TranscriptionErrorCode.asrException);
        expect(result.failure?.technicalDetail, contains('timed out'));
      } finally {
        await controller.close();
        dir.deleteSync(recursive: true);
      }
    });
  });
}
