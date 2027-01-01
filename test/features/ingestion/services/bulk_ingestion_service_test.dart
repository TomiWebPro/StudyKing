import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/prep_budget.dart' show PrepCategory;
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/services/bulk_ingestion_service.dart';
import 'package:studyking/features/ingestion/services/content_pipeline.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';
import 'package:studyking/features/questions/services/question_validator.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';

/// Hand-written fake [ContentPipeline] that records every call and allows
/// tests to control the return value. Use [failCount] to make the pipeline
/// fail the first N attempts and then succeed.
class FakeContentPipeline extends ContentPipeline {
  FakeContentPipeline()
      : super(
          llmService: _FakeLlmService(),
          sourceRepository: _FakeSourceRepo(),
          topicRepository: _FakeTopicRepo(),
          questionRepository: _FakeQuestionRepo(),
          transcriptionModelId: 'test-model',
          localeName: 'en',
        );

  /// Number of times to fail before succeeding. 0 = never fail.
  int failCount = 0;
  String failureError = '';

  /// Structured kind stamped on the failure, mirroring how the real
  /// pipeline classifies before localization (#1099).
  ResultErrorKind? failureKind;
  int callCount = 0;
  List<String> capturedTitles = [];

  /// Last `generateSlideDecks` flag forwarded by the bulk service (#2741).
  bool? lastGenerateSlideDecks;

  /// Number of times a run-scoped cancel was signalled on the shared
  /// pipeline (issues #1900/#484: a pending-job cancel must not signal it).
  int cancelCallCount = 0;

  /// Tokens cancelled through [cancelRun], in order (#484).
  final List<PipelineCancelToken> cancelledRunTokens = [];

  /// Token passed to each [processFullPipeline] call, in order (#484).
  final List<PipelineCancelToken?> capturedRunTokens = [];

  /// When set, [processFullPipeline] blocks until the completer fires,
  /// modelling a job cancelled while its pipeline run is in flight.
  Completer<void>? processGate;

  @override
  void cancel() {
    cancelCallCount++;
    super.cancel();
  }

  @override
  void cancelRun(PipelineCancelToken token) {
    cancelCallCount++;
    cancelledRunTokens.add(token);
    super.cancelRun(token);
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
    List<String> allowedQuestionTypes = const [
      'singleChoice', 'multiChoice', 'typedAnswer',
      'mathExpression', 'essay',
    ],
    ProcessingProgressCallback? onProgress,
    String? existingSourceId,
    List<String> oldQuestionIds = const [],
    bool keepOldQuestions = false,
    String? reuseExtractedText,
    PipelineCancelToken? cancelToken,
    String? pickedFilePath,
  }) async {
    callCount++;
    capturedTitles.add(title);
    capturedRunTokens.add(cancelToken);
    lastGenerateSlideDecks = generateSlideDecks;

    onProgress?.call(ProcessingStatus.extracting, 'Extracting content');
    onProgress?.call(ProcessingStatus.classifying, 'Classifying content');

    final gate = processGate;
    if (gate != null) await gate.future;

    if (callCount <= failCount) {
      return Result.failure(
        failureError.isNotEmpty ? failureError : 'Processing failed',
        errorKind: failureKind,
      );
    }
    return Result.success(Source(
      id: 'src_$callCount',
      title: title,
      type: type,
      content: content,
      studentId: studentId,
    ));
  }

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
    callCount++;
    capturedTitles.add(title);
    if (callCount <= failCount) {
      return Result.failure(
        failureError.isNotEmpty ? failureError : 'Processing failed',
        errorKind: failureKind,
      );
    }
    return Result.success(Source(
      id: 'src_$callCount',
      title: title,
      type: type,
      content: content,
      studentId: studentId,
    ));
  }
}

class _FakeLlmService extends LlmService {
  _FakeLlmService()
      : super(config: const LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'k',
          baseUrl: '',
          model: 'm',
        ));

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
    return Result.success('llm-response');
  }
}

class _FakeSourceRepo extends SourceRepository {
  final List<Source> created = [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(Source source) async {
    created.add(source);
    return Result.success(null);
  }

  @override
  Future<Result<List<Source>>> getAll() async => Result.success(created);

  @override
  Future<Result<void>> save(String key, Source item) async {
    return Result.success(null);
  }
}

class _FakeTopicRepo extends TopicRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _FakeQuestionRepo extends QuestionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

/// A controllable fake [IdleExecutor] that records enqueued tasks and
/// executes them immediately (awaiting the task function) so that tests
/// are fully deterministic without real time delays.
class _SyncIdleExecutor extends IdleExecutor {
  final List<String> enqueuedDescriptions = [];
  bool rejectEnqueue = false;
  final List<_EnqueuedPrepTool> enqueuedPrepTools = [];

  /// Optional probe run at enqueue time (e.g. "is the job already in its
  /// box?"); its result is appended to [probeResults].
  bool Function(String? jobId)? onEnqueuePrepTool;
  final List<bool> probeResults = [];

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
    final probe = onEnqueuePrepTool;
    if (probe != null) probeResults.add(probe(jobId));
    if (rejectEnqueue) throw StateError('executor unavailable');
    enqueuedDescriptions.add(description);
    enqueuedPrepTools.add(_EnqueuedPrepTool(
      description: description,
      requiresHeavy: requiresHeavy,
      feature: feature,
      taskType: taskType,
      subjectId: subjectId,
      estimatedInputTokens: estimatedInputTokens,
      estimatedOutputTokens: estimatedOutputTokens,
      jobId: jobId,
      payload: payload,
    ));
    await task();
    return Result.success(null);
  }
}

/// Real [IdleExecutor] that records whether [dispose] was called, so tests
/// can prove which owner disposed it while still exercising the real
/// queue/monitoring behaviour (#840).
class _DisposeTrackingExecutor extends IdleExecutor {
  bool disposeCalled = false;

  @override
  void dispose() {
    disposeCalled = true;
    super.dispose();
  }
}

/// Capturing fake [IdleExecutor]: records task closures without running
/// them, so tests can cancel a still-queued job and then fire its queued
/// closure manually (issue #1900).
class _CapturingIdleExecutor extends IdleExecutor {
  final List<Future<Map<String, dynamic>> Function()> capturedTasks = [];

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
    capturedTasks.add(task);
    return Result.success(null);
  }
}

/// Captured parameters from an [IdleExecutor.enqueuePrepTool] call.
class _EnqueuedPrepTool {
  final String description;
  final bool requiresHeavy;
  final String feature;
  final String taskType;
  final String? subjectId;
  final int estimatedInputTokens;
  final int estimatedOutputTokens;
  final String? jobId;
  final String? payload;

  _EnqueuedPrepTool({
    required this.description,
    required this.requiresHeavy,
    required this.feature,
    required this.taskType,
    this.subjectId,
    this.estimatedInputTokens = 0,
    this.estimatedOutputTokens = 0,
    this.jobId,
    this.payload,
  });
}

void main() {
  group('BulkIngestionService', () {
    late FakeContentPipeline pipeline;
    late _SyncIdleExecutor executor;
    late BulkIngestionService service;

    setUp(() {
      pipeline = FakeContentPipeline();
      executor = _SyncIdleExecutor();
      service = BulkIngestionService(
        pipeline: pipeline,
        idleExecutor: executor,
      );
    });

    group('enqueueBulk — queue ordering', () {
      test('preserves file order when enqueuing multiple files', () async {
        final files = List.generate(5, (i) => BulkUploadFile(
              filePath: '/test/file_$i.pdf',
              fileName: 'file_$i.pdf',
              title: 'Title $i',
              sourceType: SourceType.pdf,
            ));

        final jobs = await service.enqueueBulk(
          files: files,
          studentId: 'student-1',
          classificationModelId: 'clf',
          summarizationModelId: 'sum',
          generationModelId: 'gen',
        );

        expect(jobs.length, 5);
        expect(jobs[0].fileName, 'file_0.pdf');
        expect(jobs[4].fileName, 'file_4.pdf');
        expect(executor.enqueuedDescriptions.length, 5);
        expect(executor.enqueuedDescriptions[0], contains('file_0.pdf'));
        expect(executor.enqueuedDescriptions[4], contains('file_4.pdf'));
      });

      test('all jobs transition from pending to completed on success',
          () async {
        final files = List.generate(3, (i) => BulkUploadFile(
              filePath: '/test/f$i.pdf',
              fileName: 'f$i.pdf',
              title: 'T$i',
              sourceType: SourceType.pdf,
            ));

        await service.enqueueBulk(
          files: files,
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(service.jobs.length, 3);
        expect(service.completedCount, 3);
        expect(service.queuedCount, 0);
        expect(pipeline.callCount, 3);
      });

      test('caps finished jobs instead of growing without bound (#2239)',
          () async {
        final files = List.generate(
          12,
          (i) => BulkUploadFile(
            filePath: '/test/cap_$i.pdf',
            fileName: 'cap_$i.pdf',
            title: 'Cap $i',
            sourceType: SourceType.pdf,
          ),
        );

        await service.enqueueBulk(
          files: files,
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(
          service.jobs.length,
          BulkIngestionService.maxRetainedFinishedJobs,
        );
        expect(
          service.completedCount,
          BulkIngestionService.maxRetainedFinishedJobs,
        );
      });

      test('clearFinishedJobs drops finished jobs and keeps pending ones (#2239)',
          () async {
        await service.enqueueBulk(
          files: const [
            BulkUploadFile(
              filePath: '/test/done.pdf',
              fileName: 'done.pdf',
              title: 'Done',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );
        expect(service.completedCount, 1);

        service.clearFinishedJobs();

        expect(service.jobs, isEmpty);
      });

      test('Save Only bulk job stores an app-owned file path (#2471)',
          () async {
        final pickerDir = await Directory.systemTemp.createTemp('bulk_picker_');
        final storeDir = await Directory.systemTemp.createTemp('bulk_store_');
        addTearDown(() async {
          for (final dir in [pickerDir, storeDir]) {
            if (await dir.exists()) await dir.delete(recursive: true);
          }
        });
        final picked = File('${pickerDir.path}/handout.pdf')
          ..writeAsBytesSync([1, 2, 3]);
        final sourceRepo = _FakeSourceRepo();
        final realPipeline = ContentPipeline(
          llmService: _FakeLlmService(),
          sourceRepository: sourceRepo,
          topicRepository: _FakeTopicRepo(),
          questionRepository: _FakeQuestionRepo(),
          transcriptionModelId: 'm',
          localeName: 'en',
          sourceFilesDirectory: () async => storeDir,
        );
        final bulkService = BulkIngestionService(
          pipeline: realPipeline,
          idleExecutor: _SyncIdleExecutor(),
        );

        await bulkService.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: picked.path,
              fileName: 'handout.pdf',
              title: 'Handout',
              sourceType: SourceType.pdf,
              fullPipeline: false,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(bulkService.jobs.single.isCompleted, isTrue);
        final saved = sourceRepo.created.single;
        expect(saved.content, startsWith('file://${storeDir.path}'));
        expect(saved.content, isNot(contains(pickerDir.path)));
        expect(File(saved.content.substring(7)).existsSync(), isTrue);
        bulkService.dispose();
      });
    });

    group('retry on transient errors', () {
      test('retries and succeeds on 429 rate-limit error', () async {
        // First call fails with 429, retry succeeds.
        pipeline.failCount = 1;
        pipeline.failureError = '429 Too Many Requests';

        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/retry_429.pdf',
              fileName: 'retry_429.pdf',
              title: 'Retry Test',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 'student-1',
          classificationModelId: 'clf',
          summarizationModelId: 'sum',
          generationModelId: 'gen',
        );

        // First attempt failed, retry scheduled with 1s delay.
        expect(service.jobs.first.retryCount, 1);
        expect(service.jobs.first.isPending, isTrue);

        // Wait for the retry to fire (1s delay).
        await Future.delayed(
          Duration(
            seconds: BulkIngestionService.retryBaseDelaySeconds + 1,
          ),
        );

        expect(service.jobs.first.isCompleted, isTrue);
        expect(pipeline.callCount, 2);
        expect(service.completedCount, 1);
      });

      test('retries and succeeds on timeout error', () async {
        pipeline.failCount = 1;
        pipeline.failureError = 'Request timed out after 30s';

        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/timeout.pdf',
              fileName: 'timeout.pdf',
              title: 'Timeout Test',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 'student-1',
          classificationModelId: 'clf',
          summarizationModelId: 'sum',
          generationModelId: 'gen',
        );

        expect(service.jobs.first.retryCount, 1);
        expect(service.jobs.first.isPending, isTrue);

        await Future.delayed(
          Duration(
            seconds: BulkIngestionService.retryBaseDelaySeconds + 1,
          ),
        );

        expect(service.jobs.first.isCompleted, isTrue);
      });

      test('retries on socket error', () async {
        pipeline.failCount = 1;
        pipeline.failureError = 'SocketException: Failed host lookup';

        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/socket.pdf',
              fileName: 'socket.pdf',
              title: 'Socket',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(service.jobs.first.retryCount, 1);
        expect(service.jobs.first.isPending, isTrue);

        await Future.delayed(
          Duration(
            seconds: BulkIngestionService.retryBaseDelaySeconds + 1,
          ),
        );

        expect(service.jobs.first.isCompleted, isTrue);
      });

      test('retries on localized en rate-limited failure via errorKind (#1099)',
          () async {
        // The en display string contains none of the raw markers
        // ('rate limit' has a hyphen); retry must key on errorKind.
        pipeline.failCount = 1;
        pipeline.failureError =
            lookupAppLocalizations(const Locale('en')).pipelineErrorRateLimited;
        pipeline.failureKind = ResultErrorKind.rateLimited;

        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/localized_en.pdf',
              fileName: 'localized_en.pdf',
              title: 'Localized EN',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(service.jobs.first.retryCount, 1);
        expect(service.jobs.first.isPending, isTrue);

        await Future.delayed(
          Duration(
            seconds: BulkIngestionService.retryBaseDelaySeconds + 1,
          ),
        );

        expect(service.jobs.first.isCompleted, isTrue);
      });

      test('retries on localized es timeout failure via errorKind (#1099)',
          () async {
        // The es timeout display string matches no raw English marker;
        // retry must key on errorKind stamped before localization.
        pipeline.failCount = 1;
        pipeline.failureError =
            lookupAppLocalizations(const Locale('es')).pipelineErrorTimeout;
        pipeline.failureKind = ResultErrorKind.timeout;

        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/localized_es.pdf',
              fileName: 'localized_es.pdf',
              title: 'Localized ES',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(service.jobs.first.retryCount, 1);
        expect(service.jobs.first.isPending, isTrue);

        await Future.delayed(
          Duration(
            seconds: BulkIngestionService.retryBaseDelaySeconds + 1,
          ),
        );

        expect(service.jobs.first.isCompleted, isTrue);
      });

      test('does not retry a localized failure with a permanent kind (#1099)',
          () async {
        pipeline.failCount = 100;
        pipeline.failureError =
            lookupAppLocalizations(const Locale('es')).pipelineErrorTimeout;
        // A permanent kind wins over any string content.
        pipeline.failureKind = ResultErrorKind.auth;

        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/localized_perm.pdf',
              fileName: 'localized_perm.pdf',
              title: 'Localized Perm',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(service.jobs.first.isFailed, isTrue);
        expect(service.jobs.first.retryCount, 0);
      });
    });

    group('non-retryable failures', () {
      test('does not retry on permanent error', () async {
        pipeline.failCount = 100; // always fails
        pipeline.failureError = 'Invalid API key: unauthorized';

        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/permanent.pdf',
              fileName: 'permanent.pdf',
              title: 'Permanent Fail',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        // No Future.delayed is scheduled for permanent errors.
        expect(service.jobs.first.isFailed, isTrue);
        expect(service.jobs.first.retryCount, 0);
        expect(service.failedCount, 1);
        expect(service.jobs.first.error, contains('Invalid API key'));
      });

      test('does not retry a completed-source DUPLICATE error', () async {
        // Only a completed source produces DUPLICATE (content_pipeline
        // reuses failed/pending sources for retry instead): it is a
        // permanent outcome, never a transient one worth retrying.
        pipeline.failCount = 100; // always fails
        pipeline.failureError = 'DUPLICATE:src_old:Old Title';

        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/duplicate.pdf',
              fileName: 'duplicate.pdf',
              title: 'Duplicate',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(service.jobs.first.isFailed, isTrue);
        expect(service.jobs.first.retryCount, 0);
        expect(service.failedCount, 1);
        expect(service.jobs.first.error, contains('DUPLICATE'));
      });
    });

    group('status counters', () {
      test('tracks queued, running, completed, failed counts', () async {
        final files = List.generate(3, (i) => BulkUploadFile(
              filePath: '/test/f$i.pdf',
              fileName: 'f$i.pdf',
              title: 'T$i',
              sourceType: SourceType.pdf,
            ));

        await service.enqueueBulk(
          files: files,
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(service.totalCount, 3);
        expect(service.completedCount, 3);
        expect(service.queuedCount, 0);
        expect(service.runningCount, 0);
        expect(service.failedCount, 0);
      });
    });

    group('retryJob', () {
      test('retries a failed job and transitions to completed on success',
          () async {
        pipeline.failCount = 100; // always fails initially
        pipeline.failureError = 'Invalid API key: unauthorized';

        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/retry_manual.pdf',
              fileName: 'retry_manual.pdf',
              title: 'Manual Retry',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(service.jobs.first.isFailed, isTrue);

        // Reset pipeline to succeed and retry manually.
        pipeline.failCount = 0;
        await service.retryJob(service.jobs.first);

        expect(service.jobs.first.isCompleted, isTrue);
        expect(service.jobs.first.retryCount, 1);
      });
    });

    group('cancelJob', () {
      test('a stale cancel reports failure without changing the queue', () {
        var notified = false;
        service.addListener(() => notified = true);
        final result = service.cancelJob('removed');
        expect(result.isFailure, isTrue);
        expect(result.error, 'Job not found: removed');
        expect(service.jobs, isEmpty);
        expect(notified, isFalse);
      });

      test('cancels a pending job', () async {
        pipeline.failCount = 100; // always fails with transient error
        pipeline.failureError = '429';

        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/cancel.pdf',
              fileName: 'cancel.pdf',
              title: 'Cancel',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        final job = service.jobs.first;
        // Job failed and was retried (is pending for retry).
        expect(job.retryAt, isNotNull);
        service.cancelJob(job.id);
        expect(job.retryAt, isNull);

        expect(job.isCancelled, isTrue);
        // The job does not own an in-flight pipeline run, so the shared
        // pipeline must not be signalled (issue #1900).
        expect(pipeline.cancelCallCount, 0);

        // Observe the status after the retry delay fires (#1900): the
        // cancelled job must never transition to running/pending/failed
        // and the pipeline must not run again for it.
        await Future.delayed(
          Duration(
            seconds: BulkIngestionService.retryBaseDelaySeconds + 1,
          ),
        );

        expect(job.isCancelled, isTrue);
        expect(job.isPending, isFalse);
        expect(job.isFailed, isFalse);
        expect(job.retryCount, 1);
        expect(pipeline.callCount, 1);
      });

      test('a cancelled queued job never runs when its task fires (#1900)',
          () async {
        final capturingExecutor = _CapturingIdleExecutor();
        final capturingService = BulkIngestionService(
          pipeline: pipeline,
          idleExecutor: capturingExecutor,
        );

        await capturingService.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/cancel_queued.pdf',
              fileName: 'cancel_queued.pdf',
              title: 'Cancel Queued',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        final job = capturingService.jobs.first;
        expect(job.isPending, isTrue);
        expect(pipeline.callCount, 0);

        capturingService.cancelJob(job.id);
        expect(job.isCancelled, isTrue);
        // Pending cancel must not signal the shared pipeline singleton.
        expect(pipeline.cancelCallCount, 0);

        // The queued idle task fires after the cancel.
        final result = await capturingExecutor.capturedTasks.first();
        expect(result['success'], isFalse);
        expect(pipeline.callCount, 0,
            reason: 'A cancelled job must never reach the pipeline');
        expect(job.isCancelled, isTrue);
      });

      test('a cancelled running job stays cancelled after the pipeline '
          'returns (#1900)', () async {
        pipeline.processGate = Completer<void>();

        final enqueueFuture = service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/cancel_running.pdf',
              fileName: 'cancel_running.pdf',
              title: 'Cancel Running',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        // Let the sync executor enter the pipeline run.
        await Future.delayed(Duration.zero);
        expect(pipeline.callCount, 1);

        final job = service.jobs.first;
        expect(job.isRunning, isTrue);

        service.cancelJob(job.id);
        expect(job.isCancelled, isTrue);
        // This job owns the in-flight run, so the pipeline is signalled.
        expect(pipeline.cancelCallCount, 1);

        // Pipeline returns success after the cancel.
        pipeline.processGate!.complete();
        await enqueueFuture;

        expect(job.isCancelled, isTrue);
        expect(job.isCompleted, isFalse);
        expect(job.isFailed, isFalse);
        expect(job.isPending, isFalse);
      });

      test('a job runs on the resolved pipeline, not the captured one '
          '(#4066)', () async {
        final livePipeline = FakeContentPipeline();
        var resolutions = 0;
        final resolvingService = BulkIngestionService(
          pipeline: pipeline,
          pipelineResolver: () {
            resolutions++;
            return livePipeline;
          },
          idleExecutor: executor,
        );

        await resolvingService.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/live.pdf',
              fileName: 'live.pdf',
              title: 'Live',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(resolutions, 1);
        expect(livePipeline.callCount, 1,
            reason: 'the job must run on the resolved live pipeline');
        expect(pipeline.callCount, 0,
            reason: 'the captured pipeline may hold disposed clients (#4066)');
      });

      test('cancelling a running job signals the pipeline that owns the run '
          '(#4066)', () async {
        final livePipeline = FakeContentPipeline();
        livePipeline.processGate = Completer<void>();
        final resolvingService = BulkIngestionService(
          pipeline: pipeline,
          pipelineResolver: () => livePipeline,
          idleExecutor: executor,
        );

        final enqueueFuture = resolvingService.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/live_cancel.pdf',
              fileName: 'live_cancel.pdf',
              title: 'Live Cancel',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );
        await Future.delayed(Duration.zero);
        final job = resolvingService.jobs.single;
        expect(job.isRunning, isTrue);

        resolvingService.cancelJob(job.id);

        expect(livePipeline.cancelCallCount, 1,
            reason: 'the pipeline that owns the run must be signalled');
        expect(pipeline.cancelCallCount, 0,
            reason: 'the captured pipeline no longer owns the run');

        livePipeline.processGate!.complete();
        await enqueueFuture;
      });

      test('a run that finishes after dispose still ends cleanly', () async {
        final disposable = BulkIngestionService(
          pipeline: pipeline,
          idleExecutor: executor,
        );
        pipeline.processGate = Completer<void>();
        final enqueued = disposable.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/late.pdf',
              fileName: 'late.pdf',
              title: 'Late',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );
        await Future.delayed(Duration.zero);
        final job = disposable.jobs.single;
        expect(job.isRunning, isTrue);

        disposable.dispose();
        pipeline.processGate!.complete();
        await enqueued;

        expect(job.isCompleted, isTrue);
      });

      test('a running job cancel hits only that run, and the next job starts '
          'with a fresh token (#484)', () async {
        pipeline.processGate = Completer<void>();

        final enqueueFuture = service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/run1.pdf',
              fileName: 'run1.pdf',
              title: 'Run 1',
              sourceType: SourceType.pdf,
            ),
            BulkUploadFile(
              filePath: '/test/run2.pdf',
              fileName: 'run2.pdf',
              title: 'Run 2',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        // Let the sync executor enter the first pipeline run only.
        await Future.delayed(Duration.zero);
        expect(pipeline.callCount, 1);
        final firstToken = pipeline.capturedRunTokens.single;
        expect(firstToken, isNotNull);
        expect(firstToken!.isCancelled, isFalse);

        service.cancelJob(service.jobs.first.id);
        expect(firstToken.isCancelled, isTrue);
        expect(pipeline.cancelledRunTokens, contains(same(firstToken)));
        expect(pipeline.cancelCallCount, 1);

        pipeline.processGate!.complete();
        await enqueueFuture;

        expect(pipeline.callCount, 2);
        final secondToken = pipeline.capturedRunTokens.last;
        expect(secondToken, isNotNull);
        expect(secondToken, isNot(same(firstToken)));
        expect(
          secondToken!.isCancelled,
          isFalse,
          reason: 'a new run must never inherit a cancelled run\'s token',
        );
      });

      test('completed job stays completed when cancel is called', () async {
        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/cancel2.pdf',
              fileName: 'cancel2.pdf',
              title: 'Cancel2',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        final job = service.jobs.first;
        service.cancelJob(job.id);

        // Completed jobs can't be cancelled — cancelJob returns early.
        expect(job.isCompleted, isTrue);
      });
    });

    group('notification', () {
      test('notifies listeners when jobs are enqueued', () async {
        var notificationCount = 0;
        service.addListener(() => notificationCount++);

        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/notify.pdf',
              fileName: 'notify.pdf',
              title: 'Notify',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(notificationCount, greaterThan(0));
      });
    });

    group('prep-tool attribution', () {
      test('enqueues via enqueuePrepTool with pdf_ingestion feature and background taskType',
          () async {
        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/prep.pdf',
              fileName: 'prep.pdf',
              title: 'Prep',
              sourceType: SourceType.pdf,
              subjectId: 'chemistry',
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(executor.enqueuedPrepTools.length, 1);
        final captured = executor.enqueuedPrepTools.first;
        expect(captured.feature, PrepCategory.pdfIngestion.taskTypeKey);
        expect(captured.taskType, PrepCategory.pdfIngestion.taskTypeKey);
        expect(captured.requiresHeavy, isTrue);
      });

      test('supplies token estimates for enqueued pdf_ingestion tasks (#884)',
          () async {
        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/estimated.pdf',
              fileName: 'estimated.pdf',
              title: 'Estimated',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(executor.enqueuedPrepTools.length, 1);
        final captured = executor.enqueuedPrepTools.first;
        expect(captured.estimatedInputTokens,
            equals(BulkIngestionService.estimatedIngestionInputTokens));
        expect(captured.estimatedOutputTokens,
            equals(BulkIngestionService.estimatedIngestionOutputTokens));
        expect(
          captured.estimatedInputTokens + captured.estimatedOutputTokens,
          greaterThan(0),
          reason: 'pdf_ingestion tasks must carry an estimate so the '
              'prep-budget category cap can be checked before work starts',
        );
      });

      test('estimate scales with source size and save-only reserves zero '
          '(#2594)', () {
        final small =
            BulkIngestionService.estimateIngestion(sourceChars: 10000);
        final large =
            BulkIngestionService.estimateIngestion(sourceChars: 250000);
        expect(large.total, greaterThan(small.total));

        // A no-LLM save-only job must not reserve anything.
        final saveOnly = BulkIngestionService.estimateIngestion(
          sourceChars: 250000,
          fullPipeline: false,
        );
        expect(saveOnly.total, 0);

        // The 250k-char ceiling is ~84 chunks; the old fixed 10k/2k
        // reservation covered none of them.
        expect(large.input, greaterThan(10000));
      });

      test('passes subjectId for per-subject opt-in enforcement', () async {
        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/subject.pdf',
              fileName: 'subject.pdf',
              title: 'Subject',
              sourceType: SourceType.pdf,
              subjectId: 'biology',
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(executor.enqueuedPrepTools.first.subjectId, 'biology');
      });

      test('passes null subjectId when file has no subject', () async {
        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/nosubject.pdf',
              fileName: 'nosubject.pdf',
              title: 'No Subject',
              sourceType: SourceType.pdf,
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(executor.enqueuedPrepTools.first.subjectId, isNull);
      });

      test('retry path uses prep-tool attribution with correct feature/taskType/subjectId',
          () async {
        pipeline.failCount = 1;
        pipeline.failureError = '429 Too Many Requests';

        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/retry_attr.pdf',
              fileName: 'retry_attr.pdf',
              title: 'Retry Attr',
              sourceType: SourceType.pdf,
              subjectId: 'physics',
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        // First enqueue + first failed attempt.
        expect(executor.enqueuedPrepTools.length, 1);
        expect(executor.enqueuedPrepTools.first.subjectId, 'physics');

        // Wait for the backoff-delayed retry to fire.
        await Future.delayed(
          Duration(seconds: BulkIngestionService.retryBaseDelaySeconds + 1),
        );

        // The retry should also have gone through enqueuePrepTool with the
        // same attribution (feature/taskType/subjectId).
        expect(executor.enqueuedPrepTools.length, 2);
        final retryCall = executor.enqueuedPrepTools[1];
        expect(retryCall.feature, PrepCategory.pdfIngestion.taskTypeKey);
        expect(retryCall.taskType, PrepCategory.pdfIngestion.taskTypeKey);
        expect(retryCall.subjectId, 'physics');
        expect(retryCall.estimatedInputTokens,
            equals(BulkIngestionService.estimatedIngestionInputTokens));
        expect(retryCall.estimatedOutputTokens,
            equals(BulkIngestionService.estimatedIngestionOutputTokens));
      });

      test('manual retryJob uses prep-tool attribution', () async {
        // Force a permanent failure so the job lands in failed state.
        pipeline.failCount = 100;
        pipeline.failureError = 'Invalid API key: unauthorized';

        await service.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/manual_retry.pdf',
              fileName: 'manual_retry.pdf',
              title: 'Manual',
              sourceType: SourceType.pdf,
              subjectId: 'math',
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        expect(executor.enqueuedPrepTools.length, 1);

        // Reset pipeline to succeed, then retry manually.
        pipeline.failCount = 0;
        await service.retryJob(service.jobs.first);

        expect(executor.enqueuedPrepTools.length, 2);
        final retryCall = executor.enqueuedPrepTools[1];
        expect(retryCall.feature, PrepCategory.pdfIngestion.taskTypeKey);
        expect(retryCall.taskType, PrepCategory.pdfIngestion.taskTypeKey);
        expect(retryCall.subjectId, 'math');
      });
    });

    group('per-subject opt-in deferral', () {
      test('BulkIngestionService defers bulk ingestion for student-disabled subject',
          () async {
        // Uses the real IdleExecutor logic with an isPrepEnabledForSubject gate
        // (vision §4.2 per-syllabus opt-in): tokens must never be spent on a
        // syllabus the student toggled off.
        final realExecutor = IdleExecutor(
          isPrepEnabledForSubject: (subjectId) => subjectId != 'chemistry',
        );
        final deferredService = BulkIngestionService(
          pipeline: pipeline,
          idleExecutor: realExecutor,
        );

        await deferredService.enqueueBulk(
          files: [
            BulkUploadFile(
              filePath: '/test/opts_out.pdf',
              fileName: 'opts_out.pdf',
              title: 'Opts Out',
              sourceType: SourceType.pdf,
              subjectId: 'chemistry',
            ),
          ],
          studentId: 's',
          classificationModelId: 'c',
          summarizationModelId: 's2',
          generationModelId: 'g',
        );

        // The real IdleExecutor deferred the chemistry task — pipeline never
        // called, job still pending, task stays in the queue.
        expect(pipeline.callCount, 0,
            reason: 'No tokens may be spent on a disabled subject');
        expect(deferredService.jobs.first.isPending, isTrue);
        expect(
            realExecutor.queue.any((t) => t.subjectId == 'chemistry'), isTrue);

        realExecutor.dispose();
      });
    });

    group('dispose ownership (#840)', () {
      test(
          'disposing the service does not dispose the shared executor: '
          'it stays monitoring, keeps listeners and still runs tasks',
          () async {
        final sharedExecutor = _DisposeTrackingExecutor();
        final sharedService = BulkIngestionService(
          pipeline: pipeline,
          idleExecutor: sharedExecutor,
        );
        await sharedExecutor.startIdleMonitoring(
          interval: const Duration(seconds: 30),
        );
        var notifications = 0;
        sharedExecutor.addListener(() => notifications++);

        sharedService.dispose();

        expect(sharedExecutor.disposeCalled, isFalse,
            reason: 'the shared executor is owned by idleExecutorProvider, '
                'not by BulkIngestionService — disposing the service '
                '(e.g. on a locale change) must not tear it down');
        expect(sharedExecutor.isMonitoring, isTrue,
            reason: 'idle monitoring must survive a service rebuild');

        var ran = false;
        await sharedExecutor.enqueue('still usable', () async {
          ran = true;
        });
        for (var i = 0; i < 100 && !ran; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(ran, isTrue,
            reason: 'the shared executor must still execute tasks after '
                'the bulk service that borrowed it was disposed');
        // enqueue reports persistence only; drain the run's trailing
        // microtasks (listener notification happens in the task's finally).
        await pumpEventQueue();
        expect(notifications, greaterThan(0),
            reason: 'executor listeners must not be cleared by the service');

        // The owner (provider) disposing it still works.
        sharedExecutor.dispose();
        expect(sharedExecutor.disposeCalled, isTrue);
        expect(sharedExecutor.isMonitoring, isFalse);
      });
    });
  });

  // ------------------------------------------------------------------
  // Hive persistence for BulkIngestionJob list (Vision Next-Term §4.2:
  // jobs survive termination). Mirrors LlmTaskManager persistence
  // tests — enqueue + dispose + re-init restores the job list.
  // ------------------------------------------------------------------
  group('BulkIngestionService Hive persistence', () {
    late String hivePath;

    setUp(() async {
      hivePath =
          (await Directory.systemTemp.createTemp('bulk_ingest_persist_')).path;
      Hive.init(hivePath);
      await Hive.openBox(HiveBoxNames.bulkIngestionJobs);
      await Hive.openBox(HiveBoxNames.idleTasks);
      await Hive.box(HiveBoxNames.bulkIngestionJobs).clear();
      await Hive.box(HiveBoxNames.idleTasks).clear();
    });

    tearDown(() async {
      await Hive.close();
      if (hivePath.isNotEmpty) {
        try {
          await Directory(hivePath).delete(recursive: true);
        } catch (e, stack) {
          // Best-effort cleanup.
          printOnFailure('Failed to delete temp Hive directory: $e\n$stack');
        }
      }
    });

    test('cancel removes only the matching deferred task (#354)', () async {
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      await executor.init();
      final pipeline = FakeContentPipeline();
      final service = BulkIngestionService(pipeline: pipeline, idleExecutor: executor);
      await service.init();
      final jobs = await service.enqueueBulk(
        files: [
          for (final name in ['a', 'b'])
            BulkUploadFile(filePath: '/test/$name.pdf', fileName: '$name.pdf',
                title: name, sourceType: SourceType.pdf),
        ],
        studentId: 's', classificationModelId: 'c',
        summarizationModelId: 'm', generationModelId: 'g',
      );
      expect(executor.queuedTasks, hasLength(2));
      expect(service.cancelJob(jobs.first.id).isSuccess, isTrue);
      expect(executor.queuedTasks.single.jobId, jobs.last.id);
      expect(pipeline.callCount, 0);
      service.dispose();
      await service.persistenceComplete;
      final saved = Hive.box(HiveBoxNames.bulkIngestionJobs).get(jobs.first.id);
      expect(saved['status'], 'cancelled');
      executor.dispose();
      await executor.persistenceComplete;
    });

    for (final reject in [false, true]) {
      test('backoff survives restart, enqueue failure = $reject (#485)', () async {
        final pipeline = FakeContentPipeline()
          ..failCount = 1
          ..failureError = '429 Too Many Requests';
        final first = BulkIngestionService(
          pipeline: pipeline, idleExecutor: _SyncIdleExecutor(),
        );
        await first.init();
        await first.enqueueBulk(
          files: [BulkUploadFile(filePath: '/test/r.pdf', fileName: 'r.pdf',
              title: 'Retry', sourceType: SourceType.pdf)],
          studentId: 's', classificationModelId: 'c',
          summarizationModelId: 'm', generationModelId: 'g',
        );
        expect(first.jobs.single.retryAt, isNotNull);
        first.dispose();
        await first.persistenceComplete;

        final restarted = BulkIngestionService(
          pipeline: pipeline, idleExecutor: _SyncIdleExecutor()..rejectEnqueue = reject,
        );
        await restarted.init();
        await Future<void>.delayed(const Duration(seconds: 2));
        final job = restarted.jobs.single;
        expect(job.status, reject ? BulkJobStatus.failed : BulkJobStatus.completed);
        expect(pipeline.callCount, reject ? 1 : 2);
        expect(job.retryAt, isNull);
        restarted.dispose();
        await restarted.persistenceComplete;
      });
    }

    test(
        're-init replaces its reconstructor and dispose releases it '
        '(#2214)', () async {
      final executor = IdleExecutor();
      final service = BulkIngestionService(
        pipeline: FakeContentPipeline(),
        idleExecutor: executor,
      );

      await service.init();
      expect(executor.taskReconstructorCount, equals(1));
      await service.init();
      expect(executor.taskReconstructorCount, equals(1),
          reason: 'repeated init/provider builds must not grow the registry');

      service.dispose();
      expect(executor.taskReconstructorCount, equals(0),
          reason: 'a disposed owner must never be consulted again');

      executor.dispose();
    });

    test(
        'init prunes the oldest finished jobs beyond the cap, keeping '
        'pending work (#2239)', () async {
      final box = Hive.box<dynamic>(HiveBoxNames.bulkIngestionJobs);
      await box.clear();
      final base = DateTime(2026, 1, 1);
      for (var i = 0; i < 12; i++) {
        final job = BulkIngestionJob(
          id: 'bulk_done_$i',
          fileName: 'done_$i.pdf',
          title: 'Done $i',
          filePath: '/test/done_$i.pdf',
          sourceType: SourceType.pdf,
          studentId: 'student-1',
          classificationModelId: 'clf',
          summarizationModelId: 'sum',
          generationModelId: 'gen',
          createdAt: base.add(Duration(minutes: i)),
        )
          ..status = BulkJobStatus.completed
          ..completedAt = base.add(Duration(minutes: i));
        await box.put(job.id, job.toPersistJson());
      }
      final pending = BulkIngestionJob(
        id: 'bulk_pending',
        fileName: 'pending.pdf',
        title: 'Pending',
        filePath: '/test/pending.pdf',
        sourceType: SourceType.pdf,
        studentId: 'student-1',
        classificationModelId: 'clf',
        summarizationModelId: 'sum',
        generationModelId: 'gen',
        createdAt: base.add(const Duration(hours: 1)),
      );
      await box.put(pending.id, pending.toPersistJson());

      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      await executor.init();
      final service = BulkIngestionService(
        pipeline: FakeContentPipeline(),
        idleExecutor: executor,
      );
      await service.init();
      await service.persistenceComplete;

      final finished = service.jobs.where((j) => j.isCompleted).toList();
      expect(finished.length, BulkIngestionService.maxRetainedFinishedJobs);
      // Oldest finished jobs are the ones dropped; newest survive.
      expect(service.jobs.any((j) => j.id == 'bulk_done_0'), isFalse);
      expect(service.jobs.any((j) => j.id == 'bulk_done_1'), isFalse);
      expect(service.jobs.any((j) => j.id == 'bulk_done_11'), isTrue);
      // Pending work is never pruned.
      expect(service.jobs.any((j) => j.id == 'bulk_pending'), isTrue);
      // The persisted box was rewritten to the pruned list, so it no longer
      // grows per run.
      expect(
        box.length,
        BulkIngestionService.maxRetainedFinishedJobs + 1,
      );
      service.dispose();
      await service.persistenceComplete;
      executor.dispose();
    });

    test(
        'BulkIngestionJob toPersistJson/fromPersistJson round-trips all '
        'fields', () {
      final original = BulkIngestionJob(
        id: 'bulk_rt_1',
        fileName: 'textbook.pdf',
        title: 'Textbook',
        filePath: '/docs/textbook.pdf',
        sourceType: SourceType.pdf,
        studentId: 'student-1',
        classificationModelId: 'clf-1',
        summarizationModelId: 'sum-1',
        generationModelId: 'gen-1',
        subjectId: 'math',
        generateQuestions: true,
        generateLessons: false,
        generateSlideDecks: true,
        fullPipeline: true,
        possibleTopics: ['algebra', 'geometry'],
        createdAt: DateTime(2024, 1, 1, 10, 0, 0),
      );
      // Simulate runtime state that should round-trip.
      original.processingStage = ProcessingStatus.classifying;
      original.description = 'Classifying content';
      original.status = BulkJobStatus.deferred;
      original.error = '429 rate limited';
      original.retryCount = 2;
      original.startedAt = DateTime(2024, 1, 1, 10, 5, 0);
      original.completedAt = DateTime(2024, 1, 1, 11, 0, 0);
      original.sourceId = 'src_1';

      final json = original.toPersistJson();
      final restored = BulkIngestionJob.fromPersistJson(json);

      expect(restored.id, equals('bulk_rt_1'));
      expect(restored.fileName, equals('textbook.pdf'));
      expect(restored.title, equals('Textbook'));
      expect(restored.filePath, equals('/docs/textbook.pdf'));
      expect(restored.sourceType, equals(SourceType.pdf));
      expect(restored.studentId, equals('student-1'));
      expect(restored.classificationModelId, equals('clf-1'));
      expect(restored.summarizationModelId, equals('sum-1'));
      expect(restored.generationModelId, equals('gen-1'));
      expect(restored.subjectId, equals('math'));
      expect(restored.generateQuestions, isTrue);
      expect(restored.generateLessons, isFalse);
      expect(restored.generateSlideDecks, isTrue);
      expect(restored.fullPipeline, isTrue);
      expect(restored.possibleTopics, equals(['algebra', 'geometry']));
      expect(restored.createdAt, equals(DateTime(2024, 1, 1, 10, 0, 0)));
      // Mutable pipeline state.
      expect(restored.processingStage, equals(ProcessingStatus.classifying));
      expect(restored.description, equals('Classifying content'));
      expect(restored.status, equals(BulkJobStatus.deferred));
      expect(restored.error, equals('429 rate limited'));
      expect(restored.retryCount, equals(2));
      expect(restored.startedAt, equals(DateTime(2024, 1, 1, 10, 5, 0)));
      expect(restored.completedAt, equals(DateTime(2024, 1, 1, 11, 0, 0)));
      expect(restored.sourceId, equals('src_1'));
    });

    group('BulkIngestionJob.queuedSourceIds (#3739)', () {
      BulkIngestionJob job({
        required String id,
        String? sourceId,
        BulkJobStatus status = BulkJobStatus.pending,
      }) {
        final created = BulkIngestionJob(
          id: id,
          fileName: '$id.pdf',
          title: id,
          filePath: '/docs/$id.pdf',
          sourceType: SourceType.pdf,
          studentId: 'student-1',
          classificationModelId: 'clf',
          summarizationModelId: 'sum',
          generationModelId: 'gen',
        );
        created.status = status;
        created.sourceId = sourceId;
        return created;
      }

      test('keeps sources owned by non-terminal jobs', () {
        final ids = BulkIngestionJob.queuedSourceIds([
          job(id: 'pending', sourceId: 'src_pending').toPersistJson(),
          job(
            id: 'deferred',
            sourceId: 'src_deferred',
            status: BulkJobStatus.deferred,
          ).toPersistJson(),
          job(
            id: 'running',
            sourceId: 'src_running',
            status: BulkJobStatus.running,
          ).toPersistJson(),
        ]);

        expect(ids, {'src_pending', 'src_deferred', 'src_running'});
      });

      test('ignores terminal jobs and jobs without a source', () {
        final ids = BulkIngestionJob.queuedSourceIds([
          job(
            id: 'completed',
            sourceId: 'src_completed',
            status: BulkJobStatus.completed,
          ).toPersistJson(),
          job(
            id: 'failed',
            sourceId: 'src_failed',
            status: BulkJobStatus.failed,
          ).toPersistJson(),
          job(
            id: 'cancelled',
            sourceId: 'src_cancelled',
            status: BulkJobStatus.cancelled,
          ).toPersistJson(),
          job(id: 'nosource').toPersistJson(),
        ]);

        expect(ids, isEmpty);
      });

      test('skips unreadable entries instead of hiding every other job', () {
        final ids = BulkIngestionJob.queuedSourceIds([
          {'id': 'broken'},
          'not a map',
          job(id: 'ok', sourceId: 'src_ok').toPersistJson(),
        ]);

        expect(ids, {'src_ok'});
      });
    });

    test('portal cancel of a queued ingestion task cancels its job (#577)',
        () async {
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      final service = BulkIngestionService(
        pipeline: FakeContentPipeline(),
        idleExecutor: executor,
      );
      await executor.init();
      await service.init();

      await service.enqueueBulk(
        files: const [
          BulkUploadFile(
            filePath: '/test/portal_cancel.pdf',
            fileName: 'portal_cancel.pdf',
            title: 'Portal Cancel',
            sourceType: SourceType.pdf,
          ),
        ],
        studentId: 'student-1',
        classificationModelId: 'clf',
        summarizationModelId: 'sum',
        generationModelId: 'gen',
      );

      final job = service.jobs.single;
      expect(job.isPending, isTrue,
          reason: 'quiet hours keep the ingestion task queued');
      final task = executor.queuedTasks.single;
      expect(task.jobId, job.id);

      // The student presses cancel in the task portal.
      expect(executor.cancelQueuedTask(task.id), isTrue);

      expect(job.isCancelled, isTrue,
          reason: 'the durable job must not be orphaned by the portal cancel');
      expect(executor.queuedTasks, isEmpty);

      await service.persistenceComplete;
      await executor.persistenceComplete;
      final persisted =
          Hive.box(HiveBoxNames.bulkIngestionJobs).get(job.id) as Map?;
      expect(persisted?['status'], 'cancelled',
          reason: 'the cancelled status must survive a restart');
    });

    test('generateSlideDecks forwards from BulkUploadFile to the '
        'pipeline (#2741)', () async {
      final pipeline = FakeContentPipeline();
      final service = BulkIngestionService(
        pipeline: pipeline,
        idleExecutor: _SyncIdleExecutor(),
      );
      final jobs = await service.enqueueBulk(
        files: const [
          BulkUploadFile(
            filePath: '/test/deck.pdf',
            fileName: 'deck.pdf',
            title: 'Deck',
            sourceType: SourceType.pdf,
            generateSlideDecks: true,
          ),
        ],
        studentId: 'student-1',
        classificationModelId: 'clf-1',
        summarizationModelId: 'sum-1',
        generationModelId: 'gen-1',
      );

      expect(jobs.single.generateSlideDecks, isTrue);
      expect(pipeline.lastGenerateSlideDecks, isTrue);
    });

    test('legacy persisted job without generateSlideDecks restores '
        'as false (#2741)', () {
      final job = BulkIngestionJob(
        id: 'bulk_legacy_1',
        fileName: 'legacy.pdf',
        title: 'Legacy',
        filePath: '/docs/legacy.pdf',
        sourceType: SourceType.pdf,
        studentId: 'student-1',
        classificationModelId: 'clf-1',
        summarizationModelId: 'sum-1',
        generationModelId: 'gen-1',
      );
      final json = job.toPersistJson()..remove('generateSlideDecks');

      final restored = BulkIngestionJob.fromPersistJson(json);
      expect(restored.generateSlideDecks, isFalse);
    });

    test(
        'enqueued jobs survive dispose + re-init '
        '(simulated app restart)', () async {
      final pipeline = FakeContentPipeline();
      // Real IdleExecutor with quiet-hours always deferring so tasks
      // stay in the queue (not executed) and jobs stay pending.
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      await executor.init();

      final service = BulkIngestionService(
        pipeline: pipeline,
        idleExecutor: executor,
      );
      await service.init();

      final jobs = await service.enqueueBulk(
        files: [
          BulkUploadFile(
            filePath: '/test/persist_a.pdf',
            fileName: 'persist_a.pdf',
            title: 'Persist A',
            sourceType: SourceType.pdf,
            subjectId: 'math',
          ),
          BulkUploadFile(
            filePath: '/test/persist_b.pdf',
            fileName: 'persist_b.pdf',
            title: 'Persist B',
            sourceType: SourceType.pdf,
            subjectId: 'physics',
          ),
        ],
        studentId: 'student-1',
        classificationModelId: 'clf',
        summarizationModelId: 'sum',
        generationModelId: 'gen',
      );

      expect(jobs.length, 2);
      // Pipeline should NOT have been called — tasks are deferred for quiet-hours.
      expect(pipeline.callCount, 0,
          reason: 'Deferred tasks must not trigger pipeline');

      // Flush persistence writes, then dispose (flushes again).
      await service.persistenceComplete;
      await executor.persistenceComplete;
      service.dispose();
      await executor.persistenceComplete;

      // Simulate app restart.
      final executor2 = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      await executor2.init();

      final restoredService = BulkIngestionService(
        pipeline: pipeline,
        idleExecutor: executor2,
      );
      await restoredService.init();

      // Both jobs restored with correct fields.
      expect(restoredService.jobs.length, equals(2));
      final jobA = restoredService.jobs
          .firstWhere((j) => j.fileName == 'persist_a.pdf');
      expect(jobA.title, equals('Persist A'));
      expect(jobA.subjectId, equals('math'));
      expect(jobA.isPending, isTrue);
      expect(jobA.sourceId, isNull);

      final jobB = restoredService.jobs
          .firstWhere((j) => j.fileName == 'persist_b.pdf');
      expect(jobB.title, equals('Persist B'));
      expect(jobB.subjectId, equals('physics'));
      expect(jobB.isPending, isTrue);

      // The idle task queue should also be restored — the two deferred
      // prep tasks that BulkIngestionService enqueued.
      expect(executor2.queue.length, equals(2));
      // Restored idle tasks carry their jobId so the reconstructor can
      // re-attach the closure after restart.
      expect(
        executor2.queue.any((t) => t.jobId == jobA.id),
        isTrue,
      );
      expect(
        executor2.queue.any((t) => t.jobId == jobB.id),
        isTrue,
      );

      restoredService.dispose();
      await restoredService.persistenceComplete;
      await executor2.persistenceComplete;
    });

    test(
        'restored idle tasks carry jobId so the reconstructor can '
        're-attach closures after restart', () async {
      final pipeline = FakeContentPipeline();
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      await executor.init();

      final service = BulkIngestionService(
        pipeline: pipeline,
        idleExecutor: executor,
      );
      await service.init();

      await service.enqueueBulk(
        files: [
          BulkUploadFile(
            filePath: '/test/resume.pdf',
            fileName: 'resume.pdf',
            title: 'Resume Test',
            sourceType: SourceType.pdf,
            subjectId: 'biology',
          ),
        ],
        studentId: 's',
        classificationModelId: 'c',
        summarizationModelId: 's2',
        generationModelId: 'g',
      );

      await service.persistenceComplete;
      await executor.persistenceComplete;
      service.dispose();
      await executor.persistenceComplete;

      // Restart.
      final executor2 = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      await executor2.init();

      final service2 = BulkIngestionService(
        pipeline: pipeline,
        idleExecutor: executor2,
      );
      await service2.init();

      // The idle task is restored without a closure but carries its jobId,
      // which the service's reconstructor uses to look up the restored job
      // and rebuild the _processJob(job) closure at execution time.
      expect(executor2.queue.length, equals(1));
      final idleTask = executor2.queue.first;
      expect(idleTask.taskFn, isNull,
          reason: 'On-disk tasks arrive without a closure; the '
              'reconstructor re-attaches it on processNext()');
      expect(idleTask.jobId, isNotNull);
      expect(idleTask.isCompleted, isFalse);
      expect(idleTask.error, isNull);

      // The restored job has the same id as the idle task's jobId, so the
      // reconstructor can find it.
      final restoredJob =
          service2.jobs.firstWhere((j) => j.id == idleTask.jobId);
      expect(restoredJob.fileName, equals('resume.pdf'));
      expect(restoredJob.subjectId, equals('biology'));
      expect(restoredJob.isPending, isTrue);

      service2.dispose();
      await service2.persistenceComplete;
      await executor2.persistenceComplete;
    });

    test('each job is persisted before its idle task is enqueued (#2474)',
        () async {
      final box = Hive.box<dynamic>(HiveBoxNames.bulkIngestionJobs);
      final executor = _SyncIdleExecutor()
        ..onEnqueuePrepTool = (jobId) => jobId != null && box.containsKey(jobId);
      final service = BulkIngestionService(
        pipeline: FakeContentPipeline(),
        idleExecutor: executor,
      );
      await service.init();

      await service.enqueueBulk(
        files: const [
          BulkUploadFile(
            filePath: '/test/a.pdf',
            fileName: 'a.pdf',
            title: 'A',
            sourceType: SourceType.pdf,
          ),
          BulkUploadFile(
            filePath: '/test/b.pdf',
            fileName: 'b.pdf',
            title: 'B',
            sourceType: SourceType.pdf,
          ),
        ],
        studentId: 's',
        classificationModelId: 'c',
        summarizationModelId: 's2',
        generationModelId: 'g',
      );

      // At every enqueue the owning job was already on disk, closing the
      // crash window between task persist and job persist.
      expect(executor.probeResults, [isTrue, isTrue]);

      service.dispose();
      await service.persistenceComplete;
    });

    test('a restored idle task with no persisted job does not block the '
        'queue (#2474)', () async {
      final idleBox = Hive.box<dynamic>(HiveBoxNames.idleTasks);
      final jobsBox = Hive.box<dynamic>(HiveBoxNames.bulkIngestionJobs);

      final job = BulkIngestionJob(
        id: 'bulk_owned_2474',
        fileName: 'owned.pdf',
        title: 'Owned',
        filePath: '/test/owned.pdf',
        sourceType: SourceType.pdf,
        studentId: 's',
        classificationModelId: 'c',
        summarizationModelId: 's2',
        generationModelId: 'g',
      );
      await jobsBox.put(job.id, job.toPersistJson());

      // The crash window: the idle task reached disk, its job did not.
      final orphan = IdleTask(
        id: 'idle_orphan_2474',
        description: 'Ingest orphan',
        createdAt: DateTime(2024, 1, 1),
        feature: PrepCategory.pdfIngestion.taskTypeKey,
        taskType: PrepCategory.pdfIngestion.taskTypeKey,
        requiresHeavy: true,
        jobId: 'bulk_missing_2474',
      );
      final owned = IdleTask(
        id: 'idle_owned_2474',
        description: 'Ingest owned',
        createdAt: DateTime(2024, 1, 1, 0, 0, 1),
        feature: PrepCategory.pdfIngestion.taskTypeKey,
        taskType: PrepCategory.pdfIngestion.taskTypeKey,
        requiresHeavy: true,
        jobId: job.id,
      );
      await idleBox.put(orphan.id, orphan.toPersistJson());
      await idleBox.put(owned.id, owned.toPersistJson());

      final executor = IdleExecutor();
      await executor.init();
      expect(executor.queue.length, 2);

      final pipeline = FakeContentPipeline();
      final service = BulkIngestionService(
        pipeline: pipeline,
        idleExecutor: executor,
      );
      await service.init();

      await executor.processNext();
      await executor.processNext();

      // Without the orphan drain the executor would keep picking the
      // unmatched first task and the owned task would never run.
      expect(pipeline.callCount, 1);
      expect(
        executor.queue.firstWhere((t) => t.id == orphan.id).isCompleted,
        isTrue,
      );

      service.dispose();
      await service.persistenceComplete;
      await executor.persistenceComplete;
    });

    test(
        'a job enqueued before the box finishes opening survives init '
        'and restored jobs are not duplicated (#1899)', () async {
      final box = Hive.box<dynamic>(HiveBoxNames.bulkIngestionJobs);

      // One job persisted by a previous process.
      final persistedJob = BulkIngestionJob(
        id: 'bulk_persisted_1899',
        fileName: 'persisted.pdf',
        title: 'Persisted',
        filePath: '/test/persisted.pdf',
        sourceType: SourceType.pdf,
        studentId: 'student-1',
        classificationModelId: 'clf',
        summarizationModelId: 'sum',
        generationModelId: 'gen',
        createdAt: DateTime(2024, 1, 1, 9, 0, 0),
      );
      await box.put(persistedJob.id, persistedJob.toPersistJson());

      final pipeline = FakeContentPipeline();
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      await executor.init();

      // Simulate the delayed box open: init() is still awaiting the box
      // when the enqueue below happens (the provider fires init()
      // unawaited in production).
      final boxGate = Completer<Box<dynamic>>();
      final service = BulkIngestionService(
        pipeline: pipeline,
        idleExecutor: executor,
        boxOpener: (name) {
          expect(name, HiveBoxNames.bulkIngestionJobs);
          return boxGate.future;
        },
      );

      final initFuture = service.init();

      final created = await service.enqueueBulk(
        files: [
          BulkUploadFile(
            filePath: '/test/live.pdf',
            fileName: 'live.pdf',
            title: 'Live',
            sourceType: SourceType.pdf,
            subjectId: 'math',
          ),
        ],
        studentId: 'student-1',
        classificationModelId: 'clf',
        summarizationModelId: 'sum',
        generationModelId: 'gen',
      );
      final liveJob = created.first;
      // Sanity: live job is queued while the box is still opening, and
      // the deferred executor has not run the pipeline.
      expect(service.jobs.map((j) => j.id), contains(liveJob.id));
      expect(pipeline.callCount, 0);

      // The box finishes opening; restored jobs merge by id.
      boxGate.complete(box);
      await initFuture;
      await service.persistenceComplete;

      final ids = service.jobs.map((j) => j.id).toList();
      expect(ids, contains(persistedJob.id));
      expect(ids, contains(liveJob.id));
      expect(ids.toSet().length, ids.length,
          reason: 'Restored persisted jobs must not be duplicated');
      expect(service.jobs.length, 2);
      expect(
        service.jobs.firstWhere((j) => j.id == liveJob.id).fileName,
        equals('live.pdf'),
      );
      expect(
        service.jobs.firstWhere((j) => j.id == persistedJob.id).fileName,
        equals('persisted.pdf'),
      );

      // The merged list was persisted after load, so the live job (whose
      // enqueue-time persist was a no-op) reached the box too.
      expect(box.containsKey(liveJob.id), isTrue);
      expect(box.containsKey(persistedJob.id), isTrue);

      service.dispose();
      await service.persistenceComplete;
      await executor.persistenceComplete;
    });

    test(
        'a failed jobs-box open keeps the queue usable and a retry persists '
        'live + restored jobs (#4120)', () async {
      final box = Hive.box<dynamic>(HiveBoxNames.bulkIngestionJobs);

      // One job persisted by a previous process.
      final persistedJob = BulkIngestionJob(
        id: 'bulk_persisted_4120',
        fileName: 'persisted.pdf',
        title: 'Persisted',
        filePath: '/test/persisted.pdf',
        sourceType: SourceType.pdf,
        studentId: 'student-1',
        classificationModelId: 'clf',
        summarizationModelId: 'sum',
        generationModelId: 'gen',
        createdAt: DateTime(2024, 1, 1, 9, 0, 0),
      );
      await box.put(persistedJob.id, persistedJob.toPersistJson());

      final pipeline = FakeContentPipeline();
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      await executor.init();

      var failOpen = true;
      final service = BulkIngestionService(
        pipeline: pipeline,
        idleExecutor: executor,
        boxOpener: (name) async {
          expect(name, HiveBoxNames.bulkIngestionJobs);
          if (failOpen) throw StateError('box unavailable');
          return box;
        },
      );

      final initResult = await service.init();
      expect(initResult.isFailure, isTrue);
      expect(service.persistenceInitResult, isNotNull);
      expect(service.persistenceInitResult!.isFailure, isTrue);
      expect(service.persistenceInitResult!.error, contains('box unavailable'));

      // The in-memory queue stays usable while persistence is down.
      final created = await service.enqueueBulk(
        files: [
          BulkUploadFile(
            filePath: '/test/live.pdf',
            fileName: 'live.pdf',
            title: 'Live',
            sourceType: SourceType.pdf,
            subjectId: 'math',
          ),
        ],
        studentId: 'student-1',
        classificationModelId: 'clf',
        summarizationModelId: 'sum',
        generationModelId: 'gen',
      );
      final liveJob = created.first;
      await service.persistenceComplete;
      expect(service.jobs.map((j) => j.id), contains(liveJob.id));
      // Nothing was written while the box was unavailable.
      expect(box.containsKey(liveJob.id), isFalse);

      // Retry with a working opener: the merge restores the persisted job
      // and the live job queued while the box was down reaches disk too.
      failOpen = false;
      final retryResult = await service.retryPersistenceInit();
      expect(retryResult.isSuccess, isTrue);
      expect(service.persistenceInitResult!.isSuccess, isTrue);
      await service.persistenceComplete;

      final ids = service.jobs.map((j) => j.id).toList();
      expect(ids, contains(persistedJob.id));
      expect(ids, contains(liveJob.id));
      expect(ids.toSet().length, ids.length,
          reason: 'Restored persisted jobs must not be duplicated');
      expect(box.containsKey(liveJob.id), isTrue);
      expect(box.containsKey(persistedJob.id), isTrue);

      service.dispose();
      await service.persistenceComplete;
      await executor.persistenceComplete;
    });

    for (final opens in [true, false]) {
      test(
          'a jobs box that ${opens ? 'opens' : 'fails to open'} after dispose '
          'is reported and touches nothing', () async {
        final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
        await executor.init();
        final boxGate = Completer<Box<dynamic>>();
        final service = BulkIngestionService(
          pipeline: FakeContentPipeline(),
          idleExecutor: executor,
          boxOpener: (_) => boxGate.future,
        );
        var notified = 0;
        service.addListener(() => notified++);

        // The provider fires init() unawaited, so its container can be
        // disposed while the box is still opening.
        final opening = service.init();
        service.dispose();
        if (opens) {
          boxGate.complete(Hive.box<dynamic>(HiveBoxNames.bulkIngestionJobs));
        } else {
          boxGate.completeError(StateError('box unavailable'));
        }

        expect((await opening).isFailure, isTrue);
        expect(service.persistenceInitResult?.isFailure, isTrue);
        expect(notified, 0);
        await service.persistenceComplete;
        await executor.persistenceComplete;
      });
    }

    test(
        'job state mutated just before dispose reaches the box (#1902)',
        () async {
      final pipeline = FakeContentPipeline();
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      await executor.init();

      final service = BulkIngestionService(
        pipeline: pipeline,
        idleExecutor: executor,
      );
      await service.init();

      final created = await service.enqueueBulk(
        files: [
          BulkUploadFile(
            filePath: '/test/dispose_a.pdf',
            fileName: 'dispose_a.pdf',
            title: 'Dispose A',
            sourceType: SourceType.pdf,
            subjectId: 'math',
          ),
        ],
        studentId: 'student-1',
        classificationModelId: 'clf',
        summarizationModelId: 'sum',
        generationModelId: 'gen',
      );
      final job = created.first;

      // Flush the enqueue-time persist so the box holds the original
      // state, then mutate the job without any explicit persist.
      await service.persistenceComplete;
      final box = Hive.box<dynamic>(HiveBoxNames.bulkIngestionJobs);
      final before =
          Map<String, dynamic>.from(box.get(job.id) as Map);
      expect(before['description'], isNot('Mutated just before dispose'));

      job.description = 'Mutated just before dispose';
      job.error = 'mutated-before-dispose';

      service.dispose();
      await service.persistenceComplete;

      final after = Map<String, dynamic>.from(box.get(job.id) as Map);
      expect(after['description'], equals('Mutated just before dispose'));
      expect(after['error'], equals('mutated-before-dispose'));
      expect(after['status'], equals(BulkJobStatus.pending.name));

      await executor.persistenceComplete;
    });

    test(
        'enqueuing while a save is in flight persists every job '
        'without ConcurrentModificationError (#1771)', () async {
      final pipeline = FakeContentPipeline();
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      await executor.init();

      final service = BulkIngestionService(
        pipeline: pipeline,
        idleExecutor: executor,
      );
      await service.init();

      BulkUploadFile file(int i) => BulkUploadFile(
            filePath: '/test/race_$i.pdf',
            fileName: 'race_$i.pdf',
            title: 'Race $i',
            sourceType: SourceType.pdf,
            subjectId: 'math',
          );

      // First batch schedules a box save; enqueue a second batch while
      // that save may still be in flight (do not await persistence
      // between the two).
      final first = await service.enqueueBulk(
        files: List.generate(30, file),
        studentId: 'student-1',
        classificationModelId: 'clf',
        summarizationModelId: 'sum',
        generationModelId: 'gen',
      );
      final second = await service.enqueueBulk(
        files: List.generate(30, (i) => file(100 + i)),
        studentId: 'student-1',
        classificationModelId: 'clf',
        summarizationModelId: 'sum',
        generationModelId: 'gen',
      );
      await service.persistenceComplete;
      await executor.persistenceComplete;

      final box = Hive.box(HiveBoxNames.bulkIngestionJobs);
      expect(box.length, equals(first.length + second.length));
      for (final job in [...first, ...second]) {
        expect(box.containsKey(job.id), isTrue,
            reason: 'job ${job.id} missing from box');
      }

      service.dispose();
      await service.persistenceComplete;
      await executor.persistenceComplete;
    });
  });
}
