import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/handlers.dart';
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
  List<Topic> _topics = [];
  bool _isLoading = true;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _loadTopics();
  }

  Future<void> _loadTopics() async {
    if (_loadFailed) {
      setState(() {
        _loadFailed = false;
        _isLoading = true;
      });
    }
    try {
      final repo = ref.read(topicRepositoryProvider);
      final topicsResult = await repo.getAll();
      if (!mounted) return;
      // A failed read is not an empty box: never render it as the
      // "No topics yet" empty state (#2539).
      if (topicsResult.isFailure) {
        _logger.w('Failed to load topics', topicsResult.error);
        setState(() {
          _loadFailed = true;
          _isLoading = false;
        });
        return;
      }
      setState(() {
        _topics = topicsResult.data ?? [];
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        AppErrorHandler.handleError(
          context,
          e,
          'Topic Load',
          retry: true,
          retryCallback: _retryLoadTopics,
        );
      }
    }
  }

  Future<void> _retryLoadTopics() => _loadTopics();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.topics)),
        body: const LoadingIndicator(),
      );
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.topics)),
        body: ErrorRetryWidget(
          title: l10n.somethingWentWrong,
          onRetry: _loadTopics,
        ),
      );
    }
    if (_topics.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.topics)),
        body: EmptyStateWidget(
          icon: Icons.folder_off,
          title: l10n.noTopicsYetAddSome,
          actionLabel: l10n.addTopic,
          onAction: () =>
              Navigator.pushNamed(context, AppRoutes.subjectSelection),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l10n.topics)),
      body: ListView.builder(
        padding: ResponsiveUtils.listPadding(context),
        itemCount: _topics.length,
        itemBuilder: (context, index) {
          final t = _topics[index];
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
    );
  }
}
