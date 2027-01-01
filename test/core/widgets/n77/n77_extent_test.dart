import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/n77/n77_extent.dart';
import 'package:studyking/core/widgets/r99/r99_page_turn.dart';

const _size = Size(1000, 900);

Widget _box(double height) => DecoratedBox(
  decoration: const BoxDecoration(color: Color(0xFF123456)),
  child: SizedBox(width: 300, height: height),
);

void main() {
  late ValueNotifier<double?> foot;
  setUp(() => foot = ValueNotifier(null));
  tearDown(() => foot.dispose());

  Future<double?> end(
    WidgetTester tester,
    Widget page, {
    bool active = true,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = _size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: N77Extent(
          foot: foot,
          active: () => active,
          child: Material(child: page),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return foot.value;
  }

  testWidgets('a sheet ends below the last thing on it', (tester) async {
    expect(
      await end(
        tester,
        SingleChildScrollView(child: Column(children: [_box(200), _box(300)])),
      ),
      500 + N77Extent.margin,
    );
    expect(
      await end(
        tester,
        CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _box(150)),
            SliverList.list(children: [_box(200), _box(200)]),
          ],
        ),
      ),
      550 + N77Extent.margin,
      reason: 'slivers are counted together',
    );
    expect(
      await end(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: ListView(shrinkWrap: true, children: [_box(450)]),
        ),
      ),
      450 + N77Extent.margin,
      reason: 'a list that is as long as what is in it',
    );
  });

  testWidgets('it goes on to the foot of the window for a longer page', (
    tester,
  ) async {
    expect(await end(tester, SingleChildScrollView(child: _box(1400))), isNull);
    expect(
      await end(
        tester,
        Column(
          children: [
            Expanded(child: ListView(children: [_box(100)])),
            _box(60),
          ],
        ),
      ),
      isNull,
      reason: 'something stands at the foot of the page',
    );
    expect(
      await end(tester, Center(child: _box(80))),
      isNull,
      reason: 'a sign in the middle needs a whole sheet around it',
    );
  });

  testWidgets('a nearly empty page still has a sheet of some height', (
    tester,
  ) async {
    expect(
      await end(tester, ListView(children: [_box(20)])),
      _size.height * N77Extent.least,
    );
  });

  testWidgets('it follows a page that changes, and only the one in front', (
    tester,
  ) async {
    final long = ValueNotifier(false);
    addTearDown(long.dispose);
    final page = ValueListenableBuilder(
      valueListenable: long,
      builder: (context, long, _) =>
          SingleChildScrollView(child: _box(long ? 2000 : 500)),
    );
    expect(await end(tester, page), 500 + N77Extent.margin);
    long.value = true;
    await tester.pumpAndSettle();
    expect(foot.value, isNull);

    foot.value = 640;
    long.value = false;
    expect(await end(tester, page, active: false), 640);
  });

  testWidgets('only a sheet beside the room of 2077 can end', (tester) async {
    Future<bool> can(ThemeData theme, double aside) async {
      late bool can;
      await tester.pumpWidget(
        Theme(
          data: theme,
          child: R99Plan(
            aside: aside,
            band: aside > 0 ? 0 : 160,
            child: Builder(
              builder: (context) {
                can = N77Extent.of(context);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      return can;
    }

    final city = AppTheme.city2077Theme(brightness: Brightness.dark);
    expect(await can(city, 320), isTrue);
    expect(await can(city, 0), isFalse);
    expect(await can(ThemeData.dark(), 320), isFalse);
  });
}
