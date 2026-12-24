// The screens of the golden registry as an interface with a room shows them,
// for the tests of the 1999 and of the 2077 one.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/theme/r99_han.dart';
import 'package:studyking/core/widgets/r99/r99_cloth.dart';
import 'package:studyking/core/widgets/empty_state_widget.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/providers/app_providers.dart' show ShellTab;
import 'package:studyking/core/widgets/r99/r99_cover.dart';
import 'package:studyking/core/widgets/r99/r99_page_turn.dart';
import 'package:studyking/features/focus_mode/presentation/widgets/focus_timer_widget.dart';
import 'package:studyking/features/questions/presentation/widgets/single_answer_widget.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/teaching/presentation/widgets/chat_bubble.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/main.dart';

import 'visual_goldens.dart';
import '../features/dashboard/presentation/dashboard_screen_golden_test.dart'
    show buildDashboardGolden;
import '../features/lessons/presentation/lesson_list_screen_golden_test.dart'
    show buildLessonGolden;
import '../features/mentor/presentation/mentor_screen_golden_test.dart'
    show buildMentorGolden;
import '../features/planner/presentation/planner_screen_golden_test.dart'
    show buildPlannerGolden;
import '../features/practice/presentation/screens/practice_screen_golden_test.dart'
    show buildPracticeGolden;
import '../features/screen_golden_matrix_test.dart' show screenGoldenEntries;
import '../features/teaching/presentation/tutor_screen_golden_test.dart'
    show buildTutorGolden;

/// What differs between the two: the theme, and what a
/// question is printed on.
typedef RoomLook = ({
  GoldenTheme theme,
  Widget Function(Widget child) sheet,
});

typedef ScreenBuild = Widget Function(Locale, ThemeMode, double);

/// The fonts the app ships, so widths are the real ones.
///
/// With [device] the face of the device too, which a test otherwise shows as
/// boxes. `STUDYKING_DEVICE_FONT` names a file to use for it: on a device,
/// Chinese comes from a face the Roboto of the SDK does not have.
Future<void> loadAppFonts({bool? device}) async {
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
  await R99Han.load();
  for (final pixelRatio in [1.0, 3.0]) {
    await R99Weave.load(pixelRatio);
  }
  final sdk = Platform.environment['FLUTTER_ROOT'];
  if (!(device ?? exportingScreenshots) || sdk == null) return;
  final roboto = FontLoader('Roboto');
  if (Platform.environment['STUDYKING_DEVICE_FONT'] case final own?) {
    roboto.addFont(File(own).readAsBytes().then(ByteData.sublistView));
    return roboto.load();
  }
  for (final weight in ['regular', 'medium', 'bold']) {
    final file = File(
      '$sdk/bin/cache/artifacts/material_fonts/roboto-$weight.ttf',
    );
    roboto.addFont(file.readAsBytes().then(ByteData.sublistView));
  }
  await roboto.load();
}

Widget roomApp(
  RoomLook look,
  ThemeMode mode,
  Widget home, [
  Locale? locale,
]) => MaterialApp(
  debugShowCheckedModeBanner: false,
  locale: locale,
  theme: look.theme(mode),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

/// A tab as the shell shows it, room and navigation included.
ScreenBuild _tab(RoomLook look, int index, ScreenBuild build) =>
    (locale, mode, scale) => roomApp(
      look,
      mode,
      StudyKingShell(
        selectedIndex: index,
        onSelected: (_) {},
        bodyContent: R99Place(
          cover: index == ShellTab.home.index,
          page: index,
          child: build(locale, mode, scale),
        ),
      ),
      locale,
    );

/// A page that has been opened on a tab, as the app shows it: beside the room.
ScreenBuild _pushed(
  RoomLook look,
  ScreenBuild build, [
  ShellTab on = ShellTab.home,
]) => on != ShellTab.home
    ? _tab(look, on.index, build)
    : (locale, mode, scale) => roomApp(
        look,
        mode,
        StudyKingShell(
          selectedIndex: on.index,
          onSelected: (_) {},
          bodyContent: R99Place(
            cover: true,
            page: on.index,
            child: Builder(
              builder: (context) => Navigator(
                observers: [?R99Cover.tabOf(context)?.observer],
                onGenerateInitialRoutes: (_, _) => [
                  MaterialPageRoute<void>(
                    builder: (_) => const SizedBox.shrink(),
                  ),
                  MaterialPageRoute<void>(
                    builder: (_) => build(locale, mode, scale),
                  ),
                ],
              ),
            ),
          ),
        ),
        locale,
      );

/// The registry leaves the application widget to its runner.
ScreenBuild _inApp(ScreenBuild build) =>
    (locale, mode, scale) => screenGoldenApp(
      build(locale, mode, scale),
      locale: locale,
      theme: mode,
      textScale: scale,
    );

/// States the registry does not reach: a conversation, a running timer, a
/// marked answer, an empty page and a page that waits.
Widget _states(RoomLook look, Locale locale, ThemeMode mode, double scale) {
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
            child: look.sheet(
              SingleAnswerWidget(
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

/// The tab on which a page is opened.
ShellTab _opener(String name) => switch (name) {
  _ when name.startsWith('subject_') || name.startsWith('topic_') =>
    ShellTab.subjects,
  _
      when name.startsWith('practice_') ||
          name.startsWith('question_') ||
          name.startsWith('exam_') =>
    ShellTab.practice,
  _ => ShellTab.home,
};

/// Every screen of the golden registry and the main tabs, by name.
Map<String, ScreenBuild> roomScreens(RoomLook look) => {
  'home': (locale, mode, scale) => buildDashboardGolden(
    locale: locale,
    theme: mode,
    textScale: scale,
    shell: true,
  ),
  'practice': _tab(
    look,
    2,
    (locale, mode, scale) =>
        buildPracticeGolden(locale: locale, theme: mode, textScale: scale),
  ),
  'mentor': _tab(look, 3, buildMentorGolden),
  'planner': _pushed(
    look,
    (locale, mode, scale) =>
        buildPlannerGolden(locale, mode, scale, 'student', populated: true),
  ),
  'lessons': _pushed(look, buildLessonGolden),
  'tutor': _pushed(look, buildTutorGolden),
  'states': _pushed(
    look,
    (locale, mode, scale) => _states(look, locale, mode, scale),
  ),
  for (final entry in screenGoldenEntries)
    entry.name: switch (entry.name) {
      'subject_list_screen' => _tab(look, 1, _inApp(entry.build)),
      'focus_timer_screen' => _tab(look, 4, _inApp(entry.build)),
      _ => _pushed(look, _inApp(entry.build), _opener(entry.name)),
    },
};

Future<void> hangPictures(WidgetTester tester) => tester.runAsync(() async {
  for (final element in find.byType(Image).evaluate()) {
    await precacheImage((element.widget as Image).image, element);
  }
});

Future<void> exportScreen(
  WidgetTester tester,
  GlobalKey key,
  String name, {
  double pixelRatio = 1,
}) async {
  final png = await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  await expectVisualGolden(png!, name);
}
