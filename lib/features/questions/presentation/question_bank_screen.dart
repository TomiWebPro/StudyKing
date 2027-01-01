// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_press.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/widgets/topic_dropdown.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:studyking/core/widgets/source_filter_chip.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/services/text_retrieval.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/repositories/question_mastery_state_repository.dart';
import 'package:studyking/features/practice/data/repositories/question_evaluation_repository.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show
        questionEvaluationRepositoryProvider,
        questionMasteryStateRepositoryProvider;
import 'package:studyking/features/questions/data/models/question_evaluation_model.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/utils/label_helpers.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/in_flight_guard.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/multi_answer_codec.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/widgets/loading_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show
        questionRepositoryProvider,
        sourceRepositoryProvider,
        questionVariantServiceProvider;
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:studyking/core/widgets/dialog_utils.dart';
import 'package:studyking/core/utils/question_export_utils.dart';
import 'package:studyking/core/utils/question_import_utils.dart';
import 'package:studyking/features/questions/presentation/question_draft_validator.dart';
import 'package:studyking/core/utils/share_helper.dart';

class QuestionBankScreen extends ConsumerStatefulWidget {
  final String? initialQuestionId;

  const QuestionBankScreen({super.key, this.initialQuestionId});

  @override
  ConsumerState<QuestionBankScreen> createState() => _QuestionBankScreenState();
}

class _QuestionBankScreenState extends ConsumerState<QuestionBankScreen>
    with InFlightStateMixin<QuestionBankScreen> {
  static final Logger _logger = const Logger('QuestionBankScreen');
  static const String _textImportKey = 'import:text';
  late final QuestionRepository _questionRepo;
  late final SubjectRepository _subjectRepo;
  late final TopicRepository _topicRepo;
  late final SourceRepository _sourceRepo;
  late final QuestionMasteryStateRepository _masteryStateRepo;
  late final QuestionEvaluationRepository _evaluationRepo;

  List<Question> _allQuestions = [];
  List<Subject> _subjects = [];
  List<Topic> _allTopics = [];
  List<Source> _allSources = [];
  bool _isLoading = true;
  bool _loadFailed = false;

  String _subjectFilter = '';

  /// Value of [_subjectFilter] that shows the questions without a subject
  /// (#3956), so that they can be found and assigned to one.
  static const String _noSubjectFilter = '\u0000no-subject';
  String _typeFilter = '';
  String _sourceFilter = '';
  String _searchQuery = '';
  bool?
  _modelFilter; // null = all, true = manual (model == null), false = AI (model != null)
  final _searchController = TextEditingController();
  Timer? _debounceTimer;

  final Set<String> _selectedIds = {};
  bool _selectionMode = false;

  /// Shared re-entrancy guard for variant generation. A second run for the
  /// same question would split the variant family and double the LLM cost
  /// (#1359), so re-entry is blocked while the key is held. The keyed guard
  /// comes from [InFlightStateMixin] and is shared with the text import.
  /// One generation run per question.
  String _variantKey(String questionId) => 'variants:$questionId';

  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _questionRepo = ref.read(questionRepositoryProvider);
    _subjectRepo = ref.read(subjectRepositoryProvider);
    _topicRepo = ref.read(topicRepositoryProvider);
    _sourceRepo = ref.read(sourceRepositoryProvider);
    _masteryStateRepo = ref.read(questionMasteryStateRepositoryProvider);
    _evaluationRepo = ref.read(questionEvaluationRepositoryProvider);
    _load();
    _searchController.addListener(() {
      _debounceTimer?.cancel();
      _debounceTimer = Timer(const Duration(milliseconds: 300), () {
        if (mounted) {
          setState(() => _searchQuery = _searchController.text);
        }
      });
    });
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _loadFailed = false;
    });
    try {
      // Box opens report through Result; count an ignored failure as a load
      // failure so the screen shows the retry state instead of empty lists
      // from a closed box (#659).
      var loadFailed = false;
      final initResults = [
        ('questions', await _questionRepo.init()),
        ('subjects', await _subjectRepo.init()),
        ('topics', await _topicRepo.init()),
        ('sources', await _sourceRepo.init()),
      ];
      for (final entry in initResults) {
        if (entry.$2.isFailure) {
          loadFailed = true;
          _logger.w('Failed to open ${entry.$1} box', entry.$2.error);
        }
      }

      final questionsResult = await _questionRepo.getAll();
      final subjectsResult = await _subjectRepo.getAll();
      final topicsResult = await _topicRepo.getAll();
      final sourcesResult = await _sourceRepo.getAll();

      if (questionsResult.isFailure) {
        loadFailed = true;
        _logger.w('Failed to load questions', questionsResult.error);
      }
      if (subjectsResult.isFailure) {
        loadFailed = true;
        _logger.w('Failed to load subjects', subjectsResult.error);
      }
      if (topicsResult.isFailure) {
        loadFailed = true;
        _logger.w('Failed to load topics', topicsResult.error);
      }
      if (sourcesResult.isFailure) {
        loadFailed = true;
        _logger.w('Failed to load sources', sourcesResult.error);
      }

      if (mounted) {
        setState(() {
          _allQuestions = questionsResult.data ?? [];
          _subjects = subjectsResult.data ?? [];
          _allTopics = topicsResult.data ?? [];
          _allSources = sourcesResult.data ?? [];
          _loadFailed = loadFailed;
          _isLoading = false;
        });
        if (!loadFailed && widget.initialQuestionId != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final idx = _allQuestions.indexWhere(
              (q) => q.id == widget.initialQuestionId,
            );
            if (idx >= 0) {
              _scrollController.animateTo(
                idx * 100.0,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeInOut,
              );
            }
          });
        }
      }
    } catch (e) {
      _logger.w('Failed to load questions', e);
      if (mounted) {
        setState(() {
          _loadFailed = true;
          _isLoading = false;
        });
      }
    }
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _subjectFilter = '';
      _typeFilter = '';
      _sourceFilter = '';
      _modelFilter = null;
    });
  }

  int get _unassignedCount =>
      _allQuestions.where((q) => q.subjectId.isEmpty).length;

  List<Question> get _filteredQuestions {
    final query = _searchQuery.searchFold;
    return _allQuestions.where((q) {
      if (_subjectFilter.isNotEmpty &&
          q.subjectId !=
              (_subjectFilter == _noSubjectFilter ? '' : _subjectFilter)) {
        return false;
      }
      if (_typeFilter.isNotEmpty && q.type.index.toString() != _typeFilter) {
        return false;
      }
      if (_sourceFilter.isNotEmpty && !q.sourceIds.contains(_sourceFilter)) {
        return false;
      }
      if (_modelFilter != null && _modelFilter! == _isAiGenerated(q)) {
        return false;
      }
      if (query.isNotEmpty && !TextRetrieval.matches(q.text, query)) {
        return false;
      }
      return true;
    }).toList();
  }

  /// A question is AI-generated when it carries a generation model or is
  /// still awaiting validation. Legacy generated questions predate provenance
  /// (`model`), so the pending flag keeps them out of the "Manual" bucket
  /// (agent_must_read.md §9; vision_next_term.md §4.3).
  bool _isAiGenerated(Question q) =>
      q.model != null ||
      q.validationStatus == ValidationStatus.pending ||
      q.validationStatus == ValidationStatus.needsReview;

  bool _isChoiceType(String typeName) =>
      typeName == QuestionType.singleChoice.name ||
      typeName == QuestionType.multiChoice.name;

  List<String> _parseAcceptableAnswers(String? text) => (text ?? '')
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  /// Finds [text] in [options] ignoring case/outer whitespace, so a stored
  /// markscheme answer still preloads its option after minor formatting drift.
  int _indexOfOption(List<String> options, String text) {
    final target = text.normalized;
    return options.indexWhere((o) => o.normalized == target);
  }

  /// Resolves a stored multi-choice key to option indices (#2442).
  ///
  /// The canonical key is every correct option encoded into `correctAnswer`
  /// by [MultiAnswerCodec]. Older records may use `'||'`, or the first
  /// correct option in `correctAnswer` with the rest in
  /// `acceptableAnswers` (#2765); saving the dialog migrates them. Matching the whole stored text first
  /// keeps an option whose own text contains a comma intact; only a key
  /// that matches no option whole falls back to [MultiAnswerCodec.decode]
  /// (legacy `','`/`'||'` separators and the JSON array form), unioned with
  /// every `acceptableAnswers` entry resolved the same way.
  Set<int> _multiChoiceCorrectIndices(
    List<String> options,
    Markscheme markscheme,
  ) {
    final indices = <int>{};
    for (final text in [
      markscheme.correctAnswer,
      ...markscheme.acceptableAnswers,
    ]) {
      final whole = _indexOfOption(options, text);
      if (whole >= 0) {
        indices.add(whole);
        continue;
      }
      for (final piece in MultiAnswerCodec.decode(text)) {
        final idx = _indexOfOption(options, piece);
        if (idx >= 0) indices.add(idx);
      }
    }
    return indices;
  }

  /// Filters empty [rawOptions] out and remaps correct-option indices that
  /// were computed against the unfiltered fields onto the filtered list
  /// (#1004). An index pointing at an emptied field maps to nothing (null /
  /// dropped) instead of silently shifting onto the next option.
  ({List<String> options, int? correctOption, List<int> correctOptions})
  _remapFilteredOptions({
    required List<String> rawOptions,
    int? correctOption,
    Iterable<int> correctOptions = const [],
  }) {
    final options = <String>[];
    final oldToNew = <int, int>{};
    for (var i = 0; i < rawOptions.length; i++) {
      final text = rawOptions[i].trim();
      if (text.isEmpty) continue;
      oldToNew[i] = options.length;
      options.add(text);
    }
    final remappedOptions =
        correctOptions.map((i) => oldToNew[i]).whereType<int>().toList()
          ..sort();
    return (
      options: options,
      correctOption: correctOption == null ? null : oldToNew[correctOption],
      correctOptions: remappedOptions,
    );
  }

  /// Shifts a single-choice correct index after the field at [removedIndex]
  /// is deleted (#1003/#1004).
  int? _shiftedCorrectOption(int? selected, int removedIndex) {
    if (selected == null || selected == removedIndex) return null;
    return selected > removedIndex ? selected - 1 : selected;
  }

  /// Shifts a multi-choice correct set after the field at [removedIndex] is
  /// deleted: the removed index drops out, later indices move down (#1003).
  Set<int> _shiftedCorrectOptions(Set<int> selected, int removedIndex) {
    final shifted = <int>{};
    for (final idx in selected) {
      if (idx == removedIndex) continue;
      shifted.add(idx > removedIndex ? idx - 1 : idx);
    }
    return shifted;
  }

  String? _sourceName(String sourceId) {
    return _allSources.where((s) => s.id == sourceId).firstOrNull?.title;
  }

  String? _subjectName(String subjectId) {
    return _subjects.where((s) => s.id == subjectId).firstOrNull?.name;
  }

  String? _topicName(String topicId) {
    return _allTopics.where((t) => t.id == topicId).firstOrNull?.title;
  }

  String _typeFilterLabel(AppLocalizations l10n) {
    if (_typeFilter.isEmpty) return l10n.allTypes;
    // Defensive: _typeFilter is only ever set from QuestionType.index or
    // cleared, so a malformed value is unreachable from the UI today.
    final parsed = int.tryParse(_typeFilter);
    if (parsed == null || parsed < 0 || parsed >= QuestionType.values.length) {
      _logger.w('Ignoring malformed question type filter: $_typeFilter');
      return l10n.allTypes;
    }
    return questionTypeLabel(QuestionType.values[parsed], l10n);
  }

  /// Keeps every owning source's [Source.generatedQuestionIds] index in sync
  /// with the question bank after [question] is deleted ([linked] false) or
  /// restored by undo ([linked] true) (#3754).
  ///
  /// The index is a denormalized backlink, so a failed source write is logged
  /// and skipped - it never rolls back the question change that already
  /// succeeded. [_allSources] is updated in place so filter chips and source
  /// names reflect the pruned index without another disk read.
  Future<void> _syncSourceQuestionIndex(
    Question question, {
    required bool linked,
  }) async {
    for (final sourceId in question.sourceIds) {
      final index = _allSources.indexWhere((s) => s.id == sourceId);
      if (index == -1) continue;
      final source = _allSources[index];
      final hasQuestion = source.generatedQuestionIds.contains(question.id);
      if (hasQuestion == linked) continue;
      final updatedIds = linked
          ? [...source.generatedQuestionIds, question.id]
          : source.generatedQuestionIds
                .where((id) => id != question.id)
                .toList();
      final updated = source.copyWith(generatedQuestionIds: updatedIds);
      final saveResult = await _sourceRepo.save(source.id, updated);
      if (saveResult.isFailure) {
        _logger.w(
          'Failed to ${linked ? 're-link' : 'prune'} question '
          '${question.id} in source ${source.id}',
          saveResult.error,
        );
        continue;
      }
      _allSources[index] = updated;
    }
  }

  /// Removes the mastery and evaluation rows of a deleted question so it
  /// stops counting as due or at risk (#4239). Best effort: the repositories
  /// log failures. Returns what was removed, for Undo.
  Future<({List<QuestionMasteryState> states, QuestionEvaluation? evaluation})>
  _purgeDerivedRows(String questionId) async {
    final states = await _masteryStateRepo.deleteByQuestionId(questionId);
    final evaluation = await _evaluationRepo.deleteByQuestionId(questionId);
    return (
      // A failed delete left its rows in place: nothing to restore.
      states: states.fold((rows) => rows, (_) => const <QuestionMasteryState>[]),
      evaluation: evaluation.data,
    );
  }

  Future<void> _restoreDerivedRows(
    ({List<QuestionMasteryState> states, QuestionEvaluation? evaluation}) rows,
  ) async {
    for (final state in rows.states) {
      final result = await _masteryStateRepo.updateQuestionMasteryState(state);
      if (result.isFailure) {
        _logger.w('Failed to restore mastery state', result.error);
      }
    }
    final evaluation = rows.evaluation;
    if (evaluation == null) return;
    final result = await _evaluationRepo.saveEvaluation(evaluation);
    if (result.isFailure) {
      _logger.w('Failed to restore evaluation', result.error);
    }
  }

  Future<void> _deleteQuestion(Question question) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showConfirmationDialog(
      context,
      title: l10n.deleteQuestion,
      message: l10n.deleteQuestionConfirm,
      destructive: true,
      confirmLabel: l10n.delete,
    );
    if (confirmed != true || !mounted) return;

    final result = await _questionRepo.delete(question.id);
    if (result.isFailure) {
      _logger.w('Failed to delete question ${question.id}', result.error);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.somethingWentWrong),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
      return;
    }
    final purged = _purgeDerivedRows(question.id);
    await _syncSourceQuestionIndex(question, linked: false);
    if (mounted) {
      setState(() {
        _allQuestions.removeWhere((q) => q.id == question.id);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.questionDeleted),
          action: SnackBarAction(
            label: l10n.undo,
            onPressed: () async {
              final recreateResult = await _questionRepo.create(question);
              if (recreateResult.isFailure) {
                _logger.w(
                  'Failed to restore deleted question ${question.id}',
                  recreateResult.error,
                );
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.somethingWentWrong)),
                  );
                }
                return;
              }
              // Not awaited: the derived rows must never hold up the question.
              unawaited(purged.then(_restoreDerivedRows));
              await _syncSourceQuestionIndex(question, linked: true);
              if (mounted) setState(() => _allQuestions.add(question));
            },
          ),
        ),
      );
    }
  }

  Future<void> _approveQuestion(Question question) async {
    final l10n = AppLocalizations.of(context)!;
    final result = await _questionRepo.setValidationStatus(
      question.id,
      ValidationStatus.approved,
      // A human approving the question is what verifies its key (#3309).
      answerVerification: AnswerVerification.verified,
      verificationSource: VerificationSource.humanReview,
    );
    if (result.isFailure) {
      _logger.w('Failed to approve question ${question.id}', result.error);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.somethingWentWrong)));
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      final idx = _allQuestions.indexWhere((q) => q.id == question.id);
      if (idx != -1) {
        _allQuestions[idx] = _allQuestions[idx].copyWith(
          validationStatus: ValidationStatus.approved,
          answerVerification: AnswerVerification.verified,
          verificationSource: VerificationSource.humanReview,
          updatedAt: DateTime.now(),
        );
      }
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.questionApproved)));
  }

  Future<void> _generateVariants(Question question) async {
    if (!mounted) return;
    final key = _variantKey(question.id);
    if (!inFlight.tryEnter(key)) return;
    final l10n = AppLocalizations.of(context)!;

    setState(() {});
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.generateVariants)));

    try {
      final service = ref.read(questionVariantServiceProvider);
      final result = await service.generateVariants(question, count: 3);

      if (!mounted) return;
      if (result.isSuccess) {
        final variants = result.data;
        if (variants == null) {
          _logger.w('Variant generation returned null payload');
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.variantsGenerated(variants.length))),
        );
        await _load();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.error ?? l10n.generateVariants),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      inFlight.leave(key);
      if (mounted) setState(() {});
    }
  }

  Future<void> _deleteSelected() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showConfirmationDialog(
      context,
      title: l10n.deleteQuestions,
      message: l10n.deleteQuestionsConfirm(_selectedIds.length),
      destructive: true,
      confirmLabel: l10n.delete,
    );
    if (confirmed != true || !mounted) return;

    final idsToDelete = Set<String>.from(_selectedIds);
    final deletedIds = <String>{};
    var failedDeletes = 0;
    for (final id in idsToDelete) {
      final deleteResult = await _questionRepo.delete(id);
      if (deleteResult.isFailure) {
        failedDeletes++;
        _logger.w('Failed to delete question $id', deleteResult.error);
      } else {
        deletedIds.add(id);
        unawaited(_purgeDerivedRows(id));
      }
    }
    // Prune every source index that advertised a deleted question. Bulk
    // delete has no undo, so this is the only chance to keep the backlinks
    // honest (#3754).
    final deletedQuestions = _allQuestions
        .where((q) => deletedIds.contains(q.id))
        .toList();
    for (final question in deletedQuestions) {
      await _syncSourceQuestionIndex(question, linked: false);
    }
    if (mounted) {
      setState(() {
        _allQuestions.removeWhere((q) => deletedIds.contains(q.id));
        _selectedIds.clear();
        _selectionMode = false;
      });
      if (failedDeletes > 0) {
        // Repository.delete reports write failures as Result.failure (it
        // does not throw), so the checked result — not an exception — is
        // the realistic failure path.
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.somethingWentWrong),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.questionsDeleted(idsToDelete.length))),
        );
      }
    }
  }

  Future<void> _exportQuestions() async {
    final l10n = AppLocalizations.of(context)!;
    // The backup action must contain the whole bank: exporting the filtered
    // view silently dropped questions whenever a filter was active (#2458).
    final questions = _allQuestions;
    if (questions.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.noQuestionsAvailable)));
      return;
    }

    final format = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.exportBackup),
        content: Text(l10n.questionsCount(questions.length)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'csv'),
            child: Text(l10n.exportCsv),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'json'),
            child: Text(l10n.labelJson),
          ),
        ],
      ),
    );
    if (format == null || !mounted) return;

    final result = format == 'csv'
        ? await QuestionExportUtils.exportAsCsv(questions)
        : await QuestionExportUtils.exportAsJson(questions);

    if (!mounted) return;
    if (result.isFailure) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.exportFailed(result.error ?? ''))),
      );
      return;
    }
    final exportFile = result.data;
    if (exportFile == null) {
      _logger.w('Question export returned null payload');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.exportFailed(l10n.somethingWentWrong))),
      );
      return;
    }
    final shareResult = await QuestionExportUtils.shareFile(
      exportFile,
      sharePositionOrigin: _sharePositionOrigin(),
    );
    if (!mounted) return;
    if (shareResult.isFailure) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.exportFailed(l10n.somethingWentWrong))),
      );
      return;
    }
    final message = ShareHelper.outcomeMessage(l10n, shareResult.data!);
    if (message != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  /// Anchor for the iPad share popover: the screen's global rect, or null
  /// (the share utility then falls back to the screen center, #2205).
  Rect? _sharePositionOrigin() {
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      return box.localToGlobal(Offset.zero) & box.size;
    }
    return null;
  }

  Future<void> _batchImportQuestions() =>
      runInFlight<void>(_textImportKey, _batchImportQuestionsOnce);

  Future<void> _batchImportQuestionsOnce() async {
    final l10n = AppLocalizations.of(context)!;
    final textController = TextEditingController();
    try {
      final result = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.createQuestion),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.questionTextHint),
              const SizedBox(height: 8),
              TextField(
                controller: textController,
                decoration: InputDecoration(
                  hintText: l10n.questionTextHint,
                  border: const OutlineInputBorder(),
                ),
                maxLines: 8,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.save),
            ),
          ],
        ),
      );
      if (result != true || !mounted) return;
      final text = textController.text.trim();
      if (text.isEmpty) return;
      // A pasted JSON backup starts with '[' (exported list) or '{' (a single
      // question object). Route it through the JSON importer instead of
      // turning every line into a junk typed-answer question (#2396).
      if (text.startsWith('[') || text.startsWith('{')) {
        await _importFromPastedJson(text);
        return;
      }
      final importResult = await QuestionImportUtils.importFromText(
        text,
        existingIds: _allQuestions.map((q) => q.id).toSet(),
        existingTexts: _allQuestions.map((q) => q.text.normalized).toSet(),
      );
      if (importResult.isFailure) {
        _logger.w('Failed to import questions from text', importResult.error);
        // Defer to next frame: the dialog route is still deactivating and
        // building/snackbars in the same frame trip the focus-scope guard.
        await Future<void>.delayed(Duration.zero);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                l10n.importFailedWithError(
                  importResult.error ?? l10n.somethingWentWrong,
                ),
              ),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
      } else if (importResult.isSuccess &&
          importResult.data != null &&
          mounted) {
        final outcome = await _saveImportedQuestions(importResult.data!);        // Defer to next frame: see the import-failure branch above.
        await Future<void>.delayed(Duration.zero);
        if (mounted) {
          setState(() {});
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                outcome.failed > 0
                    ? l10n.questionsSavedFailedCount(
                        outcome.saved,
                        outcome.failed,
                      )
                    : l10n.questionsCount(outcome.saved),
              ),
              backgroundColor: outcome.failed > 0
                  ? Theme.of(context).colorScheme.error
                  : null,
            ),
          );
        }
      }
    } finally {
      textController.dispose();
    }
  }

  /// Imports a pasted JSON backup payload (#2396).
  ///
  /// Shares the conflict handling of the file importers (existing ids are
  /// skipped by default) and reports the same partial-save outcome.
  Future<void> _importFromPastedJson(String jsonStr) async {
    final l10n = AppLocalizations.of(context)!;
    final importResult = await QuestionImportUtils.importFromJsonString(
      jsonStr,
      existingIds: _allQuestions.map((q) => q.id).toSet(),
    );
    if (!mounted) return;
    if (importResult.isFailure) {
      _logger.w('Failed to import questions from pasted JSON', importResult.error);
      // Defer to next frame: the dialog route is still deactivating and
      // building/snackbars in the same frame trip the focus-scope guard.
      await Future<void>.delayed(Duration.zero);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.importFailedWithError(
            importResult.error ?? l10n.somethingWentWrong,
          )),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
      return;
    }
    final outcome = await _saveImportedQuestions(importResult.data!);
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          outcome.failed > 0
              ? l10n.questionsSavedFailedCount(outcome.saved, outcome.failed)
              : l10n.questionsCount(outcome.saved),
        ),
        backgroundColor: outcome.failed > 0
            ? Theme.of(context).colorScheme.error
            : null,
      ),
    );
  }

  Future<void> _pickAndImportFile({
    required List<String> allowedExtensions,
    required Future<void> Function(String filePath) importFile,
  }) async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: allowedExtensions,
        withData: false,
      );
      if (picked == null || picked.files.single.path == null) return;
      final filePath = picked.files.single.path;
      if (filePath == null || filePath.isEmpty) return;
      await importFile(filePath);    } catch (e) {
      _logger.w('Failed to pick import file', e);
      if (!mounted) return;
      final l10n =
          AppLocalizations.of(context) ??
          lookupAppLocalizations(const Locale('en'));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.somethingWentWrong)));
    }
  }

  /// Saves imported questions one by one, counting successes and failures.
  /// Failing writes do not abort the batch: the rest of the import still lands
  /// and the caller reports the partial outcome.
  Future<({int saved, int failed})> _saveImportedQuestions(
    List<Question> questions,
  ) async {
    var saved = 0;
    var failed = 0;
    // Start from the current bank and extend it per saved item: the
    // pre-loop snapshot goes stale as soon as the first create awaits.
    final seenTexts = _allQuestions.map((q) => q.text.normalized).toSet();
    for (final q in questions) {
      if (seenTexts.contains(q.text.normalized)) continue;
      // createIfTextUnique also dedupes against a concurrently running
      // import at the data layer, where the check-and-write is atomic.
      final saveResult = await _questionRepo.createIfTextUnique(q);
      if (saveResult.isSuccess) {
        if (saveResult.data == true) {
          saved++;
          _allQuestions.add(q);
          seenTexts.add(q.text.normalized);
        }
      } else {
        failed++;
        _logger.w('Failed to save imported question ${q.id}', saveResult.error);
      }
    }
    return (saved: saved, failed: failed);
  }

  Future<void> _importFromJsonFile(String filePath) async {
    final l10n = AppLocalizations.of(context)!;
    final importResult = await QuestionImportUtils.importFromJson(
      filePath,
      existingIds: _allQuestions.map((q) => q.id).toSet(),
    );
    if (!mounted) return;
    if (importResult.isFailure) {
      _logger.w('Failed to import questions from JSON', importResult.error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(importResult.error ?? l10n.somethingWentWrong)),
      );
      return;
    }
    final outcome = await _saveImportedQuestions(importResult.data!);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          outcome.failed > 0
              ? l10n.questionsSavedFailedCount(outcome.saved, outcome.failed)
              : l10n.questionsCount(outcome.saved),
        ),
      ),
    );
  }

  // ignore: unused_element
  Future<void> _importFromCsvFile(String filePath) async {
    final l10n = AppLocalizations.of(context)!;
    final importResult = await QuestionImportUtils.importFromCsv(
      filePath,
      existingIds: _allQuestions.map((q) => q.id).toSet(),
    );
    if (!mounted) return;
    if (importResult.isFailure) {
      _logger.w('Failed to import questions from CSV', importResult.error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(importResult.error ?? l10n.somethingWentWrong)),
      );
      return;
    }
    final csvResult = importResult.data;
    if (csvResult == null) {
      _logger.w('CSV import returned null payload');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.somethingWentWrong)));
      return;
    }
    final outcome = await _saveImportedQuestions(csvResult.questions);
    final saved = outcome.saved;
    final failed = outcome.failed;    if (!mounted) return;
    setState(() {});
    final malformed = csvResult.skippedRows.length;
    final skippedConflict = csvResult.skippedDueToConflict;
    if (malformed > 0 || skippedConflict > 0 || failed > 0) {
      final parts = <String>[];
      parts.add(
        failed > 0
            ? l10n.questionsSavedFailedCount(saved, failed)
            : l10n.questionsCount(saved),
      );
      if (malformed > 0) parts.add(l10n.malformedRowsSkipped(malformed));
      if (skippedConflict > 0) {
        parts.add(l10n.duplicateRowsSkipped(skippedConflict));
      }
      final message = parts.join(' — ');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 4),
          action: malformed > 0
              ? SnackBarAction(
                  label: l10n.detailsLabel,
                  onPressed: () {
                    showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text(l10n.detailsLabel),
                        content: SingleChildScrollView(
                          child: Text(csvResult.skippedRows.join('\n')),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: Text(l10n.ok),
                          ),
                        ],
                      ),
                    );
                  },
                )
              : null,
        ),
      );
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.questionsCount(saved))));
    }
  }

  SafeDropdown<String> _subjectDropdown(
    String selected,
    AppLocalizations l10n,
  ) {
    return safeDropdown<String>(
      items: [
        DropdownMenuItem(value: '', child: Text(l10n.none)),
        ..._subjects.map(
          (s) => DropdownMenuItem(value: s.id, child: Text(s.name)),
        ),
      ],
      current: selected.isEmpty ? null : selected,
    );
  }

  SafeDropdown<String> _typeDropdown(
    String selected,
    AppLocalizations l10n,
  ) {
    return safeDropdown<String>(
      items: QuestionType.values.map(
        (t) => DropdownMenuItem(
          value: t.name,
          child: Text(questionTypeLabel(t, l10n)),
        ),
      ),
      current: selected,
      fallback: QuestionType.singleChoice.name,
    );
  }

  SafeDropdown<String> _difficultyDropdown(String selected) {
    final l10n = AppLocalizations.of(context)!;
    return safeDropdown<String>(
      items: ['easy', 'medium', 'hard'].indexed.map(
        (level) => DropdownMenuItem(
          value: level.$2,
          child: Text(difficultyWord(level.$1 + 1, l10n)),
        ),
      ),
      current: selected,
      fallback: 'easy',
    );
  }

  Future<void> _editQuestion(Question question) async {
    final l10n = AppLocalizations.of(context)!;
    final textController = TextEditingController(text: question.text);
    final explanationController = TextEditingController(
      text: question.explanation ?? '',
    );
    final optionControllers = question.options
        .map((o) => TextEditingController(text: o))
        .toList();
    if (optionControllers.isEmpty) {
      optionControllers.add(TextEditingController());
      optionControllers.add(TextEditingController());
    }
    // A question may reference a subject that was deleted or imported from
    // another device. DropdownButton asserts when no item matches a non-null
    // value, so sanitise it like TopicDropdown.validId does for topics (#2889).
    String selectedSubjectId = _subjects.any((s) => s.id == question.subjectId)
        ? question.subjectId
        : '';
    String selectedTopicId = question.topicId;
    String selectedType = question.type.name;
    String selectedDifficulty = [
      'easy',
      'medium',
      'hard',
    ][(question.difficulty - 1).clamp(0, 2)];
    int? selectedCorrectOption;
    final selectedCorrectOptions = <int>{};
    final selectedSourceIds = Set<String>.from(question.sourceIds);
    final correctAnswerController = TextEditingController();
    final acceptableAnswersController = TextEditingController();
    var answerKeyError = false;
    var textError = false;
    final blankOptionIndices = <int>{};

    if (question.markscheme != null) {
      final markscheme = question.markscheme;
      final correct = markscheme?.correctAnswer ?? '';
      if (correct.isNotEmpty) {
        final optIdx = _indexOfOption(question.options, correct);
        if (optIdx >= 0) {
          selectedCorrectOption = optIdx;
        }
      }
      if (question.type == QuestionType.multiChoice) {
        selectedCorrectOptions.addAll(
          _multiChoiceCorrectIndices(question.options, question.markscheme!),
        );
      } else if (!_isChoiceType(question.type.name)) {
        correctAnswerController.text = correct;
        acceptableAnswersController.text = question
            .markscheme!
            .acceptableAnswers
            .join(', ');
      }
    }

    try {
      final result = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setInnerState) {
            final subjectDropdown = _subjectDropdown(selectedSubjectId, l10n);
            final typeDropdown = _typeDropdown(selectedType, l10n);
            final difficultyDropdown = _difficultyDropdown(selectedDifficulty);
            return AlertDialog(
            title: Text(l10n.editQuestion),
            content: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: textController,
                    onChanged: (v) {
                      if (v.trim().isNotEmpty && textError) {
                        setInnerState(() => textError = false);
                      }
                    },
                    decoration: InputDecoration(
                      labelText: l10n.questionText,
                      errorText: textError ? l10n.questionTextRequired : null,
                      border: const OutlineInputBorder(),
                    ),
                    maxLines: 3,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: subjectDropdown.value,
                    decoration: InputDecoration(
                      labelText: l10n.subject,
                      border: const OutlineInputBorder(),
                    ),
                    items: subjectDropdown.items,
                    onChanged: (v) {
                      selectedSubjectId = v ?? '';
                      selectedTopicId = '';
                      // Source ids belong to the previous subject: keep them
                      // out of the saved question (matches the create dialog).
                      selectedSourceIds.clear();
                      setInnerState(() {});
                    },
                  ),
                  const SizedBox(height: 12),
                  TopicDropdown(
                    topics: _allTopics,
                    subjectId: selectedSubjectId,
                    topicId: selectedTopicId,
                    onChanged: (id) =>
                        setInnerState(() => selectedTopicId = id),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: typeDropdown.value,
                    decoration: InputDecoration(
                      labelText: l10n.type,
                      border: const OutlineInputBorder(),
                    ),
                    items: typeDropdown.items,
                    onChanged: (v) {
                      setInnerState(() {
                        selectedType = v ?? QuestionType.singleChoice.name;
                        // Correct-option state belongs to the previous type:
                        // a stale radio index or checked box can otherwise
                        // override the answer the user actually sees (#2449).
                        selectedCorrectOption = null;
                        selectedCorrectOptions.clear();
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: difficultyDropdown.value,
                    decoration: InputDecoration(
                      labelText: l10n.difficulty,
                      border: const OutlineInputBorder(),
                    ),
                    items: difficultyDropdown.items,
                    onChanged: (v) => selectedDifficulty = v ?? 'easy',
                  ),
                  if (_allSources
                      .where(
                        (s) =>
                            selectedSubjectId.isEmpty ||
                            s.subjectId == selectedSubjectId,
                      )
                      .isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      decoration: InputDecoration(
                        labelText: l10n.sources,
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        DropdownMenuItem(value: '', child: Text(l10n.none)),
                        ..._allSources
                            .where(
                              (s) =>
                                  selectedSubjectId.isEmpty ||
                                  s.subjectId == selectedSubjectId,
                            )
                            .map(
                              (s) => DropdownMenuItem(
                                value: s.id,
                                child: Text(s.title),
                              ),
                            ),
                      ],
                      onChanged: (v) {
                        if (v != null && v.isNotEmpty) {
                          setInnerState(() {
                            if (selectedSourceIds.contains(v)) {
                              selectedSourceIds.remove(v);
                            } else {
                              selectedSourceIds.add(v);
                            }
                          });
                        }
                      },
                    ),
                    if (selectedSourceIds.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 2,
                          children: selectedSourceIds.map((sid) {
                            final name = _sourceName(sid) ?? sid;
                            return SourceFilterChip(
                              label: name,
                              labelStyle: const TextStyle(fontSize: 12),
                              deleteIconSize: 16,
                              onDeleted: () => setInnerState(
                                () => selectedSourceIds.remove(sid),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                  ],
                  if (selectedType == QuestionType.singleChoice.name ||
                      selectedType == QuestionType.multiChoice.name) ...[
                    const SizedBox(height: 16),
                    const Divider(),
                    Text(
                      l10n.answerOptions,
                      style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                        fontWeight: AppWeight.emphasis,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...[
                      if (selectedType == QuestionType.singleChoice.name)
                        RadioGroup<int?>(
                          groupValue: selectedCorrectOption,
                          onChanged: (v) => setInnerState(() {
                            selectedCorrectOption = v;
                            answerKeyError = false;
                          }),
                          child: Column(
                            children: List.generate(optionControllers.length, (
                              i,
                            ) {
                              final controller = optionControllers[i];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  children: [
                                    Semantics(
                                      label: l10n.markOptionCorrect(i + 1),
                                      child: Radio<int?>(value: i),
                                    ),
                                    Expanded(
                                      child: TextField(
                                        controller: controller,
                                        onChanged: (v) {
                                          if (v.trim().isNotEmpty &&
                                              blankOptionIndices.contains(i)) {
                                            setInnerState(
                                              () =>
                                                  blankOptionIndices.remove(i),
                                            );
                                          }
                                        },
                                        decoration: InputDecoration(
                                          hintText:
                                              '${l10n.addOption} ${i + 1}',
                                          errorText:
                                              blankOptionIndices.contains(i)
                                              ? l10n.optionCannotBeEmpty
                                              : null,
                                          border: const OutlineInputBorder(),
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    if (optionControllers.length > 2)
                                      IconButton(
                                        icon: Icon(
                                          Icons.remove_circle_outline,
                                          color: Theme.of(
                                            ctx,
                                          ).colorScheme.error,
                                          size: 20,
                                        ),
                                        tooltip: l10n.delete,
                                        onPressed: () {
                                          setInnerState(() {
                                            controller.dispose();
                                            optionControllers.removeAt(i);
                                            selectedCorrectOption =
                                                _shiftedCorrectOption(
                                                  selectedCorrectOption,
                                                  i,
                                                );
                                            final shiftedBlankIndices =
                                                _shiftedCorrectOptions(
                                                  blankOptionIndices,
                                                  i,
                                                );
                                            blankOptionIndices
                                              ..clear()
                                              ..addAll(shiftedBlankIndices);
                                          });
                                        },
                                      ),
                                  ],
                                ),
                              );
                            }),
                          ),
                        )
                      else
                        ...List.generate(optionControllers.length, (i) {
                          final controller = optionControllers[i];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                Checkbox(
                                  semanticLabel: l10n.markOptionCorrect(i + 1),
                                  value: selectedCorrectOptions.contains(i),
                                  onChanged: (v) {
                                    setInnerState(() {
                                      if (v == true) {
                                        selectedCorrectOptions.add(i);
                                        answerKeyError = false;
                                      } else {
                                        selectedCorrectOptions.remove(i);
                                      }
                                    });
                                  },
                                ),
                                Expanded(
                                  child: TextField(
                                    controller: controller,
                                    onChanged: (v) {
                                      if (v.trim().isNotEmpty &&
                                          blankOptionIndices.contains(i)) {
                                        setInnerState(
                                          () => blankOptionIndices.remove(i),
                                        );
                                      }
                                    },
                                    decoration: InputDecoration(
                                      hintText: '${l10n.addOption} ${i + 1}',
                                      errorText: blankOptionIndices.contains(i)
                                          ? l10n.optionCannotBeEmpty
                                          : null,
                                      border: const OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                if (optionControllers.length > 2)
                                  IconButton(
                                    icon: Icon(
                                      Icons.remove_circle_outline,
                                      color: Theme.of(ctx).colorScheme.error,
                                      size: 20,
                                    ),
                                    tooltip: l10n.delete,
                                    onPressed: () {
                                      setInnerState(() {
                                        controller.dispose();
                                        optionControllers.removeAt(i);
                                        selectedCorrectOption =
                                            _shiftedCorrectOption(
                                              selectedCorrectOption,
                                              i,
                                            );
                                        final shiftedCorrectOptions =
                                            _shiftedCorrectOptions(
                                              selectedCorrectOptions,
                                              i,
                                            );
                                        selectedCorrectOptions
                                          ..clear()
                                          ..addAll(shiftedCorrectOptions);
                                        final shiftedBlankIndices =
                                            _shiftedCorrectOptions(
                                              blankOptionIndices,
                                              i,
                                            );
                                        blankOptionIndices
                                          ..clear()
                                          ..addAll(shiftedBlankIndices);
                                      });
                                    },
                                  ),
                              ],
                            ),
                          );
                        }),
                    ],
                    TextButton.icon(
                      onPressed: () => setInnerState(
                        () => optionControllers.add(TextEditingController()),
                      ),
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(l10n.addOption),
                    ),
                    const Divider(),
                  ],
                  if (!_isChoiceType(selectedType)) ...[
                    const SizedBox(height: 16),
                    const Divider(),
                    Text(
                      l10n.correctAnswerLabel,
                      style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                        fontWeight: AppWeight.emphasis,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: correctAnswerController,
                      onChanged: (v) {
                        if (v.trim().isNotEmpty && answerKeyError) {
                          setInnerState(() => answerKeyError = false);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: l10n.correctAnswerLabel,
                        errorText:
                            answerKeyError &&
                                correctAnswerController.text.trim().isEmpty
                            ? l10n.correctAnswerRequired
                            : null,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: acceptableAnswersController,
                      decoration: InputDecoration(
                        labelText: l10n.acceptableAnswersLabel,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: explanationController,
                    decoration: InputDecoration(
                      labelText: l10n.explanation,
                      border: const OutlineInputBorder(),
                    ),
                    maxLines: 2,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () {
                  final isSingle =
                      selectedType == QuestionType.singleChoice.name;
                  final isMulti = selectedType == QuestionType.multiChoice.name;
                  final validation = QuestionDraftValidator.validate(
                    text: textController.text,
                    type: QuestionType.values.firstWhere(
                      (t) => t.name == selectedType,
                      orElse: () => QuestionType.singleChoice,
                    ),
                    options: optionControllers.map((c) => c.text).toList(),
                    answerKey: correctAnswerController.text,
                  );
                  // Clearing every option is a legitimate edit (#640): the
                  // save path then drops the markscheme. Clearing an option
                  // that is not the answer key is also legitimate - the save
                  // path drops it and remaps the key (#1004). Only a blank
                  // option that currently holds the correct answer is a draft
                  // error (#2890): saving would silently delete the key.
                  final clearingAllOptions =
                      optionControllers.isNotEmpty &&
                      optionControllers.every((c) => c.text.trim().isEmpty);
                  final blankHoldsKey =
                      validation.blankOptionIndices.contains(
                        selectedCorrectOption,
                      ) ||
                      validation.blankOptionIndices.any(
                        selectedCorrectOptions.contains,
                      );
                  final blockBlankOptions =
                      validation.blankOptionIndices.isNotEmpty &&
                      !clearingAllOptions &&
                      blankHoldsKey;
                  // Unselecting every correct option must not wipe the key
                  // (#2766).
                  final choiceKeyMissing =
                      !clearingAllOptions &&
                      ((isSingle && selectedCorrectOption == null) ||
                          (isMulti && selectedCorrectOptions.isEmpty));
                  if (validation.textMissing ||
                      blockBlankOptions ||
                      choiceKeyMissing ||
                      validation.answerKeyMissing) {
                    setInnerState(() {
                      textError = validation.textMissing;
                      blankOptionIndices
                        ..clear()
                        ..addAll(
                          blockBlankOptions
                              ? validation.blankOptionIndices
                              : const <int>{},
                        );
                      answerKeyError =
                          validation.answerKeyMissing || choiceKeyMissing;
                    });
                    return;
                  }
                  setInnerState(() {
                    textError = false;
                    blankOptionIndices.clear();
                    answerKeyError = false;
                  });
                  FocusScope.of(ctx).unfocus();
                  // Remap correct indices onto the filtered option list so
                  // clearing a field before the correct one cannot shift the
                  // saved answer onto a different option (#1004). Each set is
                  // gated on the current type so a stale radio/checkbox from
                  // the previous type cannot override the visible answer
                  // (#2449).
                  final remapped = _remapFilteredOptions(
                    rawOptions: optionControllers
                        .map((c) => c.text.trim())
                        .toList(),
                    correctOption: isMulti ? null : selectedCorrectOption,                    correctOptions: isMulti ? selectedCorrectOptions : const [],
                  );
                  Navigator.pop(ctx, {
                    'text': textController.text.trim(),
                    'subjectId': selectedSubjectId,
                    'topicId': TopicDropdown.validId(
                      _allTopics,
                      selectedSubjectId,
                      selectedTopicId,
                    ),
                    'type': selectedType,
                    'difficulty': selectedDifficulty,
                    'explanation': explanationController.text.trim(),
                    'options': remapped.options,
                    'correctOption': isSingle ? remapped.correctOption : null,
                    'correctOptions': isMulti ? remapped.correctOptions : null,
                    'correctAnswerText': _isChoiceType(selectedType)
                        ? null
                        : correctAnswerController.text.trim(),
                    'acceptableAnswersText': _isChoiceType(selectedType)
                        ? null
                        : acceptableAnswersController.text.trim(),
                    'sourceIds': selectedSourceIds.toList(),
                  });
                },
                child: Text(l10n.save),
              ),
            ],
          );
          },
        ),
      );

      if (result == null || !mounted) return;

      int difficultyValue;
      switch (selectedDifficulty) {
        case 'easy':
          difficultyValue = 1;
        case 'medium':
          difficultyValue = 2;
        case 'hard':
          difficultyValue = 3;
        default:
          difficultyValue = 1;
      }

      final options =
          (result['options'] as List<dynamic>?)?.cast<String>() ?? <String>[];
      final correctOption = result['correctOption'] as int?;
      final correctOptions = (result['correctOptions'] as List<dynamic>?)
          ?.cast<int>();
      final sourceIds =
          (result['sourceIds'] as List<dynamic>?)?.cast<String>() ??
          selectedSourceIds.toList();

      // Edit only the fields the dialog exposes on top of the stored
      // markscheme: rebuilding it from scratch dropped steps, points,
      // explanation and questionId, silently degrading step-based grading
      // (#2178). The base also carries the question id when the stored scheme
      // is missing or was itself persisted without one.
      final storedMarkscheme =
          question.markscheme ??
          Markscheme(questionId: question.id, correctAnswer: '');
      Markscheme? markscheme;
      if (correctOption != null && correctOption < options.length) {
        final newCorrect = options[correctOption];
        // Keep the stored alternative answers when the key still points at
        // the same option (a text/difficulty edit). Only a retargeted key
        // drops them, so a stale alternative can never keep grading the old
        // answer as correct (#640).
        final keyUnchanged =
            storedMarkscheme.correctAnswer.normalized == newCorrect.normalized;
        markscheme = keyUnchanged
            ? storedMarkscheme.copyWith(correctAnswer: newCorrect)
            : storedMarkscheme.copyWith(
                correctAnswer: newCorrect,
                acceptableAnswers: const [],
              );
      } else if (correctOptions != null && correctOptions.isNotEmpty) {
        final correctTexts = correctOptions
            .where((i) => i < options.length)
            .map((i) => options[i])
            .toList();
        if (correctTexts.isNotEmpty) {
          markscheme = storedMarkscheme.copyWith(
            correctAnswer: MultiAnswerCodec.encode(correctTexts),
            acceptableAnswers: const [],
          );
        }
      } else {
        final correctText =
            (result['correctAnswerText'] as String?)?.trim() ?? '';
        if (correctText.isNotEmpty) {
          markscheme = storedMarkscheme.copyWith(
            correctAnswer: correctText,
            acceptableAnswers: _parseAcceptableAnswers(
              result['acceptableAnswersText'] as String?,
            ),
          );
        }
      }

      final explanationText = (result['explanation'] as String?)?.trim() ?? '';
      final updated = question.copyWith(
        text: result['text'] as String? ?? question.text,
        subjectId: result['subjectId'] as String? ?? question.subjectId,
        topicId: result['topicId'] as String? ?? question.topicId,
        type: QuestionType.values.firstWhere(
          (t) => t.name == result['type'],
          orElse: () => question.type,
        ),
        difficulty: difficultyValue,
        // The stored difficulty label belongs to the old difficulty; clear
        // it when the difficulty changed so the display falls back to the
        // numeric difficulty (#2571).
        clearDifficultyText: difficultyValue != question.difficulty,
        options: options,
        sourceIds: sourceIds,
        markscheme: markscheme,
        // The dialog is the complete markscheme/explanation state: an empty
        // explanation (or no valid correct option) must clear the stored
        // value instead of silently resurrecting the old one (#872, #1004).
        clearMarkscheme: markscheme == null,
        explanation: explanationText.isEmpty ? null : explanationText,
        clearExplanation: explanationText.isEmpty,
        updatedAt: DateTime.now(),
      );
      final saveResult = await _questionRepo.save(question.id, updated);
      if (saveResult.isFailure) {
        _logger.w(
          'Failed to save edited question ${question.id}',
          saveResult.error,
        );
        if (mounted) {
          await Future<void>.delayed(Duration.zero);
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.somethingWentWrong),
            ),
          );
        }
        return;
      }
      if (mounted) {
        await Future<void>.delayed(Duration.zero);
        if (!mounted) return;
        setState(() {
          final idx = _allQuestions.indexWhere((q) => q.id == question.id);
          if (idx != -1) _allQuestions[idx] = updated;
        });
      }
    } finally {
      textController.dispose();
      explanationController.dispose();
      correctAnswerController.dispose();
      acceptableAnswersController.dispose();
      for (final c in optionControllers) {
        c.dispose();
      }
    }
  }

  Future<void> _showCreateQuestionDialog() async {
    final l10n = AppLocalizations.of(context)!;

    final textController = TextEditingController();
    final explanationController = TextEditingController();
    final correctAnswerController = TextEditingController();
    final acceptableAnswersController = TextEditingController();
    var answerKeyError = false;
    var textError = false;
    final blankOptionIndices = <int>{};
    final optionControllers = <TextEditingController>[];
    String selectedSubjectId = '';
    String selectedTopicId = '';
    String selectedType = QuestionType.singleChoice.name;
    String selectedDifficulty = 'easy';
    int? selectedCorrectOption;
    final selectedCorrectOptions = <int>{};
    final selectedSourceIds = <String>{};
    var saveAndAddAnother = false;

    void addOptionField() {
      optionControllers.add(TextEditingController());
    }

    addOptionField();
    addOptionField();

    List<Source> sourcesForSubject() {
      if (selectedSubjectId.isEmpty) return _allSources;
      return _allSources
          .where((s) => s.subjectId == selectedSubjectId)
          .toList();
    }

    // Returns whether the question was actually persisted. Callers must not
    // clear the dialog fields when this is false (#1960): the draft would be
    // lost even though the save failed.
    Future<bool> continueCreate() async {
      int difficultyValue;
      switch (selectedDifficulty) {
        case 'easy':
          difficultyValue = 1;
        case 'medium':
          difficultyValue = 2;
        case 'hard':
          difficultyValue = 3;
        default:
          difficultyValue = 1;
      }

      // Same filtered-list remap as the edit dialog (#1004): indices must
      // address the filtered options, not the raw option fields. Each set is
      // gated on the current type so a stale radio/checkbox from the previous
      // type cannot override the visible answer (#2449).
      final isSingle = selectedType == QuestionType.singleChoice.name;
      final isMulti = selectedType == QuestionType.multiChoice.name;
      final remapped = _remapFilteredOptions(
        rawOptions: optionControllers.map((c) => c.text.trim()).toList(),
        correctOption: isSingle ? selectedCorrectOption : null,
        correctOptions: isMulti ? selectedCorrectOptions : const [],
      );
      final options = remapped.options;

      // Generate the id first so the markscheme carries the same questionId
      // as the question it belongs to (the edit path preserves it, #2178).
      final questionId = IdGenerator.generate('question');

      Markscheme? markscheme;
      if (remapped.correctOption != null &&
          remapped.correctOption! < options.length) {
        markscheme = Markscheme(
          questionId: questionId,
          correctAnswer: options[remapped.correctOption!],
        );
      } else if (remapped.correctOptions.isNotEmpty) {
        final correctTexts = remapped.correctOptions
            .where((i) => i < options.length)
            .map((i) => options[i])
            .toList();
        if (correctTexts.isNotEmpty) {
          markscheme = Markscheme(
            questionId: questionId,
            correctAnswer: MultiAnswerCodec.encode(correctTexts),
          );
        }
      } else if (!_isChoiceType(selectedType)) {
        final correctText = correctAnswerController.text.trim();
        if (correctText.isEmpty) {
          _logger.w(
            'Refusing to create non-choice question without a correct answer',
          );
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(l10n.correctAnswerRequired)));
          }
          return false;
        }
        markscheme = Markscheme(
          questionId: questionId,
          correctAnswer: correctText,
          acceptableAnswers: _parseAcceptableAnswers(
            acceptableAnswersController.text,
          ),
        );
      }

      // Defense in depth (#1464): never persist a choice question without a
      // key, no matter which UI path produced it - practice refuses such a
      // question and MCQ validation always fails.
      if (_isChoiceType(selectedType) && markscheme == null) {
        _logger.w(
          'Refusing to create choice question without a correct option',
        );
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(l10n.correctAnswerRequired)));
        }
        return false;
      }

      final question = Question(
        id: questionId,
        text: textController.text.trim(),
        subjectId: selectedSubjectId,
        topicId: TopicDropdown.validId(
          _allTopics,
          selectedSubjectId,
          selectedTopicId,
        ),
        type: QuestionType.values.firstWhere(
          (t) => t.name == selectedType,
          orElse: () => QuestionType.singleChoice,
        ),
        difficulty: difficultyValue,
        options: options,
        sourceIds: selectedSourceIds.toList(),
        markscheme: markscheme,
        explanation: explanationController.text.trim().isNotEmpty
            ? explanationController.text.trim()
            : null,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        // Manually created by the student — trusted immediately.
        validationStatus: ValidationStatus.approved,
        answerVerification: AnswerVerification.verified,
        verificationSource: VerificationSource.humanReview,
      );

      final saveResult = await _questionRepo.create(question);
      if (saveResult.isSuccess) {
        if (mounted) {
          // Defer setState to next frame to avoid building dirty widget
          // while dialog route is still deactivating (focus scope error).
          await Future<void>.delayed(Duration.zero);
          if (mounted) {
            setState(() => _allQuestions.add(question));
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(l10n.questionCreated)));
          }
        }
        return true;
      }
      _logger.w('Failed to create question ${question.id}', saveResult.error);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.somethingWentWrong)));
      }
      return false;
    }

    try {
      while (true) {
        final result = await showDialog<Map<String, dynamic>>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setInnerState) {
              final subjectDropdown =
                  _subjectDropdown(selectedSubjectId, l10n);
              final typeDropdown = _typeDropdown(selectedType, l10n);
              final difficultyDropdown =
                  _difficultyDropdown(selectedDifficulty);
              return AlertDialog(
              title: Text(l10n.createQuestion),
              content: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: textController,
                      onChanged: (v) {
                        if (v.trim().isNotEmpty && textError) {
                          setInnerState(() => textError = false);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: l10n.questionText,
                        hintText: l10n.questionTextHint,
                        errorText: textError ? l10n.questionTextRequired : null,
                        border: const OutlineInputBorder(),
                      ),
                      maxLines: 3,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: subjectDropdown.value,
                      decoration: InputDecoration(
                        labelText: l10n.subject,
                        border: const OutlineInputBorder(),
                      ),
                      items: subjectDropdown.items,
                      onChanged: (v) {
                        selectedSubjectId = v ?? '';
                        selectedTopicId = '';
                        selectedSourceIds.clear();
                        setInnerState(() {});
                      },
                    ),
                    const SizedBox(height: 12),
                    TopicDropdown(
                      topics: _allTopics,
                      subjectId: selectedSubjectId,
                      topicId: selectedTopicId,
                      onChanged: (id) =>
                          setInnerState(() => selectedTopicId = id),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: typeDropdown.value,
                      decoration: InputDecoration(
                        labelText: l10n.type,
                        border: const OutlineInputBorder(),
                      ),
                      items: typeDropdown.items,
                      onChanged: (v) {
                        setInnerState(() {
                          selectedType = v ?? QuestionType.singleChoice.name;
                          // Correct-option state belongs to the previous type:
                          // a stale radio index or checked box can otherwise
                          // override the answer the user actually sees (#2449).
                          selectedCorrectOption = null;
                          selectedCorrectOptions.clear();
                          answerKeyError = false;
                        });                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: difficultyDropdown.value,
                      decoration: InputDecoration(
                        labelText: l10n.difficulty,
                        border: const OutlineInputBorder(),
                      ),
                      items: difficultyDropdown.items,
                      onChanged: (v) => selectedDifficulty = v ?? 'easy',
                    ),
                    if (sourcesForSubject().isNotEmpty) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        decoration: InputDecoration(
                          labelText: l10n.sources,
                          border: const OutlineInputBorder(),
                        ),
                        items: [
                          DropdownMenuItem(value: '', child: Text(l10n.none)),
                          ...sourcesForSubject().map(
                            (s) => DropdownMenuItem(
                              value: s.id,
                              child: Text(s.title),
                            ),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null && v.isNotEmpty) {
                            setInnerState(() {
                              if (selectedSourceIds.contains(v)) {
                                selectedSourceIds.remove(v);
                              } else {
                                selectedSourceIds.add(v);
                              }
                            });
                          }
                        },
                      ),
                      if (selectedSourceIds.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            spacing: 4,
                            runSpacing: 2,
                            children: selectedSourceIds.map((sid) {
                              final name = _sourceName(sid) ?? sid;
                              return SourceFilterChip(
                                label: name,
                                labelStyle: const TextStyle(fontSize: 12),
                                deleteIconSize: 16,
                                onDeleted: () => setInnerState(
                                  () => selectedSourceIds.remove(sid),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                    ],
                    if (selectedType == QuestionType.singleChoice.name ||
                        selectedType == QuestionType.multiChoice.name) ...[
                      const SizedBox(height: 16),
                      const Divider(),
                      Text(
                        l10n.answerOptions,
                        style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                          fontWeight: AppWeight.emphasis,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (selectedType == QuestionType.singleChoice.name)
                        RadioGroup<int?>(
                          groupValue: selectedCorrectOption,
                          onChanged: (v) => setInnerState(() {
                            selectedCorrectOption = v;
                            answerKeyError = false;
                          }),
                          child: Column(
                            children: List.generate(optionControllers.length, (
                              i,
                            ) {
                              final controller = optionControllers[i];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  children: [
                                    Semantics(
                                      label: l10n.markOptionCorrect(i + 1),
                                      child: Radio<int?>(value: i),
                                    ),
                                    Expanded(
                                      child: TextField(
                                        controller: controller,
                                        onChanged: (v) {
                                          if (v.trim().isNotEmpty &&
                                              blankOptionIndices.contains(i)) {
                                            setInnerState(
                                              () =>
                                                  blankOptionIndices.remove(i),
                                            );
                                          }
                                        },
                                        decoration: InputDecoration(
                                          hintText:
                                              '${l10n.addOption} ${i + 1}',
                                          errorText:
                                              blankOptionIndices.contains(i)
                                              ? l10n.optionCannotBeEmpty
                                              : null,
                                          border: const OutlineInputBorder(),
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    if (optionControllers.length > 2)
                                      IconButton(
                                        icon: Icon(
                                          Icons.remove_circle_outline,
                                          color: Theme.of(
                                            ctx,
                                          ).colorScheme.error,
                                          size: 20,
                                        ),
                                        tooltip: l10n.delete,
                                        onPressed: () {
                                          setInnerState(() {
                                            controller.dispose();
                                            optionControllers.removeAt(i);
                                            selectedCorrectOption =
                                                _shiftedCorrectOption(
                                                  selectedCorrectOption,
                                                  i,
                                                );
                                            final shiftedBlankIndices =
                                                _shiftedCorrectOptions(
                                                  blankOptionIndices,
                                                  i,
                                                );
                                            blankOptionIndices
                                              ..clear()
                                              ..addAll(shiftedBlankIndices);
                                          });
                                        },
                                      ),
                                  ],
                                ),
                              );
                            }),
                          ),
                        )
                      else
                        ...List.generate(optionControllers.length, (i) {
                          final controller = optionControllers[i];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                Checkbox(
                                  semanticLabel: l10n.markOptionCorrect(i + 1),
                                  value: selectedCorrectOptions.contains(i),
                                  onChanged: (v) {
                                    setInnerState(() {
                                      if (v == true) {
                                        selectedCorrectOptions.add(i);
                                        answerKeyError = false;
                                      } else {
                                        selectedCorrectOptions.remove(i);
                                      }
                                    });
                                  },
                                ),
                                Expanded(
                                  child: TextField(
                                    controller: controller,
                                    onChanged: (v) {
                                      if (v.trim().isNotEmpty &&
                                          blankOptionIndices.contains(i)) {
                                        setInnerState(
                                          () => blankOptionIndices.remove(i),
                                        );
                                      }
                                    },
                                    decoration: InputDecoration(
                                      hintText: '${l10n.addOption} ${i + 1}',
                                      errorText: blankOptionIndices.contains(i)
                                          ? l10n.optionCannotBeEmpty
                                          : null,
                                      border: const OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                if (optionControllers.length > 2)
                                  IconButton(
                                    icon: Icon(
                                      Icons.remove_circle_outline,
                                      color: Theme.of(ctx).colorScheme.error,
                                      size: 20,
                                    ),
                                    tooltip: l10n.delete,
                                    onPressed: () {
                                      setInnerState(() {
                                        controller.dispose();
                                        optionControllers.removeAt(i);
                                        selectedCorrectOption =
                                            _shiftedCorrectOption(
                                              selectedCorrectOption,
                                              i,
                                            );
                                        final shiftedCorrectOptions =
                                            _shiftedCorrectOptions(
                                              selectedCorrectOptions,
                                              i,
                                            );
                                        selectedCorrectOptions
                                          ..clear()
                                          ..addAll(shiftedCorrectOptions);
                                        final shiftedBlankIndices =
                                            _shiftedCorrectOptions(
                                              blankOptionIndices,
                                              i,
                                            );
                                        blankOptionIndices
                                          ..clear()
                                          ..addAll(shiftedBlankIndices);
                                      });
                                    },
                                  ),
                              ],
                            ),
                          );
                        }),
                      TextButton.icon(
                        onPressed: () => setInnerState(() {
                          optionControllers.add(TextEditingController());
                        }),
                        icon: const Icon(Icons.add, size: 18),
                        label: Text(l10n.addOption),
                      ),
                      if (answerKeyError)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            l10n.correctAnswerRequired,
                            style: TextStyle(
                              color: Theme.of(ctx).colorScheme.error,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      const Divider(),
                    ],
                    if (!_isChoiceType(selectedType)) ...[
                      const SizedBox(height: 16),
                      const Divider(),
                      Text(
                        l10n.correctAnswerLabel,
                        style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                          fontWeight: AppWeight.emphasis,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: correctAnswerController,
                        onChanged: (v) {
                          if (v.trim().isNotEmpty && answerKeyError) {
                            setInnerState(() => answerKeyError = false);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: l10n.correctAnswerLabel,
                          errorText:
                              answerKeyError &&
                                  correctAnswerController.text.trim().isEmpty
                              ? l10n.correctAnswerRequired
                              : null,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: acceptableAnswersController,
                        decoration: InputDecoration(
                          labelText: l10n.acceptableAnswersLabel,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: explanationController,
                      decoration: InputDecoration(
                        labelText: l10n.explanation,
                        border: const OutlineInputBorder(),
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      value: saveAndAddAnother,
                      onChanged: (v) =>
                          setInnerState(() => saveAndAddAnother = v ?? false),
                      title: Text(
                        l10n.saveAndAddAnother,
                        style: const TextStyle(fontSize: 13),
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(l10n.cancel),
                ),
                FilledButton(
                  onPressed: () {
                    final validation = QuestionDraftValidator.validate(
                      text: textController.text,
                      type: QuestionType.values.firstWhere(
                        (t) => t.name == selectedType,
                        orElse: () => QuestionType.singleChoice,
                      ),
                      options: optionControllers.map((c) => c.text).toList(),
                      answerKey: correctAnswerController.text,
                    );
                    final isSingle =
                        selectedType == QuestionType.singleChoice.name;
                    final isMulti =
                        selectedType == QuestionType.multiChoice.name;
                    if (!validation.isValid) {
                      setInnerState(() {
                        textError = validation.textMissing;
                        blankOptionIndices
                          ..clear()
                          ..addAll(validation.blankOptionIndices);
                        answerKeyError = validation.answerKeyMissing;
                      });
                      return;
                    }
                    // A choice question without a correct option can never be
                    // answered: practice refuses it and MCQ validation always
                    // fails (#1464). Block the save instead of persisting it.
                    if ((isSingle && selectedCorrectOption == null) ||
                        (isMulti && selectedCorrectOptions.isEmpty)) {
                      setInnerState(() => answerKeyError = true);
                      return;
                    }
                    setInnerState(() {
                      textError = false;
                      blankOptionIndices.clear();
                      answerKeyError = false;
                    });
                    FocusScope.of(ctx).unfocus();
                    Navigator.pop(ctx, {
                      'saveAndAddAnother': saveAndAddAnother,
                    });
                  },
                  child: Text(l10n.save),
                ),
              ],
            );
            },
          ),
        );

        if (result == null || !mounted) return;
        saveAndAddAnother = result['saveAndAddAnother'] as bool? ?? false;

        final saved = await continueCreate();

        if (!saved) {
          // The save failed: keep the draft and reopen the dialog with it
          // so the student can retry instead of losing the typed question,
          // options and answer key (#1960, #645) - whether or not
          // "Save and add another" is checked.
          if (!mounted) return;
          continue;
        }
        if (!saveAndAddAnother || !mounted) break;

        textController.clear();
        explanationController.clear();
        correctAnswerController.clear();
        acceptableAnswersController.clear();
        answerKeyError = false;
        textError = false;
        blankOptionIndices.clear();
        for (final c in optionControllers) {
          c.dispose();
        }
        optionControllers.clear();
        addOptionField();
        addOptionField();
        selectedCorrectOption = null;
        selectedCorrectOptions.clear();
        selectedTopicId = '';
        selectedSourceIds.clear();
      }
    } finally {
      textController.dispose();
      explanationController.dispose();
      correctAnswerController.dispose();
      acceptableAnswersController.dispose();
      for (final c in optionControllers) {
        c.dispose();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final filtered = _filteredQuestions;
    final city = N77Style.maybeOf(context) != null;

    return Scaffold(
      // In the interface of 2077 it is with the other things one can do here.
      floatingActionButton: city
          ? null
          : R99Style.maybeOf(context) != null
          ? R99Floating(
              onPressed: _showCreateQuestionDialog,
              tooltip: l10n.createQuestion,
              icon: const Icon(Icons.add),
            )
          : FloatingActionButton(
              onPressed: _showCreateQuestionDialog,
              tooltip: l10n.createQuestion,
              child: const Icon(Icons.add),
            ),
      appBar: AppBar(
        title: N77Head(
          l10n.questionBankScreen,
          fact: l10n.questionsCountMetric(filtered.length),
        ),
        actions: [
          if (_selectionMode) ...[
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: l10n.cancelSelection,
              onPressed: () => setState(() {
                _selectedIds.clear();
                _selectionMode = false;
              }),
            ),
            IconButton(
              icon: const Icon(Icons.delete),
              tooltip: l10n.deleteSelected,
              onPressed: _selectedIds.isNotEmpty ? _deleteSelected : null,
            ),
          ] else ...[
            if (city)
              IconButton(
                icon: const Icon(Icons.add),
                tooltip: l10n.createQuestion,
                onPressed: _showCreateQuestionDialog,
              ),
            PopupMenuButton<String>(
              tooltip: l10n.exportBackup,
              onSelected: (v) {
                if (v == 'export') _exportQuestions();
                if (v == 'import') _batchImportQuestions();
                if (v == 'importCsv') {
                  _pickAndImportFile(
                    allowedExtensions: ['csv'],
                    importFile: _importFromCsvFile,
                  );
                }
                if (v == 'importJson') {
                  unawaited(_pickAndImportFile(
                    allowedExtensions: ['json'],
                    importFile: _importFromJsonFile,
                  ));
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'export', child: Text(l10n.exportCsv)),
                PopupMenuItem(
                  value: 'import',
                  enabled: !isInFlight(_textImportKey),
                  child: Text(l10n.importBackup),
                ),
                PopupMenuItem(
                  value: 'importCsv',
                  child: Text('${l10n.importBackup} (CSV)'),
                ),
                PopupMenuItem(
                  value: 'importJson',
                  child: Text('${l10n.importBackup} (${l10n.labelJson})'),
                ),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.checklist),
              tooltip: l10n.selectMultiple,
              onPressed: () => setState(() {
                _selectionMode = true;
                _selectedIds.clear();
              }),
            ),
          ],
        ],
      ),
      body: _isLoading
          ? const LoadingScreen()
          : _loadFailed
          ? ErrorRetryWidget(message: l10n.somethingWentWrong, onRetry: _load)
          : Column(
              children: [
                _buildSearchAndFilter(l10n),
                const Divider(height: 1),
                // There the number is with the title.
                if (!city) Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  child: Text(
                    l10n.questionsCount(filtered.length),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: AppWeight.medium,
                    ),
                  ),
                ),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.help_outline,
                                size: 64,
                                color: theme.colorScheme.onSurfaceVariant
                                    .withValues(alpha: 0.4),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                _allQuestions.isEmpty
                                    ? l10n.noQuestionsAvailable
                                    : l10n.noQuestionsMatchFilters,
                                style: theme.textTheme.bodyLarge,
                                textAlign: TextAlign.center,
                              ),
                              if (_allQuestions.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                TextButton(
                                  onPressed: _clearFilters,
                                  child: Text(l10n.clearFilters),
                                ),
                              ],
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.builder(
                            controller: _scrollController,
                            padding: ResponsiveUtils.listPadding(context),
                            itemCount: filtered.length,
                            itemBuilder: (context, index) {
                              final q = filtered[index];
                              final isSelected = _selectedIds.contains(q.id);
                              final subjectName = _subjectName(q.subjectId);
                              final topicName = _topicName(q.topicId);

                              return Card(
                                margin: const EdgeInsets.symmetric(
                                  vertical: 4,
                                  horizontal: 0,
                                ),
                                child: Semantics(
                                  button: true,
                                  // In selection mode the row is a toggle: expose its
                                  // checked state (WCAG 4.1.2). Outside selection mode
                                  // the row opens the editor and has no selected state.
                                  selected: _selectionMode ? isSelected : null,
                                  child: InkWell(
                                    onTap: _selectionMode
                                        ? () => setState(() {
                                            if (isSelected) {
                                              _selectedIds.remove(q.id);
                                            } else {
                                              _selectedIds.add(q.id);
                                            }
                                          })
                                        : () => _editQuestion(q),
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          if (_selectionMode)
                                            Padding(
                                              padding:
                                                  const EdgeInsetsDirectional.only(
                                                    end: 12,
                                                    top: 4,
                                                  ),
                                              child: Icon(
                                                isSelected
                                                    ? Icons.check_box
                                                    : Icons
                                                          .check_box_outline_blank,
                                                color: isSelected
                                                    ? theme.colorScheme.primary
                                                    : null,
                                              ),
                                            ),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  q.text,
                                                  maxLines: 3,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: theme
                                                      .textTheme
                                                      .bodyMedium,
                                                ),
                                                const SizedBox(height: 6),
                                                Wrap(
                                                  spacing: 8,
                                                  runSpacing: 4,
                                                  children: [
                                                    _smallChip(
                                                      questionTypeLabel(
                                                        q.type,
                                                        l10n,
                                                      ),
                                                      theme,
                                                    ),
                                                    _smallChip(
                                                      l10n.difficultyLabel(
                                                        difficultyWord(
                                                          q.difficulty,
                                                          l10n,
                                                        ),
                                                      ),
                                                      theme,
                                                    ),
                                                    if (subjectName != null)
                                                      _smallChip(
                                                        subjectName,
                                                        theme,
                                                      ),
                                                    if (topicName != null)
                                                      _smallChip(
                                                        topicName,
                                                        theme,
                                                      ),
                                                    if (q.sourceIds.isNotEmpty)
                                                      _smallChip(
                                                        l10n.sourcesCount(
                                                          q.sourceIds.length,
                                                        ),
                                                        theme,
                                                      ),
                                                    if (q.variantIds.isNotEmpty)
                                                      _smallChip(
                                                        l10n.variantCount(
                                                          q.variantIds.length,
                                                        ),
                                                        theme,
                                                      ),
                                                    _smallChip(
                                                      _isAiGenerated(q)
                                                          ? l10n.aiGenerated
                                                          : l10n.manual,
                                                      theme,
                                                    ),
                                                    if (q.validationStatus ==
                                                            ValidationStatus
                                                                .pending ||
                                                        q.validationStatus ==
                                                            ValidationStatus
                                                                .needsReview)
                                                      _smallChip(
                                                        l10n.needsReview,
                                                        theme,
                                                        warning: true,
                                                      ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (!_selectionMode)
                                            PopupMenuButton<String>(
                                              onSelected: (v) {
                                                if (v == 'edit') {
                                                  _editQuestion(q);
                                                }
                                                if (v == 'variants') {
                                                  _generateVariants(q);
                                                }
                                                if (v == 'approve') {
                                                  _approveQuestion(q);
                                                }
                                                if (v == 'delete') {
                                                  _deleteQuestion(q);
                                                }
                                              },
                                              itemBuilder: (_) => [
                                                PopupMenuItem(
                                                  value: 'edit',
                                                  child: Text(l10n.edit),
                                                ),
                                                PopupMenuItem(
                                                  value: 'variants',
                                                  enabled:
                                                      !inFlight
                                                          .isInFlight(
                                                            _variantKey(q.id),
                                                          ),
                                                  child: Text(
                                                    l10n.generateVariants,
                                                  ),
                                                ),
                                                if (q.validationStatus ==
                                                        ValidationStatus
                                                            .pending ||
                                                    q.validationStatus ==
                                                        ValidationStatus
                                                            .needsReview)
                                                  PopupMenuItem(
                                                    value: 'approve',
                                                    child: Text(l10n.approve),
                                                  ),
                                                PopupMenuItem(
                                                  value: 'delete',
                                                  child: Text(
                                                    l10n.delete,
                                                    style: TextStyle(
                                                      color: theme
                                                          .colorScheme
                                                          .error,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _smallChip(String label, ThemeData theme, {bool warning = false}) {
    final background = warning
        ? theme.colorScheme.tertiaryContainer.withValues(alpha: 0.7)
        : theme.colorScheme.secondaryContainer.withValues(alpha: 0.5);
    final foreground = warning
        ? theme.colorScheme.onTertiaryContainer
        : theme.colorScheme.onSecondaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: AppRadius.circularXs,
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(color: foreground),
      ),
    );
  }

  Widget _buildSearchAndFilter(AppLocalizations l10n) {
    final city = N77Style.maybeOf(context) != null;
    final margin = city ? ResponsiveUtils.screenPadding(context).left : 16.0;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: margin,
        top: 8,
        end: margin,
        bottom: city ? 12 : 4,
      ),
      child: Column(
        crossAxisAlignment: city
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          TextField(
            controller: _searchController,
            decoration: InputDecoration(
              hintText: l10n.searchQuestions,
              prefixIcon: const Icon(Icons.search, size: 20),
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: AppRadius.circularSm,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const AlwaysScrollableScrollPhysics(),
            child: Row(
              children: [
                _filterChip(
                  label: switch (_subjectFilter) {
                    '' => l10n.allSubjects,
                    _noSubjectFilter =>
                      l10n.unassignedQuestionsFilter(_unassignedCount),
                    final id => _subjectName(id) ?? id,
                  },
                  selected: _subjectFilter.isNotEmpty,
                  onTap: () => _showSubjectFilter(l10n),
                  onClear: _subjectFilter.isNotEmpty
                      ? () => setState(() => _subjectFilter = '')
                      : null,
                ),
                const SizedBox(width: 8),
                _filterChip(
                  label: _typeFilterLabel(l10n),
                  selected: _typeFilter.isNotEmpty,
                  onTap: () => _showTypeFilter(l10n),
                  onClear: _typeFilter.isNotEmpty
                      ? () => setState(() => _typeFilter = '')
                      : null,
                ),
                const SizedBox(width: 8),
                _filterChip(
                  label: _sourceFilter.isEmpty
                      ? l10n.allSources
                      : (_sourceName(_sourceFilter) ?? _sourceFilter),
                  selected: _sourceFilter.isNotEmpty,
                  onTap: () => _showSourceFilter(l10n),
                  onClear: _sourceFilter.isNotEmpty
                      ? () => setState(() => _sourceFilter = '')
                      : null,
                ),
                const SizedBox(width: 8),
                _filterChip(
                  label: _modelFilter == null
                      ? l10n.allModels
                      : (_modelFilter! ? l10n.manual : l10n.aiGenerated),
                  selected: _modelFilter != null,
                  onTap: () => _showModelFilter(l10n),
                  onClear: _modelFilter != null
                      ? () => setState(() => _modelFilter = null)
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    VoidCallback? onClear,
  }) {
    final l10n = AppLocalizations.of(context)!;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InputChip(
        label: Text(label),
        selected: selected,
        onPressed: onTap,
        deleteIcon: onClear != null
            ? Semantics(
                label: '${l10n.delete} $label',
                child: const Icon(Icons.close, size: 16),
              )
            : null,
        onDeleted: onClear,
      ),
    );
  }

  /// Shows a filter bottom sheet whose option list scrolls when it does not
  /// fit the sheet's capped height (long type/subject/source lists overflowed
  /// a plain Column, #2517).
  void _showFilterSheet({
    required List<Widget> Function(BuildContext sheetContext) tiles,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: tiles(ctx),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showSubjectFilter(AppLocalizations l10n) {
    _showFilterSheet(tiles: (ctx) => [
      ListTile(
        title: Text(l10n.allSubjects),
        selected: _subjectFilter.isEmpty,
        trailing: _subjectFilter.isEmpty ? const Icon(Icons.check) : null,
        onTap: () {
          Navigator.pop(ctx);
          setState(() => _subjectFilter = '');
        },
      ),
      if (_unassignedCount > 0)
        ListTile(
          title: Text(l10n.unassignedQuestionsFilter(_unassignedCount)),
          selected: _subjectFilter == _noSubjectFilter,
          trailing: _subjectFilter == _noSubjectFilter
              ? const Icon(Icons.check)
              : null,
          onTap: () {
            Navigator.pop(ctx);
            setState(() => _subjectFilter = _noSubjectFilter);
          },
        ),
      ..._subjects.map((s) => ListTile(
        title: Text(s.name),
        selected: _subjectFilter == s.id,
        trailing: _subjectFilter == s.id ? const Icon(Icons.check) : null,
        onTap: () { Navigator.pop(ctx); setState(() => _subjectFilter = s.id); },
      )),
    ]);
  }

  void _showTypeFilter(AppLocalizations l10n) {
    _showFilterSheet(tiles: (ctx) => [
      ListTile(
        title: Text(l10n.allTypes),
        selected: _typeFilter.isEmpty,
        trailing: _typeFilter.isEmpty ? const Icon(Icons.check) : null,
        onTap: () {
          Navigator.pop(ctx);
          setState(() => _typeFilter = '');
        },
      ),
      ...QuestionType.values.map((t) => ListTile(
        title: Text(questionTypeLabel(t, l10n)),
        selected: _typeFilter == t.index.toString(),
        trailing: _typeFilter == t.index.toString() ? const Icon(Icons.check) : null,
        onTap: () { Navigator.pop(ctx); setState(() => _typeFilter = t.index.toString()); },
      )),
    ]);
  }

  void _showModelFilter(AppLocalizations l10n) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(l10n.allModels),
            selected: _modelFilter == null,
            trailing: _modelFilter == null ? const Icon(Icons.check) : null,
            onTap: () {
              Navigator.pop(ctx);
              setState(() => _modelFilter = null);
            },
          ),
          ListTile(
            title: Text(l10n.manual),
            selected: _modelFilter == true,
            trailing: _modelFilter == true ? const Icon(Icons.check) : null,
            onTap: () {
              Navigator.pop(ctx);
              setState(() => _modelFilter = true);
            },
          ),
          ListTile(
            title: Text(l10n.aiGenerated),
            selected: _modelFilter == false,
            trailing: _modelFilter == false ? const Icon(Icons.check) : null,
            onTap: () {
              Navigator.pop(ctx);
              setState(() => _modelFilter = false);
            },
          ),
        ],
      ),
    );
  }

  void _showSourceFilter(AppLocalizations l10n) {
    _showFilterSheet(tiles: (ctx) => [
      ListTile(
        title: Text(l10n.allSources),
        selected: _sourceFilter.isEmpty,
        trailing: _sourceFilter.isEmpty ? const Icon(Icons.check) : null,
        onTap: () {
          Navigator.pop(ctx);
          setState(() => _sourceFilter = '');
        },
      ),
      ..._allSources.map((s) => ListTile(
        title: Text(s.title),
        selected: _sourceFilter == s.id,
        trailing: _sourceFilter == s.id ? const Icon(Icons.check) : null,
        onTap: () { Navigator.pop(ctx); setState(() => _sourceFilter = s.id); },
      )),
    ]);
  }
}
