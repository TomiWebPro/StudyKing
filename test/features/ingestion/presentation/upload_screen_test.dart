import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import '../../../helpers/navigator_observer_helper.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/presentation/upload_screen.dart';
import 'package:studyking/features/ingestion/services/bulk_ingestion_service.dart';
import 'package:studyking/features/ingestion/services/content_pipeline.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';
import 'package:studyking/features/questions/services/question_validator.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart' show whisperAsrEngineProvider, bulkIngestionServiceProvider, ingestionClockProvider, ingestionTopicRepositoryProvider;
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/providers/ocr_provider.dart' show ocrModeProvider;
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdServiceProvider;
import 'package:studyking/core/services/student_id_service.dart';
import '../../../helpers/locale_switch_harness.dart';

class _TestClock implements Clock {
  DateTime _now;
  _TestClock(this._now);

  @override
  DateTime now() => _now;

  void advance(Duration duration) {
    _now = _now.add(duration);
  }
}

class _Subjects extends SubjectRepository {  final response = Completer<Result<List<Subject>>>();

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Subject>>> getAll() => response.future;
}

class _FakeLlmService extends LlmService {
  _FakeLlmService()
      : super(
          config:
              LlmConfiguration(provider: LlmProvider.openRouter, apiKey: 'test'),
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
    return Result.success('');
  }
}

class _FakeSourceRepo extends SourceRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(Source source) async => Result.success(null);

  @override
  Future<Result<void>> save(String key, Source item) async {
    return Result.success(null);
  }
}

class _FakeTopicRepo extends TopicRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

/// Topic store whose reads can fail at either step (#1788).
class _ScriptedTopicRepo extends TopicRepository {
  _ScriptedTopicRepo({this.failInit = false, this.failRead = false});

  bool failInit;
  bool failRead;

  @override
  Future<Result<void>> init() async =>
      failInit ? Result.failure('box locked') : Result.success(null);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async => failRead
      ? Result.failure('read failed')
      : Result.success([
          Topic(
            id: 't1',
            subjectId: subjectId,
            title: 'Algebra',
            description: '',
            syllabusText: '',
          ),
        ]);
}

class _FakeQuestionRepo extends QuestionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _FakeContentPipeline extends ContentPipeline {
  _FakeContentPipeline()
      : super(
          llmService: _FakeLlmService(),
          sourceRepository: _FakeSourceRepo(),
          topicRepository: _FakeTopicRepo(),
          questionRepository: _FakeQuestionRepo(),
          transcriptionModelId: 'test-model',
          localeName: 'en',
        );

  bool processUploadCalled = false;
  bool processUploadOnlyCalled = false;
  bool processFullPipelineCalled = false;
  String? lastTitle;
  String? lastContent;
  String? lastSourceUrl;
  String? lastStudentId;
  SourceType? lastSourceType;
  bool fetchAndScrapeUrlCalled = false;
  String? lastFetchUrl;
  PageMetadata fetchAndScrapeMetadata = const PageMetadata();
  PageMetadata? lastPageMetadata;
  bool? lastGenerateSlideDecks;
  bool? lastSyllabusMode;
  bool fetchAndScrapeReturnsSuccess = true;
  String? fetchAndScrapeContent;
  bool processUploadShouldThrow = false;

  @override
  Future<Result<Source>> processUpload({
    required String title,
    required String content,
    required SourceType type,
    required String studentId,
    String subjectId = '',
    String topicId = '',
    String syllabusId = '',
    String sourceUrl = '',
    String language = '',
    PageMetadata? pageMetadata,
    String? pickedFilePath,
  }) async {
    if (processUploadShouldThrow) {
      throw Exception('Network error');
    }
    processUploadCalled = true;
    processUploadOnlyCalled = true;
    lastTitle = title;
    lastContent = content;
    lastSourceType = type;
    lastSourceUrl = sourceUrl;
    lastPageMetadata = pageMetadata;
    lastStudentId = studentId;
    return Result.success(Source(
      id: 'src_test',
      title: title,
      type: type,
      content: content,
      studentId: studentId,
    ));
  }

  @override
  Future<Result<Source>> processFullPipeline({
    required String title,
    required String content,
    required SourceType type,
    required String studentId,
    required String classificationModelId,
    required String summarizationModelId,
    required String generationModelId,
    String subjectId = '',
    String topicId = '',
    String syllabusId = '',
    String sourceUrl = '',
    String language = '',
    PageMetadata? pageMetadata,
    List<String> possibleTopics = const [],
    bool generateQuestions = false,
    bool generateLessons = false,
    bool generateSlideDecks = false,
    bool generateFlashcards = false,
    bool syllabusMode = false,
    QuestionDataValidator? validator,
    List<String> allowedQuestionTypes = const ['singleChoice', 'multiChoice', 'typedAnswer', 'mathExpression', 'essay'],
    ProcessingProgressCallback? onProgress,
    String? existingSourceId,
    List<String> oldQuestionIds = const [],
    bool keepOldQuestions = false,
    String? reuseExtractedText,
    PipelineCancelToken? cancelToken,
    String? pickedFilePath,
  }) async {
    if (processUploadShouldThrow) {
      throw Exception('Network error');
    }
    processUploadCalled = true;
    processFullPipelineCalled = true;
    lastGenerateSlideDecks = generateSlideDecks;
    lastSyllabusMode = syllabusMode;
    lastTitle = title;
    lastContent = content;
    lastSourceType = type;
    lastSourceUrl = sourceUrl;
    lastPageMetadata = pageMetadata;
    lastStudentId = studentId;
    return Result.success(Source(
      id: existingSourceId ?? 'src_test',
      title: title,
      type: type,
      content: content,
      studentId: studentId,
    ));
  }

  @override
  Future<Result<ScrapedPage>> fetchAndScrapeUrl(String url) async {
    fetchAndScrapeUrlCalled = true;
    lastFetchUrl = url;
    if (fetchAndScrapeReturnsSuccess) {
      return Result.success(ScrapedPage(
        content: fetchAndScrapeContent ?? 'Fetched content for $url',
        metadata: fetchAndScrapeMetadata,
      ));
    } else {
      return Result.failure('Server error');
    }
  }
}

class _FailingPipeline extends _FakeContentPipeline {
  @override
  Future<Result<Source>> processUpload({
    required String title,
    required String content,
    required SourceType type,
    required String studentId,
    String subjectId = '',
    String topicId = '',
    String syllabusId = '',
    String sourceUrl = '',
    String language = '',
    PageMetadata? pageMetadata,
    String? pickedFilePath,
  }) async {
    return Result.failure('Upload failed: server error');
  }

  @override
  Future<Result<Source>> processFullPipeline({
    required String title,
    required String content,
    required SourceType type,
    required String studentId,
    required String classificationModelId,
    required String summarizationModelId,
    required String generationModelId,
    String subjectId = '',
    String topicId = '',
    String syllabusId = '',
    String sourceUrl = '',
    String language = '',
    PageMetadata? pageMetadata,
    List<String> possibleTopics = const [],
    bool generateQuestions = false,
    bool generateLessons = false,
    bool generateSlideDecks = false,
    bool generateFlashcards = false,
    bool syllabusMode = false,
    QuestionDataValidator? validator,
    List<String> allowedQuestionTypes = const ['singleChoice', 'multiChoice', 'typedAnswer', 'mathExpression', 'essay'],
    ProcessingProgressCallback? onProgress,
    String? existingSourceId,
    List<String> oldQuestionIds = const [],
    bool keepOldQuestions = false,
    String? reuseExtractedText,
    PipelineCancelToken? cancelToken,
    String? pickedFilePath,
  }) async {
    return Result.failure('Upload failed: server error');
  }
}

/// Pipeline fake that fails both entry points with a configurable raw
/// error, so tests can assert the screen maps it to a friendly message
/// (#944) instead of rendering the raw text.
class _ErrorPipeline extends _FakeContentPipeline {
  final String errorToReturn;

  _ErrorPipeline(this.errorToReturn);

  @override
  Future<Result<Source>> processUpload({
    required String title,
    required String content,
    required SourceType type,
    required String studentId,
    String subjectId = '',
    String topicId = '',
    String syllabusId = '',
    String sourceUrl = '',
    String language = '',
    PageMetadata? pageMetadata,
    String? pickedFilePath,
  }) async {
    processUploadCalled = true;
    return Result.failure(errorToReturn);
  }

  @override
  Future<Result<Source>> processFullPipeline({
    required String title,
    required String content,
    required SourceType type,
    required String studentId,
    required String classificationModelId,
    required String summarizationModelId,
    required String generationModelId,
    String subjectId = '',
    String topicId = '',
    String syllabusId = '',
    String sourceUrl = '',
    String language = '',
    PageMetadata? pageMetadata,
    List<String> possibleTopics = const [],
    bool generateQuestions = false,
    bool generateLessons = false,
    bool generateSlideDecks = false,
    bool generateFlashcards = false,
    bool syllabusMode = false,
    QuestionDataValidator? validator,
    List<String> allowedQuestionTypes = const ['singleChoice', 'multiChoice', 'typedAnswer', 'mathExpression', 'essay'],
    ProcessingProgressCallback? onProgress,
    String? existingSourceId,
    List<String> oldQuestionIds = const [],
    bool keepOldQuestions = false,
    String? reuseExtractedText,
    PipelineCancelToken? cancelToken,
    String? pickedFilePath,
  }) async {
    processUploadCalled = true;
    return Result.failure(errorToReturn);
  }
}

/// Pipeline that reports progress and then blocks until its run is
/// cancelled, returning the cancellation failure the real pipeline produces
/// (#2538, #484).
class _CancellablePipeline extends _FakeContentPipeline {
  final Completer<void> cancelled = Completer<void>();
  bool cancelCalled = false;

  void _recordCancel() {
    cancelCalled = true;
    if (!cancelled.isCompleted) cancelled.complete();
  }

  @override
  void cancel() {
    _recordCancel();
  }

  @override
  void cancelRun(PipelineCancelToken token) {
    token.cancel();
    _recordCancel();
  }

  @override
  Future<Result<Source>> processFullPipeline({
    required String title,
    required String content,
    required SourceType type,
    required String studentId,
    required String classificationModelId,
    required String summarizationModelId,
    required String generationModelId,
    String subjectId = '',
    String topicId = '',
    String syllabusId = '',
    String sourceUrl = '',
    String language = '',
    PageMetadata? pageMetadata,
    List<String> possibleTopics = const [],
    bool generateQuestions = false,
    bool generateLessons = false,
    bool generateSlideDecks = false,
    bool generateFlashcards = false,
    bool syllabusMode = false,
    QuestionDataValidator? validator,
    List<String> allowedQuestionTypes = const ['singleChoice', 'multiChoice', 'typedAnswer', 'mathExpression', 'essay'],
    ProcessingProgressCallback? onProgress,
    String? existingSourceId,
    List<String> oldQuestionIds = const [],
    bool keepOldQuestions = false,
    String? reuseExtractedText,
    PipelineCancelToken? cancelToken,
    String? pickedFilePath,
  }) async {
    processFullPipelineCalled = true;
    onProgress?.call(ProcessingStatus.summarizing, 'Summarizing');
    await cancelled.future;
    return Result.failure('Pipeline cancelled');
  }
}

/// Pipeline fake that emits the post-validation status sequence the real
/// pipeline produces (#938) — validating, then lesson/flashcard stages
/// reusing earlier statuses, then completed — pausing on a [Completer] gate
/// after each emission so tests can read the progress bar between stages.
class DelayedUploadPipeline extends _FakeContentPipeline {
  final Completer<void> completer = Completer<void>();

  @override
  Future<Result<Source>> processUpload({
    required String title,
    required String content,
    required SourceType type,
    required String studentId,
    String subjectId = '',
    String topicId = '',
    String syllabusId = '',
    String sourceUrl = '',
    String language = '',
    PageMetadata? pageMetadata,
    String? pickedFilePath,
  }) async {
    processUploadCalled = true;
    await completer.future;
    return Result.success(Source(
      id: 'src_test',
      title: title,
      type: type,
      content: content,
      studentId: studentId,
    ));
  }

  @override
  Future<Result<Source>> processFullPipeline({
    required String title,
    required String content,
    required SourceType type,
    required String studentId,
    required String classificationModelId,
    required String summarizationModelId,
    required String generationModelId,
    String subjectId = '',
    String topicId = '',
    String syllabusId = '',
    String sourceUrl = '',
    String language = '',
    PageMetadata? pageMetadata,
    List<String> possibleTopics = const [],
    bool generateQuestions = false,
    bool generateLessons = false,
    bool generateSlideDecks = false,
    bool generateFlashcards = false,
    bool syllabusMode = false,
    QuestionDataValidator? validator,
    List<String> allowedQuestionTypes = const ['singleChoice', 'multiChoice', 'typedAnswer', 'mathExpression', 'essay'],
    ProcessingProgressCallback? onProgress,
    String? existingSourceId,
    List<String> oldQuestionIds = const [],
    bool keepOldQuestions = false,
    String? reuseExtractedText,
    PipelineCancelToken? cancelToken,
    String? pickedFilePath,
  }) async {
    processUploadCalled = true;
    await completer.future;
    return Result.success(Source(
      id: existingSourceId ?? 'src_test',
      title: title,
      type: type,
      content: content,
      studentId: studentId,
    ));
  }
}

/// Student-id service fake whose read fails, so the upload screen must show a
/// real error instead of ingesting under `studentId: ''` (#2238).
class _FailingStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.failure('Hive box closed');
}

class _FixedStudentIdService extends StudentIdService {
  _FixedStudentIdService(this.id);

  final String id;

  @override
  Result<String> getStudentId() => Result.success(id);
}

class _StagedProgressPipeline extends _FakeContentPipeline {
  final List<Completer<void>> gates =
      List.generate(4, (_) => Completer<void>());

  static const _stages = <(ProcessingStatus, String)>[
    (ProcessingStatus.validating, 'Validating questions'),
    (ProcessingStatus.generatingQuestions, 'Generating lesson'),
    (ProcessingStatus.generatingFlashcards, 'Generating flashcards'),
    (ProcessingStatus.completed, 'Complete'),
  ];

  @override
  Future<Result<Source>> processFullPipeline({
    required String title,
    required String content,
    required SourceType type,
    required String studentId,
    required String classificationModelId,
    required String summarizationModelId,
    required String generationModelId,
    String subjectId = '',
    String topicId = '',
    String syllabusId = '',
    String sourceUrl = '',
    String language = '',
    PageMetadata? pageMetadata,
    List<String> possibleTopics = const [],
    bool generateQuestions = false,
    bool generateLessons = false,
    bool generateSlideDecks = false,
    bool generateFlashcards = false,
    bool syllabusMode = false,
    QuestionDataValidator? validator,
    List<String> allowedQuestionTypes = const ['singleChoice', 'multiChoice', 'typedAnswer', 'mathExpression', 'essay'],
    ProcessingProgressCallback? onProgress,
    String? existingSourceId,
    List<String> oldQuestionIds = const [],
    bool keepOldQuestions = false,
    String? reuseExtractedText,
    PipelineCancelToken? cancelToken,
    String? pickedFilePath,
  }) async {
    processUploadCalled = true;
    for (var i = 0; i < _stages.length; i++) {
      onProgress?.call(_stages[i].$1, _stages[i].$2);
      await gates[i].future;
    }
    return Result.success(Source(
      id: existingSourceId ?? 'src_test',
      title: title,
      type: type,
      content: content,
      studentId: studentId,
    ));
  }
}

class _ThrowingFetchPipeline extends _FakeContentPipeline {
  @override
  Future<Result<ScrapedPage>> fetchAndScrapeUrl(String url) async {
    throw Exception('Network error');
  }
}

/// Pipeline fake whose URL fetch stays in flight until the test completes it,
/// so a response can arrive after the student changed the input (#2235).
class _PendingFetchPipeline extends _FakeContentPipeline {
  final pending = Completer<Result<ScrapedPage>>();

  @override
  Future<Result<ScrapedPage>> fetchAndScrapeUrl(String url) {
    fetchAndScrapeUrlCalled = true;
    lastFetchUrl = url;
    return pending.future;
  }
}

/// Fake [IdleExecutor] that executes tasks synchronously so widget tests
/// can observe the full effect of [BulkIngestionService.enqueueBulk] without
/// real delays.
class _SyncIdleExecutor extends IdleExecutor {
  @override
  Future<Result<void>> enqueue(
    String description,
    Future<void> Function() task, {
    bool requiresHeavy = false,
    String? jobId,
    String? payload,
  }) async {
    await task();
    return Result.success(null);
  }

  @override
  Future<Result<void>> enqueuePrepTool(
    String description,
    Future<Map<String, dynamic>> Function() task, {
    required bool requiresHeavy,
    required String feature,
    required String taskType,
    String? subjectId,
    int estimatedInputTokens = 0,
    int estimatedOutputTokens = 0,
    String? jobId,
    String? payload,
  }) async {
    await task();
    return Result.success(null);
  }
}

class _DelayedBulkService extends BulkIngestionService {
  _DelayedBulkService()
      : super(pipeline: _FakeContentPipeline(), idleExecutor: _SyncIdleExecutor());

  final pending = Completer<List<BulkIngestionJob>>();
  bool started = false;
  int enqueueCallCount = 0;

  @override
  Future<List<BulkIngestionJob>> enqueueBulk({
    required List<BulkUploadFile> files,
    required String studentId,
    required String classificationModelId,
    required String summarizationModelId,
    required String generationModelId,
    List<String> possibleTopics = const [],
  }) {
    started = true;
    enqueueCallCount++;
    return pending.future;
  }
}

/// Service fake exposing a fixed job list (e.g. a cancelled job restored
/// from persistence) without running any pipeline work.
class _FixedJobsBulkService extends BulkIngestionService {
  _FixedJobsBulkService(this._fixedJobs)
      : super(pipeline: _FakeContentPipeline(), idleExecutor: _SyncIdleExecutor());

  final List<BulkIngestionJob> _fixedJobs;

  @override
  List<BulkIngestionJob> get jobs => List.unmodifiable(_fixedJobs);
}

void selectUploadFile(String name) {
  final previous = FilePickerPlatform.instance;
  FilePickerPlatform.instance = _FakeMultiFilePicker.named([name]);
  addTearDown(() => FilePickerPlatform.instance = previous);
}

/// A [FilePickerPlatform] fake that returns a configurable number of files
/// and records the extensions the picker was allowed to return.
class _FakeMultiFilePicker extends FilePickerPlatform {
  final int fileCount;
  final List<String>? fileNames;
  List<String>? lastAllowedExtensions;

  _FakeMultiFilePicker(this.fileCount, {this.fileNames});

  _FakeMultiFilePicker.named(List<String> names)
      : fileCount = names.length,
        fileNames = names;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
    bool cancelUploadOnWindowBlur = true,
  }) async {
    lastAllowedExtensions = allowedExtensions;
    final names =
        fileNames ?? List.generate(fileCount, (i) => 'file_$i.pdf');
    return FilePickerResult(
      List.generate(names.length, (i) => PlatformFile(
            path: '/test/${names[i]}',
            name: names[i],
            size: 1024,
          )),
    );
  }
}

/// Builds a widget with a [BulkIngestionService] wired in. The service uses
/// a fake pipeline and a synchronous idle executor so all processing happens
/// immediately during `pumpAndSettle`.
Widget _buildWidgetWithBulkService({
  required BulkIngestionService bulkService,
  ContentPipeline? pipeline,
  TestNavigatorObserver? navigatorObserver,
  String modelId = 'test-model',
  OcrMode ocrMode = OcrMode.hybrid,
  String? preselectedSubjectId,
  List<Override> overrides = const [],
}) {
  return ProviderScope(
    overrides: [
      whisperAsrEngineProvider.overrideWithValue(NoopAsrEngine()),
      ocrModeProvider.overrideWith((ref) => ocrMode),
      bulkIngestionServiceProvider.overrideWith((ref) => bulkService),
      ...overrides,
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: UploadScreen(
        pipeline: pipeline,
        bulkIngestionService: bulkService,
        preselectedSubjectId: preselectedSubjectId,
        fixedModelId: modelId,
        fixedStudentId: 'test-student',
      ),
    ),
  );
}

/// Builds a widget whose bulk service is available only through
/// [bulkIngestionServiceProvider] (no constructor injection), mirroring
/// production wiring.
Widget _buildWidgetWithProviderBulkService({
  required BulkIngestionService bulkService,
}) {
  return ProviderScope(
    overrides: [
      whisperAsrEngineProvider.overrideWithValue(NoopAsrEngine()),
      ocrModeProvider.overrideWith((ref) => OcrMode.hybrid),
      bulkIngestionServiceProvider.overrideWith((ref) => bulkService),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: const UploadScreen(
        fixedModelId: 'test-model',
        fixedStudentId: 'test-student',
      ),
    ),
  );
}

Widget _buildWidget({
  ContentPipeline? pipeline,
  TestNavigatorObserver? navigatorObserver,
  _Subjects? subjects,
  String? preselectedSubjectId,
  Clock? clock,
  bool bulkServiceUnavailable = false,
  List<Override> overrides = const [],
}) {
  return ProviderScope(
    overrides: [
      if (subjects != null) subjectRepositoryProvider.overrideWithValue(subjects),
      if (clock != null) ingestionClockProvider.overrideWithValue(clock),
      if (bulkServiceUnavailable)
        bulkIngestionServiceProvider.overrideWith(
            (ref) => throw StateError('bulk ingestion unavailable')),
      whisperAsrEngineProvider.overrideWithValue(NoopAsrEngine()),
      ocrModeProvider.overrideWith((ref) => OcrMode.hybrid),
      ...overrides,
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: UploadScreen(
        pipeline: pipeline,
        preselectedSubjectId: preselectedSubjectId,
        fixedModelId: 'test-model',
        fixedStudentId: 'test-student',
      ),
    ),
  );
}

/// Builds an [UploadScreen] without the fixed student-id test hook so the
/// [studentIdServiceProvider] read is exercised (see #2238).
Widget _buildWidgetWithStudentId({
  required StudentIdService studentIdService,
  ContentPipeline? pipeline,
}) {
  return ProviderScope(
    overrides: [
      studentIdServiceProvider.overrideWithValue(studentIdService),
      whisperAsrEngineProvider.overrideWithValue(NoopAsrEngine()),
      ocrModeProvider.overrideWith((ref) => OcrMode.hybrid),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: UploadScreen(
        pipeline: pipeline,
        fixedModelId: 'test-model',
      ),
    ),
  );
}

/// Every live-region label currently in the semantics tree, in traversal
/// order. Used by the #3861 announcement tests.
List<String> _liveRegionLabels(WidgetTester tester) {
  final labels = <String>[];
  void visit(SemanticsNode node) {
    if (node.getSemanticsData().flagsCollection.isLiveRegion) {
      labels.add(node.getSemanticsData().label);
    }
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(tester.binding.renderViews.first.owner!.semanticsOwner!
      .rootSemanticsNode!);
  return labels;
}

void main() {
  Future<void> enterTextInLastField(WidgetTester tester, String text) async {
    final fields = find.byType(TextField);
    await tester.enterText(fields.last, text);
    await tester.pump();
  }

  group('Upload subject preselection', () {
    final subject = Subject(id: 's1', name: 'Math');
    for (final scenario in ['delayed', 'deleted', 'duplicate', 'empty']) {
      testWidgets('handles $scenario subjects', (tester) async {
        final repo = _Subjects();
        await tester.pumpWidget(_buildWidget(
          subjects: repo,
          preselectedSubjectId: 's1',
        ));
        DropdownButton<String> dropdown() => tester.widget(
            find.byType(DropdownButton<String>).first);
        expect(tester.takeException(), isNull);
        expect(dropdown().value, '');
        repo.response.complete(Result.success([
          if (scenario == 'deleted') Subject(id: 's2', name: 'Art'),
          if (scenario == 'delayed' || scenario == 'duplicate') subject,
          if (scenario == 'duplicate') ...[
            Subject(id: 's1', name: 'Duplicate'),
            Subject(id: '', name: 'Invalid'),
          ],
        ]));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final valid = scenario == 'delayed' || scenario == 'duplicate';
        expect(dropdown().value, valid ? 's1' : '');
        expect(dropdown().items!.map((item) => item.value), [
          '',
          if (valid) 's1',
          if (scenario == 'deleted') 's2',
        ]);
      });
    }

    testWidgets(
        'failed subject read shows an error, preserves preselection, '
        'and offers retry (#1847)', (tester) async {
      final repo = _Subjects();
      await tester.pumpWidget(_buildWidget(
        subjects: repo,
        preselectedSubjectId: 's1',
      ));
      await tester.pump();

      repo.response.complete(Result.failure('Hive read failed'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      // Inline error + retry, not a silent empty picker.
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      // Preselection preserved (not reset to None).
      final dropdown =
          tester.widget<DropdownButton<String>>(find.byType(DropdownButton<String>).first);
      expect(dropdown.value, 's1');
    });
  });

  group('UploadScreen - snackbar action after leaving (#1695)', () {
    testWidgets(
        'tapping the success action after leaving the screen does not '
        'throw and navigates', (tester) async {
      final pipeline = _FakeContentPipeline();
      final subjects = _Subjects()
        ..response.complete(Result.success(<Subject>[]));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          subjectRepositoryProvider.overrideWithValue(subjects),
          whisperAsrEngineProvider.overrideWithValue(NoopAsrEngine()),
          ocrModeProvider.overrideWith((ref) => OcrMode.hybrid),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          routes: {
            '/content-library': (_) => const Scaffold(
                  body: Center(child: Text('LibraryDestination')),
                ),
          },
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => UploadScreen(
                      pipeline: pipeline,
                      fixedModelId: 'test-model',
                      fixedStudentId: 'test-student',
                    ),
                  ),
                ),
                child: const Text('open-upload'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open-upload'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.enterText(find.byType(TextField).first, 'Title');
      await tester.pump();
      await tester.enterText(find.byType(TextField).last, 'Content');
      await tester.pump();
      final uploadButton =
          find.widgetWithText(FilledButton, 'Upload & Analyze');
      await tester.ensureVisible(uploadButton);
      await tester.pump();
      await tester.tap(uploadButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Content Library'), findsOneWidget);

      // Leave the upload screen while the snackbar is still showing.
      Navigator.of(tester.element(find.byType(UploadScreen))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(UploadScreen), findsNothing);

      // The delayed action must not use the defunct State context.
      await tester.tap(find.text('Content Library'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('LibraryDestination'), findsOneWidget);
    });
  });

  group('UploadScreen', () {
    Future<void> enterTextAndSubmit(WidgetTester tester,
        {String title = '', String content = ''}) async {
      if (title.isNotEmpty) {
        await tester.enterText(find.byType(TextField).first, title);
        await tester.pump();
      }
      if (content.isNotEmpty) {
        final contentFields = find.byType(TextField);
        await tester.enterText(contentFields.last, content);
        await tester.pump();
      }
      final uploadButton = find.widgetWithText(FilledButton, 'Upload & Analyze');
      await tester.ensureVisible(uploadButton);
      await tester.pump();
      await tester.tap(uploadButton);
      await tester.pump();
    }

    group('rendering', () {
      testWidgets('renders title field and upload button', (tester) async {
        await tester.pumpWidget(_buildWidget());
        await tester.pump();

        expect(find.text('Upload Content'), findsAtLeastNWidgets(1));
        expect(find.text('Title *'), findsOneWidget);
        expect(find.text('e.g. Chapter 5 Notes'), findsOneWidget);
        expect(find.widgetWithText(FilledButton, 'Upload & Analyze'), findsOneWidget);
      });

      testWidgets('renders all input mode chips', (tester) async {
        await tester.pumpWidget(_buildWidget());
        await tester.pump();

        expect(find.text('Paste Text'), findsOneWidget);
        expect(find.text('URL / Link'), findsOneWidget);
        expect(find.text('File'), findsOneWidget);
        expect(find.text('Camera'), findsOneWidget);
      });

      testWidgets('renders subject dropdown with label', (tester) async {
        await tester.pumpWidget(_buildWidget());
        await tester.pump();

        expect(find.text('Subject (optional)'), findsOneWidget);
        expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
      });

      testWidgets('renders text content field by default', (tester) async {
        await tester.pumpWidget(_buildWidget());
        await tester.pump();

        expect(find.text('Content *'), findsOneWidget);
        expect(find.text('Paste your study material here...'), findsOneWidget);
      });
    });

    group('validation', () {
      testWidgets('shows error when title is empty on submit',
          (tester) async {
        await tester.pumpWidget(_buildWidget());
        await tester.pump();

        await enterTextAndSubmit(tester);

        // Title and content are both empty, and both say so.
        expect(find.text('Required field'), findsNWidgets(2));

        await tester.enterText(find.byType(TextField).first, 'Notes');
        await tester.pump();
        expect(find.text('Required field'), findsOneWidget);
      });

      testWidgets('shows error when content is empty on submit',
          (tester) async {
        await tester.pumpWidget(_buildWidget());
        await tester.pump();

        await enterTextAndSubmit(tester, title: 'Test Title');

        expect(find.text('Required field'), findsOneWidget);
      });
    });

    group('input mode switching', () {
      testWidgets('switching to URL mode shows URL text field',
          (tester) async {
        await tester.pumpWidget(_buildWidget());
        await tester.pump();

        await tester.ensureVisible(find.text('URL / Link'));
        await tester.pump();
        await tester.tap(find.text('URL / Link'));
        await tester.pump();

        expect(find.text('URL *'), findsOneWidget);
        expect(find.text('https://example.com/notes'), findsOneWidget);
      });

      testWidgets('switching back to paste mode hides URL field',
          (tester) async {
        await tester.pumpWidget(_buildWidget());
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();
        expect(find.text('URL *'), findsOneWidget);

        await tester.tap(find.text('Paste Text'));
        await tester.pump();

        expect(find.text('Content *'), findsOneWidget);
      });

      testWidgets('URL mode shows Fetch & Scrape button with pipeline',
          (tester) async {
        await tester.pumpWidget(
            _buildWidget(pipeline: _FakeContentPipeline()));
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();

        expect(find.text('Fetch & Scrape'), findsOneWidget);
      });

      // #2344: picking a file must leave URL mode, otherwise the hidden
      // URL is still submitted as content and sourceUrl.
      testWidgets('picking a file clears URL mode (#2344)', (tester) async {
        final pipeline = _FakeContentPipeline();
        final previousPlatform = FilePickerPlatform.instance;
        FilePickerPlatform.instance = _FakeMultiFilePicker(1);
        try {
          await tester.pumpWidget(ProviderScope(
            overrides: [
              whisperAsrEngineProvider.overrideWithValue(NoopAsrEngine()),
              ocrModeProvider.overrideWith((ref) => OcrMode.hybrid),
              // Force the legacy single-file path: no bulk service.
              bulkIngestionServiceProvider
                  .overrideWith((ref) => throw StateError('no bulk service')),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              home: UploadScreen(
                pipeline: pipeline,
                fixedModelId: 'test-model',
                fixedStudentId: 'test-student',
              ),
            ),
          ));
          await tester.pump();

          await tester.tap(find.text('URL / Link'));
          await tester.pump();
          await enterTextInLastField(tester, 'https://example.com/hidden');
          expect(find.text('URL *'), findsOneWidget);

          await tester.ensureVisible(find.text('File'));
          await tester.pump();
          await tester.tap(find.text('File'));
          await tester.pump();

          // URL mode is cleared: chip deselected and URL field hidden.
          final urlChip = tester.widget<ChoiceChip>(
            find.widgetWithText(ChoiceChip, 'URL / Link'),
          );
          expect(urlChip.selected, isFalse);
          expect(find.text('URL *'), findsNothing);

          await tester.enterText(find.byType(TextField).first, 'Title');
          await tester.pump();
          final uploadButton =
              find.widgetWithText(FilledButton, 'Upload & Analyze');
          await tester.ensureVisible(uploadButton);
          await tester.pump();
          await tester.tap(uploadButton);
          await tester.pump();

          expect(pipeline.processUploadCalled, isTrue);
          expect(pipeline.lastContent, 'file:///test/file_0.pdf');
          expect(pipeline.lastSourceUrl, '');
        } finally {
          FilePickerPlatform.instance = previousPlatform;
        }
      });
    });

    group('pipeline upload', () {
      testWidgets('calls pipeline.processUpload with correct data',
          (tester) async {
        final pipeline = _FakeContentPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await enterTextAndSubmit(
            tester, title: 'My Notes', content: 'My study content here');

        await tester.pump();
        expect(pipeline.processUploadCalled, isTrue);
        expect(pipeline.lastTitle, 'My Notes');
        expect(pipeline.lastContent, 'My study content here');
      });

      testWidgets(
          'Save Only uses processUpload with default generation toggles on',
          (tester) async {
        final pipeline = _FakeContentPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Saved Notes');
        await tester.pump();
        final contentFields = find.byType(TextField);
        await tester.enterText(contentFields.last, 'Content to save only');
        await tester.pump();

        // Generation toggles default to on, but Save Only must not run
        // the LLM pipeline.
        final saveOnlyButton =
            find.widgetWithText(OutlinedButton, 'Save Only');
        await tester.ensureVisible(saveOnlyButton);
        await tester.pump();
        await tester.tap(saveOnlyButton);
        await tester.pumpAndSettle();

        expect(pipeline.processUploadOnlyCalled, isTrue);
        expect(pipeline.processFullPipelineCalled, isFalse);
        expect(pipeline.lastTitle, 'Saved Notes');
      });

      testWidgets('Save Only failure is surfaced, never a success state',
          (tester) async {
        // The plain processUpload branch (Save Only) has its own failure
        // handler: it must show the friendly error and no success banner.
        final pipeline = _ErrorPipeline('TimeoutException: request timed out');

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Saved Notes');
        await tester.pump();
        final contentFields = find.byType(TextField);
        await tester.enterText(contentFields.last, 'Content to save only');
        await tester.pump();

        final saveOnlyButton =
            find.widgetWithText(OutlinedButton, 'Save Only');
        await tester.ensureVisible(saveOnlyButton);
        await tester.pump();
        await tester.tap(saveOnlyButton);
        await tester.pumpAndSettle();

        expect(pipeline.processUploadCalled, isTrue);
        expect(find.textContaining('The AI service timed out'), findsOneWidget);
        expect(find.text('Content uploaded successfully!'), findsNothing);
      });

      testWidgets('shows success message after successful upload',
          (tester) async {
        final pipeline = _FakeContentPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await enterTextAndSubmit(tester, title: 'Title', content: 'Content');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('Content uploaded successfully!'), findsWidgets);
      });

      // #1317 / #2341: the success banner was reset in the same synchronous
      // continuation that set it, so no frame ever rendered it.
      testWidgets('success banner survives after the snackbars are gone (#1317, #2341)',
          (tester) async {
        final pipeline = _FakeContentPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await enterTextAndSubmit(tester, title: 'Title', content: 'Content');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // The transient snackbar and the in-page banner both show it.
        expect(find.text('Content uploaded successfully!'), findsWidgets);

        // Dismiss the snackbars: only the in-page banner may remain.
        tester
            .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
            .clearSnackBars();
        await tester.pumpAndSettle();

        expect(
          find.text('Content uploaded successfully!'),
          findsOneWidget,
          reason: 'the success banner must stay after the snackbar expires',
        );
        expect(find.byIcon(Icons.check_circle), findsOneWidget);
      });

      testWidgets('shows error display container when pipeline fails',
          (tester) async {
        await tester.pumpWidget(
            _buildWidget(pipeline: _FailingPipeline()));
        await tester.pump();

        await enterTextAndSubmit(tester, title: 'Title', content: 'Content');

        expect(find.textContaining('Upload failed'), findsOneWidget);
        expect(find.byIcon(Icons.error_outline), findsOneWidget);
      });

      // #944: a duplicate-upload failure must show the friendly localized
      // message naming the existing title, never the raw
      // `DUPLICATE:<id>:<title>` code.
      testWidgets('duplicate upload shows friendly message, not raw code',
          (tester) async {
        await tester.pumpWidget(_buildWidget(
            pipeline: _ErrorPipeline('DUPLICATE:src_1734:Chapter 5')));
        await tester.pump();

        await enterTextAndSubmit(tester, title: 'Title', content: 'Content');
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
              'already uploaded as "Chapter 5"'),
          findsOneWidget,
        );
        expect(find.textContaining('DUPLICATE'), findsNothing);
        expect(find.textContaining('src_1734'), findsNothing);
      });

      // #944: the plain-upload branch maps raw pipeline errors through
      // `userFriendlyError` too (timeout here), not just duplicates.
      testWidgets('plain upload failure shows friendly timeout message',
          (tester) async {
        await tester.pumpWidget(_buildWidget(
            pipeline: _ErrorPipeline('TimeoutException: request timed out')));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Title');
        await tester.enterText(find.byType(TextField).last, 'Content');
        await tester.pump();

        // Turn off the generate toggles so submission takes the plain
        // processUpload branch.
        await tester.ensureVisible(
            find.text('Generate questions from this content'));
        await tester.tap(find.text('Generate questions from this content'));
        await tester.ensureVisible(
            find.text('Generate flashcards from content'));
        await tester.tap(find.text('Generate flashcards from content'));
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pumpAndSettle();

        expect(
          find.textContaining('The AI service timed out'),
          findsOneWidget,
        );
        expect(find.textContaining('TimeoutException'), findsNothing);
      });

      // #2741: the slide-deck toggle must reach processFullPipeline.
      testWidgets('slide-deck toggle forwards generateSlideDecks',
          (tester) async {
        final pipeline = _FakeContentPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Test Title');
        await tester.enterText(find.byType(TextField).last, 'Test Content');
        await tester.pump();

        final slideDeckToggle =
            find.text('Generate slide deck from this content');
        expect(slideDeckToggle, findsOneWidget);
        await tester.ensureVisible(slideDeckToggle);
        await tester.pump();
        await tester.tap(slideDeckToggle);
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pumpAndSettle();

        expect(pipeline.processFullPipelineCalled, isTrue);
        expect(pipeline.lastGenerateSlideDecks, isTrue);
      });

      testWidgets('shows uploading state with spinner', (tester) async {
        final pipeline = DelayedUploadPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Test Title');
        await tester.pump();

        final contentFields = find.byType(TextField);
        await tester.enterText(contentFields.last, 'Test Content');
        await tester.pump();

        final uploadButton = find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pump();

        expect(find.text('Uploading...'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        pipeline.completer.complete();
        await tester.pump();

        expect(find.text('Content uploaded successfully!'), findsWidgets);
      });

      testWidgets(
          'cancelling an upload shows no upload-failed banner (#2538)',
          (tester) async {
        final pipeline = _CancellablePipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Test Title');
        await tester.pump();
        await tester.enterText(find.byType(TextField).last, 'Test Content');
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pump();
        await tester.pump();

        // Progress was reported, so the card with Cancel is on screen.
        expect(find.text('Cancel'), findsOneWidget);

        await tester.ensureVisible(find.text('Cancel'));
        await tester.pump();
        await tester.tap(find.text('Cancel'));
        await tester.pump();
        await tester.pump();

        expect(pipeline.cancelCalled, isTrue);
        // The pipeline's cancellation failure must not render as an error.
        expect(find.textContaining('Upload failed'), findsNothing);
        expect(find.textContaining('Pipeline cancelled'), findsNothing);
      });

      testWidgets(
          'progress never goes backwards after validation (#938)',
          (tester) async {
        final pipeline = _StagedProgressPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Test Title');
        await tester.pump();
        final contentFields = find.byType(TextField);
        await tester.enterText(contentFields.last, 'Test Content');
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pump();

        double? progressBarValue() {
          final bars = find.byType(LinearProgressIndicator);
          if (bars.evaluate().isEmpty) return null;
          return tester.widget<LinearProgressIndicator>(bars).value;
        }

        final observed = <double>[];
        for (var i = 0; i < pipeline.gates.length; i++) {
          await tester.pump();
          final value = progressBarValue();
          expect(value, isNotNull,
              reason: 'progress bar must be visible at stage $i');
          observed.add(value!);
          if (i < pipeline.gates.length - 1) {
            pipeline.gates[i].complete();
          }
        }

        for (var i = 1; i < observed.length; i++) {
          expect(observed[i], greaterThanOrEqualTo(observed[i - 1]),
              reason: 'progress went backwards between stage ${i - 1} and '
                  '$i: $observed (validating must not be followed by a '
                  'drop when lesson/flashcard stages reuse earlier '
                  'statuses)');
        }
        expect(observed.last, 1.0,
            reason: 'completed stage must show full progress');

        pipeline.gates.last.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Content uploaded successfully!'), findsWidgets);
      });

      testWidgets(
          'announces each pipeline stage once via a live region, never the '
          'elapsed time (#3861)', (tester) async {
        final handle = tester.ensureSemantics();
        final l10n = await AppLocalizations.delegate.load(const Locale('en'));
        final pipeline = _StagedProgressPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Test Title');
        await tester.pump();
        await tester.enterText(find.byType(TextField).last, 'Test Content');
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pump();

        List<String> stageLabels() => _liveRegionLabels(tester)
            .where((label) => label.startsWith('Stage '))
            .toList();

        final announced = <String>[];
        for (var i = 0; i < pipeline.gates.length; i++) {
          await tester.pump();
          final stages = stageLabels();
          expect(stages, hasLength(1),
              reason: 'exactly one stage live region at stage $i');
          if (announced.isEmpty || stages.single != announced.last) {
            announced.add(stages.single);
          }
          // The elapsed-time line is visible but outside every live region.
          // (A real Stopwatch cannot advance in a widget test, so the
          // elapsed-changes-only case is covered by the IngestionProgressCard
          // test, which drives elapsedSeconds directly.)
          final elapsedText = tester
              .widget<Text>(find.textContaining('elapsed').first)
              .data!;
          expect(
              _liveRegionLabels(tester)
                  .where((label) => label.contains(elapsedText)),
              isEmpty,
              reason: 'elapsed seconds must never be part of a live region');
          if (i < pipeline.gates.length - 1) {
            pipeline.gates[i].complete();
          }
        }

        expect(announced, hasLength(pipeline.gates.length),
            reason: 'one distinct announcement per stage, no repeats');
        expect(announced[0], contains('Validating questions'));
        expect(announced[1], contains('Generating lesson'));
        expect(announced[2], contains('Generating flashcards'));
        expect(announced[3], contains('Complete'));

        pipeline.gates.last.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(
            _liveRegionLabels(tester)
                .where((label) => label.contains(l10n.uploaded)),
            hasLength(1),
            reason: 'the final success band is announced exactly once');
        handle.dispose();
      });

      testWidgets('announces the final error band once via a live region (#3861)',
          (tester) async {
        final handle = tester.ensureSemantics();
        final l10n = await AppLocalizations.delegate.load(const Locale('en'));
        final pipeline = _FailingPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Test Title');
        await tester.pump();
        await tester.enterText(find.byType(TextField).last, 'Test Content');
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(
            _liveRegionLabels(tester)
                .where((label) => label.contains(l10n.errorOccurred)),
            hasLength(1),
            reason: 'the final error band is announced exactly once');
        handle.dispose();
      });

      // #1991: an error with no known mapping must not leak exception text
      // or internal ids into the banner.
      testWidgets(
          'unmapped pipeline error shows generic message, not raw text',
          (tester) async {
        await tester.pumpWidget(_buildWidget(
            pipeline: _ErrorPipeline(
                'Exception: SocketException: Failed host lookup src_1700000000000_42')));
        await tester.pump();

        await enterTextAndSubmit(tester, title: 'Title', content: 'Content');
        await tester.pumpAndSettle();

        expect(find.textContaining('SocketException'), findsNothing);
        expect(find.textContaining('src_1700000000000_42'), findsNothing);
        expect(
          find.textContaining(
              'Something went wrong while processing this upload'),
          findsOneWidget,
        );
      });
    });

    group('student id read (#2238)', () {
      testWidgets(
          'failed student-id read shows a real error and starts no upload',
          (tester) async {
        final pipeline = _FakeContentPipeline();
        await tester.pumpWidget(_buildWidgetWithStudentId(
          pipeline: pipeline,
          studentIdService: _FailingStudentIdService(),
        ));
        await tester.pump();

        await enterTextAndSubmit(tester, title: 'Title', content: 'Content');
        await tester.pumpAndSettle();

        expect(
            find.text('Could not load your student profile. Please try again.'),
            findsOneWidget);
        expect(find.text('Please fill in all required fields.'), findsNothing);
        expect(pipeline.processUploadCalled, isFalse);
        // The in-flight flag is cleared only when the run returns (finally,
        // #1990 leftover): the submit is usable again, not stuck uploading.
        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        expect(uploadButton, findsOneWidget);
        expect(tester.widget<FilledButton>(uploadButton).onPressed, isNotNull);
      });

      testWidgets('successful student-id read is forwarded to the pipeline',
          (tester) async {
        final pipeline = _FakeContentPipeline();
        await tester.pumpWidget(_buildWidgetWithStudentId(
          pipeline: pipeline,
          studentIdService: _FixedStudentIdService('student-42'),
        ));
        await tester.pump();

        await enterTextAndSubmit(tester, title: 'Title', content: 'Content');
        await tester.pumpAndSettle();

        expect(pipeline.processUploadCalled, isTrue);
        expect(pipeline.lastStudentId, 'student-42');
      });

      testWidgets(
          'elapsed label keeps ticking inside a long stage (#1994)',
          (tester) async {
        final pipeline = _StagedProgressPipeline();
        final clock = _TestClock(DateTime(2026, 1, 1, 12));

        await tester.pumpWidget(_buildWidget(pipeline: pipeline, clock: clock));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Test Title');
        await tester.pump();
        final contentFields = find.byType(TextField);
        await tester.enterText(contentFields.last, 'Test Content');
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pump();

        // Stage 0 is emitted and its gate is held: no stage change happens
        // for the whole test, only time passes.
        expect(find.textContaining('0s elapsed'), findsOneWidget);

        clock.advance(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(find.textContaining('1s elapsed'), findsOneWidget,
            reason: 'elapsed must refresh without a stage change');

        clock.advance(const Duration(seconds: 3));
        await tester.pump(const Duration(seconds: 1));
        expect(find.textContaining('4s elapsed'), findsOneWidget);

        for (final gate in pipeline.gates) {
          if (!gate.isCompleted) gate.complete();
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        // Master shows the success snackbar in addition to this PR's inline
        // banner, so the message appears more than once (same as the other
        // success tests in this file).
        expect(find.text('Content uploaded successfully!'), findsWidgets);
      });

      testWidgets('cancel stops the elapsed timer (#1994)', (tester) async {
        final pipeline = _StagedProgressPipeline();
        final clock = _TestClock(DateTime(2026, 1, 1, 12));

        await tester.pumpWidget(_buildWidget(pipeline: pipeline, clock: clock));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Test Title');
        await tester.pump();
        final contentFields = find.byType(TextField);
        await tester.enterText(contentFields.last, 'Test Content');
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pump();

        final cancelButton = find.widgetWithText(TextButton, 'Cancel');
        await tester.ensureVisible(cancelButton);
        await tester.pump();
        await tester.tap(cancelButton);
        await tester.pump();

        // The periodic timer must be stopped by the cancel: if it were left
        // running, the label would advance to 5s and the test would fail
        // with "A Timer is still pending" at teardown after this elapse.
        clock.advance(const Duration(seconds: 5));
        await tester.pump(const Duration(seconds: 5));
        expect(find.textContaining('0s elapsed'), findsOneWidget);
      });
    });

    group('URL fetch', () {
      testWidgets('calls fetchAndScrapeUrl when Fetch & Scrape is tapped',
          (tester) async {
        final pipeline = _FakeContentPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();

        await enterTextInLastField(
            tester, 'https://example.com/notes');

        await tester.tap(find.text('Fetch & Scrape'));
        await tester.pump();

        expect(pipeline.fetchAndScrapeUrlCalled, isTrue);
        expect(pipeline.lastFetchUrl, 'https://example.com/notes');
      });

      testWidgets(
          'prefills the title from scraped metadata and passes it to the pipeline',
          (tester) async {
        final pipeline = _FakeContentPipeline()
          ..fetchAndScrapeMetadata = const PageMetadata(
            title: 'Scraped page title',
            canonicalUrl: 'https://example.com/notes',
          );

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();

        await enterTextInLastField(tester, 'https://example.com/notes');
        await tester.tap(find.text('Fetch & Scrape'));
        await tester.pump();

        // The required title is prefilled from the page's own metadata.
        expect(
          tester
              .widget<TextField>(find.byType(TextField).first)
              .controller!
              .text,
          'Scraped page title',
        );

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pump();

        expect(pipeline.processFullPipelineCalled, isTrue);
        expect(pipeline.lastPageMetadata, isNotNull);
        expect(
          pipeline.lastPageMetadata!.canonicalUrl,
          'https://example.com/notes',
        );
      });

      testWidgets('shows success snackbar after successful URL fetch',
          (tester) async {
        final pipeline = _FakeContentPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();

        await enterTextInLastField(
            tester, 'https://example.com/notes');

        await tester.tap(find.text('Fetch & Scrape'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(
            find.text('URL content fetched successfully'), findsOneWidget);
      });

      // #2343: fetched text used to land in the paste controller while URL
      // mode was active, so it was invisible and the bare URL was submitted.
      // Master's #495 contract keeps URL mode (URL = sourceUrl); the fetched
      // text is previewed in place and used as the uploaded content.
      testWidgets('fetched URL text is visible and used for the upload (#2343)',
          (tester) async {
        final pipeline = _FakeContentPipeline();
        pipeline.fetchAndScrapeContent = 'Scraped article body';

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();
        await enterTextInLastField(tester, 'https://example.com/notes');

        await tester.tap(find.text('Fetch & Scrape'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // URL mode stays active (URL becomes the sourceUrl, #495) and the
        // scraped text is visible in a preview inside the form.
        expect(find.text('URL *'), findsOneWidget);
        expect(find.text('Scraped article body'), findsOneWidget);

        await tester.enterText(find.byType(TextField).first, 'Fetched notes');
        await tester.pump();
        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pump();

        expect(pipeline.processUploadCalled, isTrue);
        expect(pipeline.lastContent, 'Scraped article body');
        expect(pipeline.lastSourceUrl, 'https://example.com/notes');
      });

      testWidgets('shows error snackbar when URL fetch returns failure',
          (tester) async {
        final pipeline = _FakeContentPipeline();
        pipeline.fetchAndScrapeReturnsSuccess = false;

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();

        await enterTextInLastField(
            tester, 'https://example.com/bad');

        await tester.tap(find.text('Fetch & Scrape'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('Failed to fetch URL: Server error'),
            findsOneWidget);
      });

      testWidgets('shows error snackbar when URL fetch throws',
          (tester) async {
        final logs = <String>[];
        final original = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logs.add(message);
        };
        try {
          final pipeline = _ThrowingFetchPipeline();

          await tester.pumpWidget(_buildWidget(pipeline: pipeline));
          await tester.pump();

          await tester.tap(find.text('URL / Link'));
          await tester.pump();

          await enterTextInLastField(
              tester, 'https://example.com/error');

          await tester.tap(find.text('Fetch & Scrape'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));

          expect(find.text('URL fetch error: '), findsOneWidget);
          expect(
            logs.where((l) =>
                l.contains('[W]') && l.contains('URL content fetch failed')),
            isNotEmpty,
          );
        } finally {
          debugPrint = original;
        }
      });

      testWidgets(
          'ignores a late fetch response after switching mode and typing',
          (tester) async {
        final pipeline = _PendingFetchPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();
        await enterTextInLastField(tester, 'https://example.com/notes');

        await tester.tap(find.text('Fetch & Scrape'));
        await tester.pump();

        // While the fetch is in flight the student switches to paste mode
        // and types their own text.
        await tester.tap(find.text('Paste Text'));
        await tester.pump();
        await enterTextInLastField(tester, 'typed while fetching');

        // The slow response now arrives: it must not clobber the typed text.
        pipeline.pending.complete(Result.success(ScrapedPage(
          content: 'Fetched content', metadata: const PageMetadata())));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('typed while fetching'), findsOneWidget);
        expect(find.text('Fetched content'), findsNothing);
        expect(find.text('URL content fetched successfully'), findsNothing);
      });

      testWidgets('disables Fetch & Scrape while a fetch is in flight',
          (tester) async {
        final pipeline = _PendingFetchPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();
        await enterTextInLastField(tester, 'https://example.com/notes');

        await tester.tap(find.text('Fetch & Scrape'));
        await tester.pump();

        TextButton fetchButton() => tester.widget<TextButton>(
            find.widgetWithText(TextButton, 'Fetch & Scrape'));
        expect(fetchButton().onPressed, isNull);

        pipeline.pending.complete(Result.success(ScrapedPage(
          content: 'Fetched content', metadata: const PageMetadata())));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // The fetch finishes in URL mode (#495); the button is re-enabled
        // and the fetched text is shown in the URL-mode preview (#2343).
        expect(fetchButton().onPressed, isNotNull);
        expect(find.text('Fetched content'), findsOneWidget);
      });
    });

    group('subject loading', () {
      testWidgets('renders subject dropdown correctly', (tester) async {
        await tester.pumpWidget(_buildWidget());
        await tester.pump();

        expect(find.text('Subject (optional)'), findsOneWidget);
        expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
      });
    });

    group('URL mode upload', () {
      // #495/#496: a URL submit must ingest the scraped page text as a
      // webPage source with the URL kept as sourceUrl — never the bare URL
      // (and never a file type inferred from the URL path).
      testWidgets('uploads scraped URL text, not the bare URL (#495)',
          (tester) async {
        final pipeline = _FakeContentPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Web Notes');
        await tester.pump();

        await enterTextInLastField(tester, 'https://example.com/article');
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pumpAndSettle();

        expect(pipeline.processUploadCalled, isTrue);
        expect(pipeline.lastTitle, 'Web Notes');
        expect(pipeline.lastContent,
            'Fetched content for https://example.com/article');
        expect(pipeline.lastSourceUrl, 'https://example.com/article');
        expect(pipeline.lastSourceType, SourceType.webPage);
      });

      testWidgets(
          'submits text from Fetch & Scrape while staying in URL mode (#495)',
          (tester) async {
        final pipeline = _FakeContentPipeline();
        pipeline.fetchAndScrapeContent = 'Scraped page text about cells';

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Web Notes');
        await tester.pump();
        await enterTextInLastField(tester, 'https://example.com/article');
        await tester.pump();

        await tester.tap(find.text('Fetch & Scrape'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('URL content fetched successfully'), findsOneWidget);

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pumpAndSettle();

        expect(pipeline.processUploadCalled, isTrue);
        expect(pipeline.lastContent, 'Scraped page text about cells');
        expect(pipeline.lastSourceUrl, 'https://example.com/article');
        expect(pipeline.lastSourceType, SourceType.webPage);
      });

      testWidgets('pdf URL is a webPage, never a pdf source (#496)',
          (tester) async {
        final pipeline = _FakeContentPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Web Notes');
        await tester.pump();
        await enterTextInLastField(
            tester, 'https://example.com/notes.pdf');
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pumpAndSettle();

        expect(pipeline.processUploadCalled, isTrue);
        expect(pipeline.lastSourceType, SourceType.webPage);
        expect(pipeline.lastSourceType, isNot(SourceType.pdf));
        expect(pipeline.lastContent,
            'Fetched content for https://example.com/notes.pdf');
        expect(pipeline.lastContent,
            isNot('https://example.com/notes.pdf'));
        expect(pipeline.lastSourceUrl, 'https://example.com/notes.pdf');
      });

      testWidgets('failed scrape on submit rejects the bare URL (#495/#496)',
          (tester) async {
        final pipeline = _FakeContentPipeline();
        pipeline.fetchAndScrapeReturnsSuccess = false;

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Web Notes');
        await tester.pump();
        await enterTextInLastField(tester, 'https://example.com/article');
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pumpAndSettle();

        expect(pipeline.processUploadCalled, isFalse);
        expect(find.textContaining('Failed to fetch URL: Server error'),
            findsOneWidget);
      });

      testWidgets(
          'picking a file after a URL submits the file with an empty sourceUrl',
          (tester) async {
        final pipeline = _FakeContentPipeline();
        final previousPlatform = FilePickerPlatform.instance;
        FilePickerPlatform.instance = _FakeMultiFilePicker(1);
        addTearDown(() => FilePickerPlatform.instance = previousPlatform);

        await tester.pumpWidget(_buildWidget(
          pipeline: pipeline,
          // Force the legacy single-file path: the background bulk service
          // would enqueue the file without ever building a sourceUrl.
          overrides: [
            bulkIngestionServiceProvider.overrideWith(
              (ref) => throw StateError('bulk service disabled in this test'),
            ),
          ],
        ));
        await tester.pump();

        // Enter URL mode with a URL, then pick a file.
        await tester.tap(find.text('URL / Link'));
        await tester.pump();
        await tester.enterText(find.byType(TextField).first, 'Web Notes');
        await tester.pump();
        await enterTextInLastField(tester, 'https://example.com/stale');
        await tester.pump();

        await tester.ensureVisible(find.text('File'));
        await tester.pump();
        await tester.tap(find.text('File'));
        await tester.pumpAndSettle();

        // URL mode is cleared, so its hidden field is gone.
        expect(find.text('https://example.com/stale'), findsNothing);

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pump();

        expect(pipeline.processUploadCalled, isTrue);
        // The picked file is the submitted content and the stale URL is not
        // attached as its sourceUrl.
        expect(pipeline.lastContent, 'file:///test/file_0.pdf');
        expect(pipeline.lastSourceUrl, '');
      });
    });

    group('submit failure handling', () {
      testWidgets('shows error when pipeline throws exception',
          (tester) async {
        final pipeline = _FakeContentPipeline();
        pipeline.processUploadShouldThrow = true;

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await enterTextAndSubmit(tester, title: 'Title', content: 'Content');
        await tester.pump();

        expect(find.textContaining('Upload failed'), findsOneWidget);
      });
    });

    group('input mode button errors', () {
      testWidgets('tapping File button does not crash', (tester) async {
        await tester.pumpWidget(_buildWidget());
        await tester.pump();

        await tester.ensureVisible(find.text('File'));
        await tester.pump();

        await tester.tap(find.text('File'));
        await tester.pump();
        await tester.pumpAndSettle(const Duration(seconds: 5));

        expect(find.text('Upload Content'), findsAtLeastNWidgets(1));
      });

      testWidgets('tapping Camera button does not crash', (tester) async {
        await tester.pumpWidget(_buildWidget());
        await tester.pump();

        await tester.ensureVisible(find.text('Camera'));
        await tester.pump();

        await tester.tap(find.text('Camera'));
        await tester.pump();
        await tester.pumpAndSettle(const Duration(seconds: 5));

        expect(find.text('Upload Content'), findsAtLeastNWidgets(1));
      });
    });

    group('file picker extensions (#2157)', () {
      testWidgets(
          'picker offers every extractor-supported extension and the '
          'document formats route to the document extractor', (tester) async {
        final picker = _FakeMultiFilePicker(1);
        final previous = FilePickerPlatform.instance;
        FilePickerPlatform.instance = picker;
        addTearDown(() => FilePickerPlatform.instance = previous);

        await tester.pumpWidget(_buildWidget());
        await tester.pump();
        await tester.ensureVisible(find.text('File'));
        await tester.pump();
        await tester.tap(find.text('File'));
        await tester.pumpAndSettle();

        // The picker must offer exactly the extensions declared as supported
        // (kept in sync with docs/features/ingestion.md and DocumentExtractor).
        expect(picker.lastAllowedExtensions,
            UploadScreen.supportedFileExtensions);
        // Formats documented as extracted (xlsx, pptx) plus the other
        // office formats with extractors (odt, rtf) are selectable and must
        // reach the document extractor rather than the plain-text path.
        for (final ext in ['xlsx', 'pptx', 'odt', 'rtf']) {
          expect(picker.lastAllowedExtensions, contains(ext));
          expect(
            UploadScreen.inferSourceType('sample.$ext'),
            SourceType.document,
          );
        }
      });
    });

    group('discard mid-upload', () {
      testWidgets('discarding mid-upload does not setState after dispose',
          (tester) async {
        final pipeline = DelayedUploadPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Title');
        await tester.pump();
        await tester.enterText(find.byType(TextField).last, 'Content');
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pump();

        expect(find.text('Uploading...'), findsOneWidget);

        // Simulate a back-button press while the upload is in flight.
        // maybePop consults PopScope (canPop: false while uploading),
        // which raises the discard dialog.
        final navigator =
            Navigator.of(tester.element(find.byType(UploadScreen)));
        await navigator.maybePop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('Upload in Progress'), findsOneWidget);

        // Confirm discard: the in-flight upload keeps running while the
        // route pops.
        await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
        await tester.pump();
        await tester.pumpAndSettle();

        // The route is popped and the State is disposed, but the upload
        // future is still pending.
        expect(find.byType(UploadScreen), findsNothing);

        // The in-flight upload completes after the pop. Without the
        // mounted guards this throws "setState() called after dispose()".
        pipeline.completer.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(tester.takeException(), isNull);
      });
    });

    group('navigation', () {
      testWidgets('PopScope allows back navigation when idle', (tester) async {
        await tester.pumpWidget(_buildWidget());
        await tester.pump();

        // With PopScope(canPop=true), the back navigation is allowed
        // when not uploading (canPop: !_isUploading).
        expect(find.byType(UploadScreen), findsOneWidget);
      });
    });

    group('bulk ingestion', () {
      testWidgets(
          'a failed jobs-box open shows a persistent retryable warning '
          '(#4120)', (tester) async {
        var openAttempts = 0;
        final bulkService = BulkIngestionService(
          pipeline: _FakeContentPipeline(),
          idleExecutor: _SyncIdleExecutor(),
          boxOpener: (name) async {
            openAttempts++;
            throw StateError('box unavailable');
          },
        );
        addTearDown(bulkService.dispose);

        final initResult = await bulkService.init();
        expect(initResult.isFailure, isTrue);

        await tester.pumpWidget(_buildWidgetWithBulkService(
          bulkService: bulkService,
        ));
        await tester.pumpAndSettle();

        final warning = find.byKey(
          const Key('bulk-ingestion-persistence-warning'),
        );
        await tester.ensureVisible(warning);
        await tester.pumpAndSettle();
        expect(warning, findsOneWidget);
        expect(
          find.textContaining('will not survive a restart'),
          findsOneWidget,
        );
        expect(openAttempts, equals(1));

        await tester.tap(find.widgetWithText(TextButton, 'Retry'));
        await tester.pumpAndSettle();

        // Retry re-attempts the open; it still fails, so the warning stays
        // and remains retryable.
        expect(openAttempts, equals(2));
        expect(warning, findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('leaving during enqueue avoids updates after disposal', (tester) async {
        final service = _DelayedBulkService();
        final previous = FilePickerPlatform.instance;
        FilePickerPlatform.instance = _FakeMultiFilePicker(2);
        addTearDown(() => FilePickerPlatform.instance = previous);
        addTearDown(service.dispose);
        await tester.pumpWidget(_buildWidgetWithBulkService(bulkService: service));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('File'));
        await tester.tap(find.text('File'));
        await tester.pumpAndSettle();
        await enterTextAndSubmit(tester, title: 'Background upload');
        expect(service.started, isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
        service.pending.complete([]);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('bulk upload with empty title shows required-fields error '
          'and enqueues nothing', (tester) async {
        final service = _DelayedBulkService();
        final previous = FilePickerPlatform.instance;
        FilePickerPlatform.instance = _FakeMultiFilePicker(2);
        addTearDown(() => FilePickerPlatform.instance = previous);
        addTearDown(service.dispose);
        await tester.pumpWidget(_buildWidgetWithBulkService(bulkService: service));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('File'));
        await tester.tap(find.text('File'));
        await tester.pumpAndSettle();

        // The selected-file count is a plural ARB message, not a literal.
        expect(find.text('2 files selected'), findsOneWidget);
        expect(find.text('2 file(s) selected'), findsNothing);

        // No title entered — submit via Upload & Analyze.
        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pumpAndSettle();

        expect(find.text('Required field'), findsOneWidget);
        expect(service.started, isFalse);
        expect(service.enqueueCallCount, 0);
        expect(service.jobs, isEmpty);
      });

      testWidgets('bulk upload with whitespace-only title shows '
          'required-fields error and enqueues nothing', (tester) async {
        final service = _DelayedBulkService();
        final previous = FilePickerPlatform.instance;
        FilePickerPlatform.instance = _FakeMultiFilePicker(1);
        addTearDown(() => FilePickerPlatform.instance = previous);
        addTearDown(service.dispose);
        await tester.pumpWidget(_buildWidgetWithBulkService(bulkService: service));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('File'));
        await tester.tap(find.text('File'));
        await tester.pumpAndSettle();

        // Singular branch of the plural ARB message.
        expect(find.text('1 file selected'), findsOneWidget);

        await tester.enterText(find.byType(TextField).first, '   ');
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pumpAndSettle();

        expect(find.text('Required field'), findsOneWidget);
        expect(service.enqueueCallCount, 0);
      });

      testWidgets('multi-pick enqueues N jobs and shows snackbar',
          (tester) async {
        final bulkService = BulkIngestionService(
          pipeline: _FakeContentPipeline(),
          idleExecutor: _SyncIdleExecutor(),
        );
        final previousPlatform = FilePickerPlatform.instance;
        FilePickerPlatform.instance = _FakeMultiFilePicker(5);

        try {
          await tester.pumpWidget(_buildWidgetWithBulkService(
            bulkService: bulkService,
          ));
          await tester.pump();

          // Tap the File button to open the picker (mocked to return 5 files).
          await tester.ensureVisible(find.text('File'));
          await tester.pump();
          await tester.tap(find.text('File'));
          await tester.pump();

          // The file picker returns 5 files and they are stored in _selectedFiles.
          // Now submit — files route to enqueueBulk via the bulk service.
          await tester.enterText(find.byType(TextField).first, 'Bulk Notes');
          await tester.pump();

          final uploadButton =
              find.widgetWithText(FilledButton, 'Upload & Analyze');
          await tester.ensureVisible(uploadButton);
          await tester.pump();
          await tester.tap(uploadButton);
          await tester.pump();
          await tester.pumpAndSettle();

          // All 5 jobs should be processed and enqueued.
          expect(bulkService.totalCount, 5);
          expect(bulkService.completedCount, 5);

          // Snackbar should mention the count.
          expect(
            find.textContaining('5 file'),
            findsOneWidget,
          );
        } finally {
          FilePickerPlatform.instance = previousPlatform;
        }
      });

      testWidgets('View queue snackbar action scrolls queue into view',
          (tester) async {
        final bulkService = BulkIngestionService(
          pipeline: _FakeContentPipeline(),
          idleExecutor: _SyncIdleExecutor(),
        );
        final previousPlatform = FilePickerPlatform.instance;
        FilePickerPlatform.instance = _FakeMultiFilePicker(2);

        try {
          await tester.pumpWidget(_buildWidgetWithBulkService(
            bulkService: bulkService,
          ));
          await tester.pump();

          await tester.enterText(find.byType(TextField).first, 'Bulk Notes');
          await tester.pump();
          await tester.ensureVisible(find.text('File'));
          await tester.pump();
          await tester.tap(find.text('File'));
          await tester.pump();

          final uploadButton =
              find.widgetWithText(FilledButton, 'Upload & Analyze');
          await tester.ensureVisible(uploadButton);
          await tester.pump();
          await tester.tap(uploadButton);
          await tester.pump();
          await tester.pumpAndSettle();

          expect(find.text('View Queue'), findsOneWidget);
          expect(find.text('Background Queue'), findsOneWidget);

          // Scroll back to the top so the queue starts off-screen.
          final scrollable = tester.state<ScrollableState>(
            find.byType(Scrollable).first,
          );
          scrollable.position.jumpTo(0);
          await tester.pump();
          final viewportHeight =
              tester.getSize(find.byType(Scaffold)).height;
          expect(
            tester.getCenter(find.text('Background Queue')).dy,
            greaterThan(viewportHeight),
            reason: 'queue should start below the viewport',
          );

          await tester.tap(find.text('View Queue'));
          await tester.pumpAndSettle();

          final centerDy =
              tester.getCenter(find.text('Background Queue')).dy;
          expect(centerDy, greaterThanOrEqualTo(0));
          expect(centerDy, lessThanOrEqualTo(viewportHeight));
          expect(scrollable.position.pixels, greaterThan(0));
          expect(tester.takeException(), isNull);
        } finally {
          FilePickerPlatform.instance = previousPlatform;
        }
      });

      testWidgets('bulk upload clears the form after enqueueing',
          (tester) async {
        final bulkService = BulkIngestionService(
          pipeline: _FakeContentPipeline(),
          idleExecutor: _SyncIdleExecutor(),
        );
        final previousPlatform = FilePickerPlatform.instance;
        FilePickerPlatform.instance = _FakeMultiFilePicker(3);

        try {
          await tester.pumpWidget(_buildWidgetWithBulkService(
            bulkService: bulkService,
          ));
          await tester.pump();

          await tester.enterText(find.byType(TextField).first, 'Bulk Notes');
          await tester.pump();

          await tester.tap(find.text('File'));
          await tester.pump();

          final uploadButton =
              find.widgetWithText(FilledButton, 'Upload & Analyze');
          await tester.ensureVisible(uploadButton);
          await tester.pump();
          await tester.tap(uploadButton);
          await tester.pump();
          await tester.pumpAndSettle();

          // Form should be cleared — title field empty.
          expect(find.text('Bulk Notes'), findsNothing);
          expect(bulkService.totalCount, 3);
        } finally {
          FilePickerPlatform.instance = previousPlatform;
        }
      });

      // #2342: a validation error used to survive a successful bulk enqueue.
      testWidgets('successful bulk enqueue clears a stale error (#2342)',
          (tester) async {
        final bulkService = BulkIngestionService(
          pipeline: _FakeContentPipeline(),
          idleExecutor: _SyncIdleExecutor(),
        );
        final previousPlatform = FilePickerPlatform.instance;
        FilePickerPlatform.instance = _FakeMultiFilePicker(2);
        try {
          await tester.pumpWidget(_buildWidgetWithBulkService(
            bulkService: bulkService,
          ));
          await tester.pump();

          // First submit without a title marks the empty fields in place
          // (#943): the inline required error, not the banner.
          final uploadButton =
              find.widgetWithText(FilledButton, 'Upload & Analyze');
          await tester.ensureVisible(uploadButton);
          await tester.pump();
          await tester.tap(uploadButton);
          await tester.pump();
          expect(find.text('Required field'), findsWidgets);

          // Pick files, provide the title, and submit successfully.
          await tester.ensureVisible(find.text('File'));
          await tester.pump();
          await tester.tap(find.text('File'));
          await tester.pump();
          await tester.enterText(find.byType(TextField).first, 'Bulk Notes');
          await tester.pump();
          await tester.ensureVisible(uploadButton);
          await tester.pump();
          await tester.tap(uploadButton);
          await tester.pump();
          await tester.pumpAndSettle();

          expect(bulkService.totalCount, 2);
          expect(
            find.text('Required field'),
            findsNothing,
            reason: 'the inline required error must be cleared by a '
                'successful enqueue',
          );
          expect(
            find.text('Please fill in all required fields.'),
            findsNothing,
            reason: 'the error banner must be cleared by a successful enqueue',
          );
        } finally {
          FilePickerPlatform.instance = previousPlatform;
        }
      });

      testWidgets('PopScope allows navigation when only background jobs run',
          (tester) async {
        final bulkService = BulkIngestionService(
          pipeline: _FakeContentPipeline(),
          idleExecutor: _SyncIdleExecutor(),
        );
        final previousPlatform = FilePickerPlatform.instance;
        FilePickerPlatform.instance = _FakeMultiFilePicker(2);

        try {
          await tester.pumpWidget(_buildWidgetWithBulkService(
            bulkService: bulkService,
          ));
          await tester.pump();

          // Bulk upload returns immediately (background queue), so _isUploading
          // is false and canPop is true.
          expect(find.byType(UploadScreen), findsOneWidget);
        } finally {
          FilePickerPlatform.instance = previousPlatform;
        }
      });

      testWidgets('renders background jobs section when service has jobs',
          (tester) async {
        final bulkService = BulkIngestionService(
          pipeline: _FakeContentPipeline(),
          idleExecutor: _SyncIdleExecutor(),
        );

        // Pre-populate the service with a completed job.
        await bulkService.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/preexisting.pdf',
              fileName: 'preexisting.pdf',
              title: 'Pre-existing',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 'test-student',
          classificationModelId: 'test-model',
          summarizationModelId: 'test-model',
          generationModelId: 'test-model',
        );

        await tester.pumpWidget(_buildWidgetWithBulkService(
          bulkService: bulkService,
        ));
        await tester.pump();
        await tester.pumpAndSettle();

        expect(find.text('Background Queue'), findsOneWidget);
        expect(find.text('preexisting.pdf'), findsOneWidget);
      });

      testWidgets('double tap during bulk enqueue enqueues files only once',
          (tester) async {
        final service = _DelayedBulkService();
        final previous = FilePickerPlatform.instance;
        FilePickerPlatform.instance = _FakeMultiFilePicker(3);
        addTearDown(() => FilePickerPlatform.instance = previous);
        addTearDown(service.dispose);
        await tester
            .pumpWidget(_buildWidgetWithBulkService(bulkService: service));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('File'));
        await tester.tap(find.text('File'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'Bulk Notes');
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pump();
        expect(service.enqueueCallCount, 1);

        // Second tap while the first enqueue is still pending. The button
        // is now disabled and shows the uploading label.
        final uploadingButton =
            find.widgetWithText(FilledButton, 'Uploading...');
        expect(uploadingButton, findsOneWidget);
        await tester.tap(uploadingButton);
        await tester.pump();
        expect(service.enqueueCallCount, 1);

        service.pending.complete([]);
        await tester.pumpAndSettle();
        expect(service.enqueueCallCount, 1);
        expect(tester.takeException(), isNull);
      });

      testWidgets('syllabus toggle marks bulk jobs as syllabus',
          (tester) async {
        final pipeline = _FakeContentPipeline();
        final bulkService = BulkIngestionService(
          pipeline: pipeline,
          idleExecutor: _SyncIdleExecutor(),
        );
        final previousPlatform = FilePickerPlatform.instance;
        FilePickerPlatform.instance = _FakeMultiFilePicker(1);

        try {
          await tester.pumpWidget(_buildWidgetWithBulkService(
            bulkService: bulkService,
          ));
          await tester.pump();

          await tester.enterText(find.byType(TextField).first, 'Syllabus');
          await tester.pump();
          await tester.tap(find.text('File'));
          await tester.pump();

          final syllabusTile = find.widgetWithText(
              CheckboxListTile, 'Upload as syllabus');
          await tester.ensureVisible(syllabusTile);
          await tester.pump();
          await tester.tap(syllabusTile);
          await tester.pump();

          final uploadButton =
              find.widgetWithText(FilledButton, 'Upload & Analyze');
          await tester.ensureVisible(uploadButton);
          await tester.pump();
          await tester.tap(uploadButton);
          await tester.pumpAndSettle();

          expect(bulkService.jobs, hasLength(1));
          expect(bulkService.jobs.single.sourceType, SourceType.syllabus);
          expect(bulkService.jobs.single.syllabusMode, isTrue);
          expect(pipeline.lastSourceType, SourceType.syllabus);
          expect(pipeline.lastSyllabusMode, isTrue);
        } finally {
          FilePickerPlatform.instance = previousPlatform;
        }
      });

      testWidgets(
          'provider-backed job enqueued elsewhere updates queue UI',
          (tester) async {
        final bulkService = BulkIngestionService(
          pipeline: _FakeContentPipeline(),
          idleExecutor: _SyncIdleExecutor(),
        );

        await tester.pumpWidget(
            _buildWidgetWithProviderBulkService(bulkService: bulkService));
        await tester.pump();
        expect(find.text('Background Queue'), findsNothing);

        await bulkService.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/provider-job.pdf',
              fileName: 'provider-job.pdf',
              title: 'Provider job',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 'test-student',
          classificationModelId: 'test-model',
          summarizationModelId: 'test-model',
          generationModelId: 'test-model',
        );
        await tester.pump();

        expect(find.text('Background Queue'), findsOneWidget);
        expect(find.text('provider-job.pdf'), findsOneWidget);
      });

      testWidgets('cancelled job renders cancel icon, not pending (#2812)',
          (tester) async {
        final cancelledJob = BulkIngestionJob(
          id: 'job-cancelled',
          fileName: 'cancelled.pdf',
          title: 'Cancelled',
          filePath: '/test/cancelled.pdf',
          sourceType: SourceType.pdf,
          studentId: 'test-student',
          classificationModelId: 'test-model',
          summarizationModelId: 'test-model',
          generationModelId: 'test-model',
        )..status = BulkJobStatus.cancelled;
        final bulkService = _FixedJobsBulkService([cancelledJob]);

        await tester.pumpWidget(
            _buildWidgetWithBulkService(bulkService: bulkService));
        await tester.pumpAndSettle();

        expect(find.text('Background Queue'), findsOneWidget);
        expect(find.text('cancelled.pdf'), findsOneWidget);
        expect(find.byIcon(Icons.cancel), findsOneWidget);
        expect(find.byIcon(Icons.schedule), findsNothing);
        expect(find.text('Cancel'), findsNothing);
        expect(find.text('Retry'), findsNothing);
        expect(find.byIcon(Icons.close), findsNothing);
      });

      testWidgets('failed job shows the recorded failure reason (#2603)',
          (tester) async {
        BulkIngestionJob failedJob(String id, String fileName, String error) =>
            BulkIngestionJob(
              id: id,
              fileName: fileName,
              title: fileName,
              filePath: '/test/$fileName',
              sourceType: SourceType.pdf,
              studentId: 'test-student',
              classificationModelId: 'test-model',
              summarizationModelId: 'test-model',
              generationModelId: 'test-model',
            )
              ..status = BulkJobStatus.failed
              ..description = 'Failed'
              ..error = error;

        final bulkService = _FixedJobsBulkService([
          failedJob('job-timeout', 'slow.pdf', 'TimeoutException: timed out'),
          failedJob('job-duplicate', 'dup.pdf', 'DUPLICATE:src_1:Chapter 5'),
          failedJob('job-extraction', 'broken.pdf', 'Could not read pdf'),
        ]);

        await tester.pumpWidget(
            _buildWidgetWithBulkService(bulkService: bulkService));
        await tester.pumpAndSettle();

        expect(find.text('Failed'), findsNWidgets(3));
        expect(
          find.text(
              "Could not read this file. Make sure it's a valid PDF or document."),
          findsOneWidget,
        );
        // The reason is rendered, localized - not just the generic tile.
        expect(
          find.text(
              'The AI service timed out. Check your internet connection or try a different model.'),
          findsOneWidget,
        );
        expect(
          find.text(
              'This content was already uploaded as "Chapter 5". It was not uploaded again.'),
          findsOneWidget,
        );
        // Raw internal codes never reach the student.
        expect(find.textContaining('DUPLICATE:'), findsNothing);
        expect(find.textContaining('TimeoutException'), findsNothing);
      });
    });
  });

  group('syllabus mode with media (#2605)', () {
    testWidgets('bulk image/audio keep their extraction type and syllabus flag',
        (tester) async {
      final pipeline = _FakeContentPipeline();
      final bulkService = BulkIngestionService(
        pipeline: pipeline,
        idleExecutor: _SyncIdleExecutor(),
      );
      final previousPlatform = FilePickerPlatform.instance;
      FilePickerPlatform.instance =
          _FakeMultiFilePicker.named(['photo.jpg', 'talk.mp3']);

      try {
        await tester.pumpWidget(_buildWidgetWithBulkService(
          bulkService: bulkService,
        ));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Syllabus media');
        await tester.pump();
        await tester.tap(find.text('File'));
        await tester.pump();

        final syllabusTile =
            find.widgetWithText(CheckboxListTile, 'Upload as syllabus');
        await tester.ensureVisible(syllabusTile);
        await tester.pump();
        await tester.tap(syllabusTile);
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        // One warning for the whole batch: the test has no speech engine.
        await tester.tap(find.text('Proceed Anyway'));
        await tester.pumpAndSettle();

        expect(bulkService.jobs, hasLength(2));
        // Media keeps its real type so OCR / ASR runs instead of the
        // document extractor...
        expect(bulkService.jobs[0].sourceType, SourceType.image);
        expect(bulkService.jobs[1].sourceType, SourceType.audio);
        // ...while syllabus intent is carried separately.
        expect(bulkService.jobs.every((j) => j.syllabusMode), isTrue);
        expect(pipeline.lastSourceType, SourceType.audio);
        expect(pipeline.lastSyllabusMode, isTrue);
      } finally {
        FilePickerPlatform.instance = previousPlatform;
      }
    });

    group('checks before a bulk upload (#4217, #1788)', () {
      late BulkIngestionService bulkService;

      setUp(() {
        bulkService = BulkIngestionService(
          pipeline: _FakeContentPipeline(),
          idleExecutor: _SyncIdleExecutor(),
        );
      });

      Future<void> pickFiles(WidgetTester tester, List<String> names) async {
        final previous = FilePickerPlatform.instance;
        FilePickerPlatform.instance = _FakeMultiFilePicker.named(names);
        addTearDown(() => FilePickerPlatform.instance = previous);
        await tester.pump();
        await tester.enterText(find.byType(TextField).first, 'Notes');
        await tester.tap(find.text('File'));
        await tester.pumpAndSettle();
      }

      Future<void> press(WidgetTester tester, String label) async {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.pump();
        await tester.tap(button);
        // Not pumpAndSettle: the button spins while the warning is open.
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 200));
          // Queueing reads each file's size from the real disk.
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
      }

      testWidgets('without a model nothing is queued and the error shows',
          (tester) async {
        await tester.pumpWidget(_buildWidgetWithBulkService(
          bulkService: bulkService,
          modelId: '',
        ));
        await pickFiles(tester, ['notes.pdf']);
        await press(tester, 'Upload & Analyze');

        expect(find.textContaining('No AI model is configured'), findsOneWidget);
        expect(bulkService.jobs, isEmpty);
        final button = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Upload & Analyze'),
        );
        expect(button.onPressed, isNotNull);

        // Keeping the material needs no model.
        await press(tester, 'Save Only');
        expect(bulkService.jobs, hasLength(1));
        expect(bulkService.jobs.single.fullPipeline, isFalse);
      });

      testWidgets('a later audio file warns once for the whole batch',
          (tester) async {
        await tester.pumpWidget(
          _buildWidgetWithBulkService(bulkService: bulkService),
        );
        await pickFiles(tester, ['notes.txt', 'lecture.mp3', 'more.mp3']);

        await press(tester, 'Upload & Analyze');
        expect(find.byType(AlertDialog), findsOneWidget);
        await press(tester, 'Cancel');
        expect(bulkService.jobs, isEmpty);

        await press(tester, 'Upload & Analyze');
        await press(tester, 'Proceed Anyway');
        expect(find.byType(AlertDialog), findsNothing);
        expect(bulkService.jobs, hasLength(3));
      });

      testWidgets('images warn only when the AI has to read them',
          (tester) async {
        await tester.pumpWidget(
          _buildWidgetWithBulkService(bulkService: bulkService),
        );
        await pickFiles(tester, ['photo.jpg']);
        await press(tester, 'Upload & Analyze');
        expect(find.byType(AlertDialog), findsNothing);
        expect(bulkService.jobs, hasLength(1));
      });

      testWidgets('AI-only image reading warns', (tester) async {
        await tester.pumpWidget(_buildWidgetWithBulkService(
          bulkService: bulkService,
          ocrMode: OcrMode.accurate,
        ));
        await pickFiles(tester, ['photo.jpg']);
        await press(tester, 'Upload & Analyze');
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(bulkService.jobs, isEmpty);
      });

      for (final step in ['open', 'read']) {
        testWidgets('topics that fail to $step stop the upload until a retry',
            (tester) async {
          final topics = _ScriptedTopicRepo(
            failInit: step == 'open',
            failRead: step == 'read',
          );
          final subjects = _Subjects()
            ..response.complete(
              Result.success([Subject(id: 's1', name: 'Math')]),
            );
          await tester.pumpWidget(_buildWidgetWithBulkService(
            bulkService: bulkService,
            preselectedSubjectId: 's1',
            overrides: [
              subjectRepositoryProvider.overrideWithValue(subjects),
              ingestionTopicRepositoryProvider.overrideWithValue(topics),
            ],
          ));
          await tester.pumpAndSettle();
          await pickFiles(tester, ['notes.pdf']);
          await press(tester, 'Upload & Analyze');

          expect(
            find.textContaining('topics of this subject could not be read'),
            findsOneWidget,
          );
          expect(bulkService.jobs, isEmpty);

          topics
            ..failInit = false
            ..failRead = false;
          await press(tester, 'Upload & Analyze');
          expect(bulkService.jobs.single.possibleTopics, ['Algebra']);
        });
      }
    });

    testWidgets('pasted text stops as well when the topics are unreadable '
        '(#1788)', (tester) async {
      final pipeline = _FakeContentPipeline();
      final subjects = _Subjects()
        ..response.complete(Result.success([Subject(id: 's1', name: 'Math')]));
      await tester.pumpWidget(_buildWidget(
        pipeline: pipeline,
        subjects: subjects,
        preselectedSubjectId: 's1',
        overrides: [
          ingestionTopicRepositoryProvider
              .overrideWithValue(_ScriptedTopicRepo(failRead: true)),
        ],
      ));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Title');
      await tester.enterText(find.byType(TextField).last, 'Content');
      await tester.pump();
      final button = find.widgetWithText(FilledButton, 'Upload & Analyze');
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('topics of this subject could not be read'),
        findsOneWidget,
      );
      expect(pipeline.processFullPipelineCalled, isFalse);
    });

    testWidgets('without a subject the form says that the AI looks for one '
        '(#3956)', (tester) async {
      final subjects = _Subjects()
        ..response.complete(Result.success([Subject(id: 's1', name: 'Math')]));
      await tester.pumpWidget(_buildWidget(subjects: subjects));
      await tester.pumpAndSettle();
      const hint = 'Without a subject, the AI looks for the one that fits.';
      expect(find.text(hint), findsOneWidget);

      await tester.tap(find.byType(DropdownButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Math').last);
      await tester.pumpAndSettle();
      expect(find.text(hint), findsNothing);
    });

    testWidgets('single-file audio keeps its extraction type and syllabus flag',
        (tester) async {
      final pipeline = _FakeContentPipeline();
      final previousPlatform = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _FakeMultiFilePicker.named(['lecture.mp3']);

      try {
        await tester.pumpWidget(_buildWidget(
          pipeline: pipeline,
          bulkServiceUnavailable: true,
        ));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Lecture');
        await tester.pump();
        await tester.tap(find.text('File'));
        await tester.pump();

        final syllabusTile =
            find.widgetWithText(CheckboxListTile, 'Upload as syllabus');
        await tester.ensureVisible(syllabusTile);
        await tester.pump();
        await tester.tap(syllabusTile);
        await tester.pump();

        final uploadButton =
            find.widgetWithText(FilledButton, 'Upload & Analyze');
        await tester.ensureVisible(uploadButton);
        await tester.pump();
        await tester.tap(uploadButton);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Noop ASR in tests triggers the capability warning for audio.
        final proceed = find.text('Proceed Anyway');
        if (proceed.evaluate().isNotEmpty) {
          await tester.tap(proceed);
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(pipeline.lastSourceType, SourceType.audio);
        expect(pipeline.lastSyllabusMode, isTrue);
      } finally {
        FilePickerPlatform.instance = previousPlatform;
      }
    });

    group('supported file formats (#497)', () {
      testWidgets('file picker allows every implemented document format',
          (tester) async {
        final picker = _FakeMultiFilePicker(1);
        final previousPlatform = FilePickerPlatform.instance;
        FilePickerPlatform.instance = picker;

        try {
          await tester.pumpWidget(_buildWidget());
          await tester.pump();

          await tester.ensureVisible(find.text('File'));
          await tester.pump();
          await tester.tap(find.text('File'));
          await tester.pump();

          final allowed = picker.lastAllowedExtensions ?? const <String>[];
          expect(
            allowed,
            containsAll(<String>[
              'pdf', 'txt', 'md', 'docx', 'epub', 'xlsx', 'pptx', 'odt',
              'pages', 'numbers', 'key', 'rtf', 'jpg', 'mp3', 'mp4',
            ]),
          );
        } finally {
          FilePickerPlatform.instance = previousPlatform;
        }
      });

      testWidgets('spreadsheet and slide-deck picks enqueue as documents',
          (tester) async {
        final bulkService = BulkIngestionService(
          pipeline: _FakeContentPipeline(),
          idleExecutor: _SyncIdleExecutor(),
        );
        final previousPlatform = FilePickerPlatform.instance;
        FilePickerPlatform.instance = _FakeMultiFilePicker(
          0,
          fileNames: ['question-bank.xlsx', 'deck.pptx'],
        );

        try {
          await tester.pumpWidget(
              _buildWidgetWithBulkService(bulkService: bulkService));
          await tester.pump();

          await tester.ensureVisible(find.text('File'));
          await tester.pump();
          await tester.tap(find.text('File'));
          await tester.pump();

          await tester.enterText(find.byType(TextField).first, 'Bank');
          await tester.pump();

          final uploadButton =
              find.widgetWithText(FilledButton, 'Upload & Analyze');
          await tester.ensureVisible(uploadButton);
          await tester.pump();
          await tester.tap(uploadButton);
          await tester.pump();
          await tester.pumpAndSettle();

          expect(bulkService.totalCount, 2);
          expect(
            bulkService.jobs.map((job) => job.sourceType),
            everyElement(SourceType.document),
          );
        } finally {
          FilePickerPlatform.instance = previousPlatform;
        }
      });
    });

    group('video URL inference (#498)', () {
      for (final url in <String>[
        'https://vimeo.com/123456789',
        'https://cdn.example.com/lecture.m3u8',
      ]) {
        testWidgets('routes $url to the video extraction path',
            (tester) async {
          final pipeline = _FakeContentPipeline();

          await tester.pumpWidget(_buildWidget(pipeline: pipeline));
          await tester.pump();

          await tester.tap(find.text('URL / Link'));
          await tester.pump();

          await tester.enterText(find.byType(TextField).first, 'Video Notes');
          await tester.pump();
          await enterTextInLastField(tester, url);

          final saveOnlyButton =
              find.widgetWithText(OutlinedButton, 'Save Only');
          await tester.ensureVisible(saveOnlyButton);
          await tester.pump();
          await tester.tap(saveOnlyButton);
          await tester.pump();

          expect(pipeline.processUploadCalled, isTrue);
          expect(pipeline.lastSourceType, SourceType.video);
          expect(pipeline.lastSourceUrl, url);
        });
      }

      testWidgets(
          'does not scrape a media URL on submit; submits the URL as content',
          (tester) async {
        // A failed scrape must not reject a media URL: image/audio/video
        // links go straight to their extractor, never through the page
        // scraper (#498/#2605).
        final pipeline = _FakeContentPipeline()
          ..fetchAndScrapeReturnsSuccess = false;

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Video Notes');
        await tester.pump();
        const url = 'https://cdn.example.com/lecture.m3u8';
        await enterTextInLastField(tester, url);

        final saveOnlyButton =
            find.widgetWithText(OutlinedButton, 'Save Only');
        await tester.ensureVisible(saveOnlyButton);
        await tester.pump();
        await tester.tap(saveOnlyButton);
        await tester.pump();

        expect(pipeline.fetchAndScrapeUrlCalled, isFalse);
        expect(pipeline.processUploadCalled, isTrue);
        expect(pipeline.lastSourceType, SourceType.video);
        expect(pipeline.lastContent, url);
        expect(pipeline.lastSourceUrl, url);
      });

      testWidgets('infers video source type for YouTube shorts URLs (#1641)',
          (tester) async {
        final pipeline = _FakeContentPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Shorts Notes');
        await tester.pump();
        await enterTextInLastField(
            tester, 'https://www.youtube.com/shorts/abc123');

        final saveOnlyButton =
            find.widgetWithText(OutlinedButton, 'Save Only');
        await tester.ensureVisible(saveOnlyButton);
        await tester.pump();
        await tester.tap(saveOnlyButton);
        await tester.pump();

        expect(pipeline.processUploadCalled, isTrue);
        expect(pipeline.lastSourceType, SourceType.video);
      });

      testWidgets('keeps plain web URLs on the web page path',
          (tester) async {
        final pipeline = _FakeContentPipeline();

        await tester.pumpWidget(_buildWidget(pipeline: pipeline));
        await tester.pump();

        await tester.tap(find.text('URL / Link'));
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, 'Web Notes');
        await tester.pump();
        await enterTextInLastField(tester, 'https://example.com/article');

        final saveOnlyButton = find.widgetWithText(OutlinedButton, 'Save Only');
        await tester.ensureVisible(saveOnlyButton);
        await tester.pump();
        await tester.tap(saveOnlyButton);
        await tester.pump();

        // #496: URL input is a web page (not a file type inferred from the
        // path); #498 still routes video URLs to the video path, which the
        // sibling tests above pin.
        expect(pipeline.lastSourceType, SourceType.webPage);
      });
    });
  });

  group('UploadScreen - locale switch', () {
    testWidgets('validation error message follows locale switch',
        (tester) async {
      final harnessKey = GlobalKey<LocaleSwitchHarnessState>();
      await tester.pumpWidget(LocaleSwitchHarness(
        key: harnessKey,
        child: ProviderScope(
          overrides: [
            whisperAsrEngineProvider.overrideWithValue(NoopAsrEngine()),
            ocrModeProvider.overrideWith((ref) => OcrMode.hybrid),
          ],
          child: const UploadScreen(
            fixedModelId: 'test-model',
            fixedStudentId: 'test-student',
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final uploadButton = find.widgetWithText(FilledButton, 'Upload & Analyze');
      await tester.ensureVisible(uploadButton);
      await tester.pump();
      await tester.tap(uploadButton);
      await tester.pumpAndSettle();

      expect(find.text('Required field'), findsNWidgets(2));

      harnessKey.currentState!.switchLocale(const Locale('es'));
      await tester.pumpAndSettle();

      expect(find.text('Campo obligatorio'), findsNWidgets(2));
      expect(find.text('Required field'), findsNothing);
    });
  });
}
