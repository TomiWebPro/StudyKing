import 'package:studyking/core/providers/secure_api_key_provider.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/data/curriculum_seed_data.dart';
import 'package:studyking/features/subjects/data/seed_topic_creator.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_revision_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/subjects/presentation/subject_form_widgets.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

enum _TopicsCreatedChoice { ok, review }

class SubjectSelectionScreen extends ConsumerStatefulWidget {
  final Subject? editingSubject;

  const SubjectSelectionScreen({super.key, this.editingSubject});

  bool get isEditing => editingSubject != null;

  @override
  ConsumerState<SubjectSelectionScreen> createState() =>
      _SubjectSelectionScreenState();
}

class _SubjectSelectionScreenState
    extends ConsumerState<SubjectSelectionScreen> {
  static final Logger _logger = const Logger('SubjectSelectionScreen');
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _codeController = TextEditingController();
  final _teacherController = TextEditingController();
  final _syllabusController = TextEditingController();
  final _descriptionController = TextEditingController();

  bool _isLoading = false;
  String _selectedColor = ColorUtils.defaultColorHex;

  /// Id of the subject row that survived a failed rollback.
  ///
  /// The subject is persisted before the seed topics are created; when a
  /// later step fails and rollback cannot delete the row, the retry must
  /// update the same subject (#3713).
  String? _persistedSubjectId;

  @override
  void initState() {
    super.initState();
    final subject = widget.editingSubject;
    if (subject != null) {
      _nameController.text = subject.name;
      _codeController.text = subject.code ?? '';
      _teacherController.text = subject.teacher ?? '';
      _syllabusController.text = subject.syllabus ?? '';
      _descriptionController.text = subject.description ?? '';
      _selectedColor = subject.color;
    } else {
      _selectedColor = ColorUtils.defaultColorHex;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    _teacherController.dispose();
    _syllabusController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _showSaveError(String step, String? error) {
    _logger.w(step, error);
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.errorSavingSubject(l10n.somethingWentWrong))),
    );
  }

  /// Makes every tab read the subjects again.
  void _announceChange() {
    if (mounted) ref.read(subjectsRevisionProvider.notifier).state++;
  }

  /// Compensates a half-committed create: the subject was written, but seed
  /// topic creation or attaching them failed. Deletes the topics written for
  /// [subjectId] and then the subject itself, so a retry cannot leave a
  /// second subject behind while the first keeps no topic links (#1394).
  Future<void> _rollbackSeed(
    String subjectId,
    SubjectRepository repo,
    TopicRepository topicRepo,
  ) async {
    final topicsResult = await topicRepo.getBySubject(subjectId);
    if (topicsResult.isFailure) {
      _logger.w(
        'Rollback: failed to list seed topics of subject $subjectId',
        topicsResult.error,
      );
    } else {
      for (final Topic topic in topicsResult.data ?? <Topic>[]) {
        final deleteResult = await topicRepo.delete(topic.id);
        if (deleteResult.isFailure) {
          _logger.w(
            'Rollback: failed to delete seed topic ${topic.id}',
            deleteResult.error,
          );
        }
      }
    }
    final deleteSubjectResult = await repo.delete(subjectId);
    if (deleteSubjectResult.isFailure) {
      _logger.w(
        'Rollback: failed to delete subject $subjectId',
        deleteSubjectResult.error,
      );
    } else {
      _persistedSubjectId = null;
    }
    _announceChange();
  }

  Future<void> _saveSubject() async {
    if (_isLoading) return;
    final l10n = AppLocalizations.of(context)!;
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final subject = Subject(
        id: widget.isEditing
            ? widget.editingSubject!.id
            : (_persistedSubjectId ?? IdGenerator.generate('subject')),
        name: _nameController.text.trim(),
        code: _codeController.text.trim().isEmpty
            ? null
            : _codeController.text.trim().toUpperCase(),
        teacher: _teacherController.text.trim().isEmpty
            ? null
            : _teacherController.text.trim(),
        syllabus: _syllabusController.text.trim().isEmpty
            ? null
            : _syllabusController.text.trim(),
        description: _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
        color: _selectedColor,
        topicIds: widget.isEditing ? widget.editingSubject!.topicIds : null,
        createdAt: widget.isEditing ? widget.editingSubject!.createdAt : null,
        // Fields the form does not expose must survive an edit instead of
        // falling back to null (#507, #1325).
        examDate: widget.isEditing ? widget.editingSubject!.examDate : null,
        iconName: widget.isEditing ? widget.editingSubject!.iconName : null,
      );

      final repo = await ref.read(subjectsRepositoryProvider.future);
      final createResult = await repo.create(subject);
      if (createResult.isFailure) {
        _showSaveError('Failed to save subject', createResult.error);
        return;
      }
      if (!widget.isEditing) {
        _persistedSubjectId = subject.id;
      }

      // #2352: the cached subject list and its session counts are stale now,
      // and so is what the other tabs show.
      _announceChange();

      final seedEntry = !widget.isEditing
          ? findSeedEntry(_nameController.text.trim())
          : null;
      if (seedEntry != null && mounted) {
        final topicRepo = ref.read(topicRepositoryProvider);
        var seedAttached = false;
        try {
          final topicInit = await topicRepo.init();
          if (topicInit.isFailure) {
            // Skip seeding (but keep the saved subject) when the topics
            // repository cannot be opened.
            _logger.w(
              'Skipping seed topic creation: topics repository unavailable',
              topicInit.error,
            );
          } else {
            final createdTopicsResult =
                await createSeedTopics(topicRepo, subject.id, seedEntry);
            if (createdTopicsResult.isFailure) {
              // Roll back the already-written subject and any seeded topics:
              // leaving them behind makes a retry create a duplicate subject.
              await _rollbackSeed(subject.id, repo, topicRepo);
              _showSaveError('Failed to auto-create seed topics', createdTopicsResult.error);
              return;
            }
            final createdTopicIds = createdTopicsResult.data ?? [];
            final updatedSubject = subject.copyWith(topicIds: createdTopicIds);
            final putResult = await repo.put(updatedSubject.id, updatedSubject);
            if (putResult.isFailure) {
              await _rollbackSeed(subject.id, repo, topicRepo);
              _showSaveError('Failed to attach seed topics to subject', putResult.error);
              return;
            }
            seedAttached = true;
            _announceChange();
            if (mounted) {
              final choice = await _showTopicsCreatedDialog(
                  context, l10n, seedEntry.topics);
              if (choice == _TopicsCreatedChoice.review) {
                if (!mounted) return;
                // Pop this (selection) route first, then push detail on
                // the captured Navigator, and return: continuing into
                // the upload/API-key flow below would unconditionally
                // pop whatever is on top — i.e. the detail screen the
                // user just opened.
                final navigator = Navigator.of(context);
                navigator.pop(true);
                navigator.pushNamed(
                  AppRoutes.subjectDetail,
                  // The real saved subject (color, topicIds, ...), not a
                  // name-only stub with default fields (#1323).
                  arguments: updatedSubject,
                );
                return;
              }
            }
          }
        } catch (e) {
          _logger.w('Failed to auto-create seed topics', e);
          // The catch used to fall through into the success dialogs, so a
          // thrown seed error looked like a successful creation (#1394).
          if (!seedAttached) {
            await _rollbackSeed(subject.id, repo, topicRepo);
          }
          _showSaveError('Failed to auto-create seed topics', e.toString());
          return;
        }
      }

      if (widget.isEditing) {
        if (!mounted) return;
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.editSubject)),
        );
        return;
      }

      if (!mounted) return;
      final l10nCtx = AppLocalizations.of(context)!;
      final subjectName = subject.name;
      final key = await ref.read(secureApiKeyServiceProvider).getApiKey();
      if(!mounted) return;
      // #1113: an unreadable key is not a missing one. The message says so
      // instead of leaving the student to set up a key they already have.
      if (key.isFailure) _logger.w('API key read failed: ${key.error}');
      final hasApiKey = key.data?.isNotEmpty ?? false;

      // Do not leave the student guessing why the new subject is empty:
      // suggestions are broader than the seeded curricula (#2601).
      final emptyNote = seedEntry == null
          ? l10nCtx.noCurriculumTopicsFor(subjectName)
          : null;

      if (!hasApiKey) {
        // Material can be kept without a key, so there is nothing to ask
        // here: the upload page says what a key would add.
        final navigator = Navigator.of(context);
        final messenger = ScaffoldMessenger.of(context);
        navigator.pop(true);
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              key.isFailure
                  ? [
                      l10nCtx.subjectCreatedApiKeyUnreadable,
                      if (emptyNote != null) emptyNote,
                    ].join('\n')
                  : emptyNote ?? l10nCtx.subjectCreatedSuccessfully,
            ),
            action: SnackBarAction(
              label: l10nCtx.uploadMaterials,
              onPressed: () => navigator.pushNamed(
                AppRoutes.upload,
                arguments: subject.id,
              ),
            ),
          ),
        );
        return;
      }
      if (!mounted) return;
      final shouldUpload = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10nCtx.subjectCreatedSuccessfully),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              if (emptyNote != null) Text(emptyNote),
              Text(l10nCtx.uploadPrompt(subjectName)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10nCtx.noThanks),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10nCtx.uploadMaterial),
            ),
          ],
        ),
      );

      if (mounted) {
        final navigator = Navigator.of(context);
        navigator.pop(true);
        if (shouldUpload == true) {
          navigator.pushNamed(
            AppRoutes.upload,
            arguments: subject.id,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        _logger.w('Save subject failed', e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorSavingSubject(l10n.somethingWentWrong))),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<_TopicsCreatedChoice> _showTopicsCreatedDialog(BuildContext context, AppLocalizations l10n, List<SeedTopic> topics) async {
    final choice = await showDialog<_TopicsCreatedChoice>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.auto_awesome, color: Theme.of(context).colorScheme.primary, size: 24),
            const SizedBox(width: 8),
            Expanded(child: Text(l10n.topicsCreatedTitle)),
          ],
        ),
        content: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.topicsCreatedDescription),
              const SizedBox(height: 16),
              ...topics.map((topic) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.folder, size: 18, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(topic.title, style: const TextStyle(fontWeight: AppWeight.title)),
                          if (topic.subtopics.isNotEmpty)
                            Text(
                              l10n.topicSubtopicsCount(topic.subtopics.length),
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              )),
              const SizedBox(height: 12),
              Text(
                l10n.curriculumBasedTopics,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontStyle: FontStyle.italic,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _TopicsCreatedChoice.ok),
            child: Text(l10n.ok),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, _TopicsCreatedChoice.review),
            child: Text(l10n.reviewAndEdit),
          ),
        ],
      ),
    );
    return choice ?? _TopicsCreatedChoice.ok;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: N77Head(widget.isEditing ? l10n.editSubject : l10n.addSubject),
        actions: [
          if (_isLoading)
            Semantics(
              label: l10n.loading,
              liveRegion: true,
              child: ResponsiveUtils.loaderInTouchTarget(),
            )
          else
            Semantics(
              label: l10n.save,
              button: true,
              child: TextButton(
                onPressed: _saveSubject,
                child: Text(l10n.save),
              ),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: ResponsiveUtils.screenPadding(context),
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SubjectFormFields(
              formKey: _formKey,
              nameController: _nameController,
              codeController: _codeController,
              teacherController: _teacherController,
              syllabusController: _syllabusController,
              descriptionController: _descriptionController,
            ),
            const SizedBox(height: 24),
            SubjectColorSelector(
              selectedColor: _selectedColor,
              onColorSelected: (color) {
                setState(() => _selectedColor = color);
              },
            ),
          ],
        ),
      ),
    );
  }
}
