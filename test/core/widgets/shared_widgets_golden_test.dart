// ignore_for_file: discarded_futures, unawaited_futures
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/study_chart.dart';
import 'package:studyking/core/widgets/animated_bar_chart.dart';
import 'package:studyking/core/widgets/chart_legend.dart';
import 'package:studyking/core/widgets/conversation_input.dart';
import 'package:studyking/core/widgets/dialog_utils.dart';
import 'package:studyking/core/widgets/empty_state_widget.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/widgets/gradient_container.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/widgets/mermaid_diagram.dart';
import 'package:studyking/core/widgets/metric_card.dart';
import 'package:studyking/core/widgets/practice_performance_card.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/widgets/snackbar_utils.dart';
import 'package:studyking/core/widgets/stat_tile.dart';
import 'package:studyking/core/widgets/status_badge.dart';
import 'package:studyking/core/widgets/study_chart.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_type.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import '../../helpers/visual_goldens.dart';

void main() {
  setUpAll(loadScreenshotFonts);

  _widgetGoldens('section_header', 112, (context, l10n) {
    return SectionHeader(
      icon: Icons.school_outlined,
      title: l10n.upcomingLessons,
      trailing: TextButton(onPressed: () {}, child: Text(l10n.viewAll)),
    );
  });

  _widgetGoldens('status_badge', 100, (context, l10n) {
    return Wrap(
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
    );
  });

  _widgetGoldens('error_retry_widget', 480, (context, l10n) {
    return ErrorRetryWidget(message: l10n.lessonsLoadFailed, onRetry: () {});
  });

  _widgetGoldens('error_retry_widget_secondary', 560, (context, l10n) {
    return ErrorRetryWidget(
      message: l10n.lessonsLoadFailed,
      onRetry: () {},
      secondaryAction: OutlinedButton(
        onPressed: () {},
        child: Text(l10n.settings),
      ),
    );
  });

  _widgetGoldens('error_retry_widget_retrying', 480, (context, l10n) {
    return ErrorRetryWidget(
      message: l10n.lessonsLoadFailed,
      onRetry: () {},
      retrying: true,
    );
  });

  _widgetGoldens('empty_state_widget', 540, (context, l10n) {
    return EmptyStateWidget(
      icon: Icons.school_outlined,
      title: l10n.noLessonsYet,
      subtitle: l10n.startLearningByCreatingTopics,
      actionLabel: l10n.addTopic,
      actionIcon: Icons.add,
      onAction: () {},
    );
  });

  _widgetGoldens('loading_indicator', 160, (context, l10n) {
    return LoadingIndicator(message: l10n.loading);
  });

  // Textless fixtures: a skeleton shimmer and icon-only row leaders render
  // identically at every text scale, so the scale-differs assertion is not
  // meaningful for them (explicit opt-out from #2845's harness check).
  _widgetGoldens('card_list_skeleton', 320, (context, l10n) {
    return const TickerMode(
      enabled: false,
      child: CardListSkeleton(heights: [88, 88, 88]),
    );
  }, assertTextScaleDiffers: false);

  _widgetGoldens('chart_legend', 150, (context, l10n) {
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
        ChartLegendEntry.compact(label: l10n.practice, color: colors.tertiary),
      ],
    );
  });

  _widgetGoldens('chart_legend_ramp', 110, (context, l10n) {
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
  });

  _widgetGoldens('conversation_input', 180, (context, l10n) {
    return const _ComposerFixture();
  }, inset: false);

  _widgetGoldens('study_chart', 540, (context, l10n) {
    return StudyChart(
      data: StudyChartData.parse(PlotKind.line, l10n.weeklyActivity, [
        [l10n.sessionsLabel, l10n.actual, l10n.planned],
        ['1', '1.5', '2'],
        ['2', '3', '2.5'],
        ['3', '2.5', '4'],
      ])!,
    );
  });

  _widgetGoldens('mermaid_pie', 430, (context, l10n) {
    return const MermaidDiagram(
      spec:
          'pie title Study time\n"Math" : 40\n"Science" : 30\n'
          '"Languages" : 20\n"History" : 10',
    );
  });

  _widgetGoldens('animated_bar_chart', 304, (context, l10n) {
    return AnimatedBarChart(
      data: const {'1': 5, '2': 0, '3': 2, '4': 8},
      gapWeeks: const {'2'},
      yAxisLabel: l10n.sessionsLabel,
      reduceMotion: true,
    );
  });

  _widgetGoldens('metric_card', 208, (context, l10n) {
    return MetricCard(
      icon: Icons.track_changes,
      value: formatPercent(87.5, l10n.localeName, maxFractionDigits: 1),
      label: l10n.accuracy,
      accent: Theme.of(context).colorScheme.primary,
    );
  });

  _widgetGoldens('stat_tile', 180, (context, l10n) {
    return StatTile(
      icon: Icons.schedule,
      label: l10n.studyTime,
      value: l10n.hoursAbbreviation(formatHours(5400, l10n.localeName)),
    );
  });

  _widgetGoldens('gradient_container', 130, (context, l10n) {
    return GradientContainer(
      accent: Theme.of(context).colorScheme.primary,
      padding: const EdgeInsets.all(16),
      child: Text(l10n.studyTime),
    );
  });

  _widgetGoldens('row_leading', 120, (context, l10n) {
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
  }, assertTextScaleDiffers: false);

  _widgetGoldens('screen_app_bar', 145, (context, l10n) {
    return ScreenAppBar(
      toolbarHeight: ScreenAppBar.heightFor(context),
      title: Text(l10n.upcomingLessons),
      commands: [
        AppBarAction(Icons.add, l10n.createNewLesson, () {}, primary: true),
        AppBarAction(Icons.settings, l10n.settings, () {}),
      ],
    );
  }, inset: false);

  _widgetGoldens('practice_performance_card', 544, (context, l10n) {
    return PracticePerformanceCard(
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
    );
  });

  _widgetGoldens('destructive_confirmation_dialog', 560, (context, l10n) {
    return _OverlayFixture((context) {
      showConfirmationDialog(
        context,
        title: l10n.deleteSession,
        message: l10n.deleteSessionConfirmation,
        destructive: true,
      );
    });
  }, inset: false);

  _widgetGoldens('shared_error_snackbar', 220, (context, l10n) {
    return _OverlayFixture(
      (context) => showErrorSnackBar(context, l10n.errorOccurred),
    );
  }, inset: false);

  _widgetGoldens('shared_success_snackbar', 220, (context, l10n) {
    return _OverlayFixture(
      (context) => showSuccessSnackBar(context, l10n.sessionDeleted),
    );
  }, inset: false);

  _widgetGoldens('shared_info_snackbar', 220, (context, l10n) {
    return _OverlayFixture(
      (context) => showInfoSnackBar(context, l10n.noActiveSession),
    );
  }, inset: false);
}

void _widgetGoldens(
  String name,
  double height,
  Widget Function(BuildContext, AppLocalizations) build, {
  bool inset = true,
  bool assertTextScaleDiffers = true,
}) {
  final phone = Size(375, height);
  visualMatrix(
    name,
    (locale, theme, scale) => visualApp(
      Align(
        alignment: AlignmentDirectional.topStart,
        child: Padding(
          padding: inset ? const EdgeInsets.all(16) : EdgeInsets.zero,
          child: Builder(
            builder: (context) => build(context, AppLocalizations.of(context)!),
          ),
        ),
      ),
      locale,
      theme,
      scale,
    ),
    sizes: [phone, Size(1200, height)],
    sweep: [phone],
    scales: const [2],
    assertTextScaleDiffers: assertTextScaleDiffers,
  );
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
