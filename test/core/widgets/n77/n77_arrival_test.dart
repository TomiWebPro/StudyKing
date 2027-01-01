import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/n77/n77_arrival.dart';
import 'package:studyking/core/widgets/n77/n77_scene.dart';

class _EmptyBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => throw StateError('no $key');
}

/// Written down in the order in which it happens.
late List<String> _calls;

Widget _app({Brightness brightness = Brightness.dark, AssetBundle? bundle}) {
  final arrival = N77Arrival(
    now: DateTime(2026, 12, 22, 20, 15),
    caption: 'Time is running forward',
    skipLabel: 'Skip',
    onCovered: () => _calls.add('covered'),
    onLeaving: () => _calls.add('leaving'),
    onDone: () => _calls.add('done'),
    landing: () => (
      frame: const Rect.fromLTWH(-40, 0, 960, 600),
      thing: 2,
      aside: const Offset(0.4, 0),
    ),
  );
  return MaterialApp(
    theme: AppTheme.city2077Theme(brightness: brightness),
    home: bundle == null
        ? arrival
        : DefaultAssetBundle(bundle: bundle, child: arrival),
  );
}

/// Lets it load its pictures, which takes real time.
Future<void> _load(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 120)),
  );
  await tester.pump();
  await tester.pump();
}

/// Lets [ms] go by in frames of a usual length.
Future<void> _run(WidgetTester tester, int ms, {int frame = 40}) async {
  for (var at = 0; at < ms; at += frame) {
    await tester.pump(Duration(milliseconds: frame));
    expect(tester.takeException(), isNull, reason: 'after $at ms');
  }
}

void main() {
  setUpAll(() => N77Scene.take(rootBundle));
  tearDownAll(N77Scene.release);
  setUp(() => _calls = []);

  for (final brightness in Brightness.values) {
    testWidgets('goes to the window and back, in this order '
        '(${brightness.name})', (tester) async {
      await tester.pumpWidget(_app(brightness: brightness));
      await _load(tester);
      await _run(tester, 600);
      expect(_calls, isEmpty, reason: 'the old interface is still seen');
      await _run(tester, 200);
      expect(_calls, ['covered']);
      await _run(tester, 3400);
      expect(_calls, ['covered']);
      await _run(tester, 1200);
      expect(_calls, ['covered', 'leaving', 'done']);
    });
  }

  testWidgets('waits for a frame that takes long', (tester) async {
    await tester.pumpWidget(_app());
    await _load(tester);
    await _run(tester, 400);
    // The first picture of the city took a second.
    await tester.pump(const Duration(seconds: 1));
    expect(_calls, isEmpty);
    await _run(tester, 300);
    expect(_calls, ['covered']);
  });

  testWidgets('comes to an end where every frame takes long', (tester) async {
    await tester.pumpWidget(_app());
    await _load(tester);
    await _run(tester, 7500, frame: 500);
    expect(_calls, ['covered', 'leaving', 'done']);
  });

  testWidgets('a tap leaves soon, but not before all is covered', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await _load(tester);
    await _run(tester, 120);
    await tester.tap(find.byType(N77Arrival));
    expect(_calls, isEmpty);
    await _run(tester, 320);
    expect(_calls, ['covered', 'leaving']);
    await tester.tap(find.byType(N77Arrival));
    await _run(tester, 640);
    expect(_calls, ['covered', 'leaving', 'done']);
  });

  testWidgets('a late tap leaves at once', (tester) async {
    await tester.pumpWidget(_app());
    await _load(tester);
    await _run(tester, 2000);
    await tester.tap(find.byType(N77Arrival));
    expect(_calls, ['covered', 'leaving']);
    await _run(tester, 640);
    expect(_calls, ['covered', 'leaving', 'done']);
  });

  testWidgets('says what happens, and can be skipped without eyes', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_app());
    await _load(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Skip')),
      isSemantics(
        isButton: true,
        hasTapAction: true,
        value: 'Time is running forward',
      ),
    );
    semantics.dispose();
  });

  testWidgets('without its pictures it is only an edge that goes over', (
    tester,
  ) async {
    N77Scene.release();
    addTearDown(() => N77Scene.take(rootBundle));
    await tester.pumpWidget(_app(bundle: _EmptyBundle()));
    await _load(tester);
    await _run(tester, 1700);
    expect(_calls, ['covered', 'leaving', 'done']);
    await tester.pumpWidget(const SizedBox());
  });
}
