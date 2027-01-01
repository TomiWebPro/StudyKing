// ignore_for_file: discarded_futures, unawaited_futures
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/r99/r99_press.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/services/text_retrieval.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/providers/llm_providers.dart'
    show modelRouterProvider;
import 'package:studyking/core/services/llm/model_router.dart'
    show LlmTaskType;
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/models/source_figure.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart';
import 'package:studyking/features/ingestion/services/source_artifact_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/widgets.dart';
import 'package:studyking/core/widgets/rich_content_renderer.dart';
import 'package:studyking/core/utils/label_helpers.dart';
import 'package:studyking/features/flashcards/data/models/study_guide_model.dart';
import 'package:studyking/features/flashcards/data/models/concept_map_model.dart';
import 'package:studyking/features/flashcards/data/repositories/study_guide_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';
import 'package:studyking/features/flashcards/providers/flashcard_providers.dart'
    show
        studyGuideGeneratorProvider,
        studyGuideRepoProvider,
        conceptMapGeneratorProvider,
        conceptMapRepoProvider;
import 'package:studyking/features/flashcards/services/study_guide_generator.dart';
import 'package:studyking/features/flashcards/services/concept_map_generator.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class SourceDetailScreen extends ConsumerStatefulWidget {
  final String sourceId;
  final SourceRepository? sourceRepo;
  final SubjectRepository? subjectRepo;
  final TopicRepository? topicRepo;
  final QuestionRepository? questionRepo;
  final StudyGuideRepository? studyGuideRepo;
  final StudyGuideGenerator? studyGuideGenerator;
  final SourceArtifactService? artifactService;
  final ConceptMapRepository? conceptMapRepo;
  final ConceptMapGenerator? conceptMapGenerator;

  const SourceDetailScreen({
    super.key,
    required this.sourceId,
    this.sourceRepo,
    this.subjectRepo,
    this.topicRepo,
    this.questionRepo,
    this.studyGuideRepo,
    this.studyGuideGenerator,
    this.artifactService,
    this.conceptMapRepo,
    this.conceptMapGenerator,
  });

  @override
  ConsumerState<SourceDetailScreen> createState() => _SourceDetailScreenState();
}

class _SourceDetailScreenState extends ConsumerState<SourceDetailScreen> {
  static final _logger = const Logger('SourceDetailScreen');
  late final SourceRepository _sourceRepo = widget.sourceRepo ?? SourceRepository();
  late final SubjectRepository _subjectRepo = widget.subjectRepo ?? SubjectRepository();
  late final TopicRepository _topicRepo = widget.topicRepo ?? TopicRepository();
  late final QuestionRepository _questionRepo = widget.questionRepo ?? QuestionRepository();
  late final StudyGuideRepository _studyGuideRepo =
      widget.studyGuideRepo ?? ref.read(studyGuideRepoProvider);
  late final StudyGuideGenerator _studyGuideGenerator =
      widget.studyGuideGenerator ?? ref.read(studyGuideGeneratorProvider);
  late final SourceArtifactService _artifactService =
      widget.artifactService ?? ref.read(sourceArtifactServiceProvider);
  late final ConceptMapRepository _conceptMapRepo =
      widget.conceptMapRepo ?? ref.read(conceptMapRepoProvider);
  late final ConceptMapGenerator _conceptMapGenerator =
      widget.conceptMapGenerator ?? ref.read(conceptMapGeneratorProvider);

  Source? _source;
  Subject? _subject;
  List<Topic> _topics = [];
  List<Question> _questions = [];
  List<StudyGuide> _studyGuides = [];
  /// True when the auxiliary topic list could not be read. The source itself
  /// still renders; the topic card shows an inline error with retry (#2604).
  bool _topicsLoadFailed = false;
  List<ConceptMap> _conceptMaps = const [];
  // Parsed once per loaded source (#2151): building these inside `build`
  // re-ran JSON decoding and base64 image decoding on every keystroke in
  // the search field. The parse result (not just the chunk list) is cached
  // so the corrupt-chunks banner (#1964) survives the move out of `build`.
  SourceChunkParseResult _parsedChunks =
      const SourceChunkParseResult(chunks: []);
  List<SourceFigure> _figures = const [];
  bool _isLoading = true;
  _SourceLoadError? _error;
  bool _isReprocessing = false;
  bool _isGeneratingGuide = false;
  bool _isGeneratingConceptMap = false;
  String _reprocessingStage = '';
  bool _keepOldQuestions = false;

  final _searchController = TextEditingController();
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      // Every box open reports through Result; an ignored failure would let
      // the reads below run against a closed box and surface later as a
      // confusing StateError (#659).
      final failedInits = [
        ('sources', await _sourceRepo.init()),
        ('subjects', await _subjectRepo.init()),
        ('topics', await _topicRepo.init()),
        ('questions', await _questionRepo.init()),
      ].where((entry) => entry.$2.isFailure).toList();
      if (failedInits.isNotEmpty) {
        for (final entry in failedInits) {
          _logger.w('Failed to open ${entry.$1} box: ${entry.$2.error}');
        }
        if (mounted) {
          setState(() {
            _isLoading = false;
            _error = _SourceLoadError.somethingWentWrong;
          });
        }
        return;
      }

      final sourceResult = await _sourceRepo.get(widget.sourceId);
      if (sourceResult.isFailure) {
        _logger.w('Failed to load source ${widget.sourceId}: ${sourceResult.error}');
        if (mounted) {
          setState(() {
            _isLoading = false;
            _error = _SourceLoadError.somethingWentWrong;
          });
        }
        return;
      }
      final source = sourceResult.data;
      if (source == null) {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _error = _SourceLoadError.sourceNotFound;
          });
        }
        return;
      }

      Subject? subject;
      if (source.subjectId.isNotEmpty) {
        final subjectResult = await _subjectRepo.get(source.subjectId);
        if (subjectResult.isFailure) {
          _logger.w('Failed to load subject for source ${source.id}: ${subjectResult.error}');
          if (mounted) {
            setState(() {
              _isLoading = false;
              _error = _SourceLoadError.somethingWentWrong;
            });
          }
          return;
        }
        subject = subjectResult.data;
      }

      // The topic list only feeds the topic picker: a failed read must not
      // blank out the source the student actually opened. It is reported
      // inline in the topic card instead (#2604).
      List<Topic> topics = [];
      var topicsLoadFailed = false;
      if (source.subjectId.isNotEmpty) {
        final topicsResult = await _topicRepo.getBySubject(source.subjectId);
        if (topicsResult.isFailure) {
          _logger.w('Failed to load topics for source ${source.id}: ${topicsResult.error}');
          topicsLoadFailed = true;
        } else {
          topics = topicsResult.data ?? [];
        }
      }

      List<Question> questions = [];
      if (source.generatedQuestionIds.isNotEmpty) {
        final allQuestionsResult = await _questionRepo.getAll();
        if (allQuestionsResult.isFailure) {
          _logger.w('Failed to load questions for source ${source.id}: ${allQuestionsResult.error}');
          if (mounted) {
            setState(() {
              _isLoading = false;
              _error = _SourceLoadError.somethingWentWrong;
            });
          }
          return;
        }
        final allQuestions = allQuestionsResult.data ?? [];
        questions = allQuestions.where((q) => source.generatedQuestionIds.contains(q.id)).toList();
      }

      // Study guides are a best-effort addition to the source detail: a Hive
      // hiccup here must not blank out the rest of the source (summary,
      // chunks, questions) the student came to read.
      final studyGuides = await _loadStudyGuides();
      final conceptMaps = await _loadConceptMaps();

      // Parse the heavy JSON columns once, here, instead of on every build
      // (#2151): figures base64-decode their image bytes.
      final chunks = SourceChunk.parse(source.chunks);
      final figures = SourceFigure.parse(source.figuresJson);

      if (mounted) {
        setState(() {
          _source = source;
          _subject = subject;
          _topics = topics;
          _topicsLoadFailed = topicsLoadFailed;
          _questions = questions;
          _studyGuides = studyGuides;
          _conceptMaps = conceptMaps;
          _parsedChunks = chunks;
          _figures = figures;
          _isLoading = false;
        });
      }
    } catch (e) {
      _logger.w('_load failed', e);
      if (mounted) setState(() { _error = _SourceLoadError.somethingWentWrong; _isLoading = false; });
    }
  }

  /// Loads the study guides generated from this source, newest first.
  ///
  /// The app opens every Hive box in `HiveInitializer` before the first
  /// screen, so the box is normally already available. Widget tests that do
  /// not initialize Hive must not trigger an `openBox` from build (it never
  /// completes there), so reads are skipped unless the box is open or a
  /// repository was injected.
  Future<List<StudyGuide>> _loadStudyGuides() async {
    if (widget.studyGuideRepo == null &&
        !Hive.isBoxOpen(HiveBoxNames.studyGuides)) {
      return const [];
    }
    try {
      final initResult = await _studyGuideRepo.init();
      if (initResult.isFailure) {
        _logger.w('Failed to init study guides box: ${initResult.error}');
        return const [];
      }
      final guidesResult = await _studyGuideRepo.getBySource(widget.sourceId);
      if (guidesResult.isFailure) {
        _logger.w('Failed to load study guides for ${widget.sourceId}: ${guidesResult.error}');
        return const [];
      }
      final guides = guidesResult.data ?? const <StudyGuide>[];
      guides.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return guides.take(3).toList();
    } catch (e) {
      _logger.w('Failed to load study guides for ${widget.sourceId}', e);
      return const [];
    }
  }

  /// Generates a condensed study guide from the source's extracted text,
  /// persists it through [StudyGuideGenerator], and links it back to the
  /// source so it is shown again on the next visit (agent_must_read.md
  /// "generated learning materials").
  Future<void> _generateStudyGuide() async {
    final source = _source;
    if (source == null || _isGeneratingGuide) return;

    if (source.extractedText.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.studyGuideNoContent)),
      );
      return;
    }

    final localeName = AppLocalizations.of(context)!.localeName;
    setState(() => _isGeneratingGuide = true);
    try {
      final modelId = ref.read(modelRouterProvider).resolve(LlmTaskType.summarization);
      final topic = _topics.where((t) => t.id == source.topicId).firstOrNull;
      final result = await _studyGuideGenerator.generateStudyGuide(
        content: source.extractedText,
        sourceId: source.id,
        topicId: source.topicId,
        subjectId: source.subjectId,
        topicTitle: topic?.title ?? source.title,
        modelId: modelId,
        localeName: localeName,
      );

      if (!mounted) return;
      final guide = result.data;
      if (result.isFailure || guide == null) {
        _logger.w('Study guide generation failed for ${source.id}: ${result.error}');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.studyGuideGenerationFailed)),
        );
        return;
      }

      final updatedGuides = [guide, ..._studyGuides].take(3).toList();
      // The source may have changed while the LLM call was in flight (topic
      // edit, reprocess): re-read it and merge only the new guide id so the
      // newer copy is not overwritten by the pre-generation snapshot (#1316).
      final latestResult = await _sourceRepo.get(source.id);
      final latest = latestResult.data;
      if (latestResult.isFailure || latest == null) {
        _logger.w(
          'Failed to re-read source ${source.id} before linking study guide ${guide.id}',
          latestResult.error,
        );
        if (!mounted) return;
        setState(() => _studyGuides = updatedGuides);
      } else {
        final updated = latest.copyWith(generatedStudyGuideId: guide.id);
        final saveResult = await _sourceRepo.save(source.id, updated);
        if (saveResult.isFailure) {
          // The guide itself is already persisted; only the back-link failed.
          _logger.w('Failed to link study guide ${guide.id} to source ${source.id}', saveResult.error);
        }
        if (!mounted) return;
        setState(() {
          _studyGuides = updatedGuides;
          // Only adopt the merged copy after a successful save: adopting it
          // on failure would show a source state that was never persisted.
          if (saveResult.isSuccess) _source = updated;
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.studyGuideReady)),
      );
    } catch (e) {
      _logger.w('Study guide generation failed for ${source.id}', e);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.studyGuideGenerationFailed)),
        );
      }
    } finally {
      if (mounted) setState(() => _isGeneratingGuide = false);
    }
  }

  /// Loads the concept maps generated from this source, newest first.
  ///
  /// Mirrors [_loadStudyGuides]: a Hive hiccup must not blank out the rest of
  /// the source, and widget tests without Hive must not trigger an `openBox`
  /// from build, so reads are skipped unless the box is open or a repository
  /// was injected.
  Future<List<ConceptMap>> _loadConceptMaps() async {
    if (widget.conceptMapRepo == null &&
        !Hive.isBoxOpen(HiveBoxNames.conceptMaps)) {
      return const [];
    }
    try {
      final initResult = await _conceptMapRepo.init();
      if (initResult.isFailure) {
        _logger.w('Failed to init concept maps box: ${initResult.error}');
        return const [];
      }
      final mapsResult = await _conceptMapRepo.getBySource(widget.sourceId);
      if (mapsResult.isFailure) {
        _logger.w('Failed to load concept maps for ${widget.sourceId}: ${mapsResult.error}');
        return const [];
      }
      final maps = mapsResult.data!;
      maps.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return maps.take(3).toList();
    } catch (e) {
      _logger.w('Failed to load concept maps for ${widget.sourceId}', e);
      return const [];
    }
  }

  /// Generates a concept map from the source's extracted text, persists it
  /// through [ConceptMapGenerator], and links it back to the source
  /// (`generatedConceptMapId`) so it is shown again on the next visit.
  Future<void> _generateConceptMap() async {
    final source = _source;
    if (source == null || _isGeneratingConceptMap) return;

    if (source.extractedText.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.conceptMapNoContent)),
      );
      return;
    }

    final localeName = AppLocalizations.of(context)!.localeName;
    setState(() => _isGeneratingConceptMap = true);
    try {
      final modelId = ref.read(modelRouterProvider).resolve(LlmTaskType.summarization);
      final topic = _topics.where((t) => t.id == source.topicId).firstOrNull;
      final result = await _conceptMapGenerator.generateConceptMap(
        content: source.extractedText,
        sourceId: source.id,
        topicId: source.topicId,
        subjectId: source.subjectId,
        topicTitle: topic?.title ?? source.title,
        modelId: modelId,
        localeName: localeName,
      );

      if (!mounted) return;
      final map = result.data;
      if (result.isFailure || map == null) {
        _logger.w('Concept map generation failed for ${source.id}: ${result.error}');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.conceptMapGenerationFailed)),
        );
        return;
      }

      final updated = source.copyWith(generatedConceptMapId: map.id);
      final saveResult = await _sourceRepo.save(source.id, updated);
      if (saveResult.isFailure) {
        // The map itself is already persisted; only the back-link failed.
        _logger.w('Failed to link concept map ${map.id} to source ${source.id}', saveResult.error);
      }
      if (!mounted) return;
      setState(() {
        _source = updated;
        _conceptMaps = [map, ..._conceptMaps].take(3).toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.conceptMapReady)),
      );
    } catch (e) {
      _logger.w('Concept map generation failed for ${source.id}', e);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.conceptMapGenerationFailed)),
        );
      }
    } finally {
      if (mounted) setState(() => _isGeneratingConceptMap = false);
    }
  }

  Future<void> _reprocess() async {
    if (_isReprocessing) return;
    final l10n = AppLocalizations.of(context)!;
    final source = _source;
    if (source == null) return;

    bool keepOld = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInnerState) => AlertDialog(
          title: Text(l10n.reprocessSource),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.reprocessingWarning),
              if (source.generatedQuestionIds.isNotEmpty) ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  title: Text(l10n.keepOldQuestionsLabel),
                  subtitle: Text(l10n.keepOldQuestionsHint),
                  value: keepOld,
                  onChanged: (v) => setInnerState(() => keepOld = v ?? false),
                  controlAffinity: ListTileControlAffinity.platform,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                ),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.cancel)),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.continueAnyway)),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted || _isReprocessing) return;
    _keepOldQuestions = keepOld;

    setState(() {
      _isReprocessing = true;
      _reprocessingStage = l10n.reprocessing;
    });

    try {
      final pipeline = ref.read(contentPipelineProvider);
      // Per-task model routing: classification, summarization and
      // generation each resolve through the model router (honoring
      // any per-task configuration) instead of the global model.
      final router = ref.read(modelRouterProvider);
      final classificationModelId =
        router.resolve(LlmTaskType.classification);
      final summarizationModelId =
        router.resolve(LlmTaskType.summarization);
      final generationModelId =
        router.resolve(LlmTaskType.generation);
      final result = await pipeline.reprocessSource(
        source,
        classificationModelId: classificationModelId,
        summarizationModelId: summarizationModelId,
        generationModelId: generationModelId,
        // Always regenerate questions on reprocess: a source whose
        // question stage failed (empty bank) must be able to retry it,
        // and an existing bank is regenerated too (keep-old only controls
        // whether the existing bank stays linked).
        generateQuestions: true,
        onProgress: (status, description) {
          if (mounted) setState(() { _reprocessingStage = description; });
        },
        oldQuestionIds: List<String>.from(source.generatedQuestionIds),
        keepOldQuestions: _keepOldQuestions,
      );

      if (!mounted) return;
      if (result.isSuccess) {
        await _load();
      } else {
        _logger.w('Reprocess failed for ${source.id}: ${result.error}');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.somethingWentWrong)),
        );
        await _load();
      }
    } catch (e) {
      if (mounted) {
        _logger.w('Reprocess failed', e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.somethingWentWrong)),
        );
      }
    } finally {
      if (mounted) setState(() { _isReprocessing = false; _reprocessingStage = ''; });
    }
  }

  Future<void> _updateTopic(String? topicId) async {
    final source = _source;
    if (source == null || topicId == null) return;
    final updated = source.copyWith(topicId: topicId);
    final saveResult = await _sourceRepo.save(widget.sourceId, updated);
    if (saveResult.isFailure) {
      _logger.w('Failed to update topic for source ${widget.sourceId}', saveResult.error);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
        );
      }
      return;
    }
    if (mounted) setState(() => _source = updated);
  }

  Future<void> _classifyNow() async {
    final source = _source;
    if (source == null || _topics.isEmpty || _isReprocessing) return;

    final pipeline = ref.read(contentPipelineProvider);
    final topicTitles = _topics.map((t) => t.title).toList();
    // Per-task model routing: classification resolves through the
    // model router (honoring any per-task configuration) instead
    // of the global model.
    final router = ref.read(modelRouterProvider);
    final classificationModelId =
      router.resolve(LlmTaskType.classification);
    final summarizationModelId =
      router.resolve(LlmTaskType.summarization);
    final generationModelId =
      router.resolve(LlmTaskType.generation);

    setState(() => _isReprocessing = true);

    try {
      final result = await pipeline.reprocessSource(
        source,
        classificationModelId: classificationModelId,
        summarizationModelId: summarizationModelId,
        generationModelId: generationModelId,
        possibleTopics: topicTitles,
        generateQuestions: false,
        onProgress: (status, description) {
          if (mounted) setState(() { _reprocessingStage = description; });
        },
      );
      if (!mounted) return;
      if (result.isFailure) {
        _logger.w('Classify now failed for ${source.id}: ${result.error}');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
        );
        return;
      }
      await _load();
    } catch (e) {
      _logger.w('Classify now failed', e);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
        );
      }
    } finally {
      if (mounted) setState(() => _isReprocessing = false);
    }
  }

  /// Formats the page reference for a [SourceChunk], using locale-aware labels.
  /// Returns null when the chunk has no page information.
  String? _formatPageLabel(BuildContext context, SourceChunk chunk) {
    final l10n = AppLocalizations.of(context)!;
    if (chunk.pageStart == null && chunk.pageEnd == null) return null;
    final start = chunk.pageStart;
    final end = chunk.pageEnd;
    if (start != null && end != null && start == end) {
      return l10n.sourcePage(start);
    }
    if (start != null && end != null) {
      return l10n.sourcePageRange(start, end);
    }
    if (start != null) {
      return l10n.sourcePage(start);
    }
    if (end != null) {
      return l10n.sourcePage(end);
    }
    return null;
  }

  /// Renders [text] with every case-insensitive occurrence of the
  /// (already normalized) [normalizedQuery] highlighted.
  Widget _buildHighlightedText(
    BuildContext context,
    String text,
    String normalizedQuery,
  ) {
    const baseStyle = TextStyle(fontFamily: 'monospace', fontSize: 13);
    if (normalizedQuery.isEmpty) return Text(text, style: baseStyle);
    final theme = Theme.of(context);
    final highlightStyle = baseStyle.copyWith(
      backgroundColor: theme.colorScheme.primaryContainer,
      color: theme.colorScheme.onPrimaryContainer,
      fontWeight: FontWeight.bold,
    );
    // Search the original text (not a lowercased copy): lowercasing can
    // expand some code points (e.g. 'İ' -> 'i\u0307'), which would make
    // indices into the lowercased string invalid for [text] and could throw
    // a RangeError. Match offsets from a case-insensitive regex over [text]
    // are indices into [text] by definition.
    final spans = <InlineSpan>[];
    var start = 0;
    for (final match in RegExp(
      RegExp.escape(normalizedQuery),
      caseSensitive: false,
    ).allMatches(text)) {
      if (match.start > start) {
        spans.add(
          TextSpan(text: text.substring(start, match.start), style: baseStyle),
        );
      }
      spans.add(
        TextSpan(
          text: text.substring(match.start, match.end),
          style: highlightStyle,
        ),
      );
      start = match.end;
    }
    if (start < text.length) {
      spans.add(TextSpan(text: text.substring(start), style: baseStyle));
    }
    // #2470: `RichText` does not inherit `DefaultTextStyle` (so unhighlighted
    // spans painted black in dark theme) nor `MediaQuery.textScaler` (so
    // accessibility text scaling was ignored). `Text.rich` merges both, just
    // like the non-search `Text` branch above.
    return Text.rich(TextSpan(children: spans), style: baseStyle);
  }

  /// Renders the figures (charts, diagrams, images) discovered during
  /// ingestion, if any. Each figure shows its image, a page reference, and
  /// an optional caption. Invalid/corrupt bytes are caught via
  /// [Image.memory] `errorBuilder` so the whole screen never crashes.
  ///
  /// [figures] is parsed once on load (#2151) - never per build.
  Widget _buildFiguresSection(List<SourceFigure> figures, AppLocalizations l10n) {
    if (figures.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(title: l10n.figuresCount(figures.length)),
        ...figures.asMap().entries.map((entry) => _FigureCard(
              figure: entry.value,
              index: entry.key + 1,
              locale: l10n.localeName,
            )),
      ],
    );
  }

  /// What there is to read. A source that was only saved has not been
  /// processed, but text that was pasted is there as it came. A file or an
  /// address is no text.
  static String _textOf(Source source) {
    if (source.extractedText.isNotEmpty) return source.extractedText;
    final isAddress =
        source.sourceUrl.isNotEmpty || source.content.startsWith('file://');
    return isAddress ? '' : source.content;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    if (_isLoading) {
      return Scaffold(appBar: AppBar(title: N77Head(l10n.loading)), body: const LoadingScreen());
    }
    if (_error != null || _source == null) {
      return Scaffold(
        appBar: AppBar(title: N77Head(l10n.sourceDetail)),
        body: Center(
          child: ErrorRetryWidget(
            message: _error == _SourceLoadError.somethingWentWrong
                ? l10n.somethingWentWrong
                : l10n.sourceNotFound,
            onRetry: _load,
          ),
        ),
      );
    }

    final source = _source!;
    final missingPages = source.pagesWithoutText;
    final pageCount = missingPages.isEmpty ? null : source.pageCount;
    final warnings = [
      if (source.errorMessage.isNotEmpty) source.errorMessage,
      if (pageCount != null) ...[
        l10n.noExtractedText,
        missingPages.map((page) => l10n.pageIndicatorAria(page, pageCount)).join(' · '),
      ],
    ];
    final subjectName = _subject?.name ?? '';
    final status = source.statusEnum;
    final topic = _topics.where((t) => t.id == source.topicId).firstOrNull;
    final parsedChunks = _parsedChunks;
    final chunks = _parsedChunks.chunks;
    final searchQuery = TextRetrieval.normalizeQuery(_searchController.text);
    final isSearching = searchQuery.isNotEmpty;
    final filteredChunks = isSearching
        ? chunks
            .where(
              (chunk) => TextRetrieval.matchesAny(
                [chunk.text, chunk.heading ?? ''],
                searchQuery,
              ),
            )
            .toList()
        : chunks;
    final text = _textOf(source);
    final extractedTextHasMatch = TextRetrieval.matches(text, searchQuery);

    return Scaffold(
      appBar: AppBar(
        title: N77Head(source.title),
        actions: [
          if (status == ProcessingStatus.failed)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: l10n.reprocess,
              onPressed: _isReprocessing ? null : _reprocess,
            ),
          PopupMenuButton<String>(
            enabled: !_isReprocessing,
            onSelected: (value) {
              switch (value) {
                case 'reprocess':
                  _reprocess();
                case 'delete':
                  _confirmDelete();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'reprocess', child: Text(l10n.reprocess)),
              PopupMenuItem(
                value: 'delete',
                child: Text(l10n.delete, style: TextStyle(color: theme.colorScheme.error)),
              ),
            ],
          ),
        ],
      ),
      body: _isReprocessing
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const LoadingIndicator(),
                const SizedBox(height: 16),
                // Announce each stage change to screen readers (#3861):
                // reprocessing can take minutes and the stage text is the
                // only progress feedback on this screen.
                Semantics(
                  container: true,
                  liveRegion: true,
                  excludeSemantics: true,
                  label: _reprocessingStage,
                  child: Text(_reprocessingStage),
                ),
              ],
            ),
          )
        : SingleChildScrollView(
            padding: ResponsiveUtils.screenPadding(context),
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _InfoRow(label: l10n.status, value: processingStatusLabel(status, l10n)),
                if (subjectName.isNotEmpty)
                  _InfoRow(label: l10n.subject, value: subjectName),
                _InfoRow(label: l10n.type, value: sourceTypeLabel(source.type, l10n)),
                if (source.createdAt != null)
                  _InfoRow(label: l10n.uploaded, value: formatDateFromContext(context, source.createdAt!)),

                const SizedBox(height: 16),
                if (status == ProcessingStatus.failed)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.errorContainer,
                      borderRadius: AppRadius.circularSm,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.error_outline, color: theme.colorScheme.onErrorContainer),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                source.errorMessage.isNotEmpty
                                    ? source.errorMessage
                                    : l10n.processingFailed,
                                style: TextStyle(color: theme.colorScheme.onErrorContainer),
                              ),
                            ),
                          ],
                        ),
                        if (source.errorMessage.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              l10n.processingFailed,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: theme.colorScheme.onErrorContainer,
                            ),
                            icon: const Icon(Icons.refresh, size: 18),
                            label: Text(l10n.retry),
                            onPressed: _isReprocessing ? null : _reprocess,
                          ),
                        ),
                      ],
                    ),
                  ),

                // #2742: non-failed sources can still carry a warning in
                // errorMessage (e.g. extraction truncation). Surface it
                // instead of showing a normally completed source.
                if (status != ProcessingStatus.failed && warnings.isNotEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.tertiaryContainer,
                      borderRadius: AppRadius.circularSm,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.warning_amber_outlined,
                          color: theme.colorScheme.onTertiaryContainer,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            warnings.join('\n'),
                            style: TextStyle(
                              color: theme.colorScheme.onTertiaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                _SectionHeader(title: l10n.topicClassification),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: topic != null
                                  ? Text(topic.title)
                                  : Text(
                                      // Keep the assigned topic id visible
                                      // when the auxiliary list failed,
                                      // instead of claiming the source is
                                      // unclassified (#2604).
                                      _topicsLoadFailed &&
                                              source.topicId.isNotEmpty
                                          ? source.topicId
                                          : l10n.notYetClassified,
                                      style: TextStyle(
                                          color: theme
                                              .colorScheme.onSurfaceVariant),
                                    ),
                            ),
                            if (_topics.isNotEmpty)
                              IconButton(
                                icon: const Icon(Icons.edit, size: 20),
                                tooltip: l10n.edit,
                                onPressed: () => _showTopicPicker(),
                              ),
                            if (topic == null && _topics.isNotEmpty)
                              TextButton(
                                onPressed:
                                    _isReprocessing ? null : _classifyNow,
                                child: Text(l10n.classifyNow),
                              ),
                          ],
                        ),
                        if (_topicsLoadFailed)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.error_outline,
                                  size: 18,
                                  color: theme.colorScheme.error,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    l10n.failedToLoadTopics,
                                    style:
                                        theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.error,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: _reloadTopics,
                                  child: Text(l10n.retry),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),
                _SectionHeader(title: l10n.summarySection),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      source.summary.isNotEmpty ? source.summary : l10n.noSummaryAvailable,
                      style: TextStyle(
                        color: source.summary.isEmpty ? theme.colorScheme.onSurfaceVariant : null,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 16),
                _SectionHeader(title: l10n.studyGuideSection),
                if (_studyGuides.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        l10n.noStudyGuideYet,
                        style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  )
                else
                  ..._studyGuides.map((guide) => Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                guide.title,
                                style: theme.textTheme.titleSmall
                                    ?.copyWith(fontWeight: AppWeight.title),
                              ),
                              const SizedBox(height: 8),
                              RichContentRenderer(
                                content: guide.content,
                                textStyle: theme.textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                      )),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    style: AppTheme.tonalButtonStyle(context),
                    onPressed: _isGeneratingGuide ? null : _generateStudyGuide,
                    icon: _isGeneratingGuide
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: LoadingIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_stories_outlined),
                    label: Text(
                      _isGeneratingGuide
                          ? l10n.studyGuideGenerating
                          : (_studyGuides.isEmpty
                              ? l10n.generateStudyGuide
                              : l10n.regenerateStudyGuide),
                    ),
                  ),
                ),

                const SizedBox(height: 16),
                _SectionHeader(title: l10n.conceptMapSection),
                if (_conceptMaps.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        l10n.noConceptMapYet,
                        style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  )
                else
                  ..._conceptMaps.map((map) => Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                map.title,
                                style: theme.textTheme.titleSmall
                                    ?.copyWith(fontWeight: AppWeight.title),
                              ),
                              const SizedBox(height: 8),
                              ...map.nodes.map((node) => Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      node.description?.isNotEmpty == true
                                          ? '${node.label} — ${node.description}'
                                          : node.label,
                                      style: theme.textTheme.bodyMedium,
                                    ),
                                  )),
                              if (map.edges.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                ...map.edges.map((edge) {
                                  final from = map.nodes
                                          .where((n) => n.id == edge.fromId)
                                          .firstOrNull
                                          ?.label ??
                                      edge.fromId;
                                  final to = map.nodes
                                          .where((n) => n.id == edge.toId)
                                          .firstOrNull
                                          ?.label ??
                                      edge.toId;
                                  return Text(
                                    '$from → $to: ${edge.relationship}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  );
                                }),
                              ],
                            ],
                          ),
                        ),
                      )),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed:
                        _isGeneratingConceptMap ? null : _generateConceptMap,
                    icon: _isGeneratingConceptMap
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: LoadingIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.account_tree_outlined),
                    label: Text(
                      _isGeneratingConceptMap
                          ? l10n.conceptMapGenerating
                          : (_conceptMaps.isEmpty
                              ? l10n.generateConceptMap
                              : l10n.regenerateConceptMap),
                    ),
                  ),
                ),

                const SizedBox(height: 16),
                _SectionHeader(title: l10n.extractedTextCount(text.length)),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _searchController,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: l10n.searchInText,
                            prefixIcon: const Icon(Icons.search, size: 20),
                            isDense: true,
                            border: OutlineInputBorder(borderRadius: AppRadius.circularSm),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          ),
                        ),
                        const SizedBox(height: 8),
                        ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.4),
                          child: Scrollbar(
                            controller: _scrollController,
                            child: SingleChildScrollView(
                              controller: _scrollController,
                              physics: const AlwaysScrollableScrollPhysics(),
                              child: text.isEmpty
                                  ? Text(
                                      l10n.noExtractedText,
                                      style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                                    )
                                  : isSearching && !extractedTextHasMatch
                                      ? Text(
                                          l10n.noSearchMatches,
                                          style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                                        )
                                      : isSearching
                                          ? _buildHighlightedText(
                                              context,
                                              text,
                                              searchQuery,
                                            )
                                          : Text(text, style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),
                _buildFiguresSection(_figures, l10n),

                const SizedBox(height: 16),
                // #1964: a partially corrupt chunk index must not render as
                // a shorter-but-successful source. Say how many stored
                // entries are unreadable and offer to reprocess the source.
                if (parsedChunks.hasCorruption)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.tertiaryContainer,
                      borderRadius: AppRadius.circularSm,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.warning_amber_outlined,
                              color: theme.colorScheme.onTertiaryContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l10n.unreadableChunks(parsedChunks.corruptCount),
                                style: TextStyle(
                                  color: theme.colorScheme.onTertiaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: theme.colorScheme.onTertiaryContainer,
                            ),
                            icon: const Icon(Icons.refresh, size: 18),
                            label: Text(l10n.reprocess),
                            onPressed: _isReprocessing ? null : _reprocess,
                          ),
                        ),
                      ],
                    ),
                  ),
                _SectionHeader(title: l10n.sourceContentCount(filteredChunks.length)),
                if (chunks.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        l10n.noChunksAvailable,
                        style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  )
                else if (filteredChunks.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        l10n.noSearchMatches,
                        style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  )
                else
                  ...filteredChunks.asMap().entries.map((entry) {
                    final chunk = entry.value;
                    final pageLabel = _formatPageLabel(context, chunk);
                    final hasHeading = chunk.heading != null && chunk.heading!.isNotEmpty;
                    final cardTitle = hasHeading
                        ? chunk.heading!
                        : l10n.chunkLabel(chunk.chunkIndex + 1);
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ExpansionTile(
                        title: Text(cardTitle),
                        subtitle: pageLabel != null
                            ? Text(pageLabel, style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant))
                            : null,
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              chunk.text,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),

                const SizedBox(height: 16),
                _SectionHeader(title: l10n.generatedQuestionsCount(_questions.length)),
                if (_questions.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(l10n.noQuestionsFromSource, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
                    ),
                  )
                else
                  ...List.generate(_questions.length, (i) {
                    final q = _questions[i];
                    return Semantics(
                      button: true,
                      label: q.text,
                      child: Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: CircleAvatar(
                            radius: 14,
                            backgroundColor: theme.colorScheme.primaryContainer,
                            child: Text('${i + 1}', style: TextStyle(fontSize: 12, color: theme.colorScheme.primary)),
                          ),
                          title: Text(q.text, maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: Text(l10n.questionSubtitle(questionTypeLabel(q.type, l10n), q.difficultyText ?? difficultyWord(q.difficulty, l10n))),
                          trailing: DirectionalChevron(),
                          onTap: () {
                            Navigator.pushNamed(context, AppRoutes.questionBank, arguments: q.id);
                          },
                        ),
                      ),
                    );
                  }),

                if (source.generatedQuestionIds.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => _navigateToPractice(source),
                      icon: const Icon(Icons.play_arrow),
                      label: Text(l10n.practiceAllQuestions),
                    ),
                  ),
                ] else ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: null,
                      icon: const Icon(Icons.play_arrow),
                      label: Text(l10n.noQuestionsToPractice),
                    ),
                  ),
                ],

                if (source.topicId.isEmpty && source.generatedQuestionIds.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Semantics(
                      liveRegion: true,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.tertiaryContainer.withValues(alpha: 0.5),
                          borderRadius: AppRadius.circularSm,
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.info_outline, size: 18, color: theme.colorScheme.tertiary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l10n.questionsWithoutTopicWarning,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.tertiary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _isReprocessing ? null : _reprocess,
                    icon: const Icon(Icons.refresh),
                    label: Text(l10n.reprocess),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _isReprocessing ? null : () => _confirmDelete(),
                    icon: Icon(Icons.delete, color: theme.colorScheme.error),
                    label: Text(l10n.delete),
                    style: R99Press.on(
                      context,
                      outlined: true,
                      OutlinedButton.styleFrom(side: BorderSide(color: theme.colorScheme.error)),
                    ),
                  ),
                ),
                const SizedBox(height: 32),
              ],
            ),
          ),
    );
  }

  /// Retries only the auxiliary topic read after an inline failure, without
  /// reloading (or blanking) the whole source (#2604).
  Future<void> _reloadTopics() async {
    final source = _source;
    if (source == null || source.subjectId.isEmpty) return;
    final topicsResult = await _topicRepo.getBySubject(source.subjectId);
    if (!mounted) return;
    if (topicsResult.isFailure) {
      _logger.w(
          'Failed to reload topics for source ${source.id}: ${topicsResult.error}');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(AppLocalizations.of(context)!.failedToLoadTopics)),
      );
      return;
    }
    setState(() {
      _topics = topicsResult.data ?? [];
      _topicsLoadFailed = false;
    });
  }

  void _showTopicPicker() {
    final l10n = AppLocalizations.of(context)!;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l10n.selectTopic, style: Theme.of(ctx).textTheme.titleMedium),
            ),
            Flexible(
              child: ListView(
                children: [
                  // #2484: allow clearing a wrong classification back to
                  // "not yet classified" by persisting an empty topicId.
                  ListTile(
                    title: Text(l10n.none),
                    trailing: (_source?.topicId.isEmpty ?? false)
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () async {
                      Navigator.pop(ctx);
                      await _updateTopic('');
                    },
                  ),
                  ..._topics.map((t) => ListTile(
                        title: Text(t.title),
                        selected: t.id == _source?.topicId,
                        trailing: t.id == _source?.topicId ? const Icon(Icons.check) : null,
                        onTap: () {
                          Navigator.pop(ctx);
                          _updateTopic(t.id);
                        },
                      )),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _navigateToPractice(Source source) {
    final l10n = AppLocalizations.of(context)!;
    if (source.generatedQuestionIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.noQuestionsToPractice)),
      );
      return;
    }
    Navigator.pushNamed(
      context,
      AppRoutes.practiceSession,
      arguments: PracticeSessionArgs(
        subjectId: source.subjectId,
        sourceId: source.id,
      ),
    );
  }

  Future<void> _confirmDelete() async {
    if (_isReprocessing) return;
    final l10n = AppLocalizations.of(context)!;
    final source = _source;
    if (source == null) return;
    final hasQuestions = source.generatedQuestionIds.isNotEmpty;
    var alsoDeleteQuestions = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInnerState) => AlertDialog(
          title: Text(l10n.deleteSourceTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.deleteSourceBody),
              if (source.generatedLessonIds.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(l10n.deleteSourceLessonsNotice),
              ],
              if (hasQuestions) ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  title: Text(l10n.alsoDeleteQuestions),
                  value: alsoDeleteQuestions,
                  onChanged: (v) => setInnerState(() => alsoDeleteQuestions = v ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.cancel)),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: AppTheme.destructiveButtonStyle(ctx),
              child: Text(l10n.delete),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted || _isReprocessing) return;

    // Cancel the in-flight pipeline run that owns this source (e.g. bulk
    // ingestion on the shared singleton) so it cannot re-save this source by
    // id after the delete and resurrect the deleted record. Scoped by source:
    // the global cancel() would abort unrelated runs too (#3329).
    try {
      ref.read(contentPipelineProvider).cancelForSource(widget.sourceId);
    } catch (e) {
      _logger.w('Failed to cancel pipeline before deleting source ${widget.sourceId}', e);
    }

    // Snapshot the questions before deleting anything so Undo can recreate
    // them (#2606). A failed snapshot leaves that question untouched
    // (skipped below) rather than deleting it unrecoverably.
    final questionsToDelete = <Question>[];
    if (alsoDeleteQuestions) {
      for (final qId in source.generatedQuestionIds) {
        try {
          final getResult = await _questionRepo.get(qId);
          if (getResult.isFailure) {
            _logger.w('Failed to load question $qId before delete', getResult.error);
            continue;
          }
          final question = getResult.data;
          if (question != null) questionsToDelete.add(question);
        } catch (e) {
          _logger.w('Failed to load question $qId before delete', e);
        }
      }
    }

    // Snapshot the generated learning materials too so Undo can restore them
    // (#1201). A failed snapshot must not block the source delete; the
    // cascade below still removes whatever is on disk.
    final artifactsResult =
        await _artifactService.snapshotForSource(
        widget.sourceId,
        lessonIds: source.generatedLessonIds,
      );
    final artifacts = artifactsResult.isSuccess
        ? artifactsResult.data!
        : const GeneratedArtifacts();
    if (artifactsResult.isFailure) {
      _logger.w(
        'Failed to snapshot generated artifacts for ${widget.sourceId}',
        artifactsResult.error,
      );
    }

    // Delete the source FIRST: if this fails the source stays and its
    // questions must not already be destroyed.
    final result = await _sourceRepo.delete(widget.sourceId);
    if (result.isFailure && mounted) {
      _logger.w('Failed to delete source ${widget.sourceId}: ${result.error}');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.somethingWentWrong)),
      );
      return;
    }
    if (result.isSuccess && mounted) {
      final messenger = ScaffoldMessenger.of(context);
      final navigator = Navigator.of(context);
      final errorColor = Theme.of(context).colorScheme.error;
      // Delete the snapshotted questions (only those actually destroyed are
      // restorable through Undo).
      final deletedQuestions = <Question>[];
      var failedQuestionDeletes = 0;
      if (alsoDeleteQuestions) {
        for (final question in questionsToDelete) {
          try {
            final deleteResult = await _questionRepo.delete(question.id);
            if (deleteResult.isFailure) {
              failedQuestionDeletes++;
              _logger.w('Failed to delete question ${question.id}', deleteResult.error);
            } else {
              deletedQuestions.add(question);
            }
          } catch (e) {
            failedQuestionDeletes++;
            _logger.w('Failed to delete question ${question.id}', e);
          }
        }
        if (failedQuestionDeletes > 0) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(l10n.somethingWentWrong),
              backgroundColor: errorColor,
            ),
          );
        }
      }
      // #1201: generated flashcards/study guides/concept maps must not
      // outlive the source they were generated from.
      final artifactsDeleted =
          await _artifactService.deleteForSource(
        widget.sourceId,
        lessonIds: source.generatedLessonIds,
      );
      if (artifactsDeleted.isFailure) {
        _logger.w(
          'Failed to delete generated artifacts for ${widget.sourceId}',
          artifactsDeleted.error,
        );
        messenger.showSnackBar(
          SnackBar(
            content: Text(l10n.somethingWentWrong),
            backgroundColor: errorColor,
          ),
        );
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.sourceDeleted),
          action: SnackBarAction(
            label: l10n.undo,
            onPressed: () async {
              // Recreate the questions first so a restored source never
              // references a destroyed bank. Only ids actually restored
              // stay referenced if some recreates fail.
              final restoredIds = <String>{};
              var restoreFailed = false;
              for (final question in deletedQuestions) {
                try {
                  final recreateQuestion = await _questionRepo.create(question);
                  if (recreateQuestion.isFailure) {
                    restoreFailed = true;
                    _logger.w('Failed to restore deleted question ${question.id}',
                        recreateQuestion.error);
                  } else {
                    restoredIds.add(question.id);
                  }
                } catch (e) {
                  restoreFailed = true;
                  _logger.w('Failed to restore deleted question ${question.id}', e);
                }
              }
              final sourceToRestore = restoreFailed
                  ? source.copyWith(
                      generatedQuestionIds: source.generatedQuestionIds
                          .where(restoredIds.contains)
                          .toList(),
                    )
                  : source;
              final recreateResult = await _sourceRepo.create(sourceToRestore);
              if (recreateResult.isFailure) {
                _logger.w('Failed to restore deleted source ${source.id}', recreateResult.error);
                // Best effort: do not leave restored questions orphaned
                // behind a source that could not be restored.
                for (final question in deletedQuestions) {
                  if (!restoredIds.contains(question.id)) continue;
                  try {
                    final cleanup = await _questionRepo.delete(question.id);
                    if (cleanup.isFailure) {
                      _logger.w('Failed to clean up question ${question.id} '
                          'after source restore failure', cleanup.error);
                    }
                  } catch (e) {
                    _logger.w('Failed to clean up question ${question.id} '
                        'after source restore failure', e);
                  }
                }
                messenger.showSnackBar(
                  SnackBar(content: Text(l10n.somethingWentWrong)),
                );
              } else if (!artifacts.isEmpty) {
                // #1201: put the generated learning materials back together
                // with the source Undo just restored.
                final restored =
                    await _artifactService.restore(artifacts);
                if (restored.isFailure) {
                  _logger.w(
                    'Failed to restore generated artifacts for ${source.id}',
                    restored.error,
                  );
                  messenger.showSnackBar(
                    SnackBar(content: Text(l10n.somethingWentWrong)),
                  );
                }
              }
            },
          ),
        ),
      );
      navigator.pop();
    }
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: AppWeight.medium,
            )),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: AppWeight.emphasis)),
      ),
    );
  }
}

/// A card widget that renders a single [SourceFigure] (chart, diagram, image)
/// extracted from an ingested source.
class _FigureCard extends StatelessWidget {
  final SourceFigure figure;
  final int index;
  final String locale;

  const _FigureCard({
    required this.figure,
    required this.index,
    required this.locale,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final caption = figure.caption.isNotEmpty
        ? figure.caption
        : l10n.figureLabel(index);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (figure.hasBytes)
            ClipRRect(
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(AppRadius.resolve(AppRadius.md)),
              ),
              child: Image.memory(
                figure.bytes,
                width: double.infinity,
                fit: BoxFit.contain,
                // The caption below names the figure (#3785).
                excludeFromSemantics: true,
                errorBuilder: (context, error, stackTrace) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Icon(Icons.broken_image,
                            color: theme.colorScheme.onSurfaceVariant),
                        const SizedBox(width: 8),
                        Text(
                          l10n.figureImageUnavailable,
                          style: TextStyle(
                              color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  caption,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: AppWeight.medium),
                ),
                // 0 means "page unknown" (office-document figures default to
                // it), so the reference is omitted rather than shown as
                // 'p. 0' (#2340).
                if (figure.pageNumber > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    l10n.figurePageReference(figure.pageNumber),
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _SourceLoadError { sourceNotFound, somethingWentWrong }
