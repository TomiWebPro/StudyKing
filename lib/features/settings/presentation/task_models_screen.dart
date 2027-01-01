import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/shared_providers.dart'
    show llmProviderProvider, settingsProvider;
import 'package:studyking/core/services/llm/model_router.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Opens the model list. The given callback stores the choice and returns
/// whether that worked; the list stays open when it did not.
typedef ModelPicker =
    Future<void> Function(
      String currentModel,
      Future<bool> Function(String modelId) onModelSelected,
    );

/// Lets the student choose a cheaper or stronger model for single kinds of AI
/// work (#1072). A task without a choice follows the router's default.
class TaskModelsScreen extends ConsumerWidget {
  const TaskModelsScreen({super.key, required this.pickModel});

  final ModelPicker pickModel;

  static final Logger _logger = const Logger('TaskModelsScreen');

  /// Stores [modelId] for [task] and, once stored, uses it.
  Future<bool> _choose(
    BuildContext context,
    WidgetRef ref,
    LlmTaskType task,
    String modelId,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final failureText = AppLocalizations.of(context)!.somethingWentWrong;
    final provider = ref.read(llmProviderProvider);
    final active = ref.read(taskModelConfigProvider.notifier);
    final next = active.state
        .forProvider(provider)
        .withModel(task, modelId)
        .copyWith(providerName: provider.name);
    final saved = await ref
        .read(settingsProvider.notifier)
        .updateSettings(SettingsUpdate(taskModelConfig: next));
    if (saved.isFailure) {
      _logger.w('Could not store the model of a task', saved.error);
      messenger.showSnackBar(SnackBar(content: Text(failureText)));
      return false;
    }
    active.state = next;
    return true;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final router = ref.watch(modelRouterProvider);
    return Scaffold(
      appBar: ScreenAppBar(
        toolbarHeight: ScreenAppBar.heightFor(context),
        maxWidth: ResponsiveUtils.formMaxWidth,
        title: N77Head(l10n.taskModels),
      ),
      body: ListView(
        padding: ResponsiveUtils.centeredPadding(
          context,
          ResponsiveUtils.listPadding(context),
          ResponsiveUtils.formMaxWidth,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              l10n.taskModelsHint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final task in LlmTaskType.values)
            _TaskRow(
              label: _label(task, l10n),
              icon: _icon(task),
              chosen: router.config.modelFor(task),
              used: router
                  .tryResolve(task)
                  .when(
                    success: (modelId) => modelId,
                    failure: (_) => l10n.selectModelFromApi,
                  ),
              onPick: () => pickModel(
                router.config.modelFor(task),
                (modelId) => _choose(context, ref, task, modelId),
              ),
              onReset: () => _choose(context, ref, task, ''),
            ),
        ],
      ),
    );
  }

  static String _label(LlmTaskType task, AppLocalizations l10n) =>
      switch (task) {
        LlmTaskType.tutor => l10n.taskModelTutor,
        LlmTaskType.mentor => l10n.taskModelMentor,
        LlmTaskType.classification => l10n.taskModelClassification,
        LlmTaskType.generation => l10n.taskModelGeneration,
        LlmTaskType.summarization => l10n.taskModelSummarization,
        LlmTaskType.evaluation => l10n.taskModelEvaluation,
        LlmTaskType.transcription => l10n.taskModelTranscription,
        LlmTaskType.background => l10n.taskModelBackground,
      };

  static IconData _icon(LlmTaskType task) => switch (task) {
    LlmTaskType.tutor => Icons.school,
    LlmTaskType.mentor => Icons.psychology,
    LlmTaskType.classification => Icons.category,
    LlmTaskType.generation => Icons.auto_awesome,
    LlmTaskType.summarization => Icons.short_text,
    LlmTaskType.evaluation => Icons.grading,
    LlmTaskType.transcription => Icons.image_search,
    LlmTaskType.background => Icons.bedtime,
  };
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({
    required this.label,
    required this.icon,
    required this.chosen,
    required this.used,
    required this.onPick,
    required this.onReset,
  });

  final String label;
  final IconData icon;

  /// The student's choice, or empty.
  final String chosen;

  /// What the router really uses: a model that cannot read images is replaced
  /// for reading pictures.
  final String used;
  final VoidCallback onPick;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final status = chosen.isEmpty
        ? l10n.taskModelDefault(used)
        : chosen == used
        ? chosen
        : l10n.taskModelReplaced(chosen, used);
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      subtitle: Text(status),
      onTap: onPick,
      trailing: chosen.isEmpty
          ? null
          : IconButton(
              icon: const Icon(Icons.restart_alt),
              tooltip: l10n.taskModelReset(label),
              onPressed: onReset,
            ),
    );
  }
}
