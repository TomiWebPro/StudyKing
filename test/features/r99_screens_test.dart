// Every screen of the golden registry, and the main tabs, in the
// experimental 1999 interface: nothing may overflow, and text and tap targets
// must meet the same guidelines as in the regular one.
//
// With STUDYKING_SCREENSHOT_OUTPUT set, each cell is also written there as a
// PNG, plates and fonts included.

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/dialog_utils.dart';
import 'package:studyking/core/widgets/empty_state_widget.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/widgets/r99/r99_backdrop.dart';
import 'package:studyking/core/widgets/r99/r99_page_turn.dart';
import 'package:studyking/core/widgets/r99/r99_paper.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/core/widgets/snackbar_utils.dart';
import 'package:studyking/features/focus_mode/presentation/widgets/focus_timer_widget.dart';
import 'package:studyking/features/questions/presentation/widgets/single_answer_widget.dart';
import 'package:studyking/features/subjects/presentation/subject_list_screen.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/teaching/presentation/widgets/chat_bubble.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/main.dart';

import '../helpers/visual_goldens.dart';
import 'dashboard/presentation/dashboard_screen_golden_test.dart'
    show buildDashboardGolden;
import 'lessons/presentation/lesson_list_screen_golden_test.dart'
    show buildLessonGolden;
import 'mentor/presentation/mentor_screen_golden_test.dart'
    show buildMentorGolden;
import 'planner/presentation/planner_screen_golden_test.dart'
    show buildPlannerGolden;
import 'practice/presentation/screens/practice_screen_golden_test.dart'
    show buildPracticeGolden;
import 'screen_golden_matrix_test.dart' show screenGoldenEntries;
import 'teaching/presentation/tutor_screen_golden_test.dart'
    show buildTutorGolden;

typedef _Build = Widget Function(Locale, ThemeMode, double);

ThemeData _archive(ThemeMode mode, {bool largeTouchTargets = false}) =>
    AppTheme.archive1999Theme(
      brightness: mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
      largeTouchTargets: largeTouchTargets,
    );

/// The fonts the app ships, so widths are the real ones.
Future<void> _loadAppFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json'))
          as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(entry['family'] as String);
    for (final font in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

Widget _app(ThemeMode mode, Widget home) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: _archive(mode),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

/// A tab as the shell shows it, room and navigation included.
_Build _tab(int index, _Build build) =>
    (locale, mode, scale) => _app(
      mode,
      StudyKingShell(
        selectedIndex: index,
        onSelected: (_) {},
        bodyContent: R99Place(
          cover: index == ShellTab.home.index,
          child: build(locale, mode, scale),
        ),
      ),
    );

/// A pushed page on the wall its transition would bring.
_Build _pushed(_Build build) =>
    (locale, mode, scale) => _app(
      mode,
      Stack(
        fit: StackFit.expand,
        children: [
          R99Ground(style: R99Style.forBrightness(_archive(mode).brightness)),
          build(locale, mode, scale),
        ],
      ),
    );

/// The registry leaves the application widget to its runner.
_Build _inApp(_Build build) =>
    (locale, mode, scale) => screenGoldenApp(
      build(locale, mode, scale),
      locale: locale,
      theme: mode,
      textScale: scale,
    );

/// States the registry does not reach: a conversation, a running timer, a
/// marked answer, an empty page and a page that waits.
Widget _states(Locale locale, ThemeMode mode, double scale) {
  ConversationMessage said(MessageRole role, String text) =>
      ConversationMessage(
        id: '$role-$text',
        sessionId: 's',
        role: role,
        type: MessageType.text,
        content: text,
        timestamp: DateTime(2026, 12, 22),
      );
  return Scaffold(
    body: SingleChildScrollView(
      child: Column(
        children: [
          ChatBubble(
            message: said(MessageRole.student, 'Why is the sky blue?'),
            bubble: true,
          ),
          ChatBubble(
            message: said(
              MessageRole.mentor,
              'Air scatters short waves of light more than long ones, so blue '
              'reaches you from every direction.',
            ),
            bubble: true,
            onThumbsUp: () {},
            onThumbsDown: () {},
          ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: R99Paper(
              child: SingleAnswerWidget(
                options: const ['Refraction', 'Scattering'],
                correctAnswer: 'Scattering',
                selectedAnswer: 'Refraction',
                isCorrect: false,
                isSubmitted: true,
                isFeedbackVisible: true,
                onAnswerSelected: (_) {},
              ),
            ),
          ),
          FocusTimerWidget(
            plannedDurationMinutes: 25,
            elapsedSeconds: 540,
            isPaused: false,
            isActive: true,
            reduceMotion: true,
            onPause: () {},
            onResume: () {},
            onComplete: () {},
            onCancel: () {},
          ),
          SizedBox(
            height: 300,
            child: EmptyStateWidget(
              icon: Icons.history,
              title: 'No sessions yet',
              subtitle: 'Start studying to see them here',
              actionLabel: 'Start',
              onAction: () {},
            ),
          ),
          const LoadingIndicator(message: 'Loading'),
          const SizedBox(height: 40),
        ],
      ),
    ),
  );
}

final Map<String, _Build> _screens = {
  'home': (locale, mode, scale) => buildDashboardGolden(
    locale: locale,
    theme: mode,
    textScale: scale,
    shell: true,
  ),
  'practice': _tab(
    2,
    (locale, mode, scale) =>
        buildPracticeGolden(locale: locale, theme: mode, textScale: scale),
  ),
  'mentor': _tab(3, buildMentorGolden),
  'planner': _pushed(
    (locale, mode, scale) =>
        buildPlannerGolden(locale, mode, scale, 'student', populated: true),
  ),
  'lessons': _pushed(buildLessonGolden),
  'tutor': _pushed(buildTutorGolden),
  'states': _pushed(_states),
  for (final entry in screenGoldenEntries)
    entry.name: switch (entry.name) {
      'subject_list_screen' => _tab(1, _inApp(entry.build)),
      'focus_timer_screen' => _tab(4, _inApp(entry.build)),
      _ => _pushed(_inApp(entry.build)),
    },
};

Future<void> _hangPictures(WidgetTester tester) => tester.runAsync(() async {
  for (final element in find.byType(Image).evaluate()) {
    await precacheImage((element.widget as Image).image, element);
  }
});

Future<void> _export(WidgetTester tester, GlobalKey key, String name) async {
  final png = await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  await expectVisualGolden(png!, name);
}

void main() {
  setUpAll(_loadAppFonts);
  setUp(() {
    goldenTheme = _archive;
    AppRadius.squareCorners = true;
  });
  tearDown(() {
    goldenTheme = regularGoldenTheme;
    AppRadius.squareCorners = false;
  });

  for (final MapEntry(key: name, value: build) in _screens.entries) {
    for (final size in [phone, const Size(1440, 900)]) {
      testWidgets('$name ${size.width.toInt()}', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        for (final mode in [ThemeMode.dark, ThemeMode.light]) {
          final key = GlobalKey();
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpWidget(
            RepaintBoundary(
              key: key,
              child: build(const Locale('en'), mode, 1),
            ),
          );
          await tester.pumpAndSettle();
          await _hangPictures(tester);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$name ${mode.name}');
          if (exportingScreenshots) {
            await _export(
              tester,
              key,
              'goldens/r99_${name}_${size.width.toInt()}_${mode.name}.png',
            );
            continue;
          }
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        }
      });
    }
  }

  testWidgets('a confirmation and a message are paper too', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final key = GlobalKey();
    bool? answer;
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: _app(
          ThemeMode.dark,
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  showSuccessSnackBar(context, 'Saved to your plan');
                  answer = await showConfirmationDialog(
                    context,
                    title: 'Delete this session?',
                    message: 'Its answers stay in your history.',
                    destructive: true,
                  );
                },
                child: const Text('ask'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ask'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.getSize(find.byType(R99Paper)).width, 1440);
    if (exportingScreenshots) {
      await _export(tester, key, 'goldens/r99_notice_1440_dark.png');
    }

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
    expect(find.byType(R99Paper), findsNothing);
  });

  testWidgets('the shell shows a figure only where there is room', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final subjects = _screens['subject_list_screen']!;
    for (final (size, aside) in [
      (phone, false),
      (const Size(1440, 900), true),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(subjects(const Locale('en'), ThemeMode.dark, 1));
      await tester.pumpAndSettle();
      expect(
        find.text(R99Plate.subjects.caption),
        aside ? findsOneWidget : findsNothing,
      );
      final page = tester.getRect(find.byType(SubjectListScreen));
      expect(page.left, aside ? greaterThan(400) : 0);
      expect(page.right, size.width);
    }
  });
}
