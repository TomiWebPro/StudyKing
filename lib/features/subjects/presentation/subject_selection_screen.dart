import 'package:studyking/core/providers/secure_api_key_provider.dart';
import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/features/subjects/data/curriculum_seed_data.dart';
import 'package:studyking/features/subjects/data/seed_topic_creator.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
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

  /// Removes every topic/subtopic created for [subjectId] so a failed save
  /// leaves no orphaned seed data behind.
  Future<void> _deleteSeedTopics(
      TopicRepository topicRepo, String subjectId) async {
    final existing = await topicRepo.getBySubject(subjectId);
    if (existing.isFailure) {
      _logger.w(
          'Failed to roll back seed topics for $subjectId', existing.error);
      return;
    }
    for (final topic in existing.data ?? const []) {
      final deleted = await topicRepo.delete(topic.id);
      if (deleted.isFailure) {
        _logger.w(
            'Failed to delete seed topic ${topic.id} during rollback',
            deleted.error);
      }
    }
  }

  void _showSaveError(String step, String? error) {
    _logger.w(step, error);
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.errorSavingSubject(l10n.somethingWentWrong))),
    );
  }

  Future<void> _saveSubject() async {
    final l10n = AppLocalizations.of(context)!;
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final subject = Subject(
        id: widget.isEditing
            ? widget.editingSubject!.id
            : IdGenerator.generate('subject'),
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
      );

      final repo = await ref.read(subjectsRepositoryProvider.future);

      // Seed the topics BEFORE creating the subject and attach their IDs in
      // the subject's single create write: a seed failure must never leave a
      // saved subject behind (a retry would create a duplicate) nor topics
      // unlinked from it.
      final seedEntry = !widget.isEditing
          ? findSeedEntry(_nameController.text.trim())
          : null;
      TopicRepository? topicRepo;
      var seedTopicIds = const <String>[];
      if (seedEntry != null && mounted) {
        try {
          if (!Hive.isBoxOpen(HiveBoxNames.topics)) {
            _logger.w('Skipping seed topic creation: topics box not open', null);
            throw Exception('Hive topics box not open');
          }
          final seedRepo = ref.read(topicRepositoryProvider);
          topicRepo = seedRepo;
          await seedRepo.init();
          final createdTopicsResult =
              await createSeedTopics(seedRepo, subject.id, seedEntry);
          if (createdTopicsResult.isFailure) {
            await _deleteSeedTopics(seedRepo, subject.id);
            _showSaveError(
                'Failed to auto-create seed topics', createdTopicsResult.error);
            return;
          }
          seedTopicIds = createdTopicsResult.data ?? const [];
        } catch (e) {
          _logger.w('Failed to auto-create seed topics', e);
          if (topicRepo != null) {
            await _deleteSeedTopics(topicRepo, subject.id);
          }
          topicRepo = null;
        }
      }

      final subjectToCreate = seedTopicIds.isEmpty
          ? subject
          : subject.copyWith(topicIds: seedTopicIds);
      final createResult = await repo.create(subjectToCreate);
      if (createResult.isFailure) {
        if (topicRepo != null) {
          await _deleteSeedTopics(topicRepo, subject.id);
        }
        _showSaveError('Failed to save subject', createResult.error);
        return;
      }

      if (seedEntry != null && seedTopicIds.isNotEmpty && mounted) {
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
            arguments: Subject(id: subject.id, name: subject.name),
          );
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
      final hasApiKey = key.data?.isNotEmpty ?? false;

      if (!hasApiKey) {
        if (!mounted) return;
        final goToConfig = await showDialog<bool>(
          context: context,
          builder: (ctx2) => AlertDialog(
            title: Text(l10nCtx.apiKeyRequiredForUploadTitle),
            content: Text(l10nCtx.apiKeyRequiredForUpload),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx2, false),
                child: Text(l10nCtx.maybeLater),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx2, true),
                child: Text(l10nCtx.configureApiKey),
              ),
            ],
          ),
        );

        if (mounted) {
          final navigator = Navigator.of(context);
          navigator.pop(true);
          if (goToConfig == true) {
            navigator.pushNamed(AppRoutes.apiConfig);
          }
        }
        return;
      }

      if (!mounted) return;
      final shouldUpload = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10nCtx.subjectCreatedSuccessfully),
          content: Text(l10nCtx.uploadPrompt(subjectName)),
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
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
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
        title: Text(widget.isEditing ? l10n.editSubject : l10n.addSubject),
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
