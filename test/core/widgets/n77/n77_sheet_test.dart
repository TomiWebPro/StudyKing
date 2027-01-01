import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/r99/r99_page_turn.dart';

const _size = Size(1000, 700);

Future<Rect> _ride(
  WidgetTester tester,
  ValueNotifier<N77Stand?> stand, {
  required bool wall,
  bool still = false,
  bool active = true,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = _size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(size: _size, disableAnimations: still),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: R99Plan(
          active: true,
          aside: 300,
          band: 0,
          child: N77Ride(
            stand: stand,
            active: active,
            wall: wall,
            child: const SizedBox.expand(key: ValueKey('page')),
          ),
        ),
      ),
    ),
  );
  return tester.getRect(find.byKey(const ValueKey('page')));
}

ClipPath _clip(WidgetTester tester) => tester.widget(find.byType(ClipPath));

Future<(double, double)> _head(
  WidgetTester tester,
  ThemeData theme,
  double width,
) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 700);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: N77Margin(
        child: Builder(
          builder: (context) => Scaffold(
            appBar: AppBar(title: const Text('Practice'), centerTitle: false),
            body: Padding(
              padding: ResponsiveUtils.screenPadding(context),
              child: const Text('Below'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (
    tester.getRect(find.text('Practice')).left,
    tester.getRect(find.text('Below')).left,
  );
}

void main() {
  testWidgets('the title keeps to the margin of what is below it', (
    tester,
  ) async {
    final city = AppTheme.city2077Theme(brightness: Brightness.dark);
    for (final width in [375.0, 1200.0]) {
      final (title, below) = await _head(tester, city, width);
      expect(title, closeTo(below, 0.5), reason: '$width wide');
    }
  });

  testWidgets('the head of a page is left alone in other interfaces', (
    tester,
  ) async {
    final (title, _) = await _head(tester, ThemeData(), 1200);
    expect(title, NavigationToolbar.kMiddleSpacing);
  });

  testWidgets('the head of a page is the same theme each time', (tester) async {
    await _head(
      tester,
      AppTheme.city2077Theme(brightness: Brightness.dark),
      1200,
    );
    ThemeData below() => Theme.of(tester.element(find.byType(AppBar)));
    final before = below();
    await _head(
      tester,
      AppTheme.city2077Theme(brightness: Brightness.dark),
      1200,
    );
    expect(below(), before, reason: 'or every button would go over to it');
  });

  group('the head of a page', () {
    Future<void> open(
      WidgetTester tester, {
      required ThemeData theme,
      double width = 1200,
      bool sheet = true,
      double scale = 1,
      String? fact = '3 questions',
    }) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = Size(width, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: R99OnSheet(
                active: sheet,
                child: N77Margin(
                  child: Scaffold(
                    appBar: AppBar(title: N77Head('Question Bank', fact: fact)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    double size(WidgetTester tester) => tester
        .renderObject<RenderParagraph>(find.text('Question Bank'))
        .text
        .style!
        .fontSize!;

    testWidgets('on a sheet is large, with a fact below it', (tester) async {
      final city = AppTheme.city2077Theme(brightness: Brightness.light);
      await open(tester, theme: city);
      expect(size(tester), 44);
      expect(tester.getSize(find.byType(AppBar)).height, 112);
      final top = tester.getTopLeft(find.text('Question Bank')).dy;
      expect(
        tester.getTopLeft(find.text('3 questions')).dy,
        greaterThan(tester.getBottomLeft(find.text('Question Bank')).dy - 1),
      );
      expect(
        tester.getBottomLeft(find.text('3 questions')).dy,
        lessThan(112 - 14),
        reason: 'what comes next does not stick to it',
      );

      await open(tester, theme: city, width: 375);
      expect(size(tester), 28);
      expect(tester.getSize(find.byType(AppBar)).height, 82);

      await open(tester, theme: city, fact: null);
      expect(find.text('3 questions'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Question Bank')).dy,
        top,
        reason: 'it stands where it does with a fact',
      );
    });

    testWidgets('gets a little smaller before it is cut off', (tester) async {
      Future<double> share(String title) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.city2077Theme(brightness: Brightness.light),
            home: R99OnSheet(
              active: true,
              child: Center(child: SizedBox(width: 300, child: N77Head(title))),
            ),
          ),
        );
        final text = tester.renderObject<RenderBox>(find.text(title));
        return tester.getRect(find.text(title)).height / text.size.height;
      }

      expect(await share('Short'), 1);
      expect(
        await share('A title that is long ${'and longer ' * 9}'),
        moreOrLessEquals(0.7),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('is a common title where there is no sheet', (tester) async {
      final city = AppTheme.city2077Theme(brightness: Brightness.light);
      for (final (theme, sheet, scale) in [
        (city, false, 1.0),
        (city, true, 2.0),
        (AppTheme.archive1999Theme(brightness: Brightness.light), true, 1.0),
      ]) {
        await open(tester, theme: theme, sheet: sheet, scale: scale);
        expect(size(tester), lessThan(30));
        expect(find.text('3 questions'), findsNothing);
      }
    });
  });

  testWidgets('what is on the sheet moves with it', (tester) async {
    final stand = ValueNotifier<N77Stand?>((
      camera: 1,
      sheet: 1,
      end: 940,
      frame: Rect.zero,
    ));
    addTearDown(stand.dispose);
    expect((await _ride(tester, stand, wall: false)).left, 0);
    expect(_clip(tester).clipBehavior, Clip.none);

    stand.value = (camera: 0.5, sheet: 0.5, end: 940, frame: Rect.zero);
    await tester.pump();
    final left = tester.getRect(find.byKey(const ValueKey('page'))).left;
    expect(left, greaterThan(200));
    expect(_clip(tester).clipBehavior, Clip.antiAlias);
    expect(
      left,
      N77SheetEdge.off(_size, rail: 0, aside: 300, band: 0, t: 0.5).dx,
      reason: 'as far as the edge the room paints',
    );
  });

  testWidgets('what is on the wall stays there and is covered', (tester) async {
    final stand = ValueNotifier<N77Stand?>((
      camera: 0,
      sheet: 0.5,
      end: 940,
      frame: Rect.zero,
    ));
    addTearDown(stand.dispose);
    expect((await _ride(tester, stand, wall: true)).left, 0);
    final seen = _clip(tester).clipper!.getClip(_size);
    expect(seen.contains(const Offset(320, 350)), isTrue);
    expect(seen.contains(const Offset(980, 350)), isFalse);
  });

  testWidgets('nothing moves where it must not, or need not', (tester) async {
    final stand = ValueNotifier<N77Stand?>((
      camera: 0.5,
      sheet: 0.5,
      end: 940,
      frame: Rect.zero,
    ));
    addTearDown(stand.dispose);
    expect((await _ride(tester, stand, wall: false, still: true)).left, 0);
    expect((await _ride(tester, stand, wall: false, active: false)).left, 0);
  });

  testWidgets('comes from the side beside a strip, and from below a band', (
    tester,
  ) async {
    Offset off(double aside, double band, double t) =>
        N77SheetEdge.off(_size, rail: 100, aside: aside, band: band, t: t);
    expect(off(300, 0, 1), Offset.zero);
    expect(off(300, 0, 0).dx, greaterThanOrEqualTo(_size.width - 400));
    expect(off(300, 0, 0).dy, 0);
    expect(off(0, 160, 0).dy, greaterThanOrEqualTo(_size.height - 160));
    expect(off(0, 160, 0).dx, 0);

    final beside = N77SheetEdge.cover(_size, aside: 400, band: 0);
    expect(beside.contains(const Offset(390, 20)), isFalse);
    expect(
      beside.contains(const Offset(390, 350)),
      isTrue,
      reason: 'here the edge steps aside',
    );
    final short = N77SheetEdge.cover(_size, aside: 400, band: 0, end: 420);
    expect(short.contains(const Offset(700, 400)), isTrue);
    expect(short.contains(const Offset(700, 430)), isFalse);
    expect(
      short.contains(const Offset(402, 418)),
      isFalse,
      reason: 'its corner is cut',
    );
    expect(beside.contains(const Offset(700, 699)), isTrue);
    final below = N77SheetEdge.cover(_size, aside: 0, band: 160);
    expect(below.contains(const Offset(100, 155)), isFalse);
    expect(below.contains(const Offset(900, 155)), isTrue);
  });
}
