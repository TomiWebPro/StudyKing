import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart'
    show LlmConfiguration, LlmProvider, LlmService;
import 'package:studyking/core/services/llm/llm_embeddings_service.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/secure_api_key_service.dart'
    show ApiCredential;
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart';
import 'package:studyking/features/ingestion/services/content_pipeline.dart';
import 'package:studyking/features/mentor/services/tools/search_sources_tool.dart';
import 'package:studyking/features/questions/providers/question_providers.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';

/// Hand-written fake embedding service (no mocking framework - AGENTS.md).
/// Vectors are keyed by the exact text so a paraphrase with no lexical
/// overlap can still rank semantically.
class _FakeEmbeddingService extends EmbeddingService {
  _FakeEmbeddingService() : super(apiKey: 'test-key');

  final Map<String, List<double>> vectorsByText = {};
  bool fail = false;

  @override
  Future<Result<List<double>>> embed({
    required String text,
    required String modelId,
  }) async {
    if (fail) return Result.failure('simulated embed failure');
    return Result.success(vectorsByText[text] ?? const [1.0, 0.0]);
  }
}

/// Hand-written fake HTTP client (no mocking framework - AGENTS.md).
class _FakeHttpClient extends http.BaseClient {
  Future<http.Response> Function(http.Request)? handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final req = request is http.Request
        ? request
        : http.Request(request.method, request.url)
          ..headers.addAll(request.headers);
    final response = await handler!(req);
    return http.StreamedResponse(
      Stream.fromIterable([utf8.encode(response.body)]),
      response.statusCode,
      contentLength: response.contentLength,
      headers: response.headers,
    );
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
  late Directory hiveDir;

  setUpAll(() async {
    AppConstants.initialize();
    initSettingsRepository(_FakeSettingsRepository());
    hiveDir = Directory.systemTemp.createTempSync('rw2_142_semantic_');
    Hive.init(hiveDir.path);
    HiveInitializer.registerAdapters();
    await Hive.openBox<Source>(HiveBoxNames.sources);
    await Hive.openBox<dynamic>(HiveBoxNames.chunkEmbeddings);
    await Hive.openBox<dynamic>(HiveBoxNames.llmTasks);
    await Hive.openBox<dynamic>(HiveBoxNames.llmUsageRecords);
    final studentIdBox = await Hive.openBox<dynamic>(HiveBoxNames.studentId);
    await studentIdBox.put('id', 'stu-1');
  });

  tearDownAll(() async {
    await Hive.close();
    if (hiveDir.existsSync()) hiveDir.deleteSync(recursive: true);
  });

  test('convergence: the production providers wire one shared semantic index '
      'and a degraded search reaches SearchSourcesTool', () async {
    final fakeEmbedding = _FakeEmbeddingService();
    final container = ProviderContainer(
      overrides: [
        // The one dependency the convergence is about: a fake embedding
        // service injected where production would provide the real one.
        embeddingServiceProvider.overrideWithValue(fakeEmbedding),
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

    // (1) The app's own providers expose a semantic index - it is no longer
    // unreachable: the source repositories share one index instance and the
    // content pipeline is constructed with it.
    final repo = container.read(sourceRepositoryProvider);
    expect(
      repo.semanticIndex,
      isNotNull,
      reason: 'question source repository must carry the semantic index',
    );
    final ingestionRepo = container.read(ingestionSourceRepositoryProvider);
    expect(
      identical(ingestionRepo.semanticIndex, repo.semanticIndex),
      isTrue,
      reason: 'ingestion and question paths must share one index',
    );
    expect(container.read(contentPipelineProvider), isA<ContentPipeline>());

    final index = repo.semanticIndex!;
    // Deterministic box state: finish init before indexing so the eager
    // unawaited init can never reload/clear the vectors written below.
    await index.init();

    // (2) Index one chunk, then a paraphrase with no lexical overlap must be
    // ranked by the semantic path.
    const chunkText = 'carbonyl reactivity deep dive';
    const paraphrase = 'paraphrase about carbonyls';
    fakeEmbedding.vectorsByText[chunkText] = const [1.0, 0.0];
    fakeEmbedding.vectorsByText[paraphrase] = const [0.96, 0.05];
    final source = Source(
      id: 'src-1',
      title: 'Chemistry notes',
      type: SourceType.pdf,
      studentId: 'stu-1',
      subjectId: 'chem',
      chunks: jsonEncode([
        {'chunkIndex': 0, 'text': chunkText},
      ]),
    );
    expect((await repo.create(source)).isSuccess, isTrue);
    final indexed = await repo.indexChunkEmbeddings(source);
    expect(
      indexed.isSuccess,
      isTrue,
      reason: 'the wired index must embed chunks: ${indexed.error}',
    );

    final semantic = await repo.searchChunks(paraphrase, 'stu-1');
    expect(semantic.isSuccess, isTrue);
    expect(
      semantic.data!.mode,
      RetrievalMode.semantic,
      reason: 'a paraphrase without lexical overlap must rank semantically',
    );

    // (3) A failed query embed is reported to a consumer, not swallowed:
    // SearchSourcesTool returns degraded: true with the lexical fallback.
    fakeEmbedding.fail = true;
    final tool = SearchSourcesTool(
      sourceRepo: repo,
      studentIdService: StudentIdService(),
    );
    final output = await tool.execute({'query': paraphrase});
    expect(output['success'], isTrue);
    expect(output['retrievalMode'], 'lexical');
    expect(
      output['degraded'],
      isTrue,
      reason: 'the ranker swap must be visible to the agent',
    );
  });

  test('production wiring records exactly one usage entry per embed',
      () async {
    final client = _FakeHttpClient();
    client.handler = (_) async => http.Response(
          jsonEncode({
            'data': [
              {'embedding': [0.1, 0.2]}
            ],
            'usage': {'prompt_tokens': 7, 'total_tokens': 7},
          }),
          200,
          headers: {'Content-Type': 'application/json'},
        );
    final meter = LlmUsageMeter();
    addTearDown(meter.dispose);
    final container = ProviderContainer(
      overrides: [
        llmUsageMeterProvider.overrideWithValue(meter),
        embeddingServiceProvider.overrideWithValue(
          EmbeddingService(
            apiKey: 'key',
            httpClient: client,
            usageMeter: meter,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final index = container.read(semanticChunkIndexProvider);
    await index.init();
    final result = await index.embedQuery('hello world');

    expect(result.isSuccess, isTrue);
    final records = meter.getRecords();
    // EmbeddingService records the provider-reported 7 tokens; the index used
    // to add a second, heuristic (len ~/ 4) entry for the same call.
    expect(records, hasLength(1));
    expect(records.single.inputTokens, 7);
  });

  test('embeddingServiceProvider follows the provider capability decision', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    // Default state: OpenRouter needs a key and none is configured.
    expect(container.read(embeddingServiceProvider), isNull);

    container.read(apiKeyProvider.notifier).state = const ApiCredential(
      'sk-test',
    );
    expect(container.read(embeddingServiceProvider), isNotNull);

    // Keyless local providers still get an embedding service.
    container.read(llmProviderProvider.notifier).state = LlmProvider.ollama;
    container.read(apiKeyProvider.notifier).state = const ApiCredential('');
    expect(container.read(embeddingServiceProvider), isNotNull);
  });
}
