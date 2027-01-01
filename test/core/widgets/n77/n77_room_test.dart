import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/utils/countdown.dart';
import 'package:studyking/core/widgets/n77/n77_room.dart';
import 'package:studyking/core/widgets/n77/n77_scene.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/core/widgets/r99/r99_surroundings.dart';

Widget _room({
  int thing = 0,
  R99Page page = R99Page.cover,
  bool still = false,
  Brightness brightness = Brightness.dark,
  Countdown? remaining,
  ValueListenable<bool>? hidden,
  ValueNotifier<({Offset gaze, double turn})>? pose,
  ValueNotifier<N77Stand?>? stand,
  ValueNotifier<double?>? foot,
}) => MaterialApp(
  theme: AppTheme.city2077Theme(brightness: brightness),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: R99Surroundings(
        place: null,
        hidden: hidden ?? ValueNotifier(false),
        child: N77Room(
          style: N77Style.forBrightness(brightness),
          thing: thing,
          page: page,
          railWidth: 148,
          remaining: remaining,
          pose: pose,
          stand: stand,
          foot: foot,
          clock: () => DateTime(2026, 12, 22, 20, 15),
        ),
      ),
    ),
  ),
);

Future<void> _pump(WidgetTester tester, Widget room) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(1280, 800);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(room);
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 120)),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  setUpAll(() => N77Scene.take(rootBundle));
  tearDownAll(N77Scene.release);

  testWidgets('the city lives while somebody can see it', (tester) async {
    final hidden = ValueNotifier(false);
    addTearDown(hidden.dispose);
    await _pump(tester, _room(hidden: hidden));
    await tester.pump(const Duration(seconds: 3));
    expect(tester.hasRunningAnimations, isTrue);

    hidden.value = true;
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(tester.hasRunningAnimations, isFalse, reason: 'behind the way in');

    hidden.value = false;
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
  });

  testWidgets('without animations everything stands still, and is there', (
    tester,
  ) async {
    final pose = ValueNotifier((gaze: Offset.zero, turn: 0.0));
    addTearDown(pose.dispose);
    await _pump(tester, _room(still: true, pose: pose));
    expect(tester.hasRunningAnimations, isFalse);
    final before = pose.value;

    await tester.pumpWidget(
      _room(still: true, pose: pose, thing: 3, page: R99Page.sheet),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isFalse);
    expect(pose.value, before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tells how the thing stands', (tester) async {
    final pose = ValueNotifier((gaze: Offset.zero, turn: 0.0));
    addTearDown(pose.dispose);
    await _pump(tester, _room(pose: pose));
    await tester.pump(const Duration(milliseconds: 200));
    final before = pose.value.turn;
    await tester.pump(const Duration(seconds: 1));
    expect(pose.value.turn, isNot(before));
  });

  testWidgets('ends its sheet where the page does, longer at once and shorter '
      'after the words', (tester) async {
    final stand = ValueNotifier<N77Stand?>(null);
    final foot = ValueNotifier<double?>(500);
    addTearDown(stand.dispose);
    addTearDown(foot.dispose);
    Widget room({bool still = false}) =>
        _room(page: R99Page.sheet, stand: stand, foot: foot, still: still);
    await _pump(tester, room());
    await tester.pump(const Duration(seconds: 1));
    expect(stand.value!.end, 500);

    foot.value = null;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(stand.value!.end, greaterThan(700));
    await tester.pump(const Duration(milliseconds: 200));
    expect(stand.value!.end, greaterThan(800), reason: 'below the window');

    foot.value = 400;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(stand.value!.end, greaterThan(800), reason: 'there may be words');
    await tester.pump(const Duration(milliseconds: 500));
    expect(stand.value!.end, 400);

    await tester.pumpWidget(room(still: true));
    foot.value = 600;
    await tester.pump();
    expect(stand.value!.end, 600, reason: 'nothing moves');
  });

  for (final brightness in Brightness.values) {
    testWidgets('changes its thing and can change its mind '
        '(${brightness.name})', (tester) async {
      await _pump(tester, _room(brightness: brightness));
      await tester.pump(const Duration(seconds: 2));
      for (final (thing, page) in [
        (2, R99Page.sheet),
        (4, R99Page.sheet),
        (0, R99Page.cover),
        (1, R99Page.sheet),
      ]) {
        await tester.pumpWidget(
          _room(brightness: brightness, thing: thing, page: page),
        );
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a session is a ring of light around the lens', (tester) async {
    final left = Countdown();
    addTearDown(left.dispose);
    await _pump(tester, _room(still: true, remaining: left));
    final painted = find
        .descendant(
          of: find.byType(N77Room),
          matching: find.byType(CustomPaint),
        )
        .first;
    int rings() {
      var count = 0;
      expect(
        painted,
        paints..everything((method, arguments) {
          if (method == #drawPath &&
              (arguments.last as Paint).style == PaintingStyle.stroke) {
            count++;
          }
          return true;
        }),
      );
      return count;
    }

    final before = rings();
    left.run(const Duration(minutes: 10), whole: const Duration(minutes: 25));
    await tester.pump();
    expect(rings(), greaterThan(before));
  });
}
