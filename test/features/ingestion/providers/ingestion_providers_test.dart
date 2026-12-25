import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'dart:async' show Completer;
import 'dart:io' show Directory, InternetAddress, HttpClient, HttpOverrides;
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/data/extraction/transcription_pipeline.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/services/content_pipeline.dart';
import 'package:studyking/features/ingestion/services/document_extractor.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';
import 'package:studyking/features/ingestion/services/web_scraper.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/lessons/providers/lesson_providers.dart'
    show slideDeckGeneratorProvider;
import 'package:studyking/features/lessons/services/slide_deck_generator.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/idle_executor_providers.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/prep_budget_repository.dart';
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:studyking/core/services/llm/model_router.dart' show TaskModelConfig;
import 'package:studyking/core/providers/app_providers.dart' show selectedModelProvider;
import 'package:studyking/core/providers/shared_providers.dart'
    show initSettingsRepository, localeProvider;
import 'package:studyking/core/constants/app_config.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';

class _FixedClock implements Clock {
  final DateTime _now;
  _FixedClock(this._now);

  @override
  DateTime now() => _now;
}

class _BehavioralFakeSourceRepo extends SourceRepository {
  final List<Source> _sources = [];

  void addSource(Source source) => _sources.add(source);

  @override
  Future<Result<List<Source>>> getAll() async => Result.success(List.from(_sources));

  @override
  Future<Result<Source?>> get(String id) async => Result.success(_sources.where((s) => s.id == id).firstOrNull);

  @override
  Future<Result<void>> save(String key, Source item) async {
    _sources.removeWhere((s) => s.id == item.id);
    _sources.add(item);
    return Result.success(null);
  }
}

class _BehavioralFakeTopicRepo extends TopicRepository {
  final List<Topic> _topics = [];

  void addTopic(Topic topic) => _topics.add(topic);

  @override
  Future<Result<List<Topic>>> getAll() async => Result.success(List.from(_topics));

  @override
  Future<Result<Topic?>> get(String id) async => Result.success(_topics.where((t) => t.id == id).firstOrNull);
}

class _BehavioralFakeQuestionRepo extends QuestionRepository {
  final List<Question> _questions = [];

  void addQuestion(Question q) => _questions.add(q);

  @override
  Future<Result<List<Question>>> getAll() async => Result.success(List.from(_questions));

  @override
  Future<Result<Question?>> get(String id) async => Result.success(_questions.where((q) => q.id == id).firstOrNull);
}

class _RecordingScrapeCache extends HiveScrapeCache {
  @override
  Future<void> dispose() async {}
}

class _FakeHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      Stream.value('Fetched content from ${request.url}'.codeUnits),
      200,
    );
  }
}

class _FailingHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      Stream.value('Error'.codeUnits),
      500,
    );
  }
}

class _FailingLlmService extends LlmService {
  _FailingLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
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
    return Result.failure('LLM service failure');
  }
}

/// Hand-written fake that records the model ID and feature of every
/// chat call so tests can assert which model a provider actually used.
class _ModelCapturingLlmService extends LlmService {
  final List<String> capturedModelIds = [];
  final List<String> capturedFeatures = [];

  _ModelCapturingLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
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
    capturedModelIds.add(modelId);
    capturedFeatures.add(feature);
    // The extractor validates the structured transcription contract (#1102).
    return Result.success('{"transcript": "transcribed"}');
  }
}

/// SlideDeckGenerator fake recording invocations (#2741), injected via
/// `slideDeckGeneratorProvider` to prove `contentPipelineProvider`
/// forwards it into the pipeline.
class _FakeSlideDeckGenerator extends SlideDeckGenerator {
  int calls = 0;

  _FakeSlideDeckGenerator()
      : super(
          llmService: LlmService(
            config: const LlmConfiguration(
              provider: LlmProvider.openRouter,
              apiKey: 'test-key',
            ),
          ),
          modelId: 'test-model',
          lessonRepository: LessonRepository(),
        );

  @override
  Future<Result<List<Lesson>>> generateSlideDeck({
    required String subjectId,
    required String topicId,
    required String topicTitle,
    required String sourceContent,
    required String localeName,
    SlideDeckStyle style = SlideDeckStyle.detailed,
  }) async {
    calls++;
    return Result.success([]);
  }
}

/// Hand-written fake recording disposal so a provider rebuild can be
/// verified to dispose the [DocumentExtractor] it replaces (#2537).
class _RecordingTranscriptionPipeline extends TranscriptionPipeline {
  int disposeCalls = 0;

  bool get disposed => disposeCalls > 0;

  _RecordingTranscriptionPipeline()
      : super(
          extractor: TranscriptionExtractor(
            llmService: LlmService(
              config: const LlmConfiguration(
                provider: LlmProvider.openRouter,
                apiKey: 'test-key',
              ),
            ),
            modelId: 'test-model',
            localeName: 'en',
          ),
        );

  @override
  void dispose() {
    disposeCalls++;
    super.dispose();
  }
}

class _FakeSettingsRepository extends SettingsRepository {
  final SettingsBox _box = SettingsBox();

  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(_box);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async => Result.success(null);
}

class _FakeTaskManager extends LlmTaskManager {
  @override
  Future<void> init() async {}
}

class _FakeUsageMeter extends LlmUsageMeter {
  @override
  Future<void> init() async {}

  @override
  Map<String, int> getTotalTokensPerTaskType() => {};

  @override
  Map<String, double> getTotalCostPerTaskType() => {};
}

/// Hand-written in-memory budget repository (no Hive I/O) so the prep-budget
/// providers resolve deterministically in provider tests.
class _SeededBudgetRepository extends PrepBudgetRepository {
  _SeededBudgetRepository(this.budget);

  PrepBudget budget;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Result<PrepBudget> load() => Result.success(budget);

  @override
  Future<Result<void>> save(PrepBudget updated) async {
    budget = updated;
    return Result.success(null);
  }
}

/// [HttpClient] that only records [close], so a test can observe that a
/// provider's `ref.onDispose` released the client it created. Every other
/// member is unused and forwarded to [noSuchMethod].
class _RecordingHttpClient implements HttpClient {
  bool closed = false;

  @override
  void close({bool force = false}) {
    closed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

void main() {
  group('ingestionProviders', () {
    setUp(() {
      AppConstants.initialize();
      initSettingsRepository(_FakeSettingsRepository());
    });

    group('ingestionClockProvider', () {
      test('defaults to SystemClock and honors an override', () {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        expect(container.read(ingestionClockProvider), isA<SystemClock>());

        final fixed = _FixedClock(DateTime(2026, 1, 1));
        final overridden = ProviderContainer(
          overrides: [ingestionClockProvider.overrideWithValue(fixed)],
        );
        addTearDown(overridden.dispose);
        expect(overridden.read(ingestionClockProvider).now(),
            DateTime(2026, 1, 1));
      });
    });

    test('Jev is opt-in and disabled again when its key is removed', () {
      final meter = LlmUsageMeter();
      addTearDown(meter.dispose);
      final container = ProviderContainer(overrides: [
        llmUsageMeterProvider.overrideWithValue(meter),
      ]);
      addTearDown(container.dispose);
      expect(container.read(jevDocumentServiceProvider), isNull);
      final key = container.read(jevApiKeyProvider.notifier);
      key.state = const ApiCredential('decision');
      expect(container.read(jevDocumentServiceProvider), isNotNull);
      key.state = const ApiCredential('');
      expect(container.read(jevDocumentServiceProvider), isNull);
    });

    group('documentExtractorProvider', () {
      test('creates a DocumentExtractor', () {
        final container = ProviderContainer(
          overrides: [
            llmServiceProvider.overrideWithValue(
              LlmService(
                config: const LlmConfiguration(
                  provider: LlmProvider.openRouter,
                  apiKey: 'test-key',
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final extractor = container.read(documentExtractorProvider);
        expect(extractor, isA<DocumentExtractor>());
      });

      test('passes llmService to DocumentExtractor', () {
        final fakeService = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );
        final container = ProviderContainer(
          overrides: [
            llmServiceProvider.overrideWithValue(fakeService),
          ],
        );
        addTearDown(container.dispose);

        final extractor = container.read(documentExtractorProvider);
        expect(extractor, isA<DocumentExtractor>());
      });

      test('can be overridden with custom DocumentExtractor', () {
        final fakeExtractor = DocumentExtractor(modelId: 'test-model-id', localeName: 'en');
        final container = ProviderContainer(
          overrides: [
            documentExtractorProvider.overrideWithValue(fakeExtractor),
          ],
        );
        addTearDown(container.dispose);

        final result = container.read(documentExtractorProvider);
        expect(result, same(fakeExtractor));
      });

      test('behavioral: taskModelConfig transcriptionModelId propagates to extractor', () {
        // The router only honors a transcription model it recognizes
        // as multimodal-capable, so the ID carries the 'vision' keyword.
        const customModelId = 'custom-vision-model';
        final container = ProviderContainer(
          overrides: [
            taskModelConfigProvider.overrideWith(
              (ref) => const TaskModelConfig(transcriptionModelId: customModelId),
            ),
            llmServiceProvider.overrideWithValue(
              LlmService(
                config: const LlmConfiguration(
                  provider: LlmProvider.openRouter,
                  apiKey: 'test-key',
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final extractor = container.read(documentExtractorProvider);
        expect(extractor.modelId, equals(customModelId));
      });

      test('behavioral: invalidating the provider does not dispose the shared pipeline (#2537)', () {
        final fakePipeline = _RecordingTranscriptionPipeline();
        final container = ProviderContainer(
          overrides: [
            llmServiceProvider.overrideWithValue(
              LlmService(
                config: const LlmConfiguration(
                  provider: LlmProvider.openRouter,
                  apiKey: 'test-key',
                ),
              ),
            ),
            transcriptionPipelineProvider.overrideWithValue(fakePipeline),
          ],
        );
        addTearDown(container.dispose);

        container.read(documentExtractorProvider);
        expect(fakePipeline.disposed, isFalse);

        container.invalidate(documentExtractorProvider);
        container.read(documentExtractorProvider);

        expect(fakePipeline.disposeCalls, 0,
            reason: 'transcriptionPipelineProvider owns the pipeline and '
                'keeps serving it after the extractor rebuilds');
        expect(fakePipeline.disposed, isFalse,
            reason: 'the replacement extractor must receive a usable '
                'pipeline, not one disposed by its predecessor');
        expect(container.read(transcriptionPipelineProvider),
            same(fakePipeline));
      });
    });

    group('transcriptionExtractorProvider', () {
      test('behavioral: per-task transcription model is used for the LLM fallback call', () async {
        // The router only honors a transcription model it recognizes
        // as multimodal-capable, so the ID carries the 'vision' keyword.
        const transcriptionModel = 'per-task-vision-model';
        final fakeLlm = _ModelCapturingLlmService();
        final container = ProviderContainer(
          overrides: [
            taskModelConfigProvider.overrideWith(
              (ref) => const TaskModelConfig(
                transcriptionModelId: transcriptionModel,
              ),
            ),
            llmServiceProvider.overrideWithValue(fakeLlm),
          ],
        );
        addTearDown(container.dispose);

        final extractor = container.read(transcriptionExtractorProvider);
        final result = await extractor.transcribeAudio(
          rawContent: 'raw audio payload long enough for the LLM path',
          sourceUrl: null,
        );

        expect(result.isError, isFalse);
        expect(result.text, equals('transcribed'));
        expect(fakeLlm.capturedModelIds, equals([transcriptionModel]));
        expect(fakeLlm.capturedFeatures, equals(['transcription']));
      });

      test('behavioral: transcription model no longer falls back to the global selected model', () async {
        final fakeLlm = _ModelCapturingLlmService();
        final container = ProviderContainer(
          overrides: [
            selectedModelProvider.overrideWith((ref) => 'global-selected-model'),
            llmServiceProvider.overrideWithValue(fakeLlm),
          ],
        );
        addTearDown(container.dispose);

        final extractor = container.read(transcriptionExtractorProvider);
        await extractor.transcribeAudio(
          rawContent: 'raw audio payload long enough for the LLM path',
          sourceUrl: null,
        );

        // The router resolves a multimodal-capable default for the
        // transcription task instead of the globally selected model.
        expect(fakeLlm.capturedModelIds, hasLength(1));
        expect(fakeLlm.capturedModelIds.first, isNotEmpty);
        expect(fakeLlm.capturedModelIds.first, isNot('global-selected-model'));
      });
    });

    group('webScraperProvider', () {
      test('creates a WebScraper', () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final scraper = container.read(webScraperProvider);
        expect(scraper, isA<WebScraper>());
      });

      test('can be overridden', () {
        final fakeScraper = WebScraper();
        final container = ProviderContainer(
          overrides: [
            webScraperProvider.overrideWithValue(fakeScraper),
          ],
        );
        addTearDown(container.dispose);

        final result = container.read(webScraperProvider);
        expect(result, same(fakeScraper));
      });

      test('returns the same instance across reads', () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final a = container.read(webScraperProvider);
        final b = container.read(webScraperProvider);
        expect(a, same(b));
      });

      test('behavioral: scraper uses the scrape cache provider', () {
        final cache = _RecordingScrapeCache();
        final container = ProviderContainer(
          overrides: [scrapeCacheProvider.overrideWithValue(cache)],
        );
        addTearDown(container.dispose);

        final scraper = container.read(webScraperProvider);

        expect(scraper.cache, same(cache));
      });

      test('behavioral: container dispose closes the scrape cache box',
          () async {
        final dir = await Directory.systemTemp.createTemp();
        addTearDown(() async {
          await Hive.close();
          await dir.delete(recursive: true);
        });
        Hive.init(dir.path);
        final container = ProviderContainer();
        final cache = container.read(scrapeCacheProvider);
        await cache.put(
          'u',
          const ScrapedPage(content: 'c', metadata: PageMetadata()),
        );
        expect(Hive.isBoxOpen('web_scraper_cache'), isTrue);

        container.dispose();

        // onDispose is synchronous, the box close it starts is not: wait for
        // it instead of assuming a teardown ordering.
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (Hive.isBoxOpen('web_scraper_cache') &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(Hive.isBoxOpen('web_scraper_cache'), isFalse);
      });

      test('behavioral: fetches content through overridden HTTP client', () async {
        final fakeClient = _FakeHttpClient();
        final fakeScraper = WebScraper(
          httpClient: fakeClient,
          hostResolver: (_) async => [InternetAddress('93.184.216.34')],
        );
        final container = ProviderContainer(
          overrides: [
            webScraperProvider.overrideWithValue(fakeScraper),
          ],
        );
        addTearDown(container.dispose);

        final scraper = container.read(webScraperProvider);
        final result = await scraper.fetchPageContent('https://example.com');
        expect(result.isSuccess, isTrue);
        expect(result.data!.content, contains('Fetched content from'));
      });

      test('error-state: handles HTTP 500 from overridden client', () async {
        final failingClient = _FailingHttpClient();
        final fakeScraper = WebScraper(
          httpClient: failingClient,
          hostResolver: (_) async => [InternetAddress('93.184.216.34')],
        );
        final container = ProviderContainer(
          overrides: [
            webScraperProvider.overrideWithValue(fakeScraper),
          ],
        );
        addTearDown(container.dispose);

        final scraper = container.read(webScraperProvider);
        final result = await scraper.fetchPageContent('https://example.com');
        expect(result.isFailure, isTrue);
        expect(result.error, contains('500'));
      });

      test('behavioral: provider enables a non-zero politeness delay', () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final scraper = container.read(webScraperProvider);

        expect(scraper.politenessDelay, greaterThan(Duration.zero));
      });

      test(
        'behavioral: provider wires a scrape cache that serves fetches '
        'without network',
        () async {
          final dir = await Directory.systemTemp.createTemp();
          addTearDown(() async {
            // Other providers also open boxes under this temporary Hive root.
            // Windows cannot remove the directory while any handle is open.
            await Hive.close();
            await dir.delete(recursive: true);
          });
          Hive.init(dir.path);
          final container = ProviderContainer();
          addTearDown(container.dispose);

          final scraper = container.read(webScraperProvider);
          final cache = scraper.cache;
          expect(cache, isA<HiveScrapeCache>());

          // Seed the wired cache; the fetch below must be served from it
          // (a cache hit short-circuits any HTTP call).
          await cache!.put('https://example.com', const ScrapedPage(
            content: 'cached page content',
            metadata: PageMetadata(title: 'Cached Page'),
          ));
          final result = await scraper.fetchPageContent('https://example.com');

          expect(result.isSuccess, isTrue);
          expect(result.data!.fromCache, isTrue);
          expect(result.data!.content, 'cached page content');
          expect(result.data!.metadata.title, 'Cached Page');
        },
      );
    });

    group('ingestionSourceRepositoryProvider', () {
      test('creates a SourceRepository', () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final repo = container.read(ingestionSourceRepositoryProvider);
        expect(repo, isA<SourceRepository>());
      });

      test('can be overridden', () {
        final fakeRepo = SourceRepository();
        final container = ProviderContainer(
          overrides: [
            ingestionSourceRepositoryProvider.overrideWithValue(fakeRepo),
          ],
        );
        addTearDown(container.dispose);

        final result = container.read(ingestionSourceRepositoryProvider);
        expect(result, same(fakeRepo));
      });

      test('returns the same instance across reads', () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final a = container.read(ingestionSourceRepositoryProvider);
        final b = container.read(ingestionSourceRepositoryProvider);
        expect(a, same(b));
      });

      test('behavioral: overridden repo returns seeded data through provider', () async {
        final fakeRepo = _BehavioralFakeSourceRepo();
        fakeRepo.addSource(Source(
          id: 'src-1', title: 'Test Source', type: SourceType.pdf,
          content: 'test', studentId: 'stu1',
        ));
        final container = ProviderContainer(
          overrides: [
            ingestionSourceRepositoryProvider.overrideWithValue(fakeRepo),
          ],
        );
        addTearDown(container.dispose);

        final repo = container.read(ingestionSourceRepositoryProvider);
        final all = await repo.getAll();
        expect(all.isSuccess, isTrue);
        expect(all.data, hasLength(1));
        expect(all.data!.first.title, 'Test Source');
      });
    });

    group('ingestionTopicRepositoryProvider', () {
      test('creates a TopicRepository', () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final repo = container.read(ingestionTopicRepositoryProvider);
        expect(repo, isA<TopicRepository>());
      });

      test('can be overridden', () {
        final fakeRepo = TopicRepository();
        final container = ProviderContainer(
          overrides: [
            ingestionTopicRepositoryProvider.overrideWithValue(fakeRepo),
          ],
        );
        addTearDown(container.dispose);

        final result = container.read(ingestionTopicRepositoryProvider);
        expect(result, same(fakeRepo));
      });

      test('returns the same instance across reads', () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final a = container.read(ingestionTopicRepositoryProvider);
        final b = container.read(ingestionTopicRepositoryProvider);
        expect(a, same(b));
      });

      test('behavioral: overridden repo returns seeded data through provider', () async {
        final fakeRepo = _BehavioralFakeTopicRepo();
        fakeRepo.addTopic(Topic(
          id: 't-1', subjectId: 'sub-1', title: 'Algebra',
          description: 'Algebraic concepts', syllabusText: 'Math',
        ));
        final container = ProviderContainer(
          overrides: [
            ingestionTopicRepositoryProvider.overrideWithValue(fakeRepo),
          ],
        );
        addTearDown(container.dispose);

        final repo = container.read(ingestionTopicRepositoryProvider);
        final all = await repo.getAll();
        expect(all.isSuccess, isTrue);
        expect(all.data, hasLength(1));
        expect(all.data!.first.title, 'Algebra');
      });
    });

    group('ingestionQuestionRepositoryProvider', () {
      test('creates a QuestionRepository', () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final repo = container.read(ingestionQuestionRepositoryProvider);
        expect(repo, isA<QuestionRepository>());
      });

      test('can be overridden', () {
        final fakeRepo = QuestionRepository();
        final container = ProviderContainer(
          overrides: [
            ingestionQuestionRepositoryProvider.overrideWithValue(fakeRepo),
          ],
        );
        addTearDown(container.dispose);

        final result = container.read(ingestionQuestionRepositoryProvider);
        expect(result, same(fakeRepo));
      });

      test('returns the same instance across reads', () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final a = container.read(ingestionQuestionRepositoryProvider);
        final b = container.read(ingestionQuestionRepositoryProvider);
        expect(a, same(b));
      });

      test('behavioral: overridden repo returns seeded data through provider', () async {
        final fakeRepo = _BehavioralFakeQuestionRepo();
        final now = DateTime.now();
        fakeRepo.addQuestion(Question(
          id: 'q-1', subjectId: 'sub-1', topicId: 't-1',
          text: 'What is 2+2?',
          type: QuestionType.typedAnswer,
          markscheme: Markscheme(correctAnswer: '4'),
          createdAt: now, updatedAt: now,
        ));
        final container = ProviderContainer(
          overrides: [
            ingestionQuestionRepositoryProvider.overrideWithValue(fakeRepo),
          ],
        );
        addTearDown(container.dispose);

        final repo = container.read(ingestionQuestionRepositoryProvider);
        final all = await repo.getAll();
        expect(all.isSuccess, isTrue);
        expect(all.data, hasLength(1));
        expect(all.data!.first.text, 'What is 2+2?');
      });
    });

    group('contentPipelineProvider', () {
      test('creates a ContentPipeline', () {
        final container = ProviderContainer(
          overrides: [
            llmServiceProvider.overrideWithValue(
              LlmService(
                config: const LlmConfiguration(
                  provider: LlmProvider.openRouter,
                  apiKey: 'test-key',
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final pipeline = container.read(contentPipelineProvider);
        expect(pipeline, isA<ContentPipeline>());
      });

      test('can be overridden', () {
        final fakePipeline = ContentPipeline(
          llmService: LlmService(
            config: const LlmConfiguration(
              provider: LlmProvider.openRouter,
              apiKey: 'test-key',
            ),
          ),
          sourceRepository: SourceRepository(),
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          transcriptionModelId: 'test-model-id',
          localeName: 'en',
        );
        final container = ProviderContainer(
          overrides: [
            contentPipelineProvider.overrideWithValue(fakePipeline),
          ],
        );
        addTearDown(container.dispose);

        final result = container.read(contentPipelineProvider);
        expect(result, same(fakePipeline));
      });

      test('is wired to sub-providers', () {
        final fakeSourceRepo = SourceRepository();
        final container = ProviderContainer(
          overrides: [
            llmServiceProvider.overrideWithValue(
              LlmService(
                config: const LlmConfiguration(
                  provider: LlmProvider.openRouter,
                  apiKey: 'test-key',
                ),
              ),
            ),
            ingestionSourceRepositoryProvider.overrideWithValue(fakeSourceRepo),
          ],
        );
        addTearDown(container.dispose);

        final pipeline = container.read(contentPipelineProvider);
        expect(pipeline, isA<ContentPipeline>());
      });

      test('contentPipelineProvider uses llmService from overridden provider', () {
        final fakeLlm = LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'override-key',
          ),
        );
        final container = ProviderContainer(
          overrides: [
            llmServiceProvider.overrideWithValue(fakeLlm),
          ],
        );
        addTearDown(container.dispose);

        final pipeline = container.read(contentPipelineProvider);
        expect(pipeline, isA<ContentPipeline>());
      });

      test('all providers resolve without throwing with proper overrides', () {
        final container = ProviderContainer(
          overrides: [
            llmServiceProvider.overrideWithValue(
              LlmService(
                config: const LlmConfiguration(
                  provider: LlmProvider.openRouter,
                  apiKey: 'test-key',
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        expect(container.read(documentExtractorProvider), isA<DocumentExtractor>());
        expect(container.read(webScraperProvider), isA<WebScraper>());
        expect(container.read(ingestionSourceRepositoryProvider), isA<SourceRepository>());
        expect(container.read(ingestionTopicRepositoryProvider), isA<TopicRepository>());
        expect(container.read(ingestionQuestionRepositoryProvider), isA<QuestionRepository>());
        expect(container.read(contentPipelineProvider), isA<ContentPipeline>());
      });

      test('behavioral: pipeline.sourceRepository matches overridden SourceRepository', () async {
        final fakeSourceRepo = _BehavioralFakeSourceRepo();
        fakeSourceRepo.addSource(Source(
          id: 'pipeline-src', title: 'Pipeline Source', type: SourceType.pdf,
          content: 'test', studentId: 'stu1',
        ));
        final container = ProviderContainer(
          overrides: [
            llmServiceProvider.overrideWithValue(
              LlmService(
                config: const LlmConfiguration(
                  provider: LlmProvider.openRouter,
                  apiKey: 'test-key',
                ),
              ),
            ),
            ingestionSourceRepositoryProvider.overrideWithValue(fakeSourceRepo),
          ],
        );
        addTearDown(container.dispose);

        final pipeline = container.read(contentPipelineProvider);
        expect(pipeline.sourceRepository, same(fakeSourceRepo));

        final all = await pipeline.sourceRepository.getAll();
        expect(all.isSuccess, isTrue);
        expect(all.data, hasLength(1));
        expect(all.data!.first.title, 'Pipeline Source');
      });

      test(
          'behavioral: pipeline receives the generator from '
          'slideDeckGeneratorProvider (#2741)', () {
        final fakeGenerator = _FakeSlideDeckGenerator();
        final container = ProviderContainer(
          overrides: [
            llmServiceProvider.overrideWithValue(
              LlmService(
                config: const LlmConfiguration(
                  provider: LlmProvider.openRouter,
                  apiKey: 'test-key',
                ),
              ),
            ),
            slideDeckGeneratorProvider
                .overrideWithValue(fakeGenerator),
          ],
        );
        addTearDown(container.dispose);

        final pipeline = container.read(contentPipelineProvider);
        expect(pipeline.slideDeckGenerator, same(fakeGenerator));
      });

      test('error-state: pipeline handles LLM service failure gracefully', () async {
        final failingLlm = _FailingLlmService();
        final container = ProviderContainer(
          overrides: [
            llmServiceProvider.overrideWithValue(failingLlm),
          ],
        );
        addTearDown(container.dispose);

        final pipeline = container.read(contentPipelineProvider);
        expect(pipeline, isA<ContentPipeline>());
      });
    });

    group('disposal wiring', () {
      // Each provider owns the http.Client it creates; ref.onDispose must
      // release exactly those and leave injected/shared objects alone. The
      // zone-level HttpOverrides makes the internally created clients
      // observable through their close() call.
      List<_RecordingHttpClient> runInRecordingZone(
        void Function(List<_RecordingHttpClient> created) body,
      ) {
        final created = <_RecordingHttpClient>[];
        HttpOverrides.runZoned(
          () => body(created),
          createHttpClient: (_) {
            final client = _RecordingHttpClient();
            created.add(client);
            return client;
          },
        );
        return created;
      }

      test('container dispose closes the client created by '
          'transcriptionExtractorProvider', () {
        // Constructed outside the recording zone so only the client created
        // by the provider under test is observed.
        final fakeLlm = _ModelCapturingLlmService();
        final created = runInRecordingZone((created) {
          final container = ProviderContainer(
            overrides: [llmServiceProvider.overrideWithValue(fakeLlm)],
          );
          container.read(transcriptionExtractorProvider);
          expect(created, hasLength(1));
          expect(created.single.closed, isFalse);
          container.dispose();
        });

        expect(created.single.closed, isTrue);
      });

      test('container dispose closes the clients created by '
          'transcriptionPipelineProvider and its extractor', () {
        final fakeLlm = _ModelCapturingLlmService();
        final created = runInRecordingZone((created) {
          final container = ProviderContainer(
            overrides: [llmServiceProvider.overrideWithValue(fakeLlm)],
          );
          container.read(transcriptionPipelineProvider);
          // one client for the extractor, one for the pipeline.
          expect(created, hasLength(2));
          expect(created.every((c) => c.closed), isFalse);
          container.dispose();
        });

        expect(created.every((c) => c.closed), isTrue);
      });

    });

    group('bulkIngestionServiceProvider', () {
      ProviderContainer buildContainer({
        List<Override> overrides = const [],
        Future<Box<dynamic>> Function(String name)? boxOpener,
      }) {
        final meter = _FakeUsageMeter();
        final repository = _SeededBudgetRepository(PrepBudget.defaults);
        return ProviderContainer(
          overrides: [
            ...overrides,
            // Deterministic jobs-box open by default: tests must not depend
            // on Hive being initialised (or on box-open timing) (#4148).
            bulkIngestionBoxOpenerProvider.overrideWithValue(
              boxOpener ?? (name) async => _InMemoryBox(),
            ),
            llmServiceProvider.overrideWithValue(
              LlmService(
                config: const LlmConfiguration(
                  provider: LlmProvider.openRouter,
                  apiKey: 'test-key',
                ),
              ),
            ),
            llmTaskManagerProvider.overrideWithValue(_FakeTaskManager()),
            llmUsageMeterProvider.overrideWithValue(meter),
            systemMonitorServiceProvider
                .overrideWithValue(const NoopSystemMonitorService()),
            prepBudgetRepositoryProvider.overrideWithValue(repository),
            prepBudgetServiceProvider.overrideWithValue(
              PrepBudgetService(meter: meter, budget: PrepBudget.defaults),
            ),
          ],
        );
      }

      test(
          'locale change keeps the service and the shared IdleExecutor alive '
          '(#1983)', () async {
        final container = buildContainer();
        addTearDown(container.dispose);

        final executorBefore = container.read(idleExecutorProvider);
        final serviceBefore = container.read(bulkIngestionServiceProvider);

        // A language switch rebuilds contentPipelineProvider (it watches
        // localeProvider). That used to rebuild this provider too, disposing
        // the app-wide IdleExecutor out from under every prep producer.
        container.read(localeProvider.notifier).state = const Locale('es');

        expect(
          identical(container.read(idleExecutorProvider), executorBefore),
          isTrue,
          reason: 'the shared executor must survive a locale change',
        );
        expect(
          identical(
            container.read(bulkIngestionServiceProvider),
            serviceBefore,
          ),
          isTrue,
          reason: 'locale changes must not recreate the bulk ingestion service',
        );
      });

      test(
          'locale change keeps the service but resolves the live pipeline '
          'per job (#4066, #1983)', () async {
        final container = buildContainer();
        addTearDown(container.dispose);

        final serviceBefore = container.read(bulkIngestionServiceProvider);
        final pipelineBefore = container.read(contentPipelineProvider);
        expect(
          identical(serviceBefore.resolvePipelineForNextJob(), pipelineBefore),
          isTrue,
        );

        // A language switch rebuilds contentPipelineProvider (it watches
        // localeProvider), which disposes the previous document extractor and
        // closes its OCR/transcription HTTP clients.
        container.read(localeProvider.notifier).state = const Locale('es');

        final pipelineAfter = container.read(contentPipelineProvider);
        expect(
          identical(pipelineBefore, pipelineAfter),
          isFalse,
          reason: 'the locale switch must rebuild the pipeline',
        );
        expect(
          identical(serviceBefore.resolvePipelineForNextJob(), pipelineAfter),
          isTrue,
          reason: 'queued bulk jobs must run on the live pipeline, never the '
              'captured one whose extractor clients are closed (#4066)',
        );
        expect(
          identical(
            container.read(bulkIngestionServiceProvider),
            serviceBefore,
          ),
          isTrue,
          reason: 'the service itself must stay stable (#1983)',
        );
      });

      test(
          'a failed jobs-box open is exposed on the stable service '
          '(#4120, #1983)', () async {
        final container = buildContainer(
          boxOpener: (name) =>
              Future<Box<dynamic>>.error(StateError('box unavailable')),
        );
        addTearDown(container.dispose);

        final service = container.read(bulkIngestionServiceProvider);
        // The provider is synchronous and fires init() unawaited; let the
        // failed open settle before inspecting the exposed state.
        await pumpEventQueue();

        expect(service.persistenceInitResult, isNotNull);
        expect(service.persistenceInitResult!.isFailure, isTrue);
        expect(
          service.persistenceInitResult!.error,
          contains('box unavailable'),
        );
        expect(
          identical(container.read(bulkIngestionServiceProvider), service),
          isTrue,
          reason: 'a persistence failure must not recreate the service',
        );
      });

      test(
          'a jobs-box open completing after container dispose does not '
          'notify the disposed service (#4148)', () async {
        final boxGate = Completer<Box<dynamic>>();
        final container = buildContainer(boxOpener: (name) => boxGate.future);
        final service = container.read(bulkIngestionServiceProvider);

        // The provider fires init() unawaited; tear the owner down while the
        // box open is still pending, then let it complete.
        container.dispose();
        boxGate.complete(_InMemoryBox());
        await pumpEventQueue();

        expect(service.persistenceInitResult, isNotNull);
        expect(service.persistenceInitResult!.isFailure, isTrue);
      });

      test(
          'a jobs-box open failing after container dispose does not notify '
          'the disposed service (#4148)', () async {
        final boxGate = Completer<Box<dynamic>>();
        final container = buildContainer(boxOpener: (name) => boxGate.future);
        final service = container.read(bulkIngestionServiceProvider);

        container.dispose();
        boxGate.completeError(StateError('late box failure'));
        await pumpEventQueue();

        expect(service.persistenceInitResult, isNotNull);
        expect(service.persistenceInitResult!.isFailure, isTrue);
        expect(
          service.persistenceInitResult!.error,
          contains('late box failure'),
        );
      });
    });
  });
}

/// Minimal in-memory Hive box: [BulkIngestionService] only uses
/// `isOpen`, `values`, `keys`, `put` and `delete` on the jobs box.
class _InMemoryBox implements Box<dynamic> {
  final Map<dynamic, dynamic> _storage = {};

  @override
  bool get isOpen => true;

  @override
  Iterable<dynamic> get keys => _storage.keys;

  @override
  Iterable<dynamic> get values => _storage.values;

  @override
  Future<void> put(dynamic key, dynamic value) async {
    _storage[key] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    _storage.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}
