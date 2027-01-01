// Registry tying every shared widget in `lib/core/widgets/` to the isolated
// golden fixture that renders it (issue #281).
//
// The shared-widget golden suite (`test/core/widgets/shared_widgets_golden_test.dart`)
// used to be an ad-hoc list of fixtures: a new file under `lib/core/widgets/`
// could ship without any isolated golden and nothing failed. This registry is
// the single source of truth: every file on disk must be either covered by an
// entry here or explicitly exempted with a documented reason for being
// non-renderable. The completeness test in
// `test/core/widgets/widget_golden_registry_test.dart` enforces both
// directions (no unregistered file, no stale entry).
//
// Model: `test/helpers/screen_golden_registry.dart` for the screen matrix and
// `scripts/check_screen_goldens.sh` for the deterministic render gate.

import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/shared_providers.dart';
import 'package:studyking/core/widgets/settings_load_error_banner.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/study_chart.dart';
import 'package:studyking/core/services/live_voice.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/widgets/animated_bar_chart.dart';
import 'package:studyking/core/widgets/app_messenger.dart';
import 'package:studyking/core/widgets/chart_legend.dart';
import 'package:studyking/core/widgets/conversation_input.dart';
import 'package:studyking/core/widgets/dialog_utils.dart';
import 'package:studyking/core/widgets/empty_state_widget.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/widgets/focus_ring.dart';
import 'package:studyking/core/widgets/gradient_container.dart';
import 'package:studyking/core/widgets/live_voice_dialog.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/widgets/loading_screen.dart';
import 'package:studyking/core/widgets/mermaid_diagram.dart';
import 'package:studyking/core/widgets/metric_card.dart';
import 'package:studyking/core/widgets/not_found_screen.dart';
import 'package:studyking/core/widgets/practice_performance_card.dart';
import 'package:studyking/core/widgets/result_state_view.dart';
import 'package:studyking/core/widgets/restart_required_screen.dart';
import 'package:studyking/core/widgets/responsive_dialog_shell.dart';
import 'package:studyking/core/widgets/rich_content_renderer.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/widgets/sheet_header.dart';
import 'package:studyking/core/widgets/shimmer_widget.dart';
import 'package:studyking/core/widgets/snackbar_utils.dart';
import 'package:studyking/core/widgets/source_filter_chip.dart';
import 'package:studyking/core/widgets/splash_screen.dart';
import 'package:studyking/core/widgets/stat_tile.dart';
import 'package:studyking/core/widgets/status_badge.dart';
import 'package:studyking/core/widgets/status_icon.dart';
import 'package:studyking/core/widgets/study_chart.dart';
import 'package:studyking/core/widgets/topic_dropdown.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_type.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import 'visual_goldens.dart';

/// One shared widget fixture in the isolated golden suite.
class WidgetGoldenEntry {
  const WidgetGoldenEntry({
    required this.name,
    required this.files,
    required this.height,
    required this.build,
    this.inset = true,
    this.assertTextScaleDiffers = true,
    this.kind = GoldenKind.widget,
  });

  /// Stable golden file prefix, e.g. `section_header`.
  final String name;

  /// `lib/core/widgets` files rendered by this fixture.
  final List<String> files;

  /// Phone/desktop viewport height for the fixture.
  final double height;

  /// Builds the widget for one locale.
  final Widget Function(BuildContext, AppLocalizations) build;

  /// Whether the fixture gets the suite's 16dp padding.
  final bool inset;

  /// When true the 2.0x render must differ from the 1.0x render. Only pure
  /// shape fixtures with no text may opt out.
  final bool assertTextScaleDiffers;

  /// Whether the fixture captures a [GoldenKind.widget] component or a
  /// [GoldenKind.screen] full-screen surface. Full-screen entries live in
  /// `test/goldens/screens/` even though they are registered here because
  /// they live in `lib/core/widgets/`.
  final GoldenKind kind;
}

/// Every isolated golden fixture in the shared-widget suite.
final List<WidgetGoldenEntry> widgetGoldenEntries = [
  WidgetGoldenEntry(
    name: 'settings_load_error_banner',
    files: ['settings_load_error_banner.dart'],
    height: 220,
    build: (context, l10n) => ProviderScope(
      overrides: [
        settingsLoadStateProvider.overrideWithValue(
          ValueNotifier(const SettingsLoadState.failed('unavailable')),
        ),
      ],
      child: const SettingsLoadErrorBanner(),
    ),
  ),
  WidgetGoldenEntry(
    name: 'restart_required_screen',
    files: ['restart_required_screen.dart'],
    height: 800,
    inset: false,
    kind: GoldenKind.screen,
    build: (context, l10n) => RestartRequiredScreen(onExit: () {}),
  ),
  WidgetGoldenEntry(
    name: 'mermaid_pie',
    files: ['mermaid_diagram.dart'],
    height: 430,
    build: (context, l10n) => const MermaidDiagram(
      spec:
          'pie title Study time\n"Math" : 40\n"Science" : 30\n'
          '"Languages" : 20\n"History" : 10',
    ),
  ),
  WidgetGoldenEntry(
    name: 'section_header',
    files: ['section_header.dart'],
    // Tall enough for the wrapped heading + trailing action at 2.0x in both
    // locales; 112dp clipped the es title after its first line (#281 gate).
    height: 240,
    build: (context, l10n) => SectionHeader(
      icon: Icons.school_outlined,
      title: l10n.upcomingLessons,
      trailing: TextButton(onPressed: () {}, child: Text(l10n.viewAll)),
    ),
  ),
  WidgetGoldenEntry(
    name: 'sheet_header',
    files: ['sheet_header.dart'],
    height: 160,
    build: (context, l10n) => SheetHeader(title: l10n.weakAreas),
  ),
  WidgetGoldenEntry(
    name: 'status_badge',
    files: ['status_badge.dart'],
    height: 100,
    build: (context, l10n) => Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        StatusBadge(label: l10n.inProgress),
        StatusBadge(
          label: l10n.completed,
          icon: Icons.check,
          outlined: true,
          emphasis: true,
        ),
      ],
    ),
  ),
  WidgetGoldenEntry(
    name: 'error_retry_widget',
    files: ['error_retry_widget.dart'],
    height: 480,
    build: (context, l10n) =>
        ErrorRetryWidget(message: l10n.lessonsLoadFailed, onRetry: () {}),
  ),
  WidgetGoldenEntry(
    name: 'error_retry_widget_secondary',
    files: ['error_retry_widget.dart'],
    height: 560,
    build: (context, l10n) => ErrorRetryWidget(
      message: l10n.lessonsLoadFailed,
      onRetry: () {},
      secondaryAction: OutlinedButton(
        onPressed: () {},
        child: Text(l10n.settings),
      ),
    ),
  ),
  WidgetGoldenEntry(
    name: 'error_retry_widget_retrying',
    files: ['error_retry_widget.dart'],
    height: 480,
    build: (context, l10n) => ErrorRetryWidget(
      message: l10n.lessonsLoadFailed,
      onRetry: () {},
      retrying: true,
    ),
  ),
  WidgetGoldenEntry(
    name: 'empty_state_widget',
    files: ['empty_state_widget.dart'],
    height: 540,
    build: (context, l10n) => EmptyStateWidget(
      icon: Icons.school_outlined,
      title: l10n.noLessonsYet,
      subtitle: l10n.startLearningByCreatingTopics,
      actionLabel: l10n.addTopic,
      actionIcon: Icons.add,
      onAction: () {},
    ),
  ),
  WidgetGoldenEntry(
    name: 'loading_indicator',
    files: ['loading_indicator.dart'],
    height: 160,
    build: (context, l10n) => LoadingIndicator(message: l10n.loading),
  ),
  WidgetGoldenEntry(
    name: 'card_list_skeleton',
    files: ['loading_indicator.dart'],
    height: 320,
    // Pure shimmer boxes with no text: identical at every text scale by
    // design, so the scale-differs assertion does not apply.
    assertTextScaleDiffers: false,
    build: (context, l10n) => const TickerMode(
      enabled: false,
      child: CardListSkeleton(heights: [88, 88, 88]),
    ),
  ),
  WidgetGoldenEntry(
    name: 'loading_screen',
    files: ['loading_screen.dart'],
    height: 180,
    build: (context, l10n) => const LoadingScreen(),
  ),
  WidgetGoldenEntry(
    name: 'chart_legend',
    files: ['chart_legend.dart'],
    height: 150,
    build: (context, l10n) {
      final colors = Theme.of(context).colorScheme;
      return Wrap(
        spacing: 16,
        runSpacing: 8,
        children: [
          ChartLegendEntry(label: l10n.actual, color: colors.primary),
          ChartLegendEntry(
            label: l10n.planned,
            color: colors.secondary,
            outlined: true,
          ),
          ChartLegendEntry.compact(
            label: l10n.practice,
            color: colors.tertiary,
          ),
        ],
      );
    },
  ),
  WidgetGoldenEntry(
    name: 'chart_legend_ramp',
    files: ['chart_legend.dart'],
    height: 110,
    build: (context, l10n) {
      final colors = Theme.of(context).colorScheme;
      return ChartLegendRamp(
        lowLabel: l10n.heatLess,
        highLabel: l10n.heatMore,
        colors: [
          colors.surface,
          for (final strength in [.25, .5, .75, 1.0])
            Color.lerp(colors.surface, colors.primary, strength)!,
        ],
        cellSize: 14,
      );
    },
  ),
  WidgetGoldenEntry(
    name: 'conversation_input',
    files: ['conversation_input.dart'],
    height: 180,
    inset: false,
    build: (context, l10n) => const _ComposerFixture(),
  ),
  WidgetGoldenEntry(
    name: 'study_chart',
    files: ['study_chart.dart'],
    height: 620,
    build: (context, l10n) => StudyChart(
      data: StudyChartData.parse(PlotKind.line, l10n.weeklyActivity, [
        [l10n.sessionsLabel, l10n.actual, l10n.planned],
        ['1', '1.5', '2'],
        ['2', '3', '2.5'],
        ['3', '2.5', '4'],
      ])!,
    ),
  ),
  WidgetGoldenEntry(
    name: 'animated_bar_chart',
    files: ['animated_bar_chart.dart'],
    height: 304,
    build: (context, l10n) => AnimatedBarChart(
      data: const {'1': 5, '2': 0, '3': 2, '4': 8},
      gapWeeks: const {'2'},
      yAxisLabel: l10n.sessionsLabel,
      reduceMotion: true,
    ),
  ),
  WidgetGoldenEntry(
    name: 'metric_card',
    files: ['metric_card.dart'],
    height: 208,
    build: (context, l10n) => MetricCard(
      icon: Icons.track_changes,
      value: formatPercent(87.5, l10n.localeName, maxFractionDigits: 1),
      label: l10n.accuracy,
      accent: Theme.of(context).colorScheme.primary,
    ),
  ),
  WidgetGoldenEntry(
    name: 'stat_tile',
    files: ['stat_tile.dart'],
    height: 180,
    build: (context, l10n) => StatTile(
      icon: Icons.schedule,
      label: l10n.studyTime,
      value: l10n.hoursAbbreviation(formatHours(5400, l10n.localeName)),
    ),
  ),
  WidgetGoldenEntry(
    name: 'gradient_container',
    files: ['gradient_container.dart'],
    height: 130,
    build: (context, l10n) => GradientContainer(
      accent: Theme.of(context).colorScheme.primary,
      padding: const EdgeInsets.all(16),
      child: Text(l10n.studyTime),
    ),
  ),
  WidgetGoldenEntry(
    name: 'row_leading',
    files: ['row_leading.dart'],
    height: 120,
    // Icons only - Icon sizes are fixed dp and do not follow text scale.
    assertTextScaleDiffers: false,
    build: (context, l10n) {
      final colors = Theme.of(context).colorScheme;
      return Row(
        spacing: 12,
        children: [
          RowLeading.icon(Icons.description_outlined),
          RowLeading.avatar(child: const Icon(Icons.person_outline)),
          RowLeading.tile(context, Icons.school_outlined, colors.primary),
          const DirectionalChevron(),
        ],
      );
    },
  ),
  WidgetGoldenEntry(
    name: 'screen_app_bar',
    files: ['screen_app_bar.dart'],
    height: 145,
    inset: false,
    build: (context, l10n) => ScreenAppBar(
      toolbarHeight: ScreenAppBar.heightFor(context),
      title: Text(l10n.upcomingLessons),
      commands: [
        AppBarAction(Icons.add, l10n.createNewLesson, () {}, primary: true),
        AppBarAction(Icons.settings, l10n.settings, () {}),
      ],
    ),
  ),
  WidgetGoldenEntry(
    name: 'practice_performance_card',
    files: ['practice_performance_card.dart'],
    height: 592,
    build: (context, l10n) => PracticePerformanceCard(
      session: FocusSession(
        id: 'practice-session',
        studentId: 'student',
        startTime: DateTime.utc(2025, 1, 15),
        durationMinutes: 30,
        questionsAnswered: 20,
        correctAnswers: 17,
        accuracy: .85,
        sessionType: FocusSessionType.spacedRepetition,
        topicBreakdown: {
          'algebra': TopicPerformance(
            topicId: 'algebra',
            correct: 7,
            total: 10,
            accuracyPercent: 70,
            masteryDelta: -.02,
          ),
        },
      ),
    ),
  ),
  WidgetGoldenEntry(
    name: 'destructive_confirmation_dialog',
    files: ['dialog_utils.dart'],
    height: 560,
    inset: false,
    build: (context, l10n) => _OverlayFixture((context) {
      // Fire-and-forget by design: the dialog is rendered for the golden; the
      // fixture never needs its dismissal result.
      unawaited(
        showConfirmationDialog(
          context,
          title: l10n.deleteSession,
          message: l10n.deleteSessionConfirmation,
          destructive: true,
        ),
      );
    }),
  ),
  WidgetGoldenEntry(
    name: 'shared_error_snackbar',
    files: ['snackbar_utils.dart'],
    height: 220,
    inset: false,
    build: (context, l10n) => _OverlayFixture(
      (context) => showErrorSnackBar(context, l10n.errorOccurred),
    ),
  ),
  WidgetGoldenEntry(
    name: 'shared_success_snackbar',
    files: ['snackbar_utils.dart'],
    height: 220,
    inset: false,
    build: (context, l10n) => _OverlayFixture(
      (context) => showSuccessSnackBar(context, l10n.sessionDeleted),
    ),
  ),
  WidgetGoldenEntry(
    name: 'shared_info_snackbar',
    files: ['snackbar_utils.dart'],
    height: 220,
    inset: false,
    build: (context, l10n) => _OverlayFixture(
      (context) => showInfoSnackBar(context, l10n.noActiveSession),
    ),
  ),
  WidgetGoldenEntry(
    name: 'mermaid_diagram',
    files: ['mermaid_diagram.dart'],
    height: 360,
    build: (context, l10n) =>
        const MermaidDiagram(spec: 'flowchart TD\nA[Start] --> B[End]'),
  ),
  WidgetGoldenEntry(
    name: 'not_found_screen',
    files: ['not_found_screen.dart'],
    // Tall enough for the whole column at 2.0x; 520dp overflowed by 5px.
    height: 700,
    inset: false,
    kind: GoldenKind.screen,
    build: (context, l10n) => const NotFoundScreen(),
  ),
  WidgetGoldenEntry(
    name: 'result_state_view',
    files: ['result_state_view.dart'],
    height: 320,
    build: (context, l10n) => ResultStateView<List<String>>(
      result: Result.success(const ['alpha', 'beta']),
      dataBuilder: (data) => Text(data.join(', ')),
      emptyBuilder: () => Text(l10n.noLessonsYet),
    ),
  ),
  WidgetGoldenEntry(
    name: 'rich_content_renderer',
    files: ['rich_content_renderer.dart'],
    height: 360,
    build: (context, l10n) => const RichContentRenderer(
      content: r'The energy is $E = mc^2$ exactly.',
    ),
  ),
  WidgetGoldenEntry(
    name: 'shimmer_widget',
    files: ['shimmer_widget.dart'],
    height: 120,
    // Pure shapes with no text - identical at every text scale by design.
    assertTextScaleDiffers: false,
    build: (context, l10n) => const TickerMode(
      enabled: false,
      child: ShimmerWidget(width: 240, height: 16),
    ),
  ),
  WidgetGoldenEntry(
    name: 'splash_screen',
    files: ['splash_screen.dart'],
    height: 700,
    inset: false,
    kind: GoldenKind.screen,
    build: (context, l10n) => const SplashScreen(),
  ),
  WidgetGoldenEntry(
    name: 'topic_dropdown',
    files: ['topic_dropdown.dart'],
    height: 180,
    build: (context, l10n) => TopicDropdown(
      topics: [
        Topic(
          id: 't1',
          subjectId: 's1',
          title: 'Algebra',
          description: '',
          syllabusText: '',
        ),
        Topic(
          id: 't2',
          subjectId: 's1',
          title: 'Geometry',
          description: '',
          syllabusText: '',
        ),
      ],
      subjectId: 's1',
      topicId: 't1',
      onChanged: (_) {},
    ),
  ),
  WidgetGoldenEntry(
    name: 'safe_dropdown',
    files: ['safe_dropdown.dart'],
    height: 140,
    build: (context, l10n) {
      final dropdown = safeDropdown<String>(
        items: [
          const DropdownMenuItem(value: 'algebra', child: Text('Algebra')),
          const DropdownMenuItem(value: 'geometry', child: Text('Geometry')),
          // Duplicate value: the first occurrence wins.
          const DropdownMenuItem(
            value: 'algebra',
            child: Text('Algebra (duplicate)'),
          ),
        ],
        // A stale/deleted id falls back to a still-present one; the rendered
        // dropdown never hits DropdownButton's "exactly one item" assertion.
        current: 'deleted-topic',
        fallback: 'geometry',
      );
      return DropdownButton<String>(
        value: dropdown.value,
        items: dropdown.items,
        onChanged: (_) {},
      );
    },
  ),
  WidgetGoldenEntry(
    name: 'source_filter_chip',
    files: ['source_filter_chip.dart'],
    height: 120,
    build: (context, l10n) => Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        SourceFilterChip(label: 'Syllabus.pdf', onDeleted: () {}),
        SourceFilterChip(label: 'Lecture notes.pdf', onDeleted: () {}),
      ],
    ),
  ),
  WidgetGoldenEntry(
    name: 'live_voice_dialog',
    files: ['live_voice_dialog.dart'],
    height: 780,
    inset: false,
    kind: GoldenKind.screen,
    build: (context, l10n) => LiveVoiceDialog(
      session: _FixtureLiveVoice(),
      lesson: LiveLesson(
        clock: _FixedClock(),
        locale: 'en',
        messages: const [],
        topic: 'Algebra',
      ),
      clock: _FixedClock(),
    ),
  ),
  WidgetGoldenEntry(
    name: 'app_messenger',
    files: ['app_messenger.dart'],
    height: 240,
    inset: false,
    build: (context, l10n) => AppMessenger(
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.appTitle)),
        body: Center(child: Text(l10n.settings)),
      ),
    ),
  ),
  WidgetGoldenEntry(
    name: 'status_icon',
    files: ['status_icon.dart'],
    height: 120,
    assertTextScaleDiffers: false,
    build: (context, l10n) => const Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        StatusIcon(Icons.check_circle, tone: StatusTone.positive),
        StatusIcon(Icons.warning_amber, tone: StatusTone.warning),
        StatusIcon(Icons.error_outline, tone: StatusTone.negative),
        StatusIcon(Icons.info_outline, tone: StatusTone.neutral),
      ],
    ),
  ),
  WidgetGoldenEntry(
    name: 'focus_ring',
    files: ['focus_ring.dart'],
    height: 160,
    assertTextScaleDiffers: false,
    build: (context, l10n) => Center(
      child: FocusRing(
        borderRadius: BorderRadius.circular(12),
        child: TextButton(onPressed: () {}, child: Text(l10n.save)),
      ),
    ),
  ),
  WidgetGoldenEntry(
    name: 'responsive_dialog_shell',
    files: ['responsive_dialog_shell.dart'],
    height: 420,
    build: (context, l10n) => ResponsiveDialogShell(
      body: Text(l10n.settings),
      actions: TextButton(onPressed: () {}, child: Text(l10n.cancel)),
    ),
  ),
];

/// Files under `lib/core/widgets/` that cannot be rendered in isolation.
///
/// Only genuinely non-renderable files belong here - a widget that merely
/// needs providers should get a fixture instead.
const widgetGoldenExemptions = <String, String>{
  'widgets.dart': 'Barrel file: it only re-exports other widgets.',
  'responsive_header_extent.dart':
      'Non-renderable measurement utility: only static layout helpers '
      '(ResponsiveHeaderExtent) and the HeaderMetaItem data class, no widget '
      'to render; covered by responsive_header_extent_test.dart.',
};

/// Files covered by at least one entry (registry or exemption).
Set<String> registeredWidgetFiles() => {
  for (final entry in widgetGoldenEntries) ...entry.files,
  ...widgetGoldenExemptions.keys,
};

/// Files on disk with neither a golden entry nor a documented exemption.
List<String> unregisteredWidgetFiles(Iterable<String> filesOnDisk) {
  final registered = registeredWidgetFiles();
  return [
    for (final file in filesOnDisk)
      if (!registered.contains(file)) file,
  ]..sort();
}

/// Registry entries that do not match a file on disk (renamed or removed).
List<String> staleWidgetRegistryEntries(Iterable<String> filesOnDisk) {
  final onDisk = filesOnDisk.toSet();
  return [
    for (final file in registeredWidgetFiles())
      if (!onDisk.contains(file)) file,
  ]..sort();
}

class _ComposerFixture extends StatefulWidget {
  const _ComposerFixture();

  @override
  State<_ComposerFixture> createState() => _ComposerFixtureState();
}

class _ComposerFixtureState extends State<_ComposerFixture> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ConversationInput(
      controller: _controller,
      hintText: l10n.tutorComposerHintShort,
      sendTooltip: l10n.send,
      onSend: _controller.clear,
    );
  }
}

class _OverlayFixture extends StatefulWidget {
  const _OverlayFixture(this.show);

  final void Function(BuildContext) show;

  @override
  State<_OverlayFixture> createState() => _OverlayFixtureState();
}

class _OverlayFixtureState extends State<_OverlayFixture> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.show(context);
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

class _FixedClock implements Clock {
  @override
  DateTime now() => DateTime.utc(2026, 1, 1, 12);
}

/// Minimal in-memory [LiveVoice] so the dialog golden needs no WebRTC,
/// microphone or network. It never notifies from [start], keeping the render
/// deterministic (no running stopwatch, no periodic setState).
class _FixtureLiveVoice extends ChangeNotifier implements LiveVoice {
  @override
  String get name => 'StudyKing voice';

  @override
  LivePhase phase = LivePhase.active;

  @override
  String get caption => 'Try dividing by the common factor first.';

  @override
  bool muted = false;

  @override
  List<SpokenTurn> get transcript => const [];

  @override
  Future<Result<void>> start(LiveLesson lesson) async => Result.success(null);

  @override
  Future<Result<void>> stop() async {
    phase = LivePhase.ended;
    return Result.success(null);
  }

  @override
  Result<void> toggleMute() {
    muted = !muted;
    notifyListeners();
    return Result.success(null);
  }
}
