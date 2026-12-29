import 'dart:async';
import 'dart:io' show File;

import 'package:studyking/core/utils/secret_redaction.dart';
import 'package:studyking/core/data/box_memory_owner.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier, VoidCallback;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/prep_budget.dart' show PrepCategory;
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/token_estimator.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/ingestion/services/content_pipeline.dart';

/// A file selected for bulk ingestion, carrying the metadata that
/// [ContentPipeline.processFullPipeline] needs per source.
class BulkUploadFile {
  final String filePath;
  final String fileName;
  final String title;
  final SourceType sourceType;
  final String subjectId;
  final bool generateQuestions;
  final bool generateLessons;
  final bool generateSlideDecks;
  final bool generateFlashcards;
  final bool fullPipeline;

  /// Whether the upload was marked as a syllabus. Carried separately from
  /// [sourceType] so media files keep their real type (OCR/ASR) while the
  /// extracted text is still treated as a syllabus (#2605).
  final bool syllabusMode;

  /// Approximate source length in characters, used by the shared
  /// [TokenEstimator] to reserve a realistic prep budget for this file
  /// (#2594). When 0, the service stats the file on disk and the estimator
  /// falls back to its representative default if that fails.
  final int sourceChars;

  const BulkUploadFile({
    required this.filePath,
    required this.fileName,
    required this.title,
    required this.sourceType,
    this.subjectId = '',
    this.generateQuestions = false,
    this.generateLessons = false,
    this.generateSlideDecks = false,
    this.generateFlashcards = false,
    this.fullPipeline = true,
    this.syllabusMode = false,
    this.sourceChars = 0,
  });
}

/// Current state of a single file in the bulk ingestion queue.
enum BulkJobStatus {
  /// Enqueued and waiting for the [IdleExecutor] to pick it up.
  pending,

  /// Deferred because the [IdleExecutor] detected quiet-hours or
  /// CPU/battery pressure (Vision Next-Term §4.2/§4.3).
  deferred,

  /// Actively being processed through [ContentPipeline].
  running,

  /// Processed successfully - a [Source] was created and stored.
  completed,

  /// Failed and not eligible for further automatic retry.
  failed,

  /// Cancelled by the student before or during processing.
  cancelled,
}

/// Tracks the lifecycle of one file through the bulk ingestion pipeline.
///
/// The processing configuration (file path, model IDs, etc.) is captured at
/// enqueue time and stored on the job so that retries can re-submit the same
/// configuration without re-reading screen state.
class BulkIngestionJob {
  final String id;
  final String fileName;
  final String title;
  final String filePath;
  final SourceType sourceType;
  final String subjectId;
  final bool generateQuestions;
  final bool generateLessons;
  final bool generateSlideDecks;
  final bool generateFlashcards;
  final bool fullPipeline;

  /// Syllabus intent independent of [sourceType] (#2605).
  final bool syllabusMode;
  final String studentId;
  final String classificationModelId;
  final String summarizationModelId;
  final String generationModelId;
  final List<String> possibleTopics;

  /// Source length in characters captured at enqueue time so retries keep
  /// the same prep-budget estimate (#2594). 0 for jobs persisted before the
  /// field existed.
  final int sourceChars;
  final DateTime createdAt;

  /// Pipeline stage (extracting, classifying, ...) reported by the
  /// pipeline's `onProgress` callback.
  ProcessingStatus? processingStage;

  /// Human-readable description of the current stage, for the UI.
  String description = '';

  BulkJobStatus status = BulkJobStatus.pending;
  String error = '';
  int retryCount = 0;
  DateTime? retryAt;
  DateTime? startedAt;
  DateTime? completedAt;
  String? sourceId;

  bool get isPending =>
      status == BulkJobStatus.pending || status == BulkJobStatus.deferred;
  bool get isRunning => status == BulkJobStatus.running;
  bool get isCompleted => status == BulkJobStatus.completed;
  bool get isFailed => status == BulkJobStatus.failed;
  bool get isCancelled => status == BulkJobStatus.cancelled;

  BulkIngestionJob({
    required this.id,
    required this.fileName,
    required this.title,
    required this.filePath,
    required this.sourceType,
    required this.studentId,
    required this.classificationModelId,
    required this.summarizationModelId,
    required this.generationModelId,
    this.subjectId = '',
    this.generateQuestions = false,
    this.generateLessons = false,
    this.generateSlideDecks = false,
    this.generateFlashcards = false,
    this.fullPipeline = true,
    this.syllabusMode = false,
    this.possibleTopics = const [],
    this.sourceChars = 0,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  /// Serialisable snapshot used for Hive persistence. The job is a pure data
  /// object (no executable closures) so all fields round-trip cleanly; the
  /// `IdleExecutor` task closure that drives `_processJob` is rebuilt from the
  /// `id` by the [TaskReconstructor] registered in [BulkIngestionService.init]
  /// (Vision Next-Term §4.1).
  Map<String, dynamic> toPersistJson() => {
        'id': id,
        'fileName': fileName,
        'title': title,
        'filePath': filePath,
        'sourceType': sourceType.name,
        'subjectId': subjectId,
        'generateQuestions': generateQuestions,
        'generateLessons': generateLessons,
        'generateSlideDecks': generateSlideDecks,
        'generateFlashcards': generateFlashcards,
        'fullPipeline': fullPipeline,
        'syllabusMode': syllabusMode,
        'studentId': studentId,
        'classificationModelId': classificationModelId,
        'summarizationModelId': summarizationModelId,
        'generationModelId': generationModelId,
        'possibleTopics': possibleTopics,
        'sourceChars': sourceChars,
        'createdAt': createdAt.toIso8601String(),
        'processingStage': processingStage?.name,
        'description': description,
        'status': status.name,
        'error': error,
        'retryCount': retryCount,
        'retryAt': retryAt?.toIso8601String(),
        'startedAt': startedAt?.toIso8601String(),
        'completedAt': completedAt?.toIso8601String(),
        'sourceId': sourceId,
      };

  factory BulkIngestionJob.fromPersistJson(Map<String, dynamic> json) {
    final job = BulkIngestionJob(
      id: json['id'] as String,
      fileName: json['fileName'] as String,
      title: json['title'] as String,
      filePath: json['filePath'] as String,
      sourceType: _sourceTypeFromName(json['sourceType'] as String?),
      studentId: json['studentId'] as String,
      classificationModelId: json['classificationModelId'] as String,
      summarizationModelId: json['summarizationModelId'] as String,
      generationModelId: json['generationModelId'] as String,
      subjectId: json['subjectId'] as String? ?? '',
      generateQuestions: json['generateQuestions'] as bool? ?? false,
      generateLessons: json['generateLessons'] as bool? ?? false,
      // Jobs persisted before #2741 have no slide-deck flag; default off.
      generateSlideDecks: json['generateSlideDecks'] as bool? ?? false,
      generateFlashcards: json['generateFlashcards'] as bool? ?? false,
      fullPipeline: json['fullPipeline'] as bool? ?? true,
      // Jobs persisted before #2605 have no syllabus flag; default off.
      syllabusMode: json['syllabusMode'] as bool? ?? false,
      possibleTopics: (json['possibleTopics'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
      // Jobs persisted before #2594 have no source size; 0 lets the shared
      // estimator fall back to its representative default.
      sourceChars: (json['sourceChars'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
    // Mutable pipeline state is restored via cascade (the constructor only
    // captures the immutable configuration above).
    return job
      ..processingStage = _processingStatusFromName(json['processingStage'] as String?)
      ..description = json['description'] as String? ?? ''
      ..status = _bulkJobStatusFromName(json['status'] as String?)
      ..error = json['error'] as String? ?? ''
      ..retryCount = (json['retryCount'] as num?)?.toInt() ?? 0
      ..retryAt = DateTime.tryParse(json['retryAt'] as String? ?? '')
      ..startedAt = json['startedAt'] != null
          ? DateTime.parse(json['startedAt'] as String)
          : null
      ..completedAt = json['completedAt'] != null
          ? DateTime.parse(json['completedAt'] as String)
          : null
      ..sourceId = json['sourceId'] as String?;
  }

  static SourceType _sourceTypeFromName(String? name) {
    if (name == null) return SourceType.document;
    return SourceType.values.firstWhere(
      (e) => e.name == name,
      orElse: () => SourceType.document,
    );
  }

  static ProcessingStatus? _processingStatusFromName(String? name) {
    if (name == null) return null;
    return ProcessingStatus.values.firstWhere(
      (e) => e.name == name,
      orElse: () => ProcessingStatus.pending,
    );
  }

  static BulkJobStatus _bulkJobStatusFromName(String? name) {
    if (name == null) return BulkJobStatus.pending;
    return BulkJobStatus.values.firstWhere(
      (e) => e.name == name,
      orElse: () => BulkJobStatus.pending,
    );
  }

  static final Logger _logger = const Logger('BulkIngestionJob');

  /// Source ids still owned by a non-terminal persisted job entry (#3739).
  ///
  /// Startup source reconciliation must not mark these failed: the job is
  /// restored and keeps working on them. Entries that cannot be decoded are
  /// skipped (a single malformed record must not hide every other queued
  /// job), so the returned keep-set errs on the side of keeping sources.
  static Set<String> queuedSourceIds(Iterable<dynamic> persistedJobs) {
    final ids = <String>{};
    for (final entry in persistedJobs) {
      if (entry is! Map) continue;
      try {
        final job = BulkIngestionJob.fromPersistJson(
          Map<String, dynamic>.from(entry),
        );
        if (job.isCompleted || job.isFailed || job.isCancelled) continue;
        final sourceId = job.sourceId;
        if (sourceId != null && sourceId.isNotEmpty) ids.add(sourceId);
      } catch (e) {
        _logger.w('Skipping unreadable persisted bulk ingestion job', e);
      }
    }
    return ids;
  }
}

/// Manages bulk ingestion of study materials (PDFs, notes, etc.) through a
/// background queue powered by [IdleExecutor] (Vision Next-Term §4.1).
///
/// Students multi-select many files at once; each file is enqueued as a
/// background [IdleTask] that processes through [ContentPipeline] without
/// blocking the UI thread. Progress is tracked per file, and failed files
/// are retried on transient errors (429, timeout, network).
///
/// The job list is persisted to the `bulkIngestionJobs` Hive box so that
/// "Prepare while I'm away" survives app termination (Vision Next-Term §4.2):
/// on `init()` the jobs are restored and their executable closures re-attached
/// via the [IdleExecutor]'s [TaskReconstructor].
class BulkIngestionService extends ChangeNotifier implements BoxMemoryOwner {
  static final Logger _logger = const Logger('BulkIngestionService');

  /// Pipeline used when no [pipelineResolver] is attached (tests and callers
  /// that own a single pipeline).
  final ContentPipeline _pipeline;

  /// Resolves the current pipeline for each queued job (#4066).
  ///
  /// The pipeline provider rebuilds when volatile inputs change (locale,
  /// model router, OCR mode) and Riverpod disposes the previous extractors,
  /// closing their HTTP clients. A long-lived service must therefore resolve
  /// the live pipeline per job instead of capturing one for the container
  /// lifetime - while the service itself stays stable (#1983).
  final ContentPipeline Function()? _pipelineResolver;

  /// The pipeline each in-flight job runs on, keyed by job id (#4066), so a
  /// cancel signals the instance that owns the run even after a switch.
  final Map<String, ContentPipeline> _runningPipelines = {};

  final IdleExecutor _idleExecutor;

  /// Maximum automatic retries per file before marking as permanently failed.
  static const int maxRetries = 3;

  /// Base delay (seconds) for exponential backoff on retry.
  static const int retryBaseDelaySeconds = 1;

  /// Maximum number of finished (completed/failed/cancelled) jobs retained
  /// in memory and in Hive. Older finished jobs are pruned on init and
  /// whenever a job finishes, so the queue and its persisted box no longer
  /// grow without bound across runs (#2239).
  static const int maxRetainedFinishedJobs = 10;

  /// Pre-run token estimates stamped on enqueued `pdf_ingestion` idle
  /// tasks so the executor's prep-budget gate can check the category cap
  /// before work starts (issue #884). The numbers come from the shared
  /// [TokenEstimator] (#2594) instead of a private constant: every file
  /// used to reserve the same 10k/2k regardless of size or stages.
  ///
  /// These getters keep the representative-source view for callers that
  /// have no file at hand; [estimateForJob] is what enqueueing uses.
  static int get estimatedIngestionInputTokens =>
      estimateIngestion(sourceChars: 0).input;
  static int get estimatedIngestionOutputTokens =>
      estimateIngestion(sourceChars: 0).output;

  /// Worst-case LLM cost of processing one bulk job, from the shared
  /// estimator (#2594). The save-only path makes no LLM call, so it
  /// reserves nothing.
  static TokenEstimate estimateIngestion({
    required int sourceChars,
    bool fullPipeline = true,
    bool generateQuestions = false,
  }) {
    if (!fullPipeline) return TokenEstimate.zero;
    return TokenEstimator.ingestion(
      sourceChars > 0 ? sourceChars : TokenEstimator.defaultSourceChars,
      generateQuestions: generateQuestions,
    );
  }

  /// Estimate for an already-created [job] (enqueue, retries, manual retry).
  static TokenEstimate estimateForJob(BulkIngestionJob job) =>
      estimateIngestion(
        sourceChars: job.sourceChars,
        fullPipeline: job.fullPipeline,
        generateQuestions: job.generateQuestions,
      );

  /// Source length in characters for [file]: the caller-supplied value
  /// when present, otherwise the on-disk byte length as a conservative
  /// upper bound. Returns 0 when the file cannot be read.
  int _sourceCharsFor(BulkUploadFile file) {
    if (file.sourceChars > 0) return file.sourceChars;
    try {
      return File(file.filePath).lengthSync();
    } catch (e) {
      _logger.w(
        'Could not determine size of ${redactPath(file.filePath)}; '
        'using the default token estimate',
        e,
      );
      return 0;
    }
  }

  final List<BulkIngestionJob> _jobs = [];

  /// Removes this service's [TaskReconstructor] from [_idleExecutor]. Replaced
  /// on every [init] and released by [dispose] (issue #2214), so repeated
  /// provider builds cannot grow the executor's registry and a disposed
  /// service is never consulted again.
  VoidCallback? _taskReconstructorDisposer;

  List<BulkIngestionJob> get jobs => List.unmodifiable(_jobs);

  int get queuedCount => _jobs.where((j) => j.isPending).length;
  int get runningCount => _jobs.where((j) => j.isRunning).length;
  int get completedCount => _jobs.where((j) => j.isCompleted).length;
  int get failedCount => _jobs.where((j) => j.isFailed).length;
  int get totalCount => _jobs.length;

  // --- Hive persistence (Vision Next-Term §4.2: jobs survive termination) ---
  Box? _box;
  Future<void> _saveChain = Future<void>.value();
  bool _disposed = false;

  /// Outcome of the most recent attempt to open the durable jobs box
  /// (#4120); `null` until [init] completes.
  ///
  /// A failure means queued jobs still run from memory but will not survive
  /// a restart. [BulkIngestionService] is a [ChangeNotifier], so the upload
  /// screen can render a persistent warning with a retry action whenever
  /// this is a failure.
  Result<void>? _persistenceInitResult;
  Result<void>? get persistenceInitResult => _persistenceInitResult;

  /// Whether the idle-executor reconstructor/cancellation handlers have been
  /// registered. Retries after a failed box open must not register them a
  /// second time (#4120): registration is additive on the executor (#573).
  bool _taskHandlersRegistered = false;

  /// Test seam for the box-open await in [init]: lets tests simulate a
  /// delayed box open while jobs are enqueued (issue #1899). Production
  /// callers omit it and get [HiveInitializer.box].
  final Future<Box<dynamic>> Function(String name) _boxOpener;

  /// Cancellation token of each job whose [_processJob] run is currently in
  /// flight, keyed by job id. Used to scope cancellation to the run that owns
  /// the job (#484): cancelling one job never aborts another job's run or a
  /// foreground upload sharing the same [ContentPipeline] singleton.
  final Map<String, PipelineCancelToken> _runningRunTokens = {};
  final _retryTimers = <String, Timer>{};

  /// Completes once every box save scheduled so far has finished.
  @visibleForTesting
  Future<void> get persistenceComplete => _saveChain;

  BulkIngestionService({
    required ContentPipeline pipeline,
    ContentPipeline Function()? pipelineResolver,
    required IdleExecutor idleExecutor,
    Future<Box<dynamic>> Function(String name)? boxOpener,
  })  : _pipeline = pipeline,
        _pipelineResolver = pipelineResolver,
        _idleExecutor = idleExecutor,
        _boxOpener = boxOpener ?? HiveInitializer.box<dynamic>;

  /// The pipeline the next job will run on (#4066): the live resolved
  /// instance when a resolver is attached, otherwise the captured one.
  @visibleForTesting
  ContentPipeline resolvePipelineForNextJob() =>
      _pipelineResolver?.call() ?? _pipeline;

  /// Opens the jobs box, restores persisted jobs and registers a
  /// [TaskReconstructor] with the [IdleExecutor] so that idle tasks for these
  /// jobs can be re-attached (and thus resumed) after a restart.
  ///
  /// Returns the box-open outcome (#4120). A failed open keeps the in-memory
  /// queue usable but disables persistence; [persistenceInitResult] exposes
  /// the failure to the UI and [retryPersistenceInit] retries the open.
  Future<Result<void>> init() => _openJobsBox();

  /// Retries the durable jobs box open after a failed [init] (#4120).
  ///
  /// On success the same restore-merge/flush/handler-registration path runs,
  /// so jobs enqueued while persistence was unavailable reach disk and
  /// handlers are still registered only once. On another failure the failure
  /// state is kept and the retry remains available.
  Future<Result<void>> retryPersistenceInit() => _openJobsBox();

  Future<Result<void>> _openJobsBox() async {
    final Box<dynamic> box;
    try {
      box = await _boxOpener(HiveBoxNames.bulkIngestionJobs);
    } catch (e) {
      _logger.w('Failed to open bulk ingestion jobs box', e);
      _persistenceInitResult =
          Result.failure('Failed to open bulk ingestion jobs box: $e');
      if (!_disposed) notifyListeners();
      return _persistenceInitResult!;
    }
    if (_disposed) {
      // The box open resumed after the service was disposed (container
      // teardown, locale-driven rebuild, app shutdown). Restoring jobs and
      // registering executor handlers would touch a disposed owner, and
      // notifying a disposed ChangeNotifier throws
      // "Bad state: ... used after being disposed" (#4148).
      _persistenceInitResult =
          Result.failure('BulkIngestionService disposed during init');
      return _persistenceInitResult!;
    }
    _box = box;
    _loadJobsFromBox();
    // Bound the restored history before persisting it back (#2239): the box
    // used to accumulate every finished job from every previous run.
    _pruneFinishedJobs();
    // Persist the merged list so jobs enqueued while the box was still
    // opening (whose `_persistJobs` was a no-op while `_box` was null)
    // reach disk instead of living only in memory (issue #1899).
    _persistJobs();
    _registerTaskHandlersOnce();
    _persistenceInitResult = Result.success(null);
    notifyListeners();
    return _persistenceInitResult!;
  }

  void _registerTaskHandlersOnce() {
    if (_taskHandlersRegistered) return;
    _taskHandlersRegistered = true;
    _registerTaskReconstructor();
    _registerTaskCancellationHandler();
  }

  /// Drops the oldest finished (completed/failed/cancelled) jobs beyond
  /// [maxRetainedFinishedJobs]. Pending/deferred/running jobs are never
  /// pruned. Returns true when at least one job was removed.
  bool _pruneFinishedJobs() {
    final finished =
        _jobs.where((j) => !j.isPending && !j.isRunning).toList();
    if (finished.length <= maxRetainedFinishedJobs) return false;
    finished.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final excess = finished.length - maxRetainedFinishedJobs;
    final staleIds = finished.take(excess).map((j) => j.id).toSet();
    _jobs.removeWhere((j) => staleIds.contains(j.id));
    return true;
  }

  /// Removes every finished (completed/failed/cancelled) job from the list
  /// and from the persisted box, keeping pending/running work (#2239).
  void clearFinishedJobs() {
    final before = _jobs.length;
    _jobs.removeWhere((j) => !j.isPending && !j.isRunning);
    if (_jobs.length == before) return;
    notifyListeners();
    _persistJobs();
  }

  void _loadJobsFromBox({bool replace = false}) {
    final box = _box;
    if (box == null || !box.isOpen) return;
    // Merge restored jobs by id instead of clearing the live list
    // (issue #1899, mirroring `IdleExecutor._loadFromBox` for #894):
    // `init()` is fired unawaited by the provider, so jobs may already
    // have been enqueued while the box was opening. Those live jobs
    // must survive the restore; a live job wins over a persisted
    // snapshot with the same id, and restored jobs are not duplicated.
    //
    // [replace] is the external-mutation reload (#3773): the box is
    // authoritative (cleared or restored behind our back), so the stale
    // mirror is dropped first.
    if (replace) _jobs.clear();
    final knownIds = {for (final job in _jobs) job.id};
    var restoredCount = 0;
    for (final entry in box.values) {
      if (entry is Map) {
        try {
          final job = BulkIngestionJob.fromPersistJson(
            Map<String, dynamic>.from(entry),
          );
          if (knownIds.contains(job.id)) continue;
          // A job that was `running` at termination never finished; reset it
          // to pending so it is retried instead of stuck in a running state.
          if (job.isRunning && !job.isCompleted) {
            job.status = BulkJobStatus.pending;
          }
          _jobs.add(job);
          // A crash during backoff can leave no idle task to reconstruct (#485).
          if (job.isPending && job.retryAt != null) {
            _scheduleRetry(job);
          }
          knownIds.add(job.id);
          restoredCount++;
        } catch (e) {
          _logger.w('Failed to restore a bulk ingestion job from box', e);
        }
      }
    }
    if (restoredCount > 0) {
      // Oldest first, so work persisted by a previous process runs before
      // jobs enqueued while the box was opening.
      _jobs.sort((a, b) {
        final byCreatedAt = a.createdAt.compareTo(b.createdAt);
        return byCreatedAt != 0 ? byCreatedAt : a.id.compareTo(b.id);
      });
      notifyListeners();
    }
  }

  @override
  Set<String> get ownedBoxNames => {HiveBoxNames.bulkIngestionJobs};

  /// Runs an external mutation of the jobs box (sign-out clear, backup
  /// restore) between saves and reloads the in-memory job list afterwards,
  /// so the next save cannot resurrect cleared jobs or overwrite restored
  /// ones (#3773).
  @override
  Future<T> runWithBoxQuiesced<T>(Future<T> Function() action) {
    final result = Completer<T>();
    _saveChain = _saveChain.then((_) async {
      T? value;
      Object? error;
      StackTrace? stackTrace;
      try {
        value = await action();
      } catch (e, st) {
        error = e;
        stackTrace = st;
      }
      _loadJobsFromBox(replace: true);
      if (!_disposed) notifyListeners();
      if (error != null) {
        result.completeError(error, stackTrace);
      } else {
        result.complete(value as T);
      }
    });
    return result.future;
  }

  /// Merges jobs written to the box by an external writer (e.g. a backup
  /// restore) into memory, then persists the merged list so a later save
  /// cannot drop them (#557).
  ///
  /// Queued on the save chain so it cannot interleave with an in-flight save.
  Future<void> reloadFromBox() {
    if (_disposed) return Future<void>.value();
    _saveChain = _saveChain.then((_) async {
      _loadJobsFromBox();
      await _saveJobsToBox();
    });
    return _saveChain;
  }

  Future<void> _saveJobsToBox() async {
    final box = _box;
    if (box == null || !box.isOpen) return;
    try {
      // Snapshot before any await (#1771): enqueueBulk keeps adding to the
      // live _jobs list while we write, and iterating it across awaits
      // throws ConcurrentModificationError, aborting the save with the
      // box already cleared. Write-first (no clear) also avoids an empty-
      // box window: a crash mid-save leaves the previous rows intact.
      // Jobs enqueued during this save are persisted by the chained save
      // that enqueueBulk schedules via _persistJobs.
      final snapshot = List<BulkIngestionJob>.of(_jobs);
      final snapshotIds = snapshot.map((j) => j.id).toSet();
      for (final job in snapshot) {
        await box.put(job.id, job.toPersistJson());
      }
      // Drop rows for jobs no longer in the snapshot (the old clear()
      // semantics), after the new rows are safely written.
      final staleKeys =
          box.keys.where((key) => !snapshotIds.contains(key)).toList();
      for (final key in staleKeys) {
        await box.delete(key);
      }
    } catch (e) {
      _logger.w('Failed to persist bulk ingestion jobs to box', e);
    }
  }

  /// Schedules an ordered box save. No-op when no box is open (e.g. tests).
  void _persistJobs() {
    if (_disposed) return;
    _saveChain = _saveChain.then((_) => _saveJobsToBox());
  }

  /// Schedules an ordered box save and completes once it has finished.
  ///
  /// [enqueueBulk] awaits this before persisting the matching idle task: the
  /// executor writes its queue immediately, so saving the job afterwards
  /// would leave a crash window with a persisted task whose job is missing
  /// (#2474).
  Future<void> _persistJobsNow() {
    if (_disposed) return Future<void>.value();
    final save = _saveChain.then((_) => _saveJobsToBox());
    _saveChain = save;
    return save;
  }

  /// Registers a [TaskReconstructor] that re-attaches a `_processJob(job)`
  /// closure for restored `pdf_ingestion` idle tasks whose owning job is still
  /// pending/deferred. This is what lets a deferred bulk upload resume after
  /// the process restarts (Vision Next-Term §4.2).
  void _registerTaskReconstructor() {
    // init() runs on every provider build: release the previous registration
    // and tag the new one with `owner: this` so the executor replaces it
    // instead of accumulating closures for the process lifetime (issue #2214).
    _taskReconstructorDisposer?.call();
    _taskReconstructorDisposer =
        _idleExecutor.addTaskReconstructor((task) {
      if (task.feature != PrepCategory.pdfIngestion.taskTypeKey) return null;
      final jobId = task.jobId;
      if (jobId == null) return null;
      if (_disposed) return null;
      // Look up the restored job the closure belonged to.
      BulkIngestionJob? job;
      for (final j in _jobs) {
        if (j.id == jobId) {
          job = j;
          break;
        }
      }
      if (job == null) {
        // Orphaned task: its job was never persisted (a crash between the
        // idle-task write and the job write, #2474) or was removed. No owner
        // can ever resume it, and the executor always picks the first
        // eligible task, so leaving it queued would starve every later prep
        // task. Return a no-op closure so it completes and the queue moves on.
        _logger.w(
          'Dropping orphaned pdf_ingestion idle task ${task.id}: '
          'jobId=$jobId has no persisted job',
        );
        return () async => Result.success(null);
      }
      // Only reattach a closure for jobs that are still awaiting execution.
      if (!job.isPending) return null;
      final jobToProcess = job;
      return () => IdleTask.runPrep(() => _processJob(jobToProcess));
    }, owner: this);
  }

  /// Registers a cancellation handler that mirrors a portal cancel of a
  /// queued ingestion task onto its durable [BulkIngestionJob] (issue #577).
  ///
  /// [IdleExecutor.cancelQueuedTask] only removes the task from the queue, so
  /// without this bridge the job stayed `pending` forever: the upload screen
  /// kept showing it as queued while nothing would ever run it again.
  /// [cancelJob] is idempotent (it early-returns for cancelled/completed
  /// jobs), so a future path that also removes the task cannot double-cancel.
  void _registerTaskCancellationHandler() {
    _idleExecutor.addTaskCancellationHandler((task) {
      if (task.feature != PrepCategory.pdfIngestion.taskTypeKey) return;
      final jobId = task.jobId;
      if (jobId == null || _disposed) return;
      final result = cancelJob(jobId);
      if (result.isFailure) {
        _logger.w(
          'Could not cancel ingestion job $jobId after its queued task '
          'was cancelled: ${result.error}',
        );
      }
    });
  }

  /// Enqueues a list of files for background processing.
  ///
  /// Each file is added as a [BulkIngestionJob] and then enqueued onto the
  /// [IdleExecutor] queue. The executor processes tasks sequentially, so the
  /// order of the input list is preserved in the queue.
  ///
  /// Returns the list of created jobs so callers can track them.
  Future<List<BulkIngestionJob>> enqueueBulk({
    required List<BulkUploadFile> files,
    required String studentId,
    required String classificationModelId,
    required String summarizationModelId,
    required String generationModelId,
    List<String> possibleTopics = const [],
  }) async {
    final created = <BulkIngestionJob>[];

    for (final file in files) {
      final job = BulkIngestionJob(
        id: IdGenerator.generate('bulk'),
        fileName: file.fileName,
        title: file.title,
        filePath: file.filePath,
        sourceType: file.sourceType,
        subjectId: file.subjectId,
        generateQuestions: file.generateQuestions,
        generateLessons: file.generateLessons,
        generateSlideDecks: file.generateSlideDecks,
        generateFlashcards: file.generateFlashcards,
        fullPipeline: file.fullPipeline,
        syllabusMode: file.syllabusMode,
        studentId: studentId,
        classificationModelId: classificationModelId,
        summarizationModelId: summarizationModelId,
        generationModelId: generationModelId,
        possibleTopics: possibleTopics,
        sourceChars: _sourceCharsFor(file),
      );
      _jobs.add(job);
      created.add(job);
      notifyListeners();

      // Persist the job BEFORE its idle task (#2474): `enqueuePrepTool`
      // writes the executor queue immediately, so a crash in between would
      // restore a task whose `jobId` has no saved job, starving the queue.
      await _persistJobsNow();

      // Stamp the job id onto the idle task so the [TaskReconstructor] can
      // rebuild the `_processJob(job)` closure after a restart.
      final estimate = estimateForJob(job);
      final enqueued = await _idleExecutor.enqueuePrepTool(
        'Ingest "${file.fileName}"',
        () => _processJob(job),
        requiresHeavy: true,
        feature: PrepCategory.pdfIngestion.taskTypeKey,
        taskType: PrepCategory.pdfIngestion.taskTypeKey,
        subjectId: job.subjectId.isNotEmpty ? job.subjectId : null,
        estimatedInputTokens: estimate.input,
        estimatedOutputTokens: estimate.output,
        jobId: job.id,
      );
      if (enqueued.isFailure) {
        _logger.w(
          'Ingestion job "${file.fileName}" was queued in memory but could '
          'not be persisted; it is lost on restart: ${enqueued.error}',
        );
      }
    }

    return created;
  }

  /// Processes a single job through the content pipeline.
  ///
  /// On success, the job status is set to [BulkJobStatus.completed] and the
  /// created [Source.id] is stored. On transient failures (429, timeout,
  /// network), the job is retried up to [maxRetries] times with exponential
  /// backoff. On permanent failure, the job status is set to
  /// [BulkJobStatus.failed] with the error captured.
  Future<Map<String, dynamic>> _processJob(BulkIngestionJob job) async {
    // Cancelled jobs must never (re)start: a pending/deferred idle task
    // (or a delayed retry closure) may fire long after `cancelJob`
    // marked the job cancelled (issue #1900).
    if (job.isCancelled) {
      return {'success': false, 'error': 'Job cancelled'};
    }
    // Each execution gets its own token (#484): a cancel aimed at this run
    // can never leak into a retry or into another job's run, and a run that
    // was cancelled stays cancelled.
    // Resolve the live pipeline per job (#4066): the captured one may hold
    // extractors whose HTTP clients were closed by a locale/model rebuild.
    final pipeline = _pipelineResolver?.call() ?? _pipeline;
    final runToken = PipelineCancelToken();
    _runningRunTokens[job.id] = runToken;
    _runningPipelines[job.id] = pipeline;
    job.retryAt = null;
    job.status = BulkJobStatus.running;
    job.startedAt = DateTime.now();
    job.error = '';
    notifyListeners();

    try {
      final Result<Source> result;

      if (job.fullPipeline) {
        result = await pipeline.processFullPipeline(
          title: job.title,
          content: 'file://${job.filePath}',
          type: job.sourceType,
          studentId: job.studentId,
          classificationModelId: job.classificationModelId,
          summarizationModelId: job.summarizationModelId,
          generationModelId: job.generationModelId,
          subjectId: job.subjectId,
          possibleTopics: job.possibleTopics,
          generateQuestions: job.generateQuestions,
          generateLessons: job.generateLessons,
          generateSlideDecks: job.generateSlideDecks,
          generateFlashcards: job.generateFlashcards,
          syllabusMode: job.syllabusMode,
          pickedFilePath: job.filePath,
          onProgress: (status, description) {
            if (job.isCancelled) return;
            job.processingStage = status;
            job.description = description;
            notifyListeners();
          },
          cancelToken: runToken,
        );
      } else {
        result = await pipeline.processUpload(
          title: job.title,
          content: 'file://${job.filePath}',
          type: job.sourceType,
          studentId: job.studentId,
          subjectId: job.subjectId,
          pickedFilePath: job.filePath,
        );
      }

      // A job cancelled while the pipeline was in flight stays cancelled
      // after the pipeline returns, whatever it returned (issue #1900).
      if (job.isCancelled) {
        return {'success': false, 'error': 'Job cancelled'};
      }

      if (result.isSuccess && result.data != null) {
        job.sourceId = result.data!.id;
        job.status = BulkJobStatus.completed;
        job.completedAt = DateTime.now();
        job.processingStage = null;
        job.description = 'Completed';
        return {'success': true};
      } else {
        job.error = result.error ?? 'Processing failed';
        _handleTransientFailure(job, errorKind: result.errorKind);
        if (job.isFailed) {
          return {'success': false, 'error': job.error};
        }
        // Retry was scheduled by [_handleTransientFailure]; this execution
        // is done - the retry will run as a separate prep task.
        return {'success': true};
      }
    } catch (e) {
      if (job.isCancelled) {
        return {'success': false, 'error': 'Job cancelled'};
      }
      _logger.w('Job "${job.fileName}" failed: $e', e);
      job.error = e.toString();
      _handleTransientFailure(job, errorKind: classifyResultError(e));
      if (job.isFailed) {
        return {'success': false, 'error': job.error};
      }
      return {'success': true};
    } finally {
      _runningRunTokens.remove(job.id);
      _runningPipelines.remove(job.id);
      _pruneFinishedJobs();
      notifyListeners();
      _persistJobs();
    }
  }

  /// Determines whether the failure is transient and worth retrying, and if
  /// so schedules a retry via the [IdleExecutor]. Otherwise marks the job
  /// as permanently failed.
  ///
  /// Classification keys on the structured [errorKind] stamped on the
  /// pipeline's `Result` before localization (#1099) — never on the
  /// localized display string in [BulkIngestionJob.error], whose wording
  /// varies by locale and matches none of the raw markers (e.g. the en
  /// rate-limited and es timeout messages). The raw-string fallback only
  /// applies to legacy/unclassified raw internal errors, which are never
  /// localized display text.
  void _handleTransientFailure(BulkIngestionJob job,
      {ResultErrorKind? errorKind}) {
    // Never overwrite `cancelled` with `pending` (retry) or `failed`
    // (issue #1900).
    if (job.isCancelled) return;
    final isTransient =
        errorKind?.isTransient ?? _isTransientError(job.error);

    if (isTransient && job.retryCount < maxRetries) {
      job.retryCount++;
      job.status = BulkJobStatus.pending;
      job.description = 'Retrying (${job.retryCount}/$maxRetries)...';
      final delaySeconds = retryBaseDelaySeconds * (1 << (job.retryCount - 1));
      _logger.d(
        'Job "${job.fileName}" will retry in ${delaySeconds}s '
        '(attempt ${job.retryCount}/$maxRetries)',
      );
      job.retryAt = DateTime.now().add(Duration(seconds: delaySeconds));
      _scheduleRetry(job);
    } else {
      job.status = BulkJobStatus.failed;
      job.completedAt = DateTime.now();
      job.description =
          isTransient ? 'Failed after $maxRetries retries' : 'Failed';
    }
  }

  void _scheduleRetry(BulkIngestionJob job) {
    if (_disposed) return;
    _retryTimers.remove(job.id)?.cancel();
    _retryTimers[job.id] = Timer(job.retryAt!.difference(DateTime.now()), () {
      _retryTimers.remove(job.id);
      unawaited(_resumeRetry(job));
    });
  }

  Future<void> _resumeRetry(BulkIngestionJob job) async {
    try {
      await _idleExecutor.ready;
      if (_disposed || !job.isPending || job.retryAt == null) return;
      // The executor may have persisted the retry just before shutdown.
      if (_idleExecutor.queue
          .any((t) => t.jobId == job.id && !t.isCompleted)) {
        return;
      }
      await _enqueueRetry(job);
    } catch (e, stack) {
      _logger.w('Could not enqueue bulk retry', e, stack);
      if (_disposed || !job.isPending) return;
      job.retryAt = null;
      job.status = BulkJobStatus.failed;
      job.error = e.toString();
      job.completedAt = DateTime.now();
      notifyListeners();
      _persistJobs();
    }
  }

  Future<void> _enqueueRetry(BulkIngestionJob job) async {
    final estimate = estimateForJob(job);
    await _idleExecutor.enqueuePrepTool(
      'Retry "${job.fileName}"',
      () => _processJob(job),
      requiresHeavy: true,
      feature: PrepCategory.pdfIngestion.taskTypeKey,
      taskType: PrepCategory.pdfIngestion.taskTypeKey,
      subjectId: job.subjectId.isNotEmpty ? job.subjectId : null,
      estimatedInputTokens: estimate.input,
      estimatedOutputTokens: estimate.output,
      jobId: job.id,
    );
  }

  /// Retry a previously failed job immediately.
  ///
  /// The job must be in [BulkJobStatus.failed] state. It is re-enqueued
  /// to the [IdleExecutor] and its retry count is incremented.
  Future<void> retryJob(BulkIngestionJob job) async {
    if (!job.isFailed) return;

    job.retryCount++;
    job.status = BulkJobStatus.pending;
    job.retryAt = null;
    job.error = '';
    job.description = '';
    notifyListeners();

    await _enqueueRetry(job);
    _persistJobs();
  }

  /// Cancel a job. If it is currently running, the pipeline run that owns
  /// it is cancelled via that run's [PipelineCancelToken].
  ///
  /// Single-job cancel contract (issues #1900, #484): [ContentPipeline] is
  /// shared by the bulk queue and foreground uploads, and every run has its
  /// own token. Cancelling a pending/deferred job never touches the pipeline
  /// (the `_processJob` entry guard makes its queued idle task a no-op), and
  /// cancelling a running job cancels only *its* run - never another job's
  /// run or a manual upload.
  Result<void> cancelJob(String jobId) {
    final job = _jobs.where((j) => j.id == jobId).firstOrNull;
    if (job == null) {
      _logger.w('Cannot cancel missing ingestion job: $jobId');
      return Result.failure('Job not found: $jobId');
    }
    if (job.isCancelled || job.isCompleted) return Result.success(null);

    job.status = BulkJobStatus.cancelled;
    // Remove this job's deferred work as well as its durable retry marker (#354).
    job.retryAt = null;
    _retryTimers.remove(job.id)?.cancel();
    for (final task in _idleExecutor.queuedTasks) {
      if (task.jobId == job.id &&
          task.feature == PrepCategory.pdfIngestion.taskTypeKey) {
        _idleExecutor.cancelQueuedTask(task.id);
      }
    }
    job.completedAt = DateTime.now();
    job.description = 'Cancelled';
    // Only signal the run that owns this job; its token aborts exactly that
    // run at its next cancellation checkpoint (#484).
    final runToken = _runningRunTokens[job.id];
    if (runToken != null) {
      // Signal the instance that owns this run (#4066): after a locale/model
      // switch it is the resolved pipeline, not the captured one.
      (_runningPipelines[job.id] ?? _pipeline).cancelRun(runToken);
    }
    _pruneFinishedJobs();
    notifyListeners();
    _persistJobs();
    return Result.success(null);
  }

  /// Legacy raw-string fallback for unclassified (never localized) errors:
  /// whether [error] represents a transient condition (rate limit, timeout,
  /// network blip) that warrants a retry. Localized pipeline failures carry
  /// a [ResultErrorKind] and never reach this fallback.
  bool _isTransientError(String error) {
    final lower = error.normalized;
    return lower.contains('429') ||
        lower.contains('rate limit') ||
        lower.contains('rate-limited') ||
        lower.contains('too many requests') ||
        lower.contains('timeout') ||
        lower.contains('timed out') ||
        lower.contains('socket') ||
        lower.contains('network') ||
        lower.contains('connection') ||
        lower.contains('econnrefused') ||
        lower.contains('etimedout');
  }

  /// A run started before [dispose] may finish after it; there is nobody left
  /// to tell then.
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    // Flush the current job list to disk so queued/failed jobs are not lost
    // when the service is torn down (Vision Next-Term §4.2). Best-effort:
    // no-op when no box is open (e.g. tests). The jobs themselves are NOT
    // cleared - they persist for the next init().
    // Schedule the final save on the ordered save chain *before* setting
    // `_disposed` (issue #1902): `_persistJobs()` is a no-op once disposed,
    // so calling it after the flag flip silently dropped the flush. The
    // chained save reads the live `_jobs` list when it runs, so mutations
    // made just before dispose are captured.
    _saveChain = _saveChain.then((_) => _saveJobsToBox());
    _disposed = true;
    for (final timer in _retryTimers.values) {
      timer.cancel();
    }
    _retryTimers.clear();
    // Release the executor registration: a disposed service must never be
    // consulted to reconstruct idle tasks again (issue #2214).
    _taskReconstructorDisposer?.call();
    _taskReconstructorDisposer = null;
    // NOTE (#840): `_idleExecutor` is the shared executor owned by
    // `idleExecutorProvider`, which creates and disposes it. This service
    // is rebuilt whenever the pipeline it watches is rebuilt (e.g. on a
    // locale change), so disposing the executor here would stop idle
    // monitoring and clear its listeners while the provider — and every
    // other prep owner sharing the queue — stays alive. Only the owner
    // disposes it.
    super.dispose();
  }
}
