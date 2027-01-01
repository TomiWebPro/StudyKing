import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_conductor.dart';
import 'package:studyking/core/widgets/r99/r99_gaze.dart';
import 'package:studyking/core/widgets/r99/r99_light.dart';
import 'package:studyking/core/widgets/r99/r99_morph.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

late BuildContext _inside;

/// Under a conductor, as in the app.
Widget _conducted(
  R99Plate plate, {
  ValueGetter<bool>? isFirm,
  R99Gaze? gaze,
  R99Light? light,
}) => MaterialApp(
  home: R99Conductor(
    child: Builder(
      builder: (context) {
        _inside = context;
        return R99Morph(
          plate: plate,
          brightness: Brightness.dark,
          isFirm: isFirm,
          gaze: gaze,
          light: light,
        );
      },
    ),
  ),
);

void _touch(bool touched) => R99Conductor.touchOf(_inside)!.value = touched;

Widget _figure(R99Plate plate, {bool still = false}) => MaterialApp(
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: R99Morph(plate: plate, brightness: Brightness.dark),
    ),
  ),
);

/// Lets pictures decode, which needs real time.
Future<void> _decode(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump();
  }
}

List<String> _plates(WidgetTester tester) => [
  for (final image in tester.widgetList<Image>(find.byType(Image)))
    (image.image as AssetImage).assetName,
];

final Finder _film = find.descendant(
  of: find.byType(R99Morph),
  matching: find.byType(CustomPaint),
);

String _asset(R99Plate plate) => plate.asset(Brightness.dark);

void main() {
  setUp(() => imageCache.clear());

  group('seen from the side', () {
    late R99Gaze gaze;
    late R99Light light;
    setUp(() {
      gaze = R99Gaze(const TestVSync());
      light = R99Light(R99Plate.home);
    });
    tearDown(() {
      gaze.dispose();
      light.dispose();
    });

    Future<void> look(WidgetTester tester, Offset at) async {
      gaze.follow(at);
      for (var i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    testWidgets('it is drawn anew, and at night the lamp goes along', (
      tester,
    ) async {
      await tester.pumpWidget(
        _conducted(R99Plate.home, gaze: gaze, light: light),
      );
      await _decode(tester);
      await tester.pumpAndSettle();
      expect(_film, findsNothing);
      expect(light.lamp.value, Offset.zero);

      double flat() => tester
          .widget<Opacity>(
            find.ancestor(of: find.byType(Image), matching: find.byType(Opacity)),
          )
          .opacity;
      expect(flat(), 1);
      await look(tester, const Offset(1, -1));
      expect(_film, findsOneWidget);
      // Drawing the plate below it as well would only take time.
      expect(flat(), 0);
      // To the right and up, as the eye.
      expect(light.lamp.value.dx, closeTo(gaze.eye.dx, 1e-6));
      expect(light.lamp.value.dy, closeTo(-gaze.eye.dy, 1e-6));
      expect(light.lamp.value.dx, greaterThan(0.5));

      await look(tester, Offset.zero);
      expect(_film, findsNothing);
      expect(flat(), 1);
      expect(light.lamp.value, Offset.zero);
    });

    testWidgets('the lamp is back in its place before the object changes', (
      tester,
    ) async {
      await tester.pumpWidget(
        _conducted(R99Plate.home, gaze: gaze, light: light),
      );
      await _decode(tester);
      await look(tester, const Offset(1, 0));
      expect(light.lamp.value.dx, greaterThan(0.5));

      _touch(true);
      var last = light.lamp.value.dx;
      for (var i = 0; i < 9; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        // Quickly, but not from one frame to the next.
        expect(light.lamp.value.dx, inInclusiveRange(last - 0.35, last));
        last = light.lamp.value.dx;
      }
      expect(last, 0);
      _touch(false);
      await tester.pumpWidget(
        _conducted(R99Plate.subjects, gaze: gaze, light: light),
      );
      await _decode(tester);
      await tester.pump(R99Morph.change * 0.5);
      expect(light.lamp.value, Offset.zero);
      final passage = light.passage.value;
      expect((passage.from, passage.to), (R99Plate.home, R99Plate.subjects));
      expect(passage.share, inExclusiveRange(0, 1));

      await tester.pumpAndSettle();
      expect(light.passage.value, const R99Passage(R99Plate.subjects));
      // It has the measures of the other plate now, and follows again.
      await _decode(tester);
      await tester.pumpAndSettle();
      expect(light.lamp.value.dx, closeTo(gaze.eye.dx, 1e-6));
      await look(tester, Offset.zero);
    });

    testWidgets('under what is drawn over it the light stays as it is', (
      tester,
    ) async {
      await tester.pumpWidget(
        _conducted(R99Plate.home, gaze: gaze, light: light, isFirm: () => true),
      );
      await _decode(tester);
      await look(tester, const Offset(1, 0));
      expect(_film, findsOneWidget);
      expect(light.lamp.value, Offset.zero);
      await look(tester, Offset.zero);
    });
  });

  testWidgets('one object turns into the next and only that one stays', (
    tester,
  ) async {
    await tester.pumpWidget(_figure(R99Plate.home));
    await _decode(tester);
    await tester.pumpAndSettle();
    expect(_plates(tester), [_asset(R99Plate.home)]);

    await tester.pumpWidget(_figure(R99Plate.subjects));
    await _decode(tester);
    await tester.pump(R99Morph.change * 0.4);
    expect(_film, findsOneWidget);
    expect(_plates(tester), [_asset(R99Plate.home), _asset(R99Plate.subjects)]);

    await tester.pumpAndSettle();
    expect(_film, findsNothing);
    expect(_plates(tester), [_asset(R99Plate.subjects)]);
  });

  testWidgets('a change of mind runs the film backwards', (tester) async {
    await tester.pumpWidget(_figure(R99Plate.home));
    await _decode(tester);
    await tester.pumpWidget(_figure(R99Plate.subjects));
    await _decode(tester);
    await tester.pump(R99Morph.change * 0.3);
    expect(_film, findsOneWidget);

    await tester.pumpWidget(_figure(R99Plate.home));
    await tester.pumpAndSettle();
    expect(_plates(tester), [_asset(R99Plate.home)]);
  });

  testWidgets('a third tab waits for the second and is not lost', (
    tester,
  ) async {
    await tester.pumpWidget(_figure(R99Plate.home));
    await _decode(tester);
    await tester.pumpWidget(_figure(R99Plate.subjects));
    await _decode(tester);
    await tester.pump(R99Morph.change * 0.6);
    await tester.pumpWidget(_figure(R99Plate.focus));
    await tester.pumpAndSettle();
    await _decode(tester);
    await tester.pumpAndSettle();
    expect(_plates(tester), [_asset(R99Plate.focus)]);
  });

  testWidgets('the object gives way under a finger, and comes back', (
    tester,
  ) async {
    await tester.pumpWidget(_conducted(R99Plate.home));
    await _decode(tester);
    await tester.pumpAndSettle();
    expect(_film, findsNothing);

    _touch(true);
    await tester.pump();
    expect(_film, findsOneWidget, reason: 'it answers in the next frame');
    await tester.pumpAndSettle();
    expect(_film, findsOneWidget, reason: 'the finger is still there');

    _touch(false);
    await tester.pumpAndSettle();
    expect(_film, findsNothing);
    expect(_plates(tester), [_asset(R99Plate.home)]);
  });

  testWidgets('it stays where it is while something is drawn over it', (
    tester,
  ) async {
    await tester.pumpWidget(_conducted(R99Plate.focus, isFirm: () => true));
    await _decode(tester);
    await tester.pumpAndSettle();
    _touch(true);
    await tester.pump();
    expect(_film, findsNothing);
  });

  testWidgets('it lands in time, and the phone feels it once', (tester) async {
    final felt = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(_figure(R99Plate.home));
    await _decode(tester);
    await tester.pumpWidget(_figure(R99Plate.mentor));
    await _decode(tester);
    expect(felt, ['HapticFeedbackType.selectionClick']);
    await tester.pump(R99Morph.change - const Duration(milliseconds: 30));
    expect(felt, hasLength(1));
    await tester.pump(const Duration(milliseconds: 60));
    expect(felt.last, 'HapticFeedbackType.lightImpact');
    await tester.pumpAndSettle();
    expect(felt, hasLength(2));
    expect(_plates(tester), [_asset(R99Plate.mentor)]);
  });

  testWidgets('without animations the object is simply there', (tester) async {
    await tester.pumpWidget(_figure(R99Plate.home, still: true));
    await tester.pumpWidget(_figure(R99Plate.mentor, still: true));
    await tester.pump();
    expect(_film, findsNothing);
    expect(_plates(tester), [_asset(R99Plate.mentor)]);
  });
}
