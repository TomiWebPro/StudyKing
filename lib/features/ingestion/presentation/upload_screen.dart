// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:studyking/core/utils/media_url_utils.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/utils/youtube_url_utils.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:studyking/core/providers/llm_providers.dart' show modelRouterProvider;
import 'package:studyking/core/services/llm/model_router.dart' show LlmTaskType;
import 'package:studyking/core/providers/ocr_provider.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart';
import 'package:studyking/features/ingestion/services/bulk_ingestion_service.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/features/ingestion/services/content_pipeline.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';
import 'package:studyking/features/ingestion/presentation/widgets/ingestion_progress_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// The one active input source of the upload form.
///
/// Replaces the old pair of independent booleans (`_useUrlInput`,
/// `_useFilePicker`) that had to stay mutually exclusive by hand: every
/// caller set both, and one forgotten cross-assignment submitted a hidden
/// field (#2341-#2344).
enum _InputSource { paste, url, file, photo }

typedef _UploadModels = ({
  String classification,
  String summarization,
  String generation,
});

class UploadScreen extends ConsumerStatefulWidget {
  /// Extensions the ingestion picker offers. Must stay in sync with the
  /// extractors in `DocumentExtractor` (`_extractFromZip` / `_extractRtf`) and
  /// the supported-file-types table in `docs/features/ingestion.md`
  /// (#2157, #497).
  static const List<String> supportedFileExtensions = [
    'pdf', 'txt', 'md', 'markdown', 'rtf',
    'jpg', 'jpeg', 'png',
    'docx', 'epub', 'xlsx', 'pptx', 'odt', 'pages', 'numbers', 'key',
    'mp3', 'mp4', 'wav', 'm4a', 'ogg', 'webm',
  ];

  /// Extensions extracted by the office-document extractors. They must route
  /// to [SourceType.document] so the document path (not the plain-text path)
  /// runs their ZIP/RTF parsing (#2157).
  static const List<String> documentFileExtensions = [
    'docx', 'epub', 'md', 'markdown', 'xlsx', 'pptx', 'odt', 'rtf',
    'pages', 'numbers', 'key',
  ];

  /// Maps a picked file name (or pasted content) to the [SourceType] that
  /// selects its extractor. Office/text formats supported by
  /// [DocumentExtractor] must route to [SourceType.document] (#2157).
  static SourceType inferSourceType(String name) {
    // Video links are not only YouTube: Vimeo/direct streams and other
    // media URLs must reach the video extraction path too (#498).
    if (isYouTubeUrl(name) || isVideoUrl(name)) {
      return SourceType.video;
    }
    final ext = name.split('.').last.normalized;
    if (documentFileExtensions.contains(ext)) {
      return SourceType.document;
    }
    switch (ext) {
      case 'pdf':
        return SourceType.pdf;
      case 'jpg':
      case 'jpeg':
      case 'png':
        return SourceType.image;
      case 'mp3':
      case 'wav':
      case 'm4a':
      case 'ogg':
        return SourceType.audio;
      case 'mp4':
      case 'webm':
        return SourceType.video;
      case 'txt':
        return SourceType.externalResource;
      default:
        return SourceType.externalResource;
    }
  }

  final String? preselectedSubjectId;
  final ContentPipeline? pipeline;
  final BulkIngestionService? bulkIngestionService;
  final String? fixedStudentId;
  final String? fixedModelId;

  const UploadScreen({
    super.key,
    this.preselectedSubjectId,
    this.pipeline,
    this.bulkIngestionService,
    this.fixedStudentId,
    this.fixedModelId,
  });

  @override
  ConsumerState<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends ConsumerState<UploadScreen> {
  static final Logger _logger = const Logger('UploadScreen');
  final _titleController = TextEditingController();
  final _contentController = TextEditingController();
  final _urlController = TextEditingController();

  /// Metadata captured by the last successful Fetch & Scrape, kept only
  /// while [_scrapedMetadataUrl] still matches the submitted URL (#2483).
  PageMetadata? _scrapedMetadata;
  String? _scrapedMetadataUrl;

  String? _selectedSubjectId;
  List<Subject> _subjects = [];
  bool _subjectsLoadFailed = false;
  bool _isUploading = false;
  // True between a cancel request and the moment the run actually ends: the
  // upload stays in flight (buttons disabled) until the pipeline returns.
  bool _isCancelling = false;
  // Cancellation token of the current full-pipeline run (#484), so a cancel
  // here never aborts an unrelated run on the shared pipeline.
  PipelineCancelToken? _runToken;
  // Set when the student deliberately cancels an in-flight upload. The
  // pipeline then reports a cancellation failure, which must not
  // be rendered as an upload error banner (#2538).
  bool _userCancelled = false;
  _UploadError? _error;
  String _errorDetail = '';

  /// Set when a submit found an empty field. Every required field that is
  /// still empty then says so itself, until it is filled in.
  bool _showMissing = false;
  final FocusNode _titleFocus = FocusNode();
  final FocusNode _contentFocus = FocusNode();
  bool _uploadSucceeded = false;
  _InputSource _source = _InputSource.paste;
  bool _isFetchingUrl = false;
  int _urlFetchGeneration = 0;

  /// The URL (trimmed) that [_contentController] was scraped from, so a
  /// later submit only reuses that text for the URL it belongs to (#495).
  String? _scrapedUrl;
  bool _generateQuestions = true;
  bool _generateLessons = false;
  bool _generateSlideDecks = false;
  bool _generateFlashcards = true;
  bool _isSyllabus = false;
  List<XFile> _selectedFiles = [];
  ProcessingStatus? _processingStage;
  String _processingStageDescription = '';
  String? _lastSourceId;
  int _processingStageIndex = 0;
  int _processingTotalStages = 6;
  /// Elapsed processing time, refreshed once per second by
  /// [_processingElapsedTimer] so the label stays live during long stages
  /// that emit no progress events (#1994).
  Duration _processingElapsed = Duration.zero;
  DateTime? _processingStartedAt;
  Timer? _processingElapsedTimer;
  late final Clock _clock;
  final GlobalKey _backgroundQueueKey = GlobalKey();

  // Read-only views of the single source, so the rest of the file keeps its
  // old vocabulary without keeping the old two-boolean invariant by hand.
  bool get _useUrlInput => _source == _InputSource.url;
  bool get _useFilePicker =>
      _source == _InputSource.file || _source == _InputSource.photo;

  /// Switches the active input source and clears everything that only
  /// belonged to the previous one. This is the single place that owns the
  /// mutual exclusion, so a hidden field can never be submitted by a
  /// forgotten half-assignment (#2341-#2344).
  void _selectSource(_InputSource source, {List<XFile>? files}) {
    setState(() {
      _source = source;
      if (source == _InputSource.file || source == _InputSource.photo) {
        _urlController.clear();
        if (files != null) _selectedFiles = files;
      } else {
        _selectedFiles = [];
        if (source == _InputSource.paste) _urlController.clear();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _clock = ref.read(ingestionClockProvider);
    _loadSubjects();
    // Subscribe to the background queue so the UI rebuilds as jobs transition
    // through states (pending → running → completed/failed) when the service
    // is injected via the widget constructor. The provider-backed service
    // (production path, constructor parameter null) is watched in [build]
    // via `ref.watch(bulkIngestionServiceProvider)` instead — reading from
    // the provider during initState (in tests without an override) can
    // create a real service that then gets disposed, causing use-after-free.
    widget.bulkIngestionService?.addListener(_onBulkIngestionChanged);
  }

  void _onBulkIngestionChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _processingElapsedTimer?.cancel();
    widget.bulkIngestionService?.removeListener(_onBulkIngestionChanged);
    _titleController.dispose();
    _contentController.dispose();
    _urlController.dispose();
    _titleFocus.dispose();
    _contentFocus.dispose();
    super.dispose();
  }

  /// Starts the processing clock and its 1-second repaint timer. The timer
  /// keeps the elapsed label live during long stages that emit no progress
  /// events (#1994); every path that ends processing must call
  /// [_stopProcessingElapsed] so it never outlives the upload.
  void _startProcessingElapsed() {
    _processingElapsedTimer?.cancel();
    _processingStartedAt = _clock.now();
    _processingElapsed = Duration.zero;
    _processingElapsedTimer = Timer.periodic(Timeouts.second, (_) {
      final startedAt = _processingStartedAt;
      if (!mounted || startedAt == null) return;
      setState(() {
        _processingElapsed = _clock.now().difference(startedAt);
      });
    });
  }

  void _stopProcessingElapsed() {
    _processingElapsedTimer?.cancel();
    _processingElapsedTimer = null;
    final startedAt = _processingStartedAt;
    if (startedAt != null) {
      _processingElapsed = _clock.now().difference(startedAt);
    }
    _processingStartedAt = null;
  }

  Future<void> _loadSubjects() async {
    try {
      final repo = ref.read(subjectRepositoryProvider);
      await repo.init();
      final subjectsResult = await repo.getAll();
      if (!mounted) return;
      if (subjectsResult.isFailure) {
        // A failed read must not be rendered as an empty picker: keep the
        // current/preselected subject untouched (it is only sanitized
        // against a successfully loaded list) and surface an inline
        // error with retry instead of silently saving subjectId: ''.
        _logger.w(
          'Failed to load subjects: ${subjectsResult.error}',
        );
        setState(() {
          _subjectsLoadFailed = true;
          _selectedSubjectId =
              _selectedSubjectId ?? widget.preselectedSubjectId;
        });
        return;
      }
      setState(() {
        _subjectsLoadFailed = false;
        // Reserve the empty ID for None and keep only the first of each ID.
        final ids = {''};
        _subjects = [
          for (final subject in subjectsResult.data ?? <Subject>[])
            if (ids.add(subject.id)) subject,
        ];
        final requested = _selectedSubjectId ?? widget.preselectedSubjectId;
        _selectedSubjectId = ids.contains(requested) ? requested : null;
      });
    } catch (e) {
      _logger.w('Failed to load subjects: $e');
      if (mounted) {
        setState(() {
          _subjectsLoadFailed = true;
          _selectedSubjectId =
              _selectedSubjectId ?? widget.preselectedSubjectId;
        });
      }
    }
  }

  /// Maps a raw pipeline failure to its user-friendly localized message
  /// (#944) so codes such as `DUPLICATE:<id>:<title>` never reach the UI.
  /// Returns null when the pipeline has no known mapping (#1991) so the
  /// banner can show a generic localized message instead of raw exception
  /// text or internal ids.
  String? _friendlyUploadError(Object? error) {
    try {
      return _getPipeline().userFriendlyErrorOrNull(error ?? '');
    } catch (e) {
      _logger.w('Failed to map upload error to a friendly message', e);
      return null;
    }
  }

  /// Reads the student id for the current upload. Returns null (and shows a
  /// real error) when the id cannot be read, instead of ingesting under
  /// `studentId: ''` and hiding the failure (#2238).
  String? _resolveStudentId() {
    String id;
    final fixed = widget.fixedStudentId;
    if (fixed != null) {
      id = fixed;
    } else {
      final result = ref.read(studentIdServiceProvider).getStudentId();
      if (result.isFailure) {
        _logger.w('Failed to read student id: ${result.error}');
        if (mounted) {
          setState(() => _error = _UploadError.studentIdUnavailable);
        }
        return null;
      }
      id = result.data ?? '';
    }
    if (id.isEmpty) {
      if (mounted) {
        setState(() => _error = _UploadError.fillRequiredFields);
      }
      return null;
    }
    return id;
  }

  /// Resolves the current upload error against [l10n] at build time so the
  /// message follows a locale switch instead of caching the old translation.
  String _errorMessage(AppLocalizations l10n) {
    switch (_error) {
      case _UploadError.fillRequiredFields:
        return l10n.fillRequiredFields;
      case _UploadError.modelNotConfigured:
        return l10n.modelNotConfigured;
      case _UploadError.topicsUnavailable:
        return l10n.uploadTopicsUnavailable;
      case _UploadError.uploadFailed:
        return l10n.uploadFailed(
          _errorDetail.isEmpty ? l10n.pipelineErrorUnexpected : _errorDetail,
        );
      case _UploadError.studentIdUnavailable:
        return l10n.studentIdUnavailable;
      case null:
        return '';
    }
  }

  /// Handles a failed pipeline result. A failure that arrives after a
  /// deliberate user cancel is not an upload error (#2538): the progress
  /// card is cleared without an "Upload failed" banner.
  void _handlePipelineFailure(Object? error) {
    _stopProcessingElapsed();
    if (!mounted) return;
    if (_userCancelled) {
      _logger.w('Upload cancelled by user: $error');
      setState(() {
        _error = null;
        _errorDetail = '';
        _isUploading = false;
        _isCancelling = false;
        _runToken = null;
        _processingStage = null;
        _processingStageDescription = '';
      });
      return;
    }
    setState(() {
      _error = _UploadError.uploadFailed;
      _errorDetail = _friendlyUploadError(error) ?? '';
      _isUploading = false;
      _isCancelling = false;
      _runToken = null;
    });
  }

  Future<void> _pickFile() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: UploadScreen.supportedFileExtensions,
        withData: false,
        allowMultiple: true,
      );

      if (!mounted) return;
      if (result != null && result.files.isNotEmpty) {
        final files =
            result.files.map((pf) => XFile(pf.path ?? '', name: pf.name)).toList();
        // A picked file supersedes URL mode: otherwise the hidden URL
        // stays the submitted content and becomes the file's sourceUrl
        // (#2344).
        _selectSource(_InputSource.file, files: files);
      }
    } catch (e) {
      _logger.w('File picker failed', e);
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.filePickerError('')),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Future<void> _captureFromCamera() async {
    try {
      final l10n = AppLocalizations.of(context)!;
      final picker = ImagePicker();
      final photo = await picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1920,
      );
      if (!mounted) return;
      if (photo != null) {
        // Same as _pickFile: a captured photo leaves URL mode, so a stale
        // URL is not submitted as the content/sourceUrl of the upload.
        _selectSource(_InputSource.photo, files: [photo]);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.imageCaptured)),
        );
      }
    } catch (e) {
      _logger.w('Camera capture failed', e);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.cameraError(''),
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  ContentPipeline _getPipeline() {
    if (widget.pipeline != null) return widget.pipeline!;
    return ref.read(contentPipelineProvider);
  }

  /// Cancels the running upload pipeline. Keeps the upload in flight until
  /// the run actually ends (#484): only then does its continuation clear the
  /// progress card.
  void _cancelProcessing() {
    _stopProcessingElapsed();
    setState(() {
      _userCancelled = true;
      _isCancelling = true;
    });
    final runToken = _runToken;
    final pipeline = _getPipeline();
    if (runToken != null) {
      pipeline.cancelRun(runToken);
    } else {
      pipeline.cancel();
    }
  }

  BulkIngestionService? _getBulkIngestionService() {
    if (widget.bulkIngestionService != null) {
      return widget.bulkIngestionService!;
    }
    // In production, read from the provider. In tests that don't override
    // the provider, this may be unavailable — fall back silently so the
    // legacy single-file pipeline path still works.
    try {
      return ref.read(bulkIngestionServiceProvider);
    } catch (e) {
      _logger.w('BulkIngestionService not available via provider: $e', e);
      return null;
    }
  }

  /// Scrolls the background-queue section into view (used by the
  /// "View queue" snackbar action). The section is only in the tree when
  /// the bulk service has jobs, so a missing context is logged rather
  /// than silently ignored.
  void _scrollToBackgroundQueue() {
    final queueContext = _backgroundQueueKey.currentContext;
    if (queueContext == null) {
      _logger.w('View queue tapped but background queue section is not '
          'visible (no jobs or not built).');
      return;
    }
    Scrollable.ensureVisible(
      queueContext,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  /// Per-task model routing: classification, summarization and generation
  /// each resolve through the model router (honoring any per-task
  /// configuration) instead of always using the globally selected model.
  /// `fixedModelId` (test hook) pins all three to a single model.
  _UploadModels _resolveModels() {
    String resolve(LlmTaskType task) =>
        widget.fixedModelId ?? ref.read(modelRouterProvider).resolve(task);
    return (
      classification: resolve(LlmTaskType.classification),
      summarization: resolve(LlmTaskType.summarization),
      generation: resolve(LlmTaskType.generation),
    );
  }

  /// Whether material of these [types] can be analyzed with [models]. Every
  /// upload path asks this before anything is queued or processed (#4217).
  ///
  /// Shows the configuration error when a needed model is missing, and one
  /// warning when any of the materials depends on image or speech recognition
  /// that is not available. False also when the student cancels it.
  Future<bool> _confirmAnalysis(
    _UploadModels models,
    Iterable<SourceType> types,
  ) async {
    if ((_generateQuestions ||
            _generateLessons ||
            _generateSlideDecks ||
            _generateFlashcards) &&
        (models.classification.isEmpty ||
            models.summarization.isEmpty ||
            models.generation.isEmpty)) {
      setState(() => _error = _UploadError.modelNotConfigured);
      return false;
    }

    // Images are processed by the on-device OCR engine unless the user
    // explicitly chose the AI-only (accurate) mode, so only warn about
    // image OCR when it actually depends on a vision-capable model.
    final ocrDependsOnAi = ref.read(ocrModeProvider) == OcrMode.accurate;
    final hasAsrEngine = ref.read(whisperAsrEngineProvider).isAvailable;
    final shouldWarn = types.any((type) => switch (type) {
          SourceType.image => ocrDependsOnAi,
          SourceType.audio || SourceType.video => !hasAsrEngine,
          _ => false,
        });
    if (!shouldWarn || models.classification.isEmpty) return true;

    final l10n = AppLocalizations.of(context)!;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.modelCapabilityWarningTitle),
        content: Text(l10n.modelCapabilityWarningBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.proceedAnyway),
          ),
        ],
      ),
    );
    return proceed == true && mounted;
  }

  /// Titles of the selected subject's topics, for the classifier to choose
  /// from. Null when they could not be read: the error is shown then, because
  /// an empty list would silently skip the classification (#1788).
  Future<List<String>?> _loadPossibleTopics() async {
    final subjectId = _selectedSubjectId ?? '';
    // Syllabus uploads extract their own topics in the pipeline (#935);
    // passing the subject's existing topics would classify the whole
    // document into a single existing topic instead.
    if (_isSyllabus || subjectId.isEmpty) return const [];
    final topicRepo = ref.read(ingestionTopicRepositoryProvider);
    final opened = await topicRepo.init();
    final Result<List<Topic>> topics = opened.isFailure
        ? Result.propagate(opened)
        : await topicRepo.getBySubject(subjectId);
    return topics.when(
      success: (data) => [
        for (final topic in data)
          if (topic.title.isNotEmpty) topic.title,
      ],
      failure: (error) {
        _logger.w('Upload stopped: topics of $subjectId unreadable: $error');
        if (mounted) {
          setState(() => _error = _UploadError.topicsUnavailable);
        }
        return null;
      },
    );
  }

  /// Enqueues selected files into the background queue via
  /// [BulkIngestionService]. Shows a snackbar with the count and allows
  /// the student to navigate away — processing continues in the background.
  Future<void> _enqueueBulkFiles(
    String studentId, {
    bool fullPipeline = true,
  }) async {
    final service = _getBulkIngestionService();
    if (service == null) {
      // Should not reach here — _submitContent checks service availability
      // before calling this method. But guard to avoid silent no-ops.
      _logger.w('BulkIngestionService unavailable; cannot enqueue.');
      return;
    }

    final l10n = AppLocalizations.of(context)!;
    final files = _selectedFiles.map((f) {
      final fileName = f.name;
      return BulkUploadFile(
        filePath: f.path,
        fileName: fileName,
        title: _titleController.text.trim(),
        sourceType: _resolveUploadSourceType(UploadScreen.inferSourceType(fileName)),
        syllabusMode: _isSyllabus,
        subjectId: _selectedSubjectId ?? '',
        generateQuestions: _generateQuestions,
        generateLessons: _generateLessons,
        generateSlideDecks: _generateSlideDecks,
        generateFlashcards: _generateFlashcards,
        fullPipeline: fullPipeline,
      );
    }).where((f) => f.filePath.isNotEmpty).toList();

    if (files.isEmpty) {
      setState(() => _error = _UploadError.fillRequiredFields);
      return;
    }

    // Save Only runs no model, so it needs neither the checks nor the topics.
    final models = _resolveModels();
    List<String>? possibleTopics = const [];
    if (fullPipeline) {
      if (!await _confirmAnalysis(models, files.map((f) => f.sourceType))) {
        return;
      }
      possibleTopics = await _loadPossibleTopics();
      if (possibleTopics == null || !mounted) return;
    }

    final jobs = await service.enqueueBulk(
      files: files,
      studentId: studentId,
      classificationModelId: models.classification,
      summarizationModelId: models.summarization,
      generationModelId: models.generation,
      possibleTopics: possibleTopics,
    );

    if (!mounted) return;

    // Clear the form — files are now in the background queue. The inline
    // required markers and any stale banner go with it: a successful enqueue
    // must not leave validation state behind (#2342).
    setState(() {
      _showMissing = false;
      _error = null;
      _errorDetail = '';
    });
    _selectSource(_InputSource.paste);
    _titleController.clear();
    _contentController.clear();
    _scrapedUrl = null;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.bulkUploadEnqueued(
          jobs.length,
          service.totalCount,
        )),
        duration: Timeouts.snackbarSuccess,
        action: SnackBarAction(
          label: l10n.viewQueue,
          onPressed: _scrollToBackgroundQueue,
        ),
        showCloseIcon: true,
      ),
    );
  }

  Future<void> _fetchUrlContent(String url) async {
    if (_isFetchingUrl) return;
    final pipeline = _getPipeline();
    final trimmedUrl = url.trim();
    // The fetch can outlive the input it was started for: the student may
    // switch to paste mode, type, or start another fetch meanwhile. Tag each
    // request and apply its response only while it is still the newest one
    // and the input has not been edited or switched (#2235).
    final generation = ++_urlFetchGeneration;
    final contentAtRequest = _contentController.text;
    setState(() => _isFetchingUrl = true);

    try {
      final result = await pipeline.fetchAndScrapeUrl(trimmedUrl);
      if (!mounted) return;
      if (generation != _urlFetchGeneration ||
          !_useUrlInput ||
          _contentController.text != contentAtRequest) {
        _logger.w('Discarded stale URL fetch response for $url');
        return;
      }
      final l10n = AppLocalizations.of(context)!;
      final page = result.data;
      if (result.isSuccess && page != null && page.content.trim().isNotEmpty) {
        setState(() {
          _contentController.text = page.content;
          _scrapedUrl = trimmedUrl;
          // Prefill the required title from the page's own metadata so the
          // student does not have to retype it (#2483).
          final pageTitle = page.metadata.title?.trim() ?? '';
          if (_titleController.text.trim().isEmpty && pageTitle.isNotEmpty) {
            _titleController.text = pageTitle;
          }
          _scrapedMetadata = page.metadata;
          _scrapedMetadataUrl = trimmedUrl;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.urlFetchSuccess)),
        );
      } else {
        setState(() => _scrapedUrl = null);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.urlFetchFailed(result.error ?? l10n.unknownError)),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } catch (e) {
      _logger.w('URL content fetch failed', e);
      if (mounted && generation == _urlFetchGeneration) {
        setState(() => _scrapedUrl = null);
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.urlFetchError('')),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted && generation == _urlFetchGeneration) {
        setState(() => _isFetchingUrl = false);
      }
    }
  }

  /// Marks the empty fields and goes to [first], which may be far above the
  /// button that was tapped.
  void _askFor(FocusNode first) {
    setState(() {
      _showMissing = true;
      _error = null;
    });
    first.requestFocus();
  }

  String? _missing(TextEditingController field, AppLocalizations l10n) =>
      _showMissing && field.text.normalized.isEmpty ? l10n.requiredField : null;

  void _answered(String _) {
    if (_showMissing) setState(() {});
  }

  Future<void> _submitContent({bool fullPipeline = false}) async {
    if (_isUploading || _isFetchingUrl) return;
    // A new submit supersedes the previous outcome: clear the stale error
    // and success banners up front so every path (bulk included) starts
    // from a clean state. The banner is never cleared right after being
    // shown (#1317) - only when the next submit begins.
    if (_error != null || _uploadSucceeded) {
      setState(() {
        _error = null;
        _errorDetail = '';
        _uploadSucceeded = false;
      });
    }
    final title = _titleController.text.trim();
    // URL mode (#495/#496): submit the scraped page text for this URL when
    // it is available; the bare URL is only the sourceUrl, never content.
    // When nothing was scraped yet, the submit path scrapes below before
    // anything reaches the pipeline.
    final urlText = _useUrlInput ? _urlController.text.trim() : '';
    final scrapedForUrl = _contentController.text.trim();
    final hasScrapedForUrl = _useUrlInput &&
        urlText.isNotEmpty &&
        scrapedForUrl.isNotEmpty &&
        _scrapedUrl != null &&
        _scrapedUrl!.normalized == urlText.normalized;
    final content = _useUrlInput
        ? (hasScrapedForUrl ? scrapedForUrl : urlText)
        : _contentController.text.trim();
    final sourceUrl = _useUrlInput ? urlText : '';
    // Only attach scraped metadata when it belongs to the URL being
    // submitted; an edited URL must not inherit the previous page's title
    // or canonical URL (#2483). Reassigned by the scrape-on-submit path
    // below when the page is fetched at submit time instead.
    PageMetadata? pageMetadata =
        _useUrlInput && hasScrapedForUrl && _scrapedMetadataUrl == urlText
            ? _scrapedMetadata
            : null;

    // The title is required on every path, including bulk file upload,
    // which returns before the legacy required-fields guard below.
    if (title.normalized.isEmpty) {
      _askFor(_titleFocus);
      return;
    }

    // If files are selected and the background service is available, enqueue
    // them for off-period processing. Otherwise fall through to the legacy
    // single-file pipeline path (backward compatible with tests that don't
    // override `bulkIngestionServiceProvider`).
    if (_useFilePicker && _selectedFiles.isNotEmpty) {
      final service = _getBulkIngestionService();
      if (service != null) {
        final studentId = _resolveStudentId();
        if (studentId == null) return;
        setState(() => _isUploading = true);
        try {
          await _enqueueBulkFiles(studentId, fullPipeline: fullPipeline);
        } finally {
          if (mounted) setState(() => _isUploading = false);
        }
        return;
      }
      // No bulk service — fall through to legacy single-file processing.
    }

    if (!_useFilePicker && content.isEmpty) {
      _askFor(_contentFocus);
      return;
    }

    setState(() {
      _isUploading = true;
      _isCancelling = false;
      _userCancelled = false;
      _processingStage = null;
      _processingStageDescription = '';
      _processingStageIndex = 0;
      _processingTotalStages = 6;
      _error = null;
      _showMissing = false;
      _uploadSucceeded = false;
      _lastSourceId = null;
    });
    _startProcessingElapsed();

    try {
      final l10n = AppLocalizations.of(context)!;
      final pipeline = _getPipeline();
      final inferredType = _useFilePicker && _selectedFiles.isNotEmpty
          ? UploadScreen.inferSourceType(_selectedFiles.first.name)
          : _useUrlInput
              // #496: a URL is a web page, never a document type inferred
              // from its path extension (a `.pdf` link must not become a
              // pdf source whose extractor would persist the URL string as
              // its text). Media URLs keep their real extraction path
              // (#498 video links, #2605 image/audio/video).
              ? (_isMediaSourceType(UploadScreen.inferSourceType(content))
                  ? UploadScreen.inferSourceType(content)
                  : SourceType.webPage)
              : SourceType.externalResource;
      final sourceType = _resolveUploadSourceType(inferredType);

      // Never ingest under an empty owner: a failed identity read aborts
      // the upload with a surfaced error instead of persisting sources
      // owned by nobody (#2208).
      final String uploadStudentId;
      if (widget.fixedStudentId != null) {
        uploadStudentId = widget.fixedStudentId!;
      } else {
        final studentIdResult =
            ref.read(studentIdServiceProvider).requireStudentId();
        if (studentIdResult.isFailure) {
          _logger.w(
            'Cannot upload: student identity unavailable',
            studentIdResult.error,
          );
          if (mounted) {
            setState(() {
              _error = _UploadError.studentIdUnavailable;
              _isUploading = false;
            });
          }
          return;
        }
        uploadStudentId = studentIdResult.data!;
      }
      if (uploadStudentId.isEmpty) {
        _logger.w('Cannot upload: student identity is empty');
        if (mounted) {
          setState(() {
            _error = _UploadError.studentIdUnavailable;
            _isUploading = false;
          });
        }
        return;
      }

      // URL mode without a successful scrape for this exact URL (#495):
      // scrape now and submit the page text. A failed/empty scrape rejects
      // the submit instead of sending the bare URL as content. File picks
      // never scrape (their content is the file path, handled below).
      // Media URLs are exempt: image/audio/video links go straight to their
      // OCR/ASR/video extractor, and the scraper rejects non-text content
      // types, so scraping here would block a valid media submit
      // (#498/#2605).
      var effectiveContent = content;
      final submittingFile =
          _useFilePicker && _selectedFiles.isNotEmpty;
      final submittingMediaUrl =
          _useUrlInput && _isMediaSourceType(sourceType);
      if (_useUrlInput &&
          !submittingFile &&
          !hasScrapedForUrl &&
          !submittingMediaUrl) {
        final scrapeResult = await pipeline.fetchAndScrapeUrl(urlText);
        if (!mounted) return;
        final scrapedPage = scrapeResult.data;
        final scraped = scrapedPage?.content.trim() ?? '';
        if (scrapeResult.isFailure || scraped.isEmpty) {
          _logger.w(
            'URL scrape on submit failed for $urlText',
            scrapeResult.error,
          );
          setState(() {
            _error = _UploadError.uploadFailed;
            _errorDetail = l10n.urlFetchFailed(
              scrapeResult.error ?? l10n.unknownError,
            );
            _isUploading = false;
          });
          _stopProcessingElapsed();
          return;
        }
        effectiveContent = scraped;
        _contentController.text = scrapedPage!.content;
        _scrapedUrl = urlText;
        _scrapedMetadata = scrapedPage.metadata;
        _scrapedMetadataUrl = urlText;
        pageMetadata = scrapedPage.metadata;
      }

      // Save Only (fullPipeline: false) must never run the LLM pipeline,
      // even when generation toggles are on (several default to on). The
      // toggles only shape the full-pipeline path.
      if (fullPipeline) {
        final models = _resolveModels();
        if (!await _confirmAnalysis(models, [sourceType])) {
          _stopProcessingElapsed();
          return;
        }
        final possibleTopics = await _loadPossibleTopics();
        if (possibleTopics == null || !mounted) {
          _stopProcessingElapsed();
          return;
        }

        final actualContent = (_useFilePicker && _selectedFiles.isNotEmpty)
            ? 'file://${_selectedFiles.first.path}'
            : effectiveContent;

        final studentId = _resolveStudentId();
        if (studentId == null) return;

        final stageOrder = ProcessingStatus.values
            .where((s) => s != ProcessingStatus.pending && s != ProcessingStatus.failed)
            .map((s) => s.name)
            .toList();
        final runToken = PipelineCancelToken();
        _runToken = runToken;
        final result = await pipeline.processFullPipeline(
          title: title,
          content: actualContent,
          type: sourceType,
          studentId: uploadStudentId,
          classificationModelId: models.classification,
          summarizationModelId: models.summarization,
          generationModelId: models.generation,
          subjectId: _selectedSubjectId ?? '',
          sourceUrl: sourceUrl,
          pageMetadata: pageMetadata,
          possibleTopics: possibleTopics,
          generateQuestions: _generateQuestions,
          generateLessons: _generateLessons,
          generateSlideDecks: _generateSlideDecks,
          generateFlashcards: _generateFlashcards,
          syllabusMode: _isSyllabus,
          pickedFilePath: (_useFilePicker && _selectedFiles.isNotEmpty)
              ? _selectedFiles.first.path
              : null,
          onProgress: (status, description) {
            if (mounted) {
              setState(() {
                _processingStage = status;
                _processingStageDescription = description;
                // Clamp to the running maximum (#938): the pipeline emits
                // `validating` (a late enum position) before the lesson,
                // slide-deck and flashcard stages, which reuse the earlier
                // `generatingQuestions`/`generatingFlashcards` statuses.
                // Mapping each status straight to its enum index made the
                // progress bar and "Stage X of Y" text go backwards after
                // validation; progress must never decrease within an upload.
                final candidateIndex = stageOrder.indexOf(status.name).clamp(0, stageOrder.length - 1);
                if (candidateIndex > _processingStageIndex) _processingStageIndex = candidateIndex;
                _processingTotalStages = stageOrder.length;
              });
            }
          },
          cancelToken: runToken,
        );
        if (!mounted) return;
        if (result.isFailure) {
          _handlePipelineFailure(result.error);
          return;
        }
        if (result.isSuccess && result.data != null) {
          _lastSourceId = result.data!.id;
        }
      } else {
        final actualContent = (_useFilePicker && _selectedFiles.isNotEmpty)
            ? 'file://${_selectedFiles.first.path}'
            : effectiveContent;

        final studentId = _resolveStudentId();
        if (studentId == null) return;

        final result = await pipeline.processUpload(
          title: title,
          content: actualContent,
          type: sourceType,
          studentId: uploadStudentId,
          subjectId: _selectedSubjectId ?? '',
          sourceUrl: sourceUrl,
          pageMetadata: pageMetadata,
          pickedFilePath: (_useFilePicker && _selectedFiles.isNotEmpty)
              ? _selectedFiles.first.path
              : null,
        );
        if (!mounted) return;
        if (result.isFailure) {
          _handlePipelineFailure(result.error);
          return;
        }
        if (result.isSuccess && result.data != null) {
          _lastSourceId = result.data!.id;
        }
      }

      if (!mounted) return;
      _stopProcessingElapsed();
      setState(() {
        _uploadSucceeded = true;
        _isUploading = false;
        _isCancelling = false;
        _runToken = null;
        _processingStage = null;
        _processingStageDescription = '';
        _titleController.clear();
        _contentController.clear();
        _urlController.clear();
        _scrapedMetadata = null;
        _scrapedMetadataUrl = null;
        _selectedFiles = [];
        _source = _InputSource.paste;
        _scrapedUrl = null;
      });
      if (mounted) {
        final sourceId = _lastSourceId;
        // Capture the NavigatorState and the practice arguments now: the
        // snackbars are owned by the root ScaffoldMessenger and can
        // outlive this route, so their actions must not use this State's
        // context (defunct after leaving the screen) or re-read mutable
        // state at tap time.
        final navigator = Navigator.of(context);
        final selectedSubjectId = _selectedSubjectId ?? '';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.contentUploadedSuccessfully),
            duration: Timeouts.snackbarSuccess,
            action: SnackBarAction(
              label: l10n.contentLibrary,
              onPressed: () =>
                  navigator.pushNamed(AppRoutes.contentLibrary),
            ),
            showCloseIcon: true,
          ),
        );
        // Only what was generated can be practised.
        if (sourceId != null && fullPipeline && _generateQuestions) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.postUploadGuidance),
              duration: Timeouts.snackbarSuccess,
              action: SnackBarAction(
                label: l10n.startPractice,
                onPressed: () => navigator.pushNamed(
                  AppRoutes.practiceSession,
                  arguments: PracticeSessionArgs(
                    subjectId: selectedSubjectId,
                    sourceId: sourceId,
                  ),
                ),
              ),
              showCloseIcon: true,
            ),
          );
        }
      }
    } catch (e) {
      _logger.w('Upload failed', e);
      _stopProcessingElapsed();
      if (!mounted) return;
      setState(() {
        _error = _UploadError.uploadFailed;
        _errorDetail = _friendlyUploadError(e) ?? '';
        _isUploading = false;
        _isCancelling = false;
        _runToken = null;
        _processingStage = null;
        _processingStageDescription = '';
      });
    } finally {
      // Re-enable the buttons only once the run has actually returned
      // (#1990) - notably after a cooperative cancel resolves.
      if (mounted && _isUploading) {
        setState(() => _isUploading = false);
      }
    }
  }

  /// True for inputs whose extraction path is OCR/ASR rather than the
  /// document/text path.
  static bool _isMediaSourceType(SourceType type) =>
      type == SourceType.image ||
      type == SourceType.audio ||
      type == SourceType.video;

  /// Resolves the type used for extraction.
  ///
  /// Syllabus mode may only replace a document/text type: forcing it onto
  /// media inputs routed images and audio/video into the document extractor,
  /// bypassing OCR and ASR (#2605). Syllabus intent is carried separately
  /// via `syllabusMode`, so media keeps its real type here.
  SourceType _resolveUploadSourceType(SourceType inferredType) =>
      _isSyllabus && !_isMediaSourceType(inferredType)
          ? SourceType.syllabus
          : inferredType;


  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final subjectDropdown = safeDropdown<String>(
      items: [
        DropdownMenuItem(value: '', child: Text(l10n.none)),
        // While a failed load preserves a preselection that is not in the
        // (not yet loaded) list, keep a placeholder item so the dropdown
        // value stays valid instead of silently falling back to None.
        if (_selectedSubjectId != null &&
            _selectedSubjectId!.isNotEmpty &&
            !_subjects.any((s) => s.id == _selectedSubjectId))
          DropdownMenuItem(
            value: _selectedSubjectId,
            child: Text(_selectedSubjectId!),
          ),
        ..._subjects.map(
          (s) => DropdownMenuItem(value: s.id, child: Text(s.name)),
        ),
      ],
      current: _selectedSubjectId ?? '',
    );
    // Watch the provider-backed bulk service (a ChangeNotifierProvider) so
    // the screen rebuilds when jobs transition, even when the service was
    // not constructor-injected. A constructor-injected service is covered
    // by the listener registered in initState.
    if (widget.bulkIngestionService == null) {
      try {
        ref.watch(bulkIngestionServiceProvider);
      } catch (e) {
        _logger.w('BulkIngestionService not available via provider: $e', e);
      }
    }
    return PopScope(
      canPop: !_isUploading,
      // Navigation is blocked only during a foreground (single-file) upload.
      // Background-bulk uploads return immediately, so the student can freely
      // navigate away while jobs continue in the [IdleExecutor] queue.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (!_isUploading) {
          if (mounted) Navigator.of(context).pop();
          return;
        }
        final navigator = Navigator.of(context);
        showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.uploadInProgressTitle),
            content: Text(l10n.uploadInProgressBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.stay),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.discard),
              ),
            ],
          ),
        ).then((confirmed) {
          if (confirmed == true && mounted) {
            final runToken = _runToken;
            final pipeline = _getPipeline();
            if (runToken != null) {
              pipeline.cancelRun(runToken);
            } else {
              pipeline.cancel();
            }
            setState(() {
              _userCancelled = true;
              _isUploading = false;
              _processingStage = null;
              _processingStageDescription = '';
            });
            navigator.pop();
          }
        });
      },
      child: Scaffold(
        appBar: AppBar(
          title: N77Head(l10n.uploadContent),
        ),
      body: SingleChildScrollView(
        padding: ResponsiveUtils.screenPadding(context),
        physics: const AlwaysScrollableScrollPhysics(),
        child: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.addStudyMaterials,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              const SizedBox(height: 24),

              FocusTraversalOrder(
                order: const NumericFocusOrder(1),
                child: TextField(
                  controller: _titleController,
                  focusNode: _titleFocus,
                  onChanged: _answered,
                  decoration: InputDecoration(
                    labelText: l10n.titleRequired,
                    hintText: l10n.titleHint,
                    border: const OutlineInputBorder(),
                    errorText: _missing(_titleController, l10n),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              FocusTraversalOrder(
                order: const NumericFocusOrder(2),
                child: DropdownButtonFormField<String>(
                  initialValue: subjectDropdown.value,
                  decoration: InputDecoration(
                    labelText: l10n.subjectOptional,
                    // Set off from the outline, which otherwise crowds the
                    // small text.
                    helper: _subjects.isNotEmpty &&
                            (_selectedSubjectId ?? '').isEmpty
                        ? Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              l10n.subjectAutoDetectHint,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                          )
                        : null,
                    border: const OutlineInputBorder(),
                  ),
                  items: subjectDropdown.items,
                  onChanged: (val) {
                    setState(() {
                      _selectedSubjectId = val;
                    });
                  },
                ),
              ),
              if (_subjectsLoadFailed)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline,
                          color: Theme.of(context).colorScheme.error,
                          size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.somethingWentWrong,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error),
                        ),
                      ),
                      TextButton(
                        onPressed: _loadSubjects,
                        child: Text(l10n.retry),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),

              FocusTraversalOrder(
                order: const NumericFocusOrder(3),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text(l10n.pasteText),
                      selected: _source == _InputSource.paste,
                      onSelected: (_) => _selectSource(_InputSource.paste),
                    ),
                    ChoiceChip(
                      label: Text(l10n.urlLink),
                      selected: _source == _InputSource.url,
                      onSelected: (_) => _selectSource(_InputSource.url),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.upload_file, size: 18),
                      label: Text(l10n.file),
                      onPressed: _pickFile,
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.camera_alt, size: 18),
                      label: Text(l10n.camera),
                      onPressed: _captureFromCamera,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              if (_useFilePicker && _selectedFiles.isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .primaryContainer
                        .withValues(alpha: 0.3),
                    borderRadius: AppRadius.circularSm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.selectedFilesCount(_selectedFiles.length),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      ..._selectedFiles.asMap().entries.map((entry) {
                        final index = entry.key;
                        final file = entry.value;
                        return Row(
                          children: [
                            const Icon(Icons.insert_drive_file, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                file.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (_selectedFiles.length > 1 || index == 0)
                              IconButton(
                                icon: const Icon(Icons.close, size: 18),
                                tooltip: l10n.removeFile,
                                onPressed: () {
                                  setState(() {
                                    _selectedFiles.removeAt(index);
                                  });
                                  if (_selectedFiles.isEmpty) {
                                    _selectSource(_InputSource.paste);
                                  }
                                },
                              ),
                          ],
                        );
                      }),
                    ],
                  ),
                ),

              if (!_useFilePicker)
                FocusTraversalOrder(
                  order: const NumericFocusOrder(4),
                  child: _useUrlInput
                      ? Column(
                          children: [
                            TextField(
                              controller: _urlController,
                              focusNode: _contentFocus,
                              onChanged: _answered,
                              decoration: InputDecoration(
                                labelText: l10n.urlRequired,
                                hintText: l10n.urlHint,
                                border: const OutlineInputBorder(),
                                errorText: _missing(_urlController, l10n),
                              ),
                              keyboardType: TextInputType.url,
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: TextButton.icon(
                                icon: _isFetchingUrl
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.download, size: 18),
                                label: Text(l10n.fetchAndScrape),
                                onPressed: _isFetchingUrl
                                    ? null
                                    : () {
                                        final url = _urlController.text.trim();
                                        if (url.isNotEmpty) _fetchUrlContent(url);
                                      },
                              ),
                            ),
                            // #2343: show the scraped page text right in URL
                            // mode, so a successful fetch is visible without
                            // leaving URL mode (the URL stays the sourceUrl,
                            // #495).
                            ListenableBuilder(
                              listenable: Listenable.merge([
                                _urlController,
                                _contentController,
                              ]),
                              builder: (context, _) {
                                final url = _urlController.text.trim();
                                final scraped = _contentController.text.trim();
                                if (scraped.isEmpty ||
                                    _scrapedUrl == null ||
                                    _scrapedUrl!.normalized !=
                                        url.normalized) {
                                  return const SizedBox.shrink();
                                }
                                return Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      scraped,
                                      maxLines: 6,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        )
                      : TextField(
                          controller: _contentController,
                          focusNode: _contentFocus,
                          onChanged: _answered,
                          decoration: InputDecoration(
                            labelText: l10n.contentRequired,
                            hintText: l10n.contentHint,
                            border: const OutlineInputBorder(),
                            errorText: _missing(_contentController, l10n),
                            alignLabelWithHint: true,
                          ),
                          maxLines: 8,
                        ),
                ),
              const SizedBox(height: 16),

              CheckboxListTile(
                title: Text(l10n.generateQuestionsFromContent),
                subtitle: Text(l10n.generateQuestionsFromContentHint),
                value: _generateQuestions,
                onChanged: (val) {
                  setState(() => _generateQuestions = val ?? true);
                },
                controlAffinity: ListTileControlAffinity.platform,
                contentPadding: EdgeInsets.zero,
              ),
              CheckboxListTile(
                title: Text(l10n.syllabusUploadToggle),
                subtitle: Text(l10n.syllabusUploadToggleHint),
                value: _isSyllabus,
                onChanged: (val) {
                  setState(() => _isSyllabus = val ?? false);
                },
                controlAffinity: ListTileControlAffinity.platform,
                contentPadding: EdgeInsets.zero,
              ),
              CheckboxListTile(
                title: Text(l10n.generateLessonFromContent),
                subtitle: Text(l10n.generateLessonFromContentHint),
                value: _generateLessons,
                onChanged: (val) {
                  setState(() => _generateLessons = val ?? true);
                },
                controlAffinity: ListTileControlAffinity.platform,
                contentPadding: EdgeInsets.zero,
              ),
              CheckboxListTile(
                title: Text(l10n.generateFlashcardsFromContent),
                subtitle: Text(l10n.generateFlashcardsFromContentHint),
                value: _generateFlashcards,
                onChanged: (val) {
                  setState(() => _generateFlashcards = val ?? true);
                },
                controlAffinity: ListTileControlAffinity.platform,
                contentPadding: EdgeInsets.zero,
              ),
              CheckboxListTile(
                title: Text(l10n.generateSlideDecksFromContent),
                subtitle: Text(l10n.generateSlideDecksFromContentHint),
                value: _generateSlideDecks,
                onChanged: (val) {
                  setState(() => _generateSlideDecks = val ?? false);
                },
                controlAffinity: ListTileControlAffinity.platform,
                contentPadding: EdgeInsets.zero,
              ),

              const SizedBox(height: 24),

              if (_error != null)
                Semantics(
                  liveRegion: true,
                  label: l10n.errorOccurred,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.errorContainer,
                      borderRadius: AppRadius.circularSm,
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline,
                            color: Theme.of(context).colorScheme.onErrorContainer),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(_errorMessage(l10n),
                              style:
                                  TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_uploadSucceeded)
                Semantics(
                  liveRegion: true,
                  label: l10n.uploaded,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .primaryContainer
                          .withValues(alpha: 0.5),
                      borderRadius: AppRadius.circularSm,
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.check_circle,
                            color: Theme.of(context).colorScheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(l10n.contentUploadedSuccessfully,
                              style:
                                  TextStyle(color: Theme.of(context).colorScheme.primary)),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_error != null || _uploadSucceeded)
                const SizedBox(height: 16),

              FocusTraversalOrder(
                order: const NumericFocusOrder(5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: (_isUploading || _isFetchingUrl)
                            ? null
                            : () => _submitContent(fullPipeline: true),
                        icon: _isUploading
                            ? ResponsiveUtils.loaderInTouchTarget()
                            : const Icon(Icons.cloud_upload),
                        label: Text(_isUploading
                            ? l10n.uploading
                            : l10n.uploadAndAnalyze),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: (_isUploading || _isFetchingUrl)
                            ? null
                            : () => _submitContent(fullPipeline: false),
                        icon: const Icon(Icons.save),
                        label: Text(l10n.saveOnly),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_isUploading && _processingStage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: IngestionProgressCard(
                    stageIndex: _processingStageIndex,
                    totalStages: _processingTotalStages,
                    stageDescription: _processingStageDescription,
                    elapsedSeconds: _processingElapsed.inSeconds,
                    isCancelling: _isCancelling,
                    onCancel: _isCancelling ? null : _cancelProcessing,
                  ),
                ),
              // Background ingestion jobs — always visible when a service
              // is present so the student can see progress after navigating
              // away and returning.
              if (_getBulkIngestionService() != null) _buildBackgroundJobsSection(),
            ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildBackgroundJobsSection() {
    final service = _getBulkIngestionService();
    if (service == null) return const SizedBox.shrink();

    final jobs = service.jobs;
    final persistenceFailed =
        service.persistenceInitResult?.isFailure ?? false;
    if (jobs.isEmpty && !persistenceFailed) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    return Container(
      key: _backgroundQueueKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (persistenceFailed) ...[
            _buildPersistenceWarning(service),
            if (jobs.isNotEmpty) const SizedBox(height: 8),
          ],
          if (jobs.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.backgroundQueue,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (jobs.any((j) => !j.isPending && !j.isRunning))
                  TextButton(
                    onPressed: service.clearFinishedJobs,
                    child: Text(l10n.clearFinishedJobs),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: jobs.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final job = jobs[index];
                return _buildJobTile(job);
              },
            ),
          ],
        ],
      ),
    );
  }

  /// Persistent warning shown while the durable job list could not be
  /// opened (#4120): queued jobs still run, but they will not survive a
  /// restart. Retry re-attempts the box open without rebuilding the service.
  Widget _buildPersistenceWarning(BulkIngestionService service) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final foreground = theme.colorScheme.onErrorContainer;
    return Container(
      key: const Key('bulk-ingestion-persistence-warning'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: AppRadius.circularSm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber, color: foreground),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.bulkQueuePersistenceWarning,
              style: theme.textTheme.bodySmall?.copyWith(color: foreground),
            ),
          ),
          TextButton(
            onPressed: () async {
              await service.retryPersistenceInit();
            },
            child: Text(l10n.retry),
          ),
        ],
      ),
    );
  }

  Widget _buildJobTile(BulkIngestionJob job) {
    final l10n = AppLocalizations.of(context)!;
    final isCompleted = job.isCompleted;
    final isFailed = job.isFailed;
    final isRunning = job.isRunning;
    final isPending = job.isPending;
    final isCancelled = job.isCancelled;
    final theme = Theme.of(context);
    final errorForeground = theme.colorScheme.onErrorContainer;

    Color? bgColor;
    if (isCompleted) {
      bgColor = Theme.of(context).colorScheme.surfaceContainerHighest;
    } else if (isFailed) {
      bgColor = Theme.of(context).colorScheme.errorContainer;
    } else if (isRunning) {
      bgColor = Theme.of(context)
          .colorScheme
          .primaryContainer
          .withValues(alpha: 0.3);
    } else if (isCancelled) {
      bgColor = Theme.of(context).colorScheme.surfaceContainerHighest;
    } else if (isPending) {
      bgColor = Theme.of(context).colorScheme.surfaceContainerHighest;
    }

    IconData statusIcon;
    if (isCompleted) {
      statusIcon = Icons.check_circle;
    } else if (isFailed) {
      statusIcon = Icons.error;
    } else if (isRunning) {
      statusIcon = Icons.sync;
    } else if (isCancelled) {
      statusIcon = Icons.cancel;
    } else {
      statusIcon = Icons.schedule;
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: AppRadius.circularSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                statusIcon,
                size: 20,
                color: isFailed
                    ? errorForeground
                    : isCancelled
                        ? theme.colorScheme.onSurfaceVariant
                        : theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  job.fileName,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: isFailed ? errorForeground : null,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (isPending || isRunning)
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: l10n.cancel,
                  onPressed: () {
                    _getBulkIngestionService()?.cancelJob(job.id);
                  },
                ),
            ],
          ),
          if (job.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                job.description,
                style: theme.textTheme.bodySmall?.copyWith(
                      color: isFailed
                          ? errorForeground
                          : theme.colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
          // The recorded failure reason, not just the generic "Failed"
          // description (#2603). Mapped through the pipeline's localized
          // error messages so raw codes (e.g. DUPLICATE:<id>:<title>)
          // never reach the student.
          if (isFailed && job.error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                ContentPipeline.userFriendlyErrorMessage(job.error, l10n),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: errorForeground,
                ),
              ),
            ),
          if (isFailed && !job.isCancelled)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: errorForeground),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(l10n.retry),
                  onPressed: () {
                    _getBulkIngestionService()?.retryJob(job);
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

enum _UploadError {
  fillRequiredFields,
  modelNotConfigured,
  topicsUnavailable,
  uploadFailed,
  studentIdUnavailable,
}
