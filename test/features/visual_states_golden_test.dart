import 'package:flutter/material.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/widgets/dialog_utils.dart';
import 'package:studyking/core/widgets/empty_state_widget.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/core/widgets/snackbar_utils.dart';
import 'package:studyking/features/dashboard/presentation/widgets/lessons_needing_review_card.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/presentation/widgets/lesson_list_item.dart';
import 'package:studyking/features/planner/presentation/widgets/catch_up_sheet.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_empty_state.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_session_nav_buttons.dart';
import 'package:studyking/features/practice/presentation/widgets/weak_areas_sheet.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'practice/presentation/widgets/weak_areas_sheet_test.dart'
    show FakeMasteryGraphService, FakeStudentIdService;
import '../helpers/visual_goldens.dart';

enum _Overlay { weakEmpty, weakPopulated, catchUp, confirmation, errorSnackBar }

class _ShowOverlay extends StatefulWidget {
  const _ShowOverlay(this.overlay);
  final _Overlay overlay;
  @override
  State<_ShowOverlay> createState() => _ShowOverlayState();
}

class _ShowOverlayState extends State<_ShowOverlay> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      switch (widget.overlay) {
        case _Overlay.weakEmpty:
        case _Overlay.weakPopulated:
          WeakAreasSheet.show(
            context,
            subjects: [
              Subject(
                id: 's1',
                name: 'Algebra',
                topicIds: ['t1'],
                createdAt: DateTime(2020),
              ),
            ],
            onSubjectSelected: (_) {},
          );
        case _Overlay.catchUp:
          showModalBottomSheet<void>(
            context: context,
            builder: (_) => CatchUpSheet(daysAway: 3, onStrategy: (_) {}),
          );
        case _Overlay.confirmation:
          showConfirmationDialog(
            context,
            title: l10n.deleteAccount,
            message: l10n.deleteAccountConfirmation,
          );
        case _Overlay.errorSnackBar:
          showErrorSnackBar(context, l10n.errorOccurred);
      }
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

enum _Screen { dashboard, lessons, practice, planner, mentor, tutor }

enum _State { empty, loading, error }

// Exercise the shared state surfaces independently of asynchronous startup.
// For screens with a feature-specific state, use its production widget.
Widget _surface(_Screen screen, _State state, AppLocalizations l10n) {
  final (title, icon, empty) = switch (screen) {
    _Screen.dashboard => (
      l10n.studyDashboard,
      Icons.flag_outlined,
      l10n.lessonsNeedingReviewEmpty,
    ),
    _Screen.practice => (
      l10n.practice,
      Icons.quiz_outlined,
      l10n.noPracticeSessionsYet,
    ),
    _Screen.lessons => (
      l10n.lessonsTab,
      Icons.school_outlined,
      l10n.noLessonsYet,
    ),
    _Screen.planner => (
      l10n.studyPlanner,
      Icons.calendar_today,
      l10n.noPlanForToday,
    ),
    _Screen.mentor => (
      l10n.mentorGreeting,
      Icons.auto_awesome,
      l10n.mentorSubtitle,
    ),
    _Screen.tutor => (l10n.aiTutor, Icons.smart_toy, l10n.noActiveSession),
  };
  return Scaffold(
    appBar: ScreenAppBar(title: Text(title)),
    body: switch (state) {
      _State.empty when screen == _Screen.practice =>
        const PracticeEmptyState(),
      _State.empty when screen == _Screen.dashboard => ProviderScope(
        overrides: [
          lessonsNeedingReviewProvider('student').overrideWith((_) async => []),
        ],
        child: const Padding(
          padding: EdgeInsets.all(12),
          child: LessonsNeedingReviewCard(studentId: 'student'),
        ),
      ),
      _State.empty => EmptyStateWidget(
        icon: icon,
        title: empty,
        actionLabel: screen == _Screen.lessons ? l10n.startAiTutoring : null,
        onAction: screen == _Screen.lessons ? () {} : null,
      ),
      _State.loading => TickerMode(
        enabled: false,
        child: screen == _Screen.dashboard || screen == _Screen.lessons
            ? Builder(
                builder: (context) => SingleChildScrollView(
                  padding: screen == _Screen.lessons
                      ? ResponsiveUtils.centeredPadding(
                          context,
                          ResponsiveUtils.screenPadding(context),
                          ResponsiveUtils.flowMaxWidth,
                        )
                      : const EdgeInsets.all(12),
                  child: const CardListSkeleton(),
                ),
              )
            : LoadingIndicator(
                message: screen == _Screen.mentor ? l10n.loading : null,
              ),
      ),
      _State.error => ErrorRetryWidget(
        title: switch (screen) {
          _Screen.mentor => l10n.mentorLoadFailed,
          _Screen.tutor => l10n.tutorLoadFailed,
          _Screen.lessons => l10n.lessonsLoadFailed,
          _Screen.dashboard => l10n.dashboardLoadFailed,
          _Screen.planner => l10n.plannerLoadFailed,
          _Screen.practice => l10n.practiceLoadFailed,
        },
        message: screen == _Screen.mentor || screen == _Screen.tutor
            ? l10n.checkApiSettingsHint
            : null,
        secondaryAction: screen == _Screen.mentor || screen == _Screen.tutor
            ? OutlinedButton.icon(
                onPressed: () {},
                icon: const Icon(Icons.settings),
                label: Text(l10n.goToSettings),
              )
            : null,
        onRetry: () {},
      ),
    },
  );
}

void main() {
  setUpAll(loadScreenshotFonts);
  for (final screen in _Screen.values) {
    for (final state in _State.values) {
      visualMatrix(
        '${screen.name}_${state.name}',
        (locale, theme, scale) => visualApp(
          _surface(screen, state, lookupAppLocalizations(locale)),
          locale,
          theme,
          scale,
        ),
        sizes: const [phone, desktop],
        sweep: const [phone],
        scales: const [2],
      );
    }
  }
  for (final overlay in _Overlay.values) {
    visualMatrix(
      'overlay_${overlay.name}',
      (locale, theme, scale) => ProviderScope(
        overrides: [
          studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
          masteryGraphServiceProvider.overrideWithValue(
            FakeMasteryGraphService(
              weakTopics: [
                if (overlay == _Overlay.weakPopulated)
                  MasteryState(
                    studentId: 'test-student',
                    topicId: 't1',
                    lastAttempt: DateTime(2020),
                    lastUpdated: DateTime(2020),
                  ),
              ],
            ),
          ),
        ],
        child: visualApp(_ShowOverlay(overlay), locale, theme, scale),
      ),
      sizes: const [phone, desktop],
      sweep: const [phone],
      scales: const [2],
    );
  }
  visualMatrix(
    'lesson_navigation_rtl',
    (locale, theme, scale) => visualApp(
      Directionality(
        textDirection: TextDirection.rtl,
        child: Column(
          children: [
            LessonListItem(
              topicTitle: 'Algebra',
              onTap: () {},
              lesson: Lesson(
                id: 'l1',
                subjectId: 's1',
                title: 'Algebra',
                topicId: 't1',
                createdAt: DateTime(2020),
                blocks: [
                  LessonBlock(
                    id: 'b1',
                    subjectId: 's1',
                    lessonId: 'l1',
                    type: LessonBlockType.text,
                    content: 'Content',
                    order: 0,
                  ),
                ],
              ),
            ),
            PracticeSessionNavButtons(onPrevious: () {}, onNext: () {}),
          ],
        ),
      ),
      locale,
      theme,
      scale,
    ),
    sizes: const [phone, desktop],
    sweep: const [],
  );
}
