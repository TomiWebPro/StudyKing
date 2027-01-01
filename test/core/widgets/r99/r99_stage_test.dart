import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/app_ui_style.dart';
import 'package:studyking/core/utils/sun.dart';
import 'package:studyking/core/widgets/n77/n77_arrival.dart';
import 'package:studyking/core/widgets/r99/r99_backdrop.dart';
import 'package:studyking/core/widgets/r99/r99_cloth.dart';
import 'package:studyking/core/widgets/r99/r99_rewind.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/core/widgets/r99/r99_stage.dart';
import 'package:studyking/core/widgets/r99/r99_surroundings.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => setState(() => _taps++),
    child: Text('taps $_taps'),
  );
}

/// Has no pictures at all.
class _EmptyBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      throw FlutterError('There is no $key');
}

Widget _app({
  required ThemeData theme,
  bool still = false,
  Widget child = const _Counter(),
  Future<Result<GeoPlace?>> Function()? findPlace,
}) => MaterialApp(
  theme: theme,
  themeAnimationStyle: AnimationStyle.noAnimation,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: still),
    child: R99Stage(
      clock: () => DateTime(2026, 12, 22, 20, 15),
      findPlace: findPlace ?? () async => Result.success(null),
      child: child!,
    ),
  ),
  home: Scaffold(body: Center(child: child)),
);

final _archive = AppTheme.archive1999Theme(brightness: Brightness.dark);

R99StageState _stage(WidgetTester tester) =>
    tester.state<R99StageState>(find.byType(R99Stage));

void main() {
  testWidgets('the regular theme gets no ground', (tester) async {
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));

    expect(find.byType(R99Ground), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('sends for the first picture before the room is there', (
    tester,
  ) async {
    imageCache.clear();
    final key = await AssetImage(
      R99Plate.home.asset(Brightness.dark),
    ).obtainKey(ImageConfiguration.empty);

    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));
    expect(imageCache.statusForKey(key).untracked, isTrue);

    await tester.pumpWidget(_app(theme: _archive));
    expect(find.byType(R99Room), findsNothing);
    expect(imageCache.statusForKey(key).tracked, isTrue);
  });

  testWidgets('has the cloth of the buttons woven before one is seen', (
    tester,
  ) async {
    // A screen of its own, whose threads no other test has asked for.
    tester.view.devicePixelRatio = 6;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));
    final before = R99Weave.ready.value;
    // Nothing on this page is made of cloth.
    await tester.pumpWidget(_app(theme: _archive));
    for (var i = 0; i < 200 && R99Weave.ready.value == before; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(R99Weave.ready.value, before + 1);
  });

  testWidgets('changing the interface keeps the open page and its state', (
    tester,
  ) async {
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme(), still: true));
    await tester.tap(find.byType(TextButton));
    await tester.pump();
    expect(find.text('taps 1'), findsOneWidget);

    await tester.pumpWidget(_app(theme: _archive, still: true));
    expect(find.byType(R99Ground), findsOneWidget);
    expect(find.text('taps 1'), findsOneWidget);

    await tester.pumpWidget(_app(theme: AppTheme.lightTheme(), still: true));
    expect(find.byType(R99Ground), findsNothing);
    expect(find.text('taps 1'), findsOneWidget);
  });

  testWidgets('the ground is painted once and does not keep the app busy', (
    tester,
  ) async {
    await tester.pumpWidget(_app(theme: _archive));
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the rewind hands over once, under cover, then leaves', (
    tester,
  ) async {
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));
    var covered = 0;
    _stage(tester).enter(AppUiStyle.archive1999, onCovered: () => covered++);
    await tester.pump();
    await tester.pump();
    expect(find.byType(R99Rewind), findsOneWidget);
    expect(covered, 0, reason: 'the old screen is still visible');

    await tester.pump(R99Rewind.length * 0.25);
    expect(covered, 1);

    await tester.pump(R99Rewind.length);
    await tester.pump();
    expect(find.byType(R99Rewind), findsNothing);
    expect(covered, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the rewind paints at every beat without an error', (
    tester,
  ) async {
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));
    _stage(tester).enter(AppUiStyle.archive1999);
    await tester.pump();
    for (var i = 0; i < 50; i++) {
      await tester.pump(R99Rewind.length ~/ 49);
      expect(tester.takeException(), isNull);
    }
    await tester.pump();
    expect(find.byType(R99Rewind), findsNothing);
  });

  testWidgets('a tap skips ahead but still changes the interface', (
    tester,
  ) async {
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));
    var covered = 0;
    _stage(tester).enter(AppUiStyle.archive1999, onCovered: () => covered++);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    await tester.tap(find.byType(R99Rewind));
    await tester.pump();
    expect(covered, 0, reason: 'the old screen is still visible');

    // It is covered in a moment, not cut off.
    await tester.pump(const Duration(milliseconds: 200));
    expect(covered, 1);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(find.byType(R99Rewind), findsNothing);
    expect(covered, 1);
    expect(find.text('taps 0'), findsOneWidget, reason: 'the page kept out');
  });

  testWidgets('a late tap leaves at once and changes nothing twice', (
    tester,
  ) async {
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));
    var covered = 0;
    _stage(tester).enter(AppUiStyle.archive1999, onCovered: () => covered++);
    await tester.pump();
    await tester.pump(R99Rewind.length * 0.5);
    expect(covered, 1);

    await tester.tap(find.byType(R99Rewind));
    await tester.pump();
    await tester.tap(find.byType(R99Rewind));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(find.byType(R99Rewind), findsNothing);
    expect(covered, 1);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('nothing of the old screen is left when it changes '
        '(${brightness.name})', (tester) async {
      const loud = Color(0xFFFF00FF);
      final edge = GlobalKey();
      ui.Image? shot;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: RepaintBoundary(
            key: edge,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: loud),
                R99Rewind(
                  now: DateTime(2026, 12, 22, 20, 15),
                  caption: '',
                  skipLabel: 'Skip',
                  onCovered: () {},
                  onDone: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1200));
      final boundary =
          edge.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      shot = boundary.toImageSync();
      final data = await tester.runAsync(shot.toByteData);
      var left = 0;
      for (var i = 0; i < data!.lengthInBytes; i += 4) {
        final red = data.getUint8(i), green = data.getUint8(i + 1);
        final blue = data.getUint8(i + 2);
        if (red > green + 60 && blue > green + 60) left++;
      }
      shot.dispose();
      expect(left, 0);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('it ends in the room when the picture is there '
        '(${brightness.name})', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const SizedBox(),
        ),
      );
      final plate = AssetImage(R99Plate.home.asset(brightness));
      await tester.runAsync(
        () => precacheImage(plate, tester.element(find.byType(SizedBox))),
      );
      final calls = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: R99Rewind(
            now: DateTime(2026, 12, 22, 20, 15),
            caption: '',
            skipLabel: 'Skip',
            onCovered: () => calls.add('covered'),
            landing: () {
              calls.add('landing');
              return (
                frame: const Rect.fromLTWH(-100, 0, 1066, 600),
                beside: 400,
                below: null,
              );
            },
            onDone: () => calls.add('done'),
          ),
        ),
      );
      for (var i = 0; i < 60; i++) {
        await tester.pump(R99Rewind.length ~/ 58);
        expect(tester.takeException(), isNull);
      }
      expect(calls, ['covered', 'landing', 'done']);
    });
  }

  testWidgets('without the picture of the room it still comes to its end', (
    tester,
  ) async {
    final calls = <String>[];
    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: _EmptyBundle(),
        child: MaterialApp(
          home: R99Rewind(
            now: DateTime(2026, 12, 22, 20, 15),
            caption: '',
            skipLabel: 'Skip',
            onCovered: () => calls.add('covered'),
            onDone: () => calls.add('done'),
          ),
        ),
      ),
    );
    for (var i = 0; i < 60; i++) {
      await tester.pump(R99Rewind.length ~/ 58);
      expect(tester.takeException(), isNull);
    }
    expect(calls, ['covered', 'done']);
  });

  group('the place of the reader', () {
    const shanghai = (latitude: 31.2, longitude: 121.5);
    const madrid = (latitude: 40.4, longitude: -3.7);

    /// What the page inside of the interface knows of it.
    GeoPlace? known(WidgetTester tester) =>
        R99Surroundings.maybeOf(tester.element(find.byType(_Counter)))?.place;

    testWidgets('is asked for in the 1999 interface only, and once', (
      tester,
    ) async {
      var asked = 0;
      Future<Result<GeoPlace?>> find() async {
        asked++;
        return Result.success(shanghai);
      }

      await tester.pumpWidget(
        _app(theme: AppTheme.lightTheme(), still: true, findPlace: find),
      );
      await tester.pump();
      expect(asked, 0);
      expect(known(tester), isNull);

      await tester.pumpWidget(
        _app(theme: _archive, still: true, findPlace: find),
      );
      await tester.pump();
      await tester.pump();
      expect(asked, 1);
      expect(known(tester), shanghai);
    });

    testWidgets('is looked up again when the app comes back', (tester) async {
      GeoPlace? place = shanghai;
      var fails = false;
      Future<Result<GeoPlace?>> find() async =>
          fails ? Result.failure('no zone') : Result.success(place);
      Future<void> comeBack() async {
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(_app(theme: _archive, findPlace: find));
      await tester.pumpAndSettle();
      place = madrid;
      await comeBack();
      expect(known(tester), madrid);

      // Whoever is somewhere does not get lost because the device is silent.
      fails = true;
      await comeBack();
      expect(known(tester), madrid);
    });

    testWidgets('reaches the rewind, and eyes stay shut until it is over', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          theme: AppTheme.lightTheme(),
          findPlace: () async => Result.success(shanghai),
        ),
      );
      ValueListenable<bool> hidden() => R99Surroundings.maybeOf(
        tester.element(find.byType(_Counter)),
      )!.hidden;
      expect(hidden().value, isFalse);
      _stage(tester).enter(AppUiStyle.archive1999);
      await tester.pump();
      await tester.pump();
      expect(tester.widget<R99Rewind>(find.byType(R99Rewind)).place, shanghai);
      expect(hidden().value, isTrue);

      await tester.pump(R99Rewind.length * 1.1);
      await tester.pump();
      expect(find.byType(R99Rewind), findsNothing);
      expect(hidden().value, isFalse);
    });
  });

  group('into 2077', () {
    final city = AppTheme.city2077Theme(brightness: Brightness.dark);

    Future<void> enter(WidgetTester tester, VoidCallback onCovered) async {
      _stage(tester).enter(AppUiStyle.city2077, onCovered: onCovered);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();
    }

    Future<void> run(WidgetTester tester, int frames) async {
      for (var i = 0; i < frames; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    testWidgets('hands over once, under cover, then leaves', (tester) async {
      await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));
      var covered = 0;
      await enter(tester, () => covered++);
      expect(find.byType(N77Arrival), findsOneWidget);
      expect(_stage(tester).isEntering, isTrue);
      expect(covered, 0, reason: 'the old screen is still visible');

      await run(tester, 20);
      expect(covered, 1);
      await run(tester, 130);
      expect(find.byType(N77Arrival), findsNothing);
      expect(_stage(tester).isEntering, isFalse);
      expect(covered, 1);
      expect(find.text('taps 0'), findsOneWidget);
    });

    testWidgets('the years begin where the reader is', (tester) async {
      await tester.pumpWidget(_app(theme: _archive));
      await tester.pumpAndSettle();
      await enter(tester, () {});
      expect(tester.widget<N77Arrival>(find.byType(N77Arrival)).year, 1999);
      await run(tester, 150);

      await tester.pumpWidget(_app(theme: city));
      _stage(tester).enter(AppUiStyle.archive1999);
      await tester.pump();
      expect(tester.widget<R99Rewind>(find.byType(R99Rewind)).year, 2077);
      await tester.pump(R99Rewind.length * 1.1);
      await tester.pump();
      expect(find.byType(R99Rewind), findsNothing);
    });

    testWidgets('the standard interface needs no way in', (tester) async {
      await tester.pumpWidget(_app(theme: city));
      var covered = 0;
      _stage(tester).enter(AppUiStyle.standard, onCovered: () => covered++);
      expect(covered, 1);
      expect(_stage(tester).isEntering, isFalse);
    });
  });

  testWidgets('without animations the change is immediate', (tester) async {
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme(), still: true));
    var covered = 0;
    _stage(tester).enter(AppUiStyle.archive1999, onCovered: () => covered++);
    await tester.pump();

    expect(covered, 1);
    expect(find.byType(R99Rewind), findsNothing);
  });

  testWidgets('a second request during a rewind is applied at once', (
    tester,
  ) async {
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));
    final calls = <String>[];
    _stage(tester)
      ..enter(AppUiStyle.archive1999, onCovered: () => calls.add('first'))
      ..enter(AppUiStyle.archive1999, onCovered: () => calls.add('second'));
    expect(calls, ['second']);

    await tester.pump();
    await tester.pump();
    await tester.pump(R99Rewind.length * 0.5);
    expect(calls, ['second', 'first']);
    await tester.pump(R99Rewind.length);
  });

  testWidgets('the rewind can be skipped by assistive technology', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));
    _stage(tester).enter(AppUiStyle.archive1999);
    await tester.pump();

    expect(
      tester.getSemantics(find.byType(R99Rewind)),
      isSemantics(label: 'Skip', isButton: true, hasTapAction: true),
    );
    await tester.pump(R99Rewind.length);
    handle.dispose();
  });
}
