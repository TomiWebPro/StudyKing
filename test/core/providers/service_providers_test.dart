import 'dart:io' show HttpClient, HttpOverrides, SecurityContext;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/providers/shared_providers.dart'
    show initSettingsRepository;
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import '../../helpers/fakes.dart';

/// Minimal client for the overridden [LlmService] so the only `http.Client`
/// created through [HttpOverrides] is the one owned by the [OcrExtractor].
class _StubHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(const Stream.empty(), 200);
}

/// Records whether the client was closed, which is exactly what
/// `OcrExtractor.dispose()` does for the client it owns (#2636).
class _RecordingHttpClient implements HttpClient {
  bool closed = false;

  @override
  void close({bool force = false}) {
    closed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingHttpOverrides extends HttpOverrides {
  final List<_RecordingHttpClient> clients = [];

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = _RecordingHttpClient();
    clients.add(client);
    return client;
  }
}

class _FakeSettingsRepository extends SettingsRepository {
  final SettingsBox _box = SettingsBox();

  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(_box);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async =>
      Result.success(null);
}

void main() {
  group('service_providers', () {
    test('voiceServiceProvider creates VoiceService', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final service = container.read(voiceServiceProvider);
      expect(service, isNotNull);
    });

    test('studentIdServiceProvider creates StudentIdService', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final service = container.read(studentIdServiceProvider);
      expect(service, isNotNull);
    });

    test('first action on a fresh launch resolves the real student id via studentIdProvider.future (#765)', () async {
      final fakeIdService = FakeStudentIdService();
      final container = ProviderContainer(
        overrides: [
          studentIdServiceProvider.overrideWithValue(fakeIdService),
        ],
      );
      addTearDown(() => container.dispose());
      // The pattern async callbacks use: the synchronous value is empty
      // on the first read before the future resolves, so awaiting the
      // future must yield the real id (never '') and warm the sync view.
      var value = container.read(studentIdValueProvider);
      if (value.isEmpty) {
        value = await container.read(studentIdProvider.future);
      }
      expect(fakeIdService.initCalled, isTrue,
          reason: 'awaiting the future must initialize the id service');
      expect(value, 'test-student');
      expect(container.read(studentIdValueProvider), 'test-student',
          reason: 'after resolution the synchronous provider is warm');
    });

    test('studentIdProvider resolves through the injected service (behavioral wiring)', () async {
      final fakeIdService = FakeStudentIdService()..setStudentId('student-42');
      final container = ProviderContainer(
        overrides: [
          studentIdServiceProvider.overrideWithValue(fakeIdService),
        ],
      );
      addTearDown(() => container.dispose());
      expect(await container.read(studentIdProvider.future), 'student-42');
      expect(container.read(studentIdValueProvider), 'student-42');
    });

    test('same studentIdService instance across reads', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final a = container.read(studentIdServiceProvider);
      final b = container.read(studentIdServiceProvider);
      expect(identical(a, b), isTrue);
    });

    group('visionInterpretationServiceProvider', () {
      setUp(() {
        AppConstants.initialize();
        initSettingsRepository(_FakeSettingsRepository());
      });

      test('rebuild disposes the previous OcrExtractor (#2636)', () {
        final overrides = _RecordingHttpOverrides();
        HttpOverrides.global = overrides;
        addTearDown(() => HttpOverrides.global = null);

        final container = ProviderContainer(
          overrides: [
            llmServiceProvider.overrideWithValue(
              LlmService(
                config: const LlmConfiguration(
                  provider: LlmProvider.openRouter,
                  apiKey: 'test-key',
                ),
                httpClient: _StubHttpClient(),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        container.read(visionInterpretationServiceProvider);
        expect(overrides.clients, hasLength(1),
            reason: 'the extractor owns exactly one http client');
        expect(overrides.clients.single.closed, isFalse);

        // A locale/model/OCR-mode change invalidates the provider: the
        // previous OcrExtractor must be disposed, not leaked.
        container.invalidate(visionInterpretationServiceProvider);
        container.read(visionInterpretationServiceProvider);

        expect(overrides.clients, hasLength(2));
        expect(overrides.clients.first.closed, isTrue,
            reason: 'the replaced OcrExtractor must close its http client');
        expect(overrides.clients.last.closed, isFalse,
            reason: 'the current extractor stays usable');
      });
    });
  });
}
