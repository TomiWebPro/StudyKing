// ignore_for_file: discarded_futures, unawaited_futures
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/widgets.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';

class TopicListScreen extends ConsumerStatefulWidget {
  const TopicListScreen({super.key});

  @override
  ConsumerState<TopicListScreen> createState() => _TopicListScreenState();
}

class _TopicListScreenState extends ConsumerState<TopicListScreen> {
  static final Logger _logger = const Logger('TopicListScreen');
  // null while loading; a failure stays a failure instead of collapsing
  // into an empty list (the shared ResultStateView keeps them apart).
  Result<List<Topic>>? _topicsResult;

  @override
  void initState() {
    super.initState();
    _loadTopics();
  }

  Future<void> _loadTopics() async {
    // First run comes from initState with the field already null; on a
    // retry drop back to the loading state so progress is visible.
    if (_topicsResult != null) {
      setState(() => _topicsResult = null);
    }
    try {
      final repo = ref.read(topicRepositoryProvider);
      final topicsResult = await repo.getAll();
      if (topicsResult.isFailure) {
        _logger.w('Failed to load topics: ${topicsResult.error}');
      }
      if (!mounted) return;
      setState(() => _topicsResult = topicsResult);
    } catch (e) {
      _logger.w('Failed to load topics', e);
      if (!mounted) return;
      setState(() => _topicsResult = Result.failure(e.toString()));
    }
  }

  Future<void> _retryLoadTopics() => _loadTopics();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: N77Head(
          l10n.topics,
          fact: switch (_topicsResult?.data) {
            final topics? => l10n.topicCount(topics.length),
            null => null,
          },
        ),
      ),
      body: ResultStateView<List<Topic>>(
        result: _topicsResult,
        isEmpty: (topics) => topics.isEmpty,
        errorTitle: l10n.topicsLoadFailed,
        onRetry: _retryLoadTopics,
        emptyBuilder: () => EmptyStateWidget(
          icon: Icons.folder_off,
          title: l10n.noTopicsYetAddSome,
          actionLabel: l10n.addTopic,
          onAction: () =>
              Navigator.pushNamed(context, AppRoutes.subjectSelection),
        ),
        dataBuilder: (topics) => ListView.builder(
          padding: ResponsiveUtils.listPadding(context),
          itemCount: topics.length,
          itemBuilder: (context, index) {
            final t = topics[index];
            return Semantics(
              label:
                  '${l10n.topicTitleLabel}: ${t.title}, ${l10n.topicDescriptionLabel}: ${t.description}',
              button: true,
              child: Card(
                margin: EdgeInsets.only(
                  bottom: ResponsiveUtils.verticalSpacing(context) * 0.75,
                ),
                child: ListTile(
                  leading: Icon(
                    Icons.folder,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  title: Text(t.title),
                  subtitle: Text(t.description),
                  trailing: DirectionalChevron(),
                  onTap: () => Navigator.pushNamed(
                    context,
                    AppRoutes.lessonList,
                    arguments: LessonListArgs(
                      topicId: t.id,
                      topicTitle: t.title,
                      subjectId: t.subjectId,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
