// What single pages do differently in the experimental 2077 interface: where
// they end, what stands in their heads, and what is not said twice.

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/conversation_input.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/r99/r99_cover.dart';
import 'package:studyking/features/dashboard/presentation/widgets/city_cover.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_mode_card.dart';

import '../helpers/room_screens.dart';
import '../helpers/visual_goldens.dart';

const _desk = Size(1440, 900);

ThemeData _city(ThemeMode mode, {bool largeTouchTargets = false}) =>
    AppTheme.city2077Theme(
      brightness: mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
      largeTouchTargets: largeTouchTargets,
    );

final Map<String, ScreenBuild> _screens = roomScreens(
  RoomLook(
    theme: _city,
    sheet: (child) => Builder(
      builder: (context) =>
          N77Panel(style: N77Style.maybeOf(context)!, child: child),
    ),
  ),
);

Future<void> _open(WidgetTester tester, String name, Size size) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    _screens[name]!(const Locale('en'), ThemeMode.dark, 1),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

/// Where the sheet ends, or null if it goes on to the foot of the window.
double? _end(WidgetTester tester, Type on) =>
    R99Cover.maybeOf(tester.element(find.byType(on).first))!.foot.value;

Finder _head(String title) =>
    find.descendant(of: find.byType(N77Head), matching: find.text(title));

void main() {
  setUpAll(loadAppFonts);
  setUp(() => goldenTheme = _city);
  tearDown(() => goldenTheme = regularGoldenTheme);

  testWidgets('a short page ends its sheet and a long one does not', (
    tester,
  ) async {
    for (final (name, short) in [
      ('subject_list_screen', true),
      ('topic_list_screen', true),
      ('practice', false),
      ('focus_timer_screen', false),
    ]) {
      await _open(tester, name, _desk);
      expect(
        _end(tester, Scaffold),
        short ? inInclusiveRange(300, 670) : isNull,
        reason: name,
      );
    }
  });

  testWidgets('the mentor is asked right below its first words', (
    tester,
  ) async {
    await _open(tester, 'mentor', _desk);
    final field = tester.getRect(find.byType(ConversationInput));
    final offer = tester.getRect(find.text('Cheer me on'));
    expect(field.top - offer.bottom, lessThan(60));
    expect(_end(tester, ConversationInput), greaterThan(field.bottom));
    expect(find.text('Mentor'), findsOneWidget, reason: 'the tab, no name');

    // A phone has no room to show, and its field is where the thumb is.
    await _open(tester, 'mentor', phone);
    final bar = tester.getRect(find.byType(ConversationInput));
    expect(bar.top, greaterThan(500));
    expect(
      tester.getRect(find.text('Cheer me on')).bottom,
      lessThan(bar.top),
      reason: 'everything there is to ask can be seen',
    );
  });

  testWidgets('a head says what the page is, and one fact', (tester) async {
    for (final (name, title, fact) in [
      ('subject_detail_screen', 'Mathematics', null),
      ('exam_session_screen', 'Exam Configuration', 'Mathematics'),
      ('subject_list_screen', 'My Subjects', '2 subjects · 12 due'),
      ('question_bank_screen', 'Question Bank', '3 questions'),
      ('planner', 'Study Planner', 'Physics'),
      ('flashcard_review_screen', null, '1 of 1'),
    ]) {
      for (final size in [phone, _desk]) {
        await _open(tester, name, size);
        final reason = '$name ${size.width}';
        if (title != null) {
          expect(_head(title), findsOneWidget, reason: reason);
          expect(find.text(title), findsOneWidget, reason: reason);
        }
        if (fact != null) {
          expect(_head(fact), findsOneWidget, reason: reason);
        }
      }
    }
  });

  testWidgets('titles stand at one height, and begin at one line', (
    tester,
  ) async {
    final at = <String, Offset>{};
    for (final (name, title) in [
      ('subject_detail_screen', 'Mathematics'),
      ('exam_session_screen', 'Exam Configuration'),
      ('question_bank_screen', 'Question Bank'),
      ('llm_task_manager_screen', 'LLM Task Manager'),
      ('lesson_detail_screen', 'Algebra'),
      ('subject_selection_screen', 'Add Subject'),
      ('profile_screen', 'Profile'),
      ('focus_timer_screen', 'Focus'),
    ]) {
      await _open(tester, name, _desk);
      final place = tester.getTopLeft(_head(title));
      // An arrow before it takes the title to the right.
      at[name] = find.byType(BackButtonIcon).evaluate().isEmpty
          ? place
          : Offset(at.values.first.dx, place.dy);
    }
    expect(at.values.toSet(), hasLength(1), reason: '$at');
  });

  testWidgets('nothing is said twice', (tester) async {
    await _open(tester, 'practice', _desk);
    final due = find.ancestor(
      of: find.text('8 due'),
      matching: find.byType(PracticeModeCard),
    );
    expect(due, findsOneWidget);
    expect(
      find.descendant(of: due, matching: find.byType(N77Count)),
      findsNothing,
    );

    await _open(tester, 'home', _desk);
    expect(
      find.descendant(of: find.byType(CityCover), matching: find.text('Focus')),
      findsNothing,
      reason: 'the navigation has it',
    );
  });

  testWidgets('a question is added from the bar', (tester) async {
    await _open(tester, 'question_bank_screen', _desk);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.add),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the ways to ask about a lesson fit the window', (tester) async {
    double between() =>
        (tester.getCenter(find.text('AI Tutor')).dy -
                tester.getCenter(find.text('Lesson by call')).dy)
            .abs();
    await _open(tester, 'lesson_detail_screen', _desk);
    expect(between(), lessThan(4));
    await _open(tester, 'lesson_detail_screen', phone);
    // On a phone they stand below the text, which the list builds only there.
    await tester.scrollUntilVisible(
      find.text('AI Tutor'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(between(), greaterThan(40));
  });

  testWidgets('what counts up under a bar ends at the margins', (tester) async {
    await _open(tester, 'practice_session_screen', _desk);
    final bar = tester.getRect(
      find.descendant(
        of: find.byType(N77Bar),
        matching: find.byType(LinearProgressIndicator),
      ),
    );
    final title = tester.getTopLeft(find.byType(N77Head)).dx;
    expect(bar.left, moreOrLessEquals(title, epsilon: 1));
    expect(bar.right, moreOrLessEquals(_desk.width - 24, epsilon: 8));
  });
}
