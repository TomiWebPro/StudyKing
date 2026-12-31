// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async' show unawaited;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart' show Box;
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/data/extraction/transcription_pipeline.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/providers/app_providers.dart' show localeProvider;
import 'package:studyking/core/providers/idle_executor_providers.dart'
    show idleExecutorProvider;
import 'package:studyking/core/providers/llm_providers.dart'
    show
        whisperAsrEngineProvider,
        jevDocumentServiceProvider,
        llmServiceProvider,
        modelRouterProvider,
        embeddingServiceProvider,
        llmTaskManagerProvider;
import 'package:studyking/core/services/box_owner_registry.dart';
import 'package:studyking/core/services/llm/model_router.dart' show LlmTaskType;
import 'package:studyking/core/utils/clock.dart';
export 'package:studyking/core/providers/llm_providers.dart' show whisperAsrEngineProvider;
import 'package:studyking/core/providers/ocr_provider.dart';
import 'package:studyking/features/ingestion/services/bulk_ingestion_service.dart';
import 'package:studyking/features/ingestion/services/content_pipeline.dart';
import 'package:studyking/features/ingestion/services/document_extractor.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';
import 'package:studyking/features/ingestion/services/semantic_chunk_index.dart';
import 'package:studyking/features/ingestion/services/web_scraper.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/lessons/providers/lesson_providers.dart'
    show
        lessonAgentServiceProvider,
        lessonRepositoryProvider,
        slideDeckGeneratorProvider;
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/flashcards/services/flashcard_generator.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/providers/flashcard_providers.dart'
    show
        conceptMapRepoProvider,
        flashcardRepoProvider,
        studyGuideRepoProvider;
import 'package:studyking/features/ingestion/services/source_artifact_service.dart';

/// Clock used by the ingestion UI (e.g. the upload processing stopwatch) so
/// elapsed-time behaviour is driven by an injectable time source in tests,
/// following the same per-feature [Clock] pattern as practice/planner/teaching.
final ingestionClockProvider = Provider<Clock>((ref) => SystemClock());

final transcriptionExtractorProvider = Provider<TranscriptionExtractor>((ref) {
  final llmService = ref.watch(llmServiceProvider);
  final locale = ref.watch(localeProvider);
  // Transcription LLM fallback resolves through the model router so a
  // per-task `transcriptionModelId` (multimodal-capable) is honored
  // instead of always using the globally selected model.
  final modelId = ref
      .watch(modelRouterProvider)
      .resolve(LlmTaskType.transcription);
  final asrEngine = ref.watch(whisperAsrEngineProvider);
  final extractor = TranscriptionExtractor(
    llmService: llmService,
    modelId: modelId,
    localeName: locale.languageCode,
    asrEngine: asrEngine,
  );
  ref.onDispose(extractor.dispose);
  return extractor;
});

final transcriptionPipelineProvider = Provider<TranscriptionPipeline>((ref) {
  final extractor = ref.watch(transcriptionExtractorProvider);
  final asrEngine = ref.watch(whisperAsrEngineProvider);
  final llmService = ref.watch(llmServiceProvider);
  final locale = ref.watch(localeProvider);
  final pipeline = TranscriptionPipeline(
    extractor: extractor,
    asrEngine: asrEngine,
    llmService: llmService,
    localeName: locale.languageCode,
  );
  ref.onDispose(pipeline.dispose);
  return pipeline;
});

final documentExtractorProvider = Provider<DocumentExtractor>((ref) {
  final llmService = ref.watch(llmServiceProvider);
  final locale = ref.watch(localeProvider);
  // OCR/transcription extraction resolves through the model router so a
  // per-task `transcriptionModelId` is honored instead of always using
  // the globally selected model.
  final modelId = ref
      .watch(modelRouterProvider)
      .resolve(LlmTaskType.transcription);
  final asrEngine = ref.watch(whisperAsrEngineProvider);
  final transcriptionPipeline = ref.watch(transcriptionPipelineProvider);
  final ocrMode = ref.watch(ocrModeProvider);
  final extractor = DocumentExtractor(
    llmService: llmService,
    modelId: modelId,
    localeName: locale.languageCode,
    ocrMode: ocrMode,
    asrEngine: asrEngine,
    transcriptionPipeline: transcriptionPipeline,
  );
  // DocumentExtractor owns OCR/ASR/HTTP resources: dispose it when this
  // provider rebuilds (locale/model/OCR-mode change) or the container tears
  // down, matching webScraperProvider below (#2537).
  ref.onDispose(extractor.dispose);
  return extractor;
});

final scrapeCacheProvider = Provider<HiveScrapeCache>((ref) {
  final cache = HiveScrapeCache(ttl: const Duration(hours: 24));
  ref.onDispose(cache.dispose);
  return cache;
});

final webScraperProvider = Provider<WebScraper>((ref) {
  final scraper = WebScraper(
    cache: ref.watch(scrapeCacheProvider),
    politenessDelay: const Duration(seconds: 1),
  );
  ref.onDispose(scraper.dispose);
  return scraper;
});

/// Semantic chunk index shared by every retrieval consumer (source
/// repository, content pipeline and mentor grounding).
///
/// The index embeds chunks at ingest and queries at search time through the
/// app-wide [embeddingServiceProvider]; when that service is absent (no key
/// for a key-requiring provider) the index has no vectors and
/// `SourceChunkIndex.search` stays lexical by documented policy. `init()` is
/// started eagerly like the other Hive-backed services (#2282): a failed box
/// open is logged and the index keeps working in memory-only mode.
final semanticChunkIndexProvider = Provider<SemanticChunkIndex>((ref) {
  final index = SemanticChunkIndex(
    embeddingService: ref.watch(embeddingServiceProvider),
    taskManager: ref.watch(llmTaskManagerProvider),
  );
  unawaited(index.init());
  return index;
});

final ingestionSourceRepositoryProvider = Provider<SourceRepository>((ref) {
  return SourceRepository(
    semanticIndex: ref.watch(semanticChunkIndexProvider),
  );
});

final ingestionTopicRepositoryProvider = Provider<TopicRepository>((ref) {
  return TopicRepository();
});

final ingestionQuestionRepositoryProvider = Provider<QuestionRepository>((ref) {
  return QuestionRepository();
});

final flashcardRepositoryProvider = Provider<FlashcardRepository>((ref) {
  return FlashcardRepository();
});

final flashcardGeneratorProvider = Provider<FlashcardGenerator>((ref) {
  final llmService = ref.watch(llmServiceProvider);
  final flashcardRepo = ref.watch(flashcardRepositoryProvider);
  return FlashcardGenerator(
    llmService: llmService,
    flashcardRepository: flashcardRepo,
  );
});

final contentPipelineProvider = Provider<ContentPipeline>((ref) {
  final llmService = ref.watch(llmServiceProvider);
  final sourceRepository = ref.watch(ingestionSourceRepositoryProvider);
  final topicRepository = ref.watch(ingestionTopicRepositoryProvider);
  final questionRepository = ref.watch(ingestionQuestionRepositoryProvider);
  final documentExtractor = ref.watch(documentExtractorProvider);
  final webScraper = ref.watch(webScraperProvider);
  final locale = ref.watch(localeProvider);
  // The default document extractor (OCR/transcription) resolves through
  // the model router so the per-task `transcriptionModelId` is honored.
  // Classification/summarization/generation models are resolved per call
  // by the screens via `modelRouterProvider`.
  final transcriptionModelId = ref
      .watch(modelRouterProvider)
      .resolve(LlmTaskType.transcription);
  return ContentPipeline(
    jev: ref.watch(jevDocumentServiceProvider),
    llmService: llmService,
    sourceRepository: sourceRepository,
    topicRepository: topicRepository,
    questionRepository: questionRepository,
    lessonAgentService: ref.watch(lessonAgentServiceProvider),
    slideDeckGenerator: ref.watch(slideDeckGeneratorProvider),
    flashcardGenerator: ref.watch(flashcardGeneratorProvider),
    documentExtractor: documentExtractor,
    webScraper: webScraper,
    transcriptionModelId: transcriptionModelId,
    localeName: locale.languageCode,
    semanticIndex: ref.watch(semanticChunkIndexProvider),
  );
});

/// Box opener for the durable bulk-ingestion job list. Production opens the
/// encrypted Hive box; tests override it to exercise the persistence-init
/// failure path (#4120).
final bulkIngestionBoxOpenerProvider =
    Provider<Future<Box<dynamic>> Function(String name)>(
      (ref) => HiveInitializer.box<dynamic>,
    );

/// Service that manages bulk ingestion of study materials through the shared
/// off-period idle-executor queue (from
/// `core/providers/idle_executor_providers.dart`, also used by the mentor
/// agent so the task-manager portal sees every prep job per Vision Next-Term
/// §4.2). The student can multi-select many files, leave the upload screen,
/// and the queue continues processing in the background with per-file
/// progress tracking and retry on transient errors.
final bulkIngestionServiceProvider = ChangeNotifierProvider<BulkIngestionService>((
  ref,
) {
  // Capture the pipeline ONCE instead of watching it: contentPipelineProvider
  // transitively watches volatile providers (localeProvider, modelRouterProvider),
  // so watching it here rebuilt this provider - and disposed the old service
  // mid-queue - on every language or model change (#1983). The service must be
  // stable for the container lifetime because it owns the durable job list and
  // the closures queued on the app-wide IdleExecutor.
  final pipeline = ref.read(contentPipelineProvider);
  final idleExecutor = ref.watch(idleExecutorProvider);
  final service = BulkIngestionService(
    pipeline: pipeline,
    // Resolve the live pipeline per queued job (#4066): contentPipelineProvider
    // rebuilds on locale/model/OCR-mode switches and disposes the previous
    // extractors (closing their HTTP clients), while this service must stay
    // stable for the container lifetime (#1983).
    pipelineResolver: () => ref.read(contentPipelineProvider),
    idleExecutor: idleExecutor,
    boxOpener: ref.read(bulkIngestionBoxOpenerProvider),
  );
  // Fire-and-forget (#4120): this provider is synchronous, so `init`'s
  // box-open outcome is exposed on the service (`persistenceInitResult`)
  // instead; the upload screen shows a retryable warning on failure.
  service.init();
  BoxOwnerRegistry.register(
    HiveBoxNames.bulkIngestionJobs,
    service,
    service.reloadFromBox,
  );
  ref.onDispose(
    () => BoxOwnerRegistry.unregister(HiveBoxNames.bulkIngestionJobs, service),
  );
  return service;
});

/// Cascades source/topic deletes onto the flashcards, study guides and
/// concept maps generated from them (#1201).
final sourceArtifactServiceProvider = Provider<SourceArtifactService>((ref) {
  return SourceArtifactService(
    flashcardRepo: ref.watch(flashcardRepoProvider),
    studyGuideRepo: ref.watch(studyGuideRepoProvider),
    conceptMapRepo: ref.watch(conceptMapRepoProvider),
    lessonRepo: ref.watch(lessonRepositoryProvider),
  );
});
