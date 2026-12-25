// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/widgets/dialog_utils.dart';
import 'package:studyking/core/widgets/conversation_input.dart';
import 'package:studyking/core/errors/result.dart';
import 'dashboard/presentation/dashboard_screen_golden_test.dart'
    show buildDashboardLoadingGolden;
import 'package:studyking/features/mentor/presentation/mentor_screen.dart';
import 'package:studyking/features/teaching/presentation/tutor_screen.dart';
import 'lessons/presentation/lesson_list_screen_golden_test.dart'
    show buildLessonGolden;
import 'planner/presentation/planner_screen_golden_test.dart'
    show buildPlannerGolden;
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/widgets/loading_screen.dart';
import 'package:studyking/core/widgets/shimmer_widget.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/core/widgets/snackbar_utils.dart';
import 'package:studyking/features/dashboard/presentation/widgets/lessons_needing_review_card.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/presentation/widgets/lesson_list_item.dart';
import 'package:studyking/features/planner/presentation/widgets/catch_up_sheet.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart'
    show AbsenceDeviation;
import 'package:studyking/features/planner/providers/planner_providers.dart'
    show plannerProvider, PlannerState, PlannerNotifier;
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_empty_state.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_session_nav_buttons.dart';
import 'package:studyking/features/practice/presentation/widgets/weak_areas_sheet.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'practice/presentation/widgets/weak_areas_sheet_test.dart'
    show FakeMasteryGraphService, FakeStudentIdService;
import '../helpers/visual_goldens.dart';

// Keep the destination of the empty-state action in the fixture, as in TutorScreen.
class _EmptyTutor extends StatefulWidget {
  const _EmptyTutor();

  @override
  State<_EmptyTutor> createState() => _EmptyTutorState();
}

class _EmptyTutorState extends State<_EmptyTutor> {
  final _focus = FocusNode();
  final _controller = TextEditingController();

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      children: [
        Expanded(child: TutorEmptyConversation(onAsk: _focus.requestFocus)),
        ConversationInput(
          controller: _controller,
          focusNode: _focus,
          hintText: l10n.tutorComposerHintShort,
          sendTooltip: l10n.send,
          onSend: _controller.clear,
        ),
      ],
    );
  }
}

enum _Overlay {
  weakEmpty,
  weakPopulated,
  catchUp,
  confirmation,
  successSnackBar,
  errorSnackBar,
  infoSnackBar,
  actionSnackBar,
}

class _FakePlannerService extends Fake implements PlannerService {}

class _ShowOverlay extends ConsumerStatefulWidget {
  const _ShowOverlay(this.overlay);
  final _Overlay overlay;
  @override
  ConsumerState<_ShowOverlay> createState() => _ShowOverlayState();
}

class _ShowOverlayState extends ConsumerState<_ShowOverlay> {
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
          showCatchUpSheet(context, ref);
        case _Overlay.confirmation:
          showConfirmationDialog(
            context,
            title: l10n.deleteAccount,
            message: l10n.deleteAccountConfirmation,
            destructive: true,
          );
        case _Overlay.successSnackBar:
          showSuccessSnackBar(context, l10n.profileSavedSuccessfully);
        case _Overlay.errorSnackBar:
          showErrorSnackBar(context, l10n.errorOccurred);
        case _Overlay.infoSnackBar:
          showInfoSnackBar(context, l10n.noSessionsYet);
        case _Overlay.actionSnackBar:
          showAppSnackBar(
            context,
            l10n.sessionDeleted,
            kind: AppSnackBarKind.success,
            action: SnackBarAction(label: l10n.undo, onPressed: () {}),
          );
      }
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

enum _Screen { dashboard, lessons, practice, planner, mentor, tutor }

enum _State { empty, loading, error }

// Use host screens where state can be selected with a repository override.
// Otherwise render the production state widget without the async startup.
Widget _surface(
  _Screen screen,
  _State state,
  Locale locale,
  ThemeMode theme,
  double scale,
) {
  final l10n = lookupAppLocalizations(locale);
  if (screen == _Screen.dashboard && state == _State.loading) {
    return buildDashboardLoadingGolden(locale, theme, scale);
  }
  if (screen == _Screen.lessons) {
    final result = switch (state) {
      _State.empty => Future.value(Result.success(<Lesson>[])),
      _State.loading => Completer<Result<List<Lesson>>>().future,
      _State.error => Future.value(Result<List<Lesson>>.failure('offline')),
    };
    return TickerMode(
      enabled: false,
      child: buildLessonGolden(locale, theme, scale, result: result),
    );
  }
  if (screen == _Screen.planner && state == _State.empty) {
    return buildPlannerGolden(locale, theme, scale, 'test-student', tab: 1);
  }
  final title = switch (screen) {
    _Screen.dashboard => l10n.studyDashboard,
    _Screen.practice => l10n.practice,
    _Screen.planner => l10n.studyPlanner,
    _Screen.mentor => l10n.mentorGreeting,
    _Screen.tutor => l10n.aiTutor,
    _Screen.lessons => l10n.lessonsTab,
  };
  return visualApp(
    Builder(
      builder: (context) => Scaffold(
        appBar: ScreenAppBar(
          title: Text(title),
          toolbarHeight: ScreenAppBar.heightFor(context),
        ),
        body: switch (state) {
          _State.empty => switch (screen) {
            _Screen.practice => const PracticeEmptyState(),
            _Screen.dashboard => ProviderScope(
              overrides: [
                lessonsNeedingReviewProvider(
                  'student',
                ).overrideWith((_) async => []),
              ],
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: LessonsNeedingReviewCard(studentId: 'student'),
              ),
            ),
            _Screen.mentor => MentorWelcome(
              onSchedule: () {},
              onProgress: () {},
              onTopics: () {},
            ),
            _Screen.tutor => const _EmptyTutor(),
            _ => throw StateError('Expected a host screen for $screen'),
          },
          _State.loading => TickerMode(
            enabled: false,
            child: switch (screen) {
              _Screen.tutor => const TutorLoading(),
              _ => const LoadingScreen(),
            },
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
      ),
    ),
    locale,
    theme,
    scale,
  );
}

Widget _overlayApp(
  _Overlay overlay,
  Locale locale,
  ThemeMode theme,
  double scale,
) => ProviderScope(
  overrides: [
    if (overlay == _Overlay.catchUp)
      plannerProvider.overrideWith(
        (ref) => PlannerNotifier(_FakePlannerService())
          ..currentState = const PlannerState(
            adherenceDeviation: AbsenceDeviation(daysSinceLastActivity: 3),
          ),
      ),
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
);

void main() {
  testWidgets('catch-up launcher exposes all three strategies at 2x', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final locale in visualLocales) {
      final l10n = lookupAppLocalizations(locale);
      for (final size in [phone, desktop]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          _overlayApp(_Overlay.catchUp, locale, ThemeMode.light, 2),
        );
        await tester.pumpAndSettle();
        final sheet = find.byType(CatchUpSheet);
        final route =
            ModalRoute.of(tester.element(sheet))! as ModalBottomSheetRoute;
        expect(route.isScrollControlled, isTrue);
        expect(route.useSafeArea, isTrue);
        expect(tester.widget<CatchUpSheet>(sheet).daysAway, 3);
        final bounds = tester.getRect(sheet);
        expect(bounds.width, lessThanOrEqualTo(640));
        expect(bounds.center.dx, closeTo(size.width / 2, 1));
        for (final label in [
          l10n.catchUpRedistribute,
          l10n.catchUpExtend(3),
          l10n.regeneratePlan,
        ]) {
          final action = find.text(label);
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          expect(action.hitTestable(), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    }
  });

  testWidgets(
    'production state fixtures contain the real controls and skeletons',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final locale in visualLocales) {
        final l10n = lookupAppLocalizations(locale);
        for (final size in [phone, desktop]) {
          tester.view.physicalSize = size;
          Future<void> show(_Screen screen, _State state) async {
            // Unmount the previous shell first: home:-shaped apps
            // (visualApp, root screenGoldenApp) and onGenerateRoute-shaped
            // ones (pushed screenGoldenApp) cannot share one MaterialApp
            // element session - WidgetsApp reuses the Navigator and its
            // page-content closure would dereference a null `home`.
            await tester.pumpWidget(const SizedBox());
            await tester.pumpAndSettle();
            await tester.pumpWidget(
              _surface(screen, state, locale, ThemeMode.light, 1),
            );
            await tester.pumpAndSettle();
          }

          await show(_Screen.dashboard, _State.loading);
          expect(find.byType(ShimmerWidget), findsNWidgets(18));
          // #260: the loading state announces once, not once per skeleton.
          final loadingAnnouncements = tester
              .widgetList<Semantics>(find.byType(Semantics))
              .where(
                (s) =>
                    s.properties.liveRegion == true &&
                    s.properties.label == l10n.loading,
              )
              .length;
          expect(loadingAnnouncements, 1);
          await show(_Screen.mentor, _State.empty);
          expect(find.text(l10n.mentorSubtitle), findsOneWidget);
          expect(find.byType(ActionChip), findsNWidgets(3));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await show(_Screen.tutor, _State.empty);
          expect(find.text(l10n.startingLesson), findsNothing);
          expect(find.byIcon(Icons.chat_bubble_outline), findsOneWidget);
          expect(find.text(l10n.tutorEmptyTitle), findsOneWidget);
          expect(find.text(l10n.tutorEmptyHint), findsOneWidget);
          expect(find.text(l10n.tutorEmptyAction), findsOneWidget);
          await show(_Screen.planner, _State.empty);
          expect(find.text(l10n.noStudyPlanYet), findsOneWidget);
          await show(_Screen.lessons, _State.empty);
          expect(find.text(l10n.startAiTutoring), findsOneWidget);
        }
      }
    },
  );

  testWidgets('empty tutor action stays centered and opens the composer', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final locale in visualLocales) {
      final l10n = lookupAppLocalizations(locale);
      for (final size in [phone, desktop]) {
        tester.view.physicalSize = size;
        for (final scale in [1.0, 2.0]) {
          await tester.pumpWidget(
            _surface(
              _Screen.tutor,
              _State.empty,
              locale,
              ThemeMode.light,
              scale,
            ),
          );
          await tester.pumpAndSettle();
          final action = find.text(l10n.tutorEmptyAction);
          expect(tester.getCenter(action).dx, closeTo(size.width / 2, 1));
          final composer = tester.widget<TextField>(find.byType(TextField));
          expect(composer.focusNode!.hasFocus, isFalse);
          await tester.ensureVisible(action);
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect(composer.focusNode!.hasFocus, isTrue);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        }
      }
    }
  });

  testWidgets('mentor actions keep full labels and padded tap targets', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final locale in visualLocales) {
      final l10n = lookupAppLocalizations(locale);
      for (final size in [phone, desktop]) {
        tester.view.physicalSize = size;
        for (final scale in [1.0, 2.0]) {
          await tester.pumpWidget(
            _surface(
              _Screen.mentor,
              _State.empty,
              locale,
              ThemeMode.light,
              scale,
            ),
          );
          await tester.pumpAndSettle();
          final chips = find.byType(ActionChip);
          final first = tester.getRect(chips.first);
          for (var index = 1; index < 3; index++) {
            final rect = tester.getRect(chips.at(index));
            expect(rect.width, closeTo(first.width, .01));
            if (size == desktop && scale == 1) {
              expect(rect.top, first.top);
            }
          }
          for (final text in [
            l10n.mentorCapabilityScheduleShort,
            l10n.mentorCapabilityProgressShort,
            l10n.mentorCapabilityTopicsShort,
          ]) {
            final label = find.text(text);
            final paragraph = tester.renderObject<RenderParagraph>(label);
            expect(paragraph.didExceedMaxLines, isFalse, reason: text);
            final chip = find.ancestor(
              of: label,
              matching: find.byType(ActionChip),
            );
            expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));
          }
        }
      }
    }
  });

  setUpAll(loadScreenshotFonts);
  for (final screen in _Screen.values) {
    for (final state in _State.values) {
      visualMatrix(
        '${screen.name}_${state.name}',
        (locale, theme, scale) => _surface(screen, state, locale, theme, scale),
        sizes: const [phone, desktop],
        sweep: const [phone],
        scales: const [2],
      );
    }
  }
  for (final overlay in _Overlay.values) {
    visualMatrix(
      'overlay_${overlay.name}',
      (locale, theme, scale) => _overlayApp(overlay, locale, theme, scale),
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
