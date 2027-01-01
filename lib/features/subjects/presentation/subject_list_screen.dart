import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:intl/intl.dart' show DateFormat;
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_revision_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/widgets/widgets.dart';

class SubjectListScreen extends ConsumerStatefulWidget {
  const SubjectListScreen({super.key});

  @override
  ConsumerState<SubjectListScreen> createState() => _SubjectListScreenState();
}

class _SubjectListScreenState extends ConsumerState<SubjectListScreen> {
  static final Logger _logger = const Logger('SubjectListScreen');

  SubjectRepository? _repository;
  Future<List<Subject>>? _subjectsFuture;

  /// The subject read is cached per repository instance: a plain rebuild
  /// (locale/theme change, session counts resolving, ...) must not start
  /// another Hive read and flash the FutureBuilder back to loading. A new
  /// repository (pull-to-refresh invalidates the provider) or a change made
  /// to a subject anywhere starts a fresh read (#2250).
  Future<List<Subject>> _subjectsFutureFor(SubjectRepository repository) {
    if (!identical(_repository, repository) || _subjectsFuture == null) {
      _repository = repository;
      _subjectsFuture = repository.getAll().then((result) {
        if (result.isFailure || result.data == null) {
          throw StateError(result.error ?? 'Failed to load subjects');
        }
        return result.data!;
      });
    }
    return _subjectsFuture!;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final subjectsAsync = ref.watch(subjectsRepositoryProvider);
    final sessionCountsAsync = ref.watch(subjectSessionCountsProvider);
    ref.listen(subjectsRevisionProvider, (_, _) {
      setState(() => _subjectsFuture = null);
    });

    return Scaffold(
      appBar: ScreenAppBar(
        toolbarHeight: ScreenAppBar.heightFor(context),
        title: N77Head(l10n.mySubjects, fact: _fact(l10n)),
        actions: [
          Semantics(
            label: l10n.topics,
            child: IconButton(
              icon: const Icon(Icons.topic),
              tooltip: l10n.topics,
              onPressed: () {
                Navigator.pushNamed(context, AppRoutes.topicList);
              },
            ),
          ),
          Semantics(
            label: l10n.addSubject,
            child: IconButton(
              icon: const Icon(Icons.add),
              tooltip: l10n.addSubject,
              onPressed: () {
                Navigator.pushNamed(context, AppRoutes.subjectSelection);
              },
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(subjectsRepositoryProvider);
        },
        child: subjectsAsync.when(
          data: (repository) => _buildSubjectList(
            context,
            repository,
            sessionCountsAsync,
          ),
          loading: () => const Center(child: LoadingIndicator()),
          error: (error, stack) {
            _logger.w('Error loading subjects', error, stack);
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: ErrorRetryWidget(
                  message: l10n.somethingWentWrong,
                  retryLabel: l10n.retry,
                  onRetry: () => ref.invalidate(subjectsRepositoryProvider),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSubjectList(
    BuildContext context,
    SubjectRepository repository,
    AsyncValue<Map<String, int>> sessionCountsAsync,
  ) {
    final l10n = AppLocalizations.of(context)!;
    return FutureBuilder<List<Subject>>(
      future: _subjectsFutureFor(repository),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingIndicator();
        }

        if (snapshot.hasError) {
          _logger.w('Error in subject list builder', snapshot.error);
          return ErrorRetryWidget(
            message: l10n.somethingWentWrong,
            retryLabel: l10n.retry,
            onRetry: () => ref.invalidate(subjectsRepositoryProvider),
          );
        }

        final subjects = snapshot.data ?? [];

        if (subjects.isEmpty) {
          return EmptyStateWidget(
            icon: Icons.school_outlined,
            title: l10n.noSubjectsYet,
            subtitle: l10n.addFirstSubject,
            actionLabel: l10n.addSubject,
            onAction: () =>
                Navigator.pushNamed(context, AppRoutes.subjectSelection),
          );
        }

        // Asked for out here: what an entry reads from the context of the lazy
        // list is not read again when the light changes.
        final archive = R99Style.maybeOf(context);
        final city = N77Style.maybeOf(context);
        if (city != null) {
          return _keys(context, city, subjects, sessionCountsAsync);
        }
        return ListView.builder(
          padding: ResponsiveUtils.listPadding(context),
          itemCount: subjects.length,
          itemBuilder: (_, index) {
            final subject = subjects[index];
            if (archive == null) {
              return _buildSubjectCard(context, subject, sessionCountsAsync);
            }
            return _buildSubjectEntry(
              context,
              archive,
              index + 1,
              subject,
              sessionCountsAsync,
            );
          },
        );
      },
    );
  }

  void _openSubject(BuildContext context, Subject subject) =>
      Navigator.pushNamed(
        context,
        AppRoutes.subjectDetail,
        arguments: subject,
      );

  /// The subject as a volume in the catalogue.
  Widget _buildSubjectEntry(
    BuildContext context,
    R99Style style,
    int order,
    Subject subject,
    AsyncValue<Map<String, int>> sessionCountsAsync,
  ) {
    final wide = MediaQuery.sizeOf(context).width >= 560;
    final count = _sessionCount(context, subject, sessionCountsAsync);
    final code = subject.code;
    return Semantics(
      label: subject.name,
      button: true,
      child: R99LedgerRow(
        style: style,
        order: order,
        cloth: ColorUtils.stringToColor(subject.color),
        volume: subject.id,
        title: subject.name,
        subtitle: code == null && wide
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [if (code != null) Text(code), if (!wide) count],
              ),
        trailing: wide ? count : null,
        onTap: () => _openSubject(context, subject),
      ),
    );
  }

  /// How many there are and how much is due, as far as it is known.
  String? _fact(AppLocalizations l10n) {
    if (N77Style.maybeOf(context) == null) return null;
    final digests = ref.watch(subjectDigestProvider).value?.values;
    if (digests == null || digests.isEmpty) return null;
    final due = digests.fold(0, (sum, digest) => sum + digest.due);
    return [
      l10n.subjectsCount(digests.length),
      if (due > 0) l10n.dueQuestionsCount(due),
    ].join(' · ');
  }

  /// Plates in two columns, or keys below each other on a phone.
  Widget _keys(
    BuildContext context,
    N77Style style,
    List<Subject> subjects,
    AsyncValue<Map<String, int>> sessionCountsAsync,
  ) => LayoutBuilder(
    builder: (_, constraints) {
      final columns = constraints.maxWidth >= 620 ? 2 : 1;
      const gap = 12.0;
      return ListView.builder(
        padding: ResponsiveUtils.listPadding(context),
        itemCount: (subjects.length / columns).ceil(),
        itemBuilder: (_, row) {
          final first = row * columns;
          if (columns == 1) {
            return _buildSubjectKey(
              context,
              style,
              subjects[first],
              sessionCountsAsync,
            );
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: gap),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: gap,
                children: [
                  for (var i = first; i < first + columns; i++)
                    Expanded(
                      child: i < subjects.length
                          ? _buildSubjectPlate(
                              context,
                              style,
                              subjects[i],
                              sessionCountsAsync,
                            )
                          : const SizedBox(),
                    ),
                ],
              ),
            ),
          );
        },
      );
    },
  );

  /// The subject as a plate: its mark, its name, and what there is of it.
  Widget _buildSubjectPlate(
    BuildContext context,
    N77Style style,
    Subject subject,
    AsyncValue<Map<String, int>> sessionCountsAsync,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final soft = text.bodySmall?.copyWith(color: style.textSoft);
    final digest = ref.watch(subjectDigestProvider);
    final known = digest.value?[subject.id];
    final failed = digest.hasError ? l10n.somethingWentWrong : '…';
    return Semantics(
      label: subject.name,
      button: true,
      child: Card(
        child: InkWell(
          onTap: () => _openSubject(context, subject),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 260),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                spacing: 18,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      N77Tile(
                        style: style,
                        icon: subject.icon,
                        size: 48,
                        color: style.inkOf(
                          ColorUtils.stringToColor(subject.color),
                        ),
                      ),
                      const Spacer(),
                      const DirectionalChevron(size: 20),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Text(subject.name, style: text.headlineMedium),
                      Wrap(
                        spacing: 16,
                        runSpacing: 4,
                        children: [
                          if (subject.code case final code?)
                            Text(code, style: soft),
                          _sessionCount(context, subject, sessionCountsAsync),
                        ],
                      ),
                    ],
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: style.line)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 12,
                        children: [
                          for (final (flex, label, value) in [
                            (
                              3,
                              l10n.topics,
                              formatCompactNumber(
                                subject.topicIds.length,
                                l10n.localeName,
                              ),
                            ),
                            (
                              3,
                              l10n.subjectDue,
                              known == null
                                  ? failed
                                  : formatCompactNumber(
                                      known.due,
                                      l10n.localeName,
                                    ),
                            ),
                            (
                              5,
                              l10n.subjectLastStudied,
                              known == null
                                  ? failed
                                  : known.last == null
                                  ? '–'
                                  : _day(known.last!, l10n),
                            ),
                          ])
                            Expanded(
                              flex: flex,
                              child: N77Figure(
                                style: style,
                                label: label,
                                value: value,
                                framed: false,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Without the year, which a figure on a plate has no room for.
  static String _day(DateTime time, AppLocalizations l10n) =>
      DateTime.now().dateOnly.difference(time.dateOnly).inDays < 2
      ? formatDate(time, l10n: l10n)
      : DateFormat.MMMd(l10n.localeName).format(time);

  /// The subject as a key with its own colour on it.
  Widget _buildSubjectKey(
    BuildContext context,
    N77Style style,
    Subject subject,
    AsyncValue<Map<String, int>> sessionCountsAsync,
  ) {
    final wide = MediaQuery.sizeOf(context).width >= 560;
    final count = _sessionCount(context, subject, sessionCountsAsync);
    final code = subject.code;
    final l10n = AppLocalizations.of(context)!;
    final due = ref.watch(subjectDigestProvider).value?[subject.id]?.due ?? 0;
    // Large text leaves no room for the figure beside the name.
    final below = !wide && MediaQuery.textScalerOf(context).scale(16) > 24;
    return Semantics(
      label: subject.name,
      button: true,
      child: N77Row(
        style: style,
        leading: N77Tile(
          style: style,
          icon: subject.icon,
          size: 48,
          color: style.inkOf(ColorUtils.stringToColor(subject.color)),
        ),
        title: subject.name,
        subtitle: code == null && wide
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (code != null) Text(code),
                  if (!wide) count,
                  if (below && due > 0)
                    Text(
                      l10n.dueQuestionsCount(due),
                      style: TextStyle(color: style.signalText),
                    ),
                ],
              ),
        trailing: wide
            ? count
            : due > 0 && !below
            ? N77Count(style: style, value: l10n.dueQuestionsCount(due))
            : null,
        onTap: () => _openSubject(context, subject),
      ),
    );
  }

  Widget _sessionCount(
    BuildContext context,
    Subject subject,
    AsyncValue<Map<String, int>> sessionCountsAsync,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final style = TextStyle(
      fontSize: 12,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return sessionCountsAsync.when(
      skipLoadingOnRefresh: true,
      data: (counts) {
        final count = counts[subject.id];
        // A missing count means the read failed; never present it as
        // "0 sessions".
        final label = count == null
            ? l10n.somethingWentWrong
            : count > 0
            ? l10n.sessionsCount(count)
            : hasRoomBehind(context)
            ? l10n.noSessionsYet
            : l10n.practiceSessions;
        return Text(label, style: style);
      },
      loading: () => Text(
        '…',
        key: ValueKey('session-count-loading-${subject.id}'),
        style: style,
      ),
      error: (error, stack) {
        _logger.w(
          'Error loading session count for subject ${subject.id}',
          error,
          stack,
        );
        return Text(l10n.somethingWentWrong, style: style);
      },
    );
  }

  Widget _buildSubjectCard(
    BuildContext context,
    Subject subject,
    AsyncValue<Map<String, int>> sessionCountsAsync,
  ) {
    return Semantics(
      label: subject.name,
      button: true,
      child: Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: FocusRing(
          borderRadius: AppRadius.circularMd,
          child: InkWell(
            focusColor: Colors.transparent,
            onTap: () => _openSubject(context, subject),
            borderRadius: AppRadius.circularMd,
          child: Container(
            padding: ResponsiveUtils.cardPadding(context),
            decoration: BoxDecoration(
              borderRadius: AppRadius.circularMd,
              border: Border.all(color: Colors.transparent),
            ),
            child: Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: ColorUtils.stringToColor(subject.color),
                    borderRadius: AppRadius.circularMd,
                  ),
                  child: Icon(
                    subject.icon,
                    color: ColorUtils.contrastingTextColor(
                      ColorUtils.stringToColor(subject.color),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        subject.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (subject.code != null)
                        Text(
                          subject.code!,
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(Icons.timer, size: 14),
                          const SizedBox(width: 4),
                          Flexible(
                            child: _sessionCount(
                              context,
                              subject,
                              sessionCountsAsync,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                DirectionalChevron(size: 16),
              ],
            ),
          ),
          ),
        ),
      ),
    );
  }
}
