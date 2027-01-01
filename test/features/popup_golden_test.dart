import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:record/record.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_provider_profile.dart'
    show LlmProvider;
import 'package:studyking/core/services/prerequisite_check_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/widgets/live_voice_dialog.dart';
import 'package:studyking/core/widgets/loading_screen.dart';
import 'package:studyking/core/widgets/not_found_screen.dart';
import 'package:studyking/core/widgets/restart_required_screen.dart';
import 'package:studyking/core/widgets/splash_screen.dart';
import 'package:studyking/features/focus_mode/presentation/widgets/focus_timer_widget.dart';
import 'package:studyking/features/onboarding/presentation/onboarding_dialog.dart';
import 'package:studyking/features/planner/data/models/student_availability_model.dart';
import 'package:studyking/features/planner/data/repositories/student_availability_repository.dart';
import 'package:studyking/features/planner/presentation/widgets/lesson_booking_sheet.dart';
import 'package:studyking/features/planner/presentation/widgets/scheduled_lessons_section.dart';
import 'package:studyking/features/practice/data/models/session_draft.dart';
import 'package:studyking/features/practice/presentation/screens/practice_results_screen.dart';
import 'package:studyking/features/practice/presentation/widgets/mistake_review_widget.dart';
import 'package:studyking/features/practice/presentation/widgets/spaced_repetition_sheet.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show sessionDraftRepositoryProvider, examSessionServiceProvider;
import 'package:studyking/features/practice/services/exam_session_service.dart';
import 'package:studyking/features/practice/services/mistake_review_service.dart';
import 'package:studyking/features/sessions/presentation/study_cap_enforcement.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart'
    show studyCapGuardProvider;
import 'package:studyking/features/sessions/services/study_cap_guard.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/main.dart'
    show StartupErrorScreen, showPlanExtensionDialog, showOrphanedSessionDialog;

import '../helpers/visual_goldens.dart';
import 'practice/presentation/screens/practice_screen_golden_test.dart'
    show buildPracticeGolden;
import 'dashboard/presentation/dashboard_screen_golden_test.dart'
    show buildDashboardGolden;
import 'mentor/presentation/mentor_screen_golden_test.dart'
    show buildMentorGolden;
import 'mentor/presentation/mentor_screen_test_helpers.dart' as mentor;
import 'planner/presentation/planner_screen_golden_test.dart'
    show buildPlannerGolden;
import 'practice/presentation/shared_test_helpers.dart'
    show
        FakeSessionDraftRepository,
        FakeSessionRepository,
        FakeStudentIdService;
import 'teaching/presentation/tutor_screen_golden_test.dart'
    show buildTutorGolden;
import 'ingestion/presentation/upload_screen_test.dart'
    show DelayedUploadPipeline, selectUploadFile;
import 'screen_golden_matrix_test.dart'
    show
        buildGuideGolden,
        buildExamGolden,
        buildUploadGolden,
        buildPracticeSessionGolden;
import 'questions/presentation/widgets/audio_recording_widget_test.dart'
    show FakeDeniedPermissionRecordPlatform;
import 'responsive_golden_test.dart'
    show responsiveScreens, loadVisualFonts, focusStateGolden;
import 'settings/presentation/settings_screen_test_helpers.dart'
    show useHttpOverrides, FakeSettingsHttpOverride;

class _Limit implements StudyCapGuard {
  _Limit(this.failed, {this.reached = true});
  final bool reached;
  final bool failed;
  @override
  Future<Result<StudyCapStartDecision>> checkBeforeStart({
    int additionalMinutes = 0,
  }) async => failed
      ? Result.failure('Unavailable')
      : Result.success(
          StudyCapStartDecision(
            remainingMinutes: reached ? 10 : 120,
            capReached: reached,
          ),
        );
  @override
  Future<Result<bool>> isMidSessionCapExceeded({
    Duration currentSessionElapsed = Duration.zero,
  }) async => failed ? Result.failure('Unavailable') : Result.success(true);
}

class _StudyClock implements Clock {
  @override
  DateTime now() => DateTime(2026, 1, 15, 12);
}

class _Availability extends StudentAvailabilityRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
  @override
  Future<Result<StudentAvailabilityModel?>> getByStudent(
    String studentId,
  ) async => Result.success(null);
}

final equation = Question(
  id: 'q1',
  text: 'Solve for x when 3x + 2 = 14.',
  type: QuestionType.typedAnswer,
  subjectId: 'math',
  topicId: 'algebra',
  explanation: 'Subtract 2, then divide both sides by 3.',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

final pages = <String, Widget>{
  'missed_question': PracticeResultsScreen(
    totalQuestions: 1,
    correctAnswers: 0,
    onPracticeAgain: () {},
    reviewQuestions: [
      QuestionReviewData(
        question: equation,
        userAnswer: '6',
        correctAnswer: '4',
        isCorrect: false,
      ),
    ],
  ),
  'splash': const SplashScreen(),
  'loading': const Scaffold(body: Center(child: LoadingScreen())),
  'not_found': NotFoundScreen(onGoToDashboard: () {}),
  'restart_required': RestartRequiredScreen(onExit: () {}),
  'startup_error': StartupErrorScreen(
    onRetry: () {},
    onResetLocalData: () {},
    detail: 'The device could not unlock the local study database.',
  ),
};

Future<void> openPage(
  WidgetTester t,
  String screen,
  GlobalKey key, {
  Size size = phone,
  ThemeMode mode = ThemeMode.light,
  Widget? custom,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  final app =
      custom ??
      (pages.containsKey(screen)
          ? screenGoldenApp(
              pages[screen]!,
              locale: const Locale('en'),
              theme: mode,
            )
          : responsiveScreens['${screen}_screen']!(
              const Locale('en'),
              mode,
              1,
            ));
  await t.pumpWidget(RepaintBoundary(key: key, child: app));
  if (screen == 'loading' || screen == 'splash') {
    await t.pump(const Duration(milliseconds: 320));
  } else {
    await settle(t);
  }
}

Future<void> settle(WidgetTester t) async {
  await t.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 4),
  );
  expect(t.takeException(), isNull);
}

Future<void> tap(WidgetTester t, Finder target) async {
  if (target.evaluate().isEmpty) {
    final list = find.byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    );
    if (t.any(list)) {
      await t.scrollUntilVisible(
        target,
        400,
        scrollable: list.first,
        maxScrolls: 20,
      );
      await settle(t);
    }
  }
  if (!t.any(target.hitTestable()) && t.any(target)) {
    await Scrollable.ensureVisible(t.element(target.first), alignment: .5);
    await settle(t);
  }
  expect(target.hitTestable(), findsAtLeastNWidgets(1));
  await t.tap(target.hitTestable().first);
  await settle(t);
}

// Match the actual foreground widget as well as the pixels. A failed
// prerequisite check can otherwise leave a completely different dialog open.
const popupWidgets = <String, String>{
  'planner_availability': '_AvailabilityEditorDialog',
  'profile_delete': '_DeleteAccountDialog',
  'startup_error_reset': '_ResetLocalDataDialog',
  'notice': 'LocalDataNotice',
  'quick_guide_help': 'QuickGuideHelpDialog',
  'active_call': 'LiveVoiceDialog',
  'subject_detail_edit': 'TopicEditDialog',
  'subject_detail_dependencies': 'TopicDependencyDialog',
  'tutor_canvas': 'DrawingCanvasDialog',
  'booking': 'LessonBookingSheet',
  'planner_catch_up': 'CatchUpSheet',
  'practice_spaced_repetition': 'SpacedRepetitionSheet',
  'practice_quick_practice': 'PracticeModeSheet',
  'practice_topic_focus': 'TopicSelectionSheet',
  'practice_weak_areas': 'WeakAreasSheet',
  'practice_exam_mode': 'SubjectSelectionSheet',
  'practice_source_practice': 'SourcePracticeSheet',
  'session_tracker_end': '_SessionEndDialog',
  'api_config_custom': '_CustomModelDialog',
  'configured_models': '_AiModelLoadingSheet',
};

Future<void> snap(
  WidgetTester t,
  GlobalKey key,
  String name, {
  bool popup = true,
}) async {
  final expectedWidget = popupWidgets[name];
  if (expectedWidget != null) {
    expect(
      find.byWidgetPredicate((w) => w.runtimeType.toString() == expectedWidget),
      findsOneWidget,
      reason: name,
    );
  }
  if (name.startsWith('llm_task_manager_')) {
    expect(find.byType(MenuItemButton), findsWidgets);
  } else if (popup) {
    final modal = find.byElementPredicate((e) {
      if (e.widget is! Text) return false;
      final route = ModalRoute.of(e);
      return route is PopupRoute && route.isCurrent;
    });
    expect(modal, findsWidgets, reason: '$name must show a foreground popup');
  }
  await expectLocalViewport(key, 'popups/$name');
  // Thin antialiased glyphs on colored surfaces are misread at 1x.
  final sample = const {
    'planner_availability',
    'settings_encryption',
    'subject_detail_edit',
    'mentor_report',
    'settings_sign_out',
    'tutor_canvas',
    'seeded_topics',
    'subject_detail_dependencies',
    'settings_font_size',
    'settings_about_studyking',
    'question_bank_edit',
    'tutor_image',
    'backup_password',
    'upload_filled',
    'llm_task_manager_filter',
    'llm_task_manager_session',
    'session_tracker_end',
    'planner_create',
    'planner_roadmap_edit',
  }.contains(name.replaceFirst(RegExp(r'_(768|800|844|1024|1440)$'), ''));
  if (t.any(find.byType(DatePickerDialog))) {
    // Flutter's stock date grid uses seven 45.7dp columns on phones.
    for (final guideline in [
      iOSTapTargetGuideline,
      labeledTapTargetGuideline,
      textContrastGuideline,
    ]) {
      await expectLater(t, meetsGuideline(guideline));
    }
  } else {
    await expectAccessible(t, checkContrast: !sample);
  }
  if (sample) {
    final root = key.currentWidget!;
    final size = t.view.physicalSize;
    t.view.physicalSize = size * 3;
    await t.pumpWidget(
      FittedBox(
        child: SizedBox.fromSize(
          size: size,
          child: MediaQuery(
            data: MediaQueryData(size: size),
            child: root,
          ),
        ),
      ),
    );
    // One frame is enough for contrast sampling; pumpAndSettle would hang on
    // screens with an ongoing spinner or animation.
    await t.pump(const Duration(milliseconds: 100));
    expect(t.takeException(), isNull);
    await expectLater(t, meetsGuideline(textContrastGuideline));
  }
}

void main() {
  setUpAll(loadVisualFonts);
  // Tests open Hive boxes for their fixtures; close them after each test so a
  // later screen cannot render differently depending on test order.
  tearDown(() async {
    await Hive.close();
  });
  for (final page in pages.keys) {
    for (final size in [phone, landscape]) {
      testWidgets('page $page ${size.width}', (t) async {
        final key = GlobalKey();
        await openPage(t, page, key, size: size);
        expect(t.getSize(find.byKey(key)), size);
        await snap(t, key, '${page}_${size.width.toInt()}', popup: false);
      });
    }
  }
  void flow(String screen, String name, List<Finder> path) {
    final wide = const {
      'settings_theme',
      'source_detail_delete',
      'subject_detail_menu',
      'question_bank_edit',
      'practice_quick_practice',
      'tutor_canvas',
      'planner_roadmap_edit',
      'session_tracker_end',
      'mentor_report',
      'api_config_custom',
      'profile_avatar',
      'focus_timer_help',
      'content_library_delete',
      'startup_error_reset',
      'session_history_export',
    }.contains('${screen}_$name');
    for (final size in [
      phone,
      if (wide) tablet,
      if (wide) landscape,
      if (wide) desktop,
    ]) {
      final suffix = size == phone ? '' : '_${size.width.toInt()}';
      testWidgets('$screen $name$suffix', (t) async {
        final key = GlobalKey();
        if (name == 'automatic_backup') {
          await t.runAsync(
            () => Hive.openBox(HiveBoxNames.settings, bytes: Uint8List(0)),
          );
        }
        await openPage(
          t,
          screen,
          key,
          size: size,
          mode: size == phone ? ThemeMode.light : ThemeMode.dark,
        );
        if (screen == 'lesson_detail') await t.pump(const Duration(seconds: 2));
        for (final target in path) {
          await tap(t, target);
        }
        expect(t.getSize(find.byKey(key)), size);
        await snap(t, key, '${screen}_$name$suffix');
      });
    }
  }

  final text = find.text;
  final tool = find.byTooltip;
  final more = tool('More options');
  final menu = tool('Show menu');
  for (final state in [
    'guide',
    'empty_practice',
    'empty_exam',
    'failed_exam',
    'upload_exit',
  ]) {
    testWidgets('secondary $state', (t) async {
      final key = GlobalKey();
      const mode = ThemeMode.light;
      final pipeline = state == 'upload_exit' ? DelayedUploadPipeline() : null;
      final child = switch (state) {
        'guide' => buildGuideGolden(mode, navigation: true),
        'empty_practice' => buildPracticeSessionGolden(mode, empty: true),
        'upload_exit' => buildUploadGolden(mode, pipeline: pipeline),
        _ => buildExamGolden(
          mode,
          empty: state == 'empty_exam',
          failed: state == 'failed_exam',
        ),
      };
      await openPage(
        t,
        state,
        key,
        custom: screenGoldenApp(
          child,
          locale: const Locale('en'),
          theme: mode,
          pushed: true,
        ),
      );
      if (state == 'guide') {
        await tap(t, text('AI Tutor'));
        expect(find.textContaining('Please create a subject'), findsOneWidget);
      } else if (state == 'upload_exit') {
        await t.enterText(
          find.byType(TextField).first,
          'Physics revision notes',
        );
        await t.enterText(
          find.byType(TextField).last,
          'Momentum is the product of mass and velocity.',
        );
        await t.pump();
        final submit = text('Upload & Analyze');
        await t.ensureVisible(submit);
        await t.pump();
        await t.tap(submit);
        await t.pump();
        await t.binding.handlePopRoute();
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        expect(text('Upload in Progress'), findsOneWidget);
      } else {
        expect(
          text(
            state == 'failed_exam' ? 'Unknown error' : 'No Questions Available',
          ),
          findsWidgets,
        );
      }
      await snap(t, key, state);
      if (pipeline != null) {
        await t.pumpWidget(const SizedBox.shrink());
        pipeline.completer.complete();
        await t.pump();
      }
    });
  }
  for (final label in [
    'Export PDF',
    'Export CSV',
    'Export Progress CSV',
    'JSON',
    'Progress Analytics',
    'Export Backup',
  ]) {
    flow('dashboard', label.toLowerCase().replaceAll(' ', '_'), [text(label)]);
  }
  for (final weak in [false, true]) {
    testWidgets('next up picker weak=$weak', (t) async {
      final key = GlobalKey();
      await openPage(
        t,
        'dashboard',
        key,
        custom: buildDashboardGolden(
          locale: const Locale('en'),
          theme: ThemeMode.light,
          shell: true,
          nextUp: true,
        ),
      );
      await tap(
        t,
        text(weak ? 'Practice weak areas' : 'Due for spaced repetition review'),
      );
      expect(find.byType(BottomSheet), findsOneWidget);
      await snap(t, key, weak ? 'dashboard_weak' : 'dashboard_due');
    });
  }
  for (final manual in [true, false]) {
    testWidgets('imported questions manual=$manual', (t) async {
      final key = GlobalKey();
      await openPage(
        t,
        'practice',
        key,
        custom: buildPracticeGolden(
          locale: const Locale('en'),
          theme: ThemeMode.light,
          importedOnly: true,
        ),
      );
      if (manual) {
        await tap(t, text('Manual'));
        expect(text('No Questions Available'), findsOneWidget);
        await snap(t, key, 'practice_no_manual_questions');
        return;
      }
      await tap(t, text('Topic Focus'));
      expect(text('No topics available'), findsOneWidget);
      await snap(t, key, 'practice_no_topics');
    });
  }
  flow('dashboard', 'sensitive', [
    text('Export Backup'),
    text('Exclude sensitive data'),
  ]);
  for (final entry in const <QuestionType, String>{
    QuestionType.audioRecording:
        'Explain Newton’s second law in your own words.',
    QuestionType.fileUpload:
        'Attach your lab report for the acceleration experiment.',
    QuestionType.typedAnswer: 'What is the SI unit of force?',
    QuestionType.essay:
        'Compare kinetic and potential energy using a roller coaster as an example.',
    QuestionType.stepByStep: 'Show each step as you solve 3x + 2 = 14.',
    QuestionType.mathExpression: 'Write the derivative of f(x) = 3x² + 2x.',
    QuestionType.graphDrawing:
        'Graph the line y = 2x + 1 and mark the intercept.',
    QuestionType.canvas: 'Draw a free-body diagram for a book on a table.',
    QuestionType.multiChoice: 'Which of these numbers are prime?',
  }.entries) {
    final type = entry.key;
    testWidgets('question input ${type.name}', (t) async {
      if (type == QuestionType.audioRecording) {
        final original = RecordPlatform.instance;
        RecordPlatform.instance = FakeDeniedPermissionRecordPlatform();
        addTearDown(() => RecordPlatform.instance = original);
      }
      final key = GlobalKey();
      final prompt = Question(
        id: 'q1',
        type: type,
        text: entry.value,
        subjectId: 'subject-a',
        topicId: 'topic-1',
        options: type == QuestionType.multiChoice
            ? const ['2', '9', '11', '15']
            : const [],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      const mode = ThemeMode.light;
      await openPage(
        t,
        'practice_session',
        key,
        custom: screenGoldenApp(
          buildPracticeSessionGolden(mode, prompt: prompt),
          locale: const Locale('en'),
          theme: mode,
          pushed: true,
        ),
      );
      expect(text(entry.value), findsWidgets);
      if (type == QuestionType.graphDrawing) {
        final hint = text('Draw your graph here');
        final origin = t.getCenter(hint);
        await snap(t, key, 'graph_empty', popup: false);
        // Start horizontally to claim the gesture before the page scrolls.
        final stroke = await t.startGesture(origin + const Offset(-100, 100));
        await stroke.moveBy(const Offset(40, 0));
        await t.pump();
        await stroke.moveTo(origin + const Offset(40, -100));
        await stroke.up();
        await settle(t);
        expect(hint, findsNothing);
      }
      if (type == QuestionType.multiChoice) {
        await tap(t, text('11'));
        await tap(t, text('2').first);
      }
      if (type == QuestionType.typedAnswer) {
        await t.enterText(find.byType(TextField).first, 'Newton (N)');
        await settle(t);
      }
      await snap(t, key, 'answer_${type.name}', popup: false);
      if (type == QuestionType.audioRecording) {
        await tap(t, text('Start recording'));
        expect(text('Microphone Permission Required'), findsOneWidget);
        await snap(t, key, 'record_permission');
      }
    });
  }
  testWidgets('audio capability notice', (t) async {
    selectUploadFile('physics-lecture.mp3');
    final key = GlobalKey();
    await openPage(
      t,
      'upload',
      key,
      custom: screenGoldenApp(
        buildUploadGolden(
          ThemeMode.light,
          foregroundOnly: true,
          pipeline: DelayedUploadPipeline(),
        ),
        locale: const Locale('en'),
        theme: ThemeMode.light,
        pushed: true,
      ),
    );
    await t.enterText(find.byType(TextField).first, 'Physics lecture');
    await t.pump();
    await t.tap(find.widgetWithText(ActionChip, 'File'));
    await t.pump();
    final submit = text('Upload & Analyze');
    await t.ensureVisible(submit);
    await t.pump();
    await t.tap(submit);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(text('Model Capability Notice'), findsOneWidget);
    await snap(t, key, 'audio_capability');
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('malformed CSV details', (t) async {
    final key = GlobalKey();
    await openPage(t, 'question_bank', key);
    await tap(t, tool('Export Backup'));
    await t.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('studyking-csv');
      addTearDown(() => dir.delete(recursive: true));
      final csv = File('${dir.path}/questions.csv');
      await csv.writeAsString(
        'id,text,type,difficulty,subjectId,topicId,sourceIds,options,correctAnswer,explanation,model,createdAt,updatedAt\n'
        'q9,What is 2+2?,0,1,sub1,t1,,,4,,,2024-01-01T00:00:00,2024-01-01T00:00:00\n'
        'incomplete question row\n',
      );
      const picker = MethodChannel('miguelruivo.flutter.plugins.filepicker');
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        picker,
        (call) async => [
          {'path': csv.path, 'name': 'questions.csv', 'size': csv.lengthSync()},
        ],
      );
      addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
      await t.tap(text('Import Backup (CSV)'));
      await t.pumpAndSettle();
      for (var i = 0; i < 100 && text('Details').evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await t.pump();
      }
    });
    await settle(t);
    await tap(t, text('Details'));
    expect(text('incomplete question row'), findsOneWidget);
    await snap(t, key, 'csv_errors');
  });
  testWidgets('practice exam history', (t) async {
    final key = GlobalKey();
    await t.runAsync(() async {
      final box = await Hive.openBox(
        HiveBoxNames.examResults,
        bytes: Uint8List(0),
      );
      for (final score in [7, 9]) {
        await box.put('exam-$score', {
          'id': 'exam-$score',
          'studentId': 'test-student-1',
          'result': {
            'accuracy': score / 10,
            'totalCorrect': score,
            'totalIncorrect': 10 - score,
            'totalSkipped': 0,
            'startTime': DateTime(2026, 1, score).toIso8601String(),
          },
        });
      }
    });
    await openPage(t, 'practice', key);
    await tap(t, text('Exam History'));
    expect(text('2026-01-09'), findsOneWidget);
    await snap(t, key, 'exam_history');
  });
  for (final state in ['plan', 'schedule', 'reply']) {
    testWidgets('conversation $state', (t) async {
      final key = GlobalKey();
      final llm = mentor.FakeLlmService(
        reply: switch (state) {
          'plan' =>
            'A 30-day calculus plan can start with limits and build up to derivatives and integrals.',
          'schedule' =>
            'Let’s reserve a lesson to work through linear equations.',
          _ =>
            'Choose two points on the line. Divide the change in height by the horizontal distance between them. What slope do you get for (1, 2) and (3, 6)?',
        },
        planningIntentResponse: switch (state) {
          'plan' => mentor.planCalculus30IntentResponse,
          'schedule' => mentor.scheduleAlgebraResolvedIntentResponse,
          _ => mentor.noMatchIntentResponse,
        },
      );
      await openPage(
        t,
        'mentor',
        key,
        custom: buildMentorGolden(
          const Locale('en'),
          ThemeMode.light,
          1,
          llm: llm,
          clock: _StudyClock(),
          topics: [
            Topic(
              id: 'topic-algebra',
              title: 'Algebra',
              subjectId: 'math',
              description: 'Solving linear equations',
              syllabusText: 'Algebra',
            ),
            Topic(
              id: 'topic-geometry',
              title: 'Geometry',
              subjectId: 'math',
              description: 'Angles and triangles',
              syllabusText: 'Geometry',
            ),
          ],
        ),
      );
      await t.enterText(find.byType(TextField), switch (state) {
        'plan' => 'Plan for learning calculus in 30 days',
        'schedule' => 'I want to schedule a lesson about algebra',
        _ => 'How do I find the slope of a line?',
      });
      await t.pump();
      await t.tap(find.byIcon(Icons.send_rounded));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump(const Duration(milliseconds: 500));
      if (state == 'reply') {
        await settle(t);
        expect(
          find.textContaining('Choose two points', findRichText: true),
          findsWidgets,
        );
      }
      await snap(t, key, 'mentor_$state', popup: state != 'reply');
    });
  }
  testWidgets('settings quiet hours', (t) async {
    final key = GlobalKey();
    await openPage(
      t,
      'settings',
      key,
      custom: buildDashboardGolden(
        locale: const Locale('en'),
        theme: ThemeMode.light,
        variant: 'settings',
        prepBudget: true,
      ),
    );
    await tap(t, text('Set quiet hours'));
    expect(find.byType(ModalBarrier), findsWidgets);
    await snap(t, key, 'quiet_hours');
  });
  flow('tutor', 'complete', [
    more,
    text('End Lesson'),
    text('End Lesson').last,
  ]);
  testWidgets('voice permission', (t) async {
    final key = GlobalKey();
    await openPage(
      t,
      'tutor',
      key,
      custom: buildTutorGolden(
        const Locale('en'),
        ThemeMode.light,
        1,
        microphonePermission: false,
      ),
    );
    await tap(t, tool('Voice Input'));
    expect(text('Microphone Permission Required'), findsOneWidget);
    await snap(t, key, 'voice_permission');
  });
  for (final phase in ['running', 'exit', 'before', 'mid', 'error']) {
    final exit = phase == 'exit';
    testWidgets('focus timer $phase', (t) async {
      final key = GlobalKey();
      await openPage(
        t,
        'focus_timer',
        key,
        custom: focusStateGolden(cap: phase),
      );
      await tap(t, text('Got it'));
      await tap(t, find.byType(Switch));
      // The active timer pulses continuously.
      final start = find.textContaining('Focus for ');
      await t.ensureVisible(start);
      await t.pump();
      await t.tap(start);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      if (phase != 'before') {
        expect(find.byType(FocusTimerWidget), findsOneWidget);
      }
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      if (exit) {
        await t.binding.handlePopRoute();
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        expect(text('Stay'), findsOneWidget);
      }
      await snap(t, key, 'focus_$phase', popup: phase != 'running');
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
  flow('practice', 'empty_source', [
    text('Source Practice'),
    text('Geometry handout'),
  ]);
  flow('practice', 'source_actions', [text('Source Practice'), menu]);
  flow('question_bank', 'bulk_delete', [
    tool('Select multiple'),
    find.textContaining('A 2 kg cart'),
    tool('Delete selected'),
  ]);
  for (final subject in ['AP Physics 1', 'Urban geography']) {
    testWidgets('save $subject', (t) async {
      final key = GlobalKey();
      await openPage(t, 'subject_selection', key);
      await t.enterText(find.byType(TextField).first, subject);
      await settle(t);
      // Saving keeps the app bar spinner active behind the confirmation.
      await t.tap(text('Save'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      final seeded = subject == 'AP Physics 1';
      expect(
        text(seeded ? 'Topics Created' : 'Subject created successfully'),
        findsOneWidget,
      );
      await snap(t, key, seeded ? 'seeded_topics' : 'upload_prompt');
    });
  }
  testWidgets('resume focus after restart', (t) async {
    final key = GlobalKey();
    await openPage(
      t,
      'focus_timer',
      key,
      custom: focusStateGolden(interrupted: true),
    );
    expect(text('Resume focus session?'), findsOneWidget);
    await snap(t, key, 'resume_focus');
  });
  testWidgets('planner workload warning', (t) async {
    final key = GlobalKey();
    await openPage(t, 'planner', key);
    await t.enterText(find.byType(TextField).at(0), '90');
    await t.enterText(find.byType(TextField).at(1), '4');
    await settle(t);
    final generate = text('Generate Plan');
    await t.ensureVisible(generate);
    await t.pump();
    await t.tap(generate);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(text('Check your plan'), findsOneWidget);
    await snap(t, key, 'plan_feasibility');
  });
  for (final action in ['all', 'menu', 'Cancel', 'Reschedule lesson']) {
    testWidgets('scheduled $action', (t) async {
      final key = GlobalKey();
      await openPage(
        t,
        'planner',
        key,
        custom: buildPlannerGolden(
          const Locale('en'),
          ThemeMode.light,
          1,
          'student',
          populated: true,
          scheduled: true,
        ),
      );
      if (action == 'all') {
        await tap(t, text('1 more...'));
      } else {
        await tap(
          t,
          find
              .descendant(
                of: find.byType(ScheduledLessonsSection),
                matching: more,
              )
              .first,
        );
        if (action != 'menu') await tap(t, text(action));
      }
      expect(find.byType(ModalBarrier), findsWidgets);
      await snap(
        t,
        key,
        'scheduled_${action.toLowerCase().replaceAll(' ', '_')}',
      );
    });
  }
  flow('practice', 'source_practice', [text('Source Practice')]);
  flow('session_history', 'delete', [tool('Delete Session')]);
  for (final success in [true, false]) {
    testWidgets('configured models $success', (t) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: success ? 200 : 503,
          responseBody:
              '{"data":[{"id":"openai/gpt-4o-mini","name":"GPT-4o Mini"},{"id":"anthropic/claude-3","name":"Claude 3"}]}',
        ),
      );
      final key = GlobalKey();
      await openPage(
        t,
        'settings',
        key,
        custom: buildDashboardGolden(
          locale: const Locale('en'),
          theme: ThemeMode.light,
          variant: 'settings',
          configured: true,
        ),
      );
      await tap(t, text('AI Model'));
      if (success) expect(text('Claude 3'), findsOneWidget);
      await snap(t, key, success ? 'configured_models' : 'models_unavailable');
    });
  }
  for (final extension in [true, false]) {
    testWidgets('returning to dashboard $extension', (t) async {
      final key = GlobalKey();
      await openPage(t, 'dashboard', key);
      final context = t.element(find.byType(Scaffold).last);
      final l10n = AppLocalizations.of(context)!;
      if (extension) {
        unawaited(showPlanExtensionDialog(context, l10n, 5));
      } else {
        unawaited(
          showOrphanedSessionDialog(
            context,
            l10n,
            'Linear equations',
            '10:15 AM',
          ),
        );
      }
      await settle(t);
      expect(find.byType(ModalBarrier), findsWidgets);
      await snap(t, key, extension ? 'extend_plan' : 'orphaned_session');
    });
  }
  flow('subject_detail', 'add', [text('Topics'), tool('Add Topic')]);
  flow('subject_detail', 'edit', [text('Topics'), menu, text('Edit Topic')]);
  flow('subject_detail', 'dependencies', [
    text('Topics'),
    menu,
    text('Dependencies'),
  ]);
  flow('subject_detail', 'delete_topic', [
    text('Topics'),
    menu,
    text('Delete'),
  ]);
  flow('subject_detail', 'session', [text('History'), text('Session 1')]);
  flow('session_tracker', 'end', [text('Start'), text('End')]);
  flow('session_tracker', 'exit', [text('Start'), tool('Back')]);

  flow('missed_question', 'review', [text('Review Mistakes')]);
  flow('tutor', 'call', [tool('Lesson by call')]);
  flow('tutor', 'voice', [more, text('Live voice')]);
  testWidgets('active lesson by call', (t) async {
    final key = GlobalKey();
    await openPage(t, 'tutor', key);
    await tap(t, tool('Lesson by call'));
    await tap(t, text('Start'));
    expect(find.byType(LiveVoiceDialog), findsOneWidget);
    await snap(t, key, 'active_call', popup: false);
    await t.pumpWidget(const SizedBox.shrink());
  });
  for (final state in [
    'caught_up',
    'retry',
    'prerequisites',
    'mistakes',
    'booking',
    'booking_time',
    'booking_date',
  ]) {
    testWidgets('study $state', (t) async {
      final key = GlobalKey();
      await openPage(
        t,
        state.startsWith('booking') ? 'planner' : 'practice',
        key,
      );
      final context = t.element(find.byType(Scaffold).last);
      switch (state) {
        case 'caught_up':
          SpacedRepetitionSheet.showAllCaughtUp(context);
        case 'retry':
          SpacedRepetitionSheet.showLoadError(context, onRetry: () {});
        case 'prerequisites':
          unawaited(
            PrerequisiteCheckService.showPrerequisiteDialog(
              context,
              unmetTopics: [
                Topic(
                  id: 't1',
                  subjectId: 'math',
                  title: 'Linear equations',
                  description: 'Solving for one variable',
                  syllabusText: 'Algebra',
                ),
              ],
              onPracticePrerequisites: () {},
            ),
          );
        case 'mistakes':
          unawaited(
            MistakeReviewWidget.show(
              context,
              mistakes: [
                MistakeEntry(
                  question: equation,
                  attempt: StudentAttempt(
                    id: 'a1',
                    studentId: 'learner',
                    questionId: equation.id,
                    subjectId: 'math',
                    timestamp: DateTime(2026),
                    userAnswer: '6',
                  ),
                  correctAnswer: '4',
                  explanation: equation.explanation,
                ),
              ],
              onScheduleLesson: (_) {},
              onRedo: () {},
              onTryVariant: (_) {},
            ),
          );
        default:
          unawaited(
            showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => LessonBookingSheet(
                topicId: 't1',
                topicTitle: 'Linear equations and inequalities',
                subjectId: 'math',
                clock: _StudyClock(),
                availabilityRepository: _Availability(),
                onSchedule: (_, _) async => true,
              ),
            ),
          );
      }
      await settle(t);
      if (state == 'booking_time') await tap(t, text('Change').last);
      if (state == 'booking_date') await tap(t, text('Change').first);
      expect(find.byType(ModalBarrier), findsWidgets);
      await snap(t, key, state);
    });
  }
  flow('source_detail', 'reprocess', [menu, text('Reprocess')]);
  flow('exam_session', 'exit', [text('Start Exam'), tool('Back')]);
  for (final state in ['notice', 'cap', 'cap_error', 'limit', 'limit_error']) {
    testWidgets('gate $state', (t) async {
      final key = GlobalKey();
      await openPage(t, state == 'notice' ? 'dashboard' : 'practice', key);
      final context = t.element(find.byType(Scaffold).last);
      final guard = _Limit(state.endsWith('error'));
      if (state == 'notice') {
        unawaited(
          showDialog<void>(
            context: context,
            builder: (_) => const LocalDataNotice(),
          ),
        );
      } else if (state.startsWith('cap')) {
        unawaited(
          enforceStudyCapBeforeStart(context, guard: guard, plannedMinutes: 30),
        );
      } else {
        unawaited(
          enforceStudyCapMidSession(
            context,
            guard: guard,
            elapsed: const Duration(minutes: 30),
          ),
        );
      }
      await settle(t);
      expect(find.byType(ModalBarrier), findsWidgets);
      await snap(t, key, state);
    });
  }
  for (final state in ['practice_resume', 'exam_resume', 'exam_expired']) {
    testWidgets('draft $state', (t) async {
      final key = GlobalKey();
      final exam = state.startsWith('exam');
      final start = state == 'exam_expired'
          ? DateTime(2024)
          : _StudyClock().now().subtract(const Duration(minutes: 5));
      final repo = FakeSessionDraftRepository()
        ..drafts.add(
          SessionDraft(
            id: state,
            studentId: exam ? 'test-student' : 'test-student-id',
            subjectId: exam ? 'sub1' : 'subject-a',
            kind: exam ? SessionDraftKind.exam : SessionDraftKind.practice,
            startedAt: start,
            updatedAt: start,
            currentIndex: 1,
            questionIds: const ['q1', 'q2'],
            answers: const [
              SessionDraftAnswer(
                questionId: 'q1',
                isCorrect: true,
                userAnswer: '4',
                timeSpentMs: 15000,
              ),
            ],
            examConfig: exam
                ? const {'durationMinutes': 30, 'questionCount': 2}
                : null,
          ),
        );
      final screen = exam ? 'exam_session' : 'practice_session';
      await openPage(
        t,
        screen,
        key,
        custom: ProviderScope(
          overrides: [
            studyCapGuardProvider.overrideWithValue(
              _Limit(false, reached: false),
            ),
            if (exam)
              examSessionServiceProvider.overrideWith(
                (ref) => ExamSessionService(
                  sessionRepo: FakeSessionRepository(),
                  studentIdService: FakeStudentIdService(),
                  clock: _StudyClock(),
                ),
              ),
            sessionDraftRepositoryProvider.overrideWithValue(repo),
          ],
          child: responsiveScreens['${screen}_screen']!(
            const Locale('en'),
            ThemeMode.light,
            1,
          ),
        ),
      );
      expect(
        text(
          state == 'exam_expired' ? 'Exam draft expired' : 'Resume session?',
        ),
        findsOneWidget,
      );
      await snap(t, key, state);
    });
  }
  for (final state in [
    'local',
    'password',
    'select',
    'method',
    'identity',
    'success',
    'partial',
    'unreadable',
    'dashboard_partial',
    'dashboard_unreadable',
  ]) {
    testWidgets('backup $state', (t) async {
      final key = GlobalKey();
      if (const {'select', 'method', 'identity', 'success'}.contains(state)) {
        await t.runAsync(() async {
          for (final name in [HiveBoxNames.subjects, HiveBoxNames.questions]) {
            await Hive.openBox(name, bytes: Uint8List(0));
          }
        });
      }
      final dashboard = state.startsWith('dashboard_');
      final export = dashboard || state == 'partial' || state == 'unreadable';
      await openPage(
        t,
        'settings',
        key,
        custom: buildDashboardGolden(
          locale: const Locale('en'),
          theme: ThemeMode.light,
          shell: dashboard,
          variant: dashboard
              ? null
              : export
              ? 'settings'
              : 'restore',
          partialBackup: export,
        ),
      );
      if (export) {
        await tap(t, text('Export Backup'));
        await tap(t, text('Export Backup').last);
        if (state.endsWith('unreadable')) {
          await tap(t, text('Export Backup').last);
        }
      } else if (state == 'password') {
        await tap(t, text('studyking_backup.1.skbak'));
      } else if (state != 'local') {
        await tap(t, find.textContaining('Latest'));
        if (state != 'select') {
          await tap(t, find.widgetWithText(FilledButton, 'Import Backup'));
        }
        if (state == 'identity' || state == 'success') {
          await tap(t, text('Overwrite all'));
          if (state == 'success') {
            await tap(t, find.widgetWithText(FilledButton, 'Import Backup'));
          }
        }
      }
      expect(find.byType(ModalBarrier), findsWidgets);
      await snap(t, key, 'backup_$state');
    });
  }
  for (final screen in [
    'flashcard_review',
    'practice_session',
    'upload',
    'exam_session',
  ]) {
    testWidgets('populated $screen', (t) async {
      final key = GlobalKey();
      await openPage(t, screen, key);
      switch (screen) {
        case 'flashcard_review':
          await tap(t, text('Show answer'));
          expect(text('Paris'), findsOneWidget);
        case 'practice_session':
          await tap(t, text('London'));
          expect(text('Submit Answer'), findsOneWidget);
        case 'upload':
          await t.enterText(find.byType(TextField).first, 'Physics • Week 3');
          await t.enterText(
            find.byType(TextField).last,
            'Forces and motion\nNewton’s second law relates net force to acceleration: F = ma. A 2 kg cart accelerates at 2 m/s². What is the net force?',
          );
          await settle(t);
        case 'exam_session':
          await tap(t, text('Start Exam'));
          expect(text('Submit Answer'), findsOneWidget);
      }
      await snap(t, key, '${screen}_filled', popup: false);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
  flow('startup_error', 'reset', [text('Reset local data')]);
  for (final label in [
    'Theme',
    'Font Size',
    'AI Model',
    'Request Timeout',
    'Reminder Time',
    'Mentor check-in frequency',
    'Session Duration',
    'Min interval',
    'Max interval',
    'Daily review limit',
    'Daily Study Cap',
    'Break Duration',
    'Total Study Sessions',
    'Total Tokens',
    'Automatic Backup',
    'Export Backup',
    'About StudyKing',
    'Sign Out',
  ]) {
    flow('settings', label.toLowerCase().replaceAll(' ', '_'), [text(label)]);
  }
  flow('question_bank', 'subject', [text('All subjects')]);
  flow('question_bank', 'type', [text('All types')]);
  flow('question_bank', 'source', [text('All sources')]);
  flow('question_bank', 'model', [text('All models')]);
  flow('question_bank', 'create', [tool('Create Question')]);
  flow('question_bank', 'actions', [menu]);
  flow('question_bank', 'edit', [menu, text('Edit')]);
  flow('question_bank', 'delete', [menu, text('Delete')]);
  flow('question_bank', 'export', [tool('Export Backup')]);
  flow('question_bank', 'format', [tool('Export Backup'), text('Export CSV')]);
  flow('question_bank', 'import', [
    tool('Export Backup'),
    text('Import Backup'),
  ]);
  flow('content_library', 'subjects', [text('All subjects')]);
  flow('content_library', 'types', [text('All types')]);
  flow('content_library', 'status', [text('All statuses')]);
  flow('content_library', 'sort', [tool('Sort by')]);
  flow('content_library', 'delete', [tool('Delete Source')]);
  flow('source_detail', 'topics', [tool('Edit')]);
  flow('source_detail', 'menu', [menu]);
  flow('source_detail', 'delete', [menu, text('Delete')]);
  flow('session_history', 'date', [text('Filter by Date')]);
  flow('session_history', 'export', [tool('Session History')]);
  flow('session_history', 'subject', [text('Filter by Subject')]);
  flow('session_history', 'dismiss', [text('Dismiss session')]);
  flow('session_tracker', 'subject', [text('Mathematics')]);
  flow('quick_guide', 'help', [tool('Help')]);
  flow('focus_timer', 'help', [tool('Help')]);
  flow('focus_timer', 'options', [text('Mathematics')]);
  flow('practice_session', 'exit', [tool('Back')]);
  flow('practice_session', 'create', [tool('Create Question')]);
  flow('settings', 'sensitive_warning', [
    text('Export Backup'),
    text('Include sensitive data'),
  ]);
  flow('settings', 'encryption', [
    text('Export Backup'),
    text('Export Backup').last,
  ]);
  flow('settings', 'clear_data', [
    text('Sign Out'),
    text('Clear all study data'),
  ]);
  flow('profile', 'avatar', [find.byKey(const Key('avatarPickerTrigger'))]);
  flow('profile', 'language', [find.byType(DropdownButton<String>)]);
  flow('profile', 'delete', [text('Delete')]);
  flow('upload', 'subject', [text('None')]);
  flow('lesson_detail', 'exit', [tool('Back')]);
  flow('subject_detail', 'menu', [more]);
  flow('subject_detail', 'delete', [more, text('Delete Subject')]);
  flow('api_config', 'backup', [
    find.byType(DropdownButtonFormField<LlmProvider>).last,
  ]);
  flow('api_config', 'backup_switch', [
    find.byType(DropdownButtonFormField<LlmProvider>).last,
    text('Ollama'),
  ]);
  flow('api_config', 'discard', [
    text('OpenRouter').first,
    text('Ollama'),
    text('OK'),
    tool('Back'),
  ]);
  flow('api_config', 'models', [text('gpt-4o-mini')]);
  flow('api_config', 'custom', [text('gpt-4o-mini'), text('Custom model…')]);
  flow('api_config', 'switch', [text('OpenRouter').first, text('Ollama')]);
  flow('dashboard', 'menu', [more]);
  flow('mentor', 'menu', [more]);
  flow('mentor', 'help', [more, text('What I Can Do')]);
  flow('mentor', 'clear', [more, text('Clear conversation')]);
  flow('mentor', 'report', [tool('Progress Report')]);
  flow('tutor', 'menu', [more]);
  flow('tutor', 'end', [more, text('End Lesson')]);
  flow('tutor', 'clear', [more, text('Clear conversation')]);
  flow('tutor', 'exit', [tool('Back')]);
  flow('tutor', 'image', [tool('Capture Image')]);
  flow('tutor', 'canvas', [tool('Open drawing canvas')]);
  flow('llm_task_manager', 'filter', [text('All types')]);
  flow('llm_task_manager', 'session', [text('All sessions')]);
  flow('planner', 'availability', [text('Edit')]);
  flow('planner', 'hours', [text('Edit'), text('14:00')]);
  flow('planner', 'blackout', [text('Edit'), text('Add date')]);
  flow('planner', 'menu', [more]);
  flow('planner', 'switch', [tool('Switch study plan')]);
  flow('planner', 'catch_up', [more, text('Catch Up')]);
  flow('planner', 'regenerate', [more, text('Regenerate Plan')]);
  flow('planner', 'create', [text('Roadmaps'), text('Create Roadmap')]);
  flow('planner', 'roadmap_menu', [text('Roadmaps'), menu]);
  flow('planner', 'roadmap_edit', [text('Roadmaps'), menu, text('Edit')]);
  flow('planner', 'roadmap_delete', [text('Roadmaps'), menu, text('Delete')]);
  for (final mode in [
    'Quick Practice',
    'Spaced Repetition',
    'Topic Focus',
    'Weak Areas',
    'Exam Mode',
    'Review Pending Mistakes',
  ]) {
    flow('practice', mode.toLowerCase().replaceAll(' ', '_'), [text(mode)]);
  }
}
