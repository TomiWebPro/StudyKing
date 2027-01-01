import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/responsive_header_extent.dart';

Future<BuildContext> _pumpContext(
  WidgetTester tester, {
  Size size = const Size(375, 800),
  double textScale = 1,
}) async {
  late BuildContext captured;
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    ),
  );
  return captured;
}

void main() {
  testWidgets('toolbar keeps the single-line legacy extent', (tester) async {
    final phone = await _pumpContext(tester);
    expect(ResponsiveHeaderExtent.toolbar(phone), kToolbarHeight);

    final phoneLarge = await _pumpContext(tester, textScale: 2);
    final large = ResponsiveHeaderExtent.toolbar(phoneLarge);
    expect(large, greaterThan(kToolbarHeight));
    expect(large, lessThanOrEqualTo(120));

    final desktop = await _pumpContext(
      tester,
      size: const Size(1440, 900),
      textScale: 2,
    );
    expect(ResponsiveHeaderExtent.toolbar(desktop), 72);
  });

  testWidgets('tabSection is the strip plus padding and divider', (
    tester,
  ) async {
    final context = await _pumpContext(tester);
    final strip = ResponsiveHeaderExtent.tabStrip(context);
    expect(strip, 44);
    expect(ResponsiveHeaderExtent.tabSection(context), strip + 9);

    final scaled = await _pumpContext(tester, textScale: 2);
    expect(ResponsiveHeaderExtent.tabStrip(scaled), greaterThan(strip));
  });

  testWidgets('meta rows wrap at the available width', (tester) async {
    final context = await _pumpContext(tester);
    const items = [
      HeaderMetaItem(text: 'MATH101', chromeWidth: 18, chromeHeight: 6),
      HeaderMetaItem(text: 'Dr. Smith', leadingIconSize: 14, gapAfterIcon: 4),
    ];
    final oneRow = ResponsiveHeaderExtent.metaWrapHeight(
      context,
      items: items,
      availableWidth: 2000,
    );
    final twoRows = ResponsiveHeaderExtent.metaWrapHeight(
      context,
      items: items,
      availableWidth: 80,
    );
    expect(twoRows, greaterThan(oneRow));
    expect(
      ResponsiveHeaderExtent.metaWrapHeight(
        context,
        items: const [],
        availableWidth: 100,
      ),
      0,
    );
  });

  testWidgets('customToolbar reserves the metadata block', (tester) async {
    final context = await _pumpContext(tester, size: const Size(320, 800));
    final bare = ResponsiveHeaderExtent.customToolbar(
      context,
      title: 'Mathematics',
      titleStyle: Theme.of(context).textTheme.headlineSmall,
      verticalPadding: 24,
    );
    final withMeta = ResponsiveHeaderExtent.customToolbar(
      context,
      title: 'Mathematics',
      titleStyle: Theme.of(context).textTheme.headlineSmall,
      verticalPadding: 24,
      metaItems: const [
        HeaderMetaItem(text: 'MATH101', chromeWidth: 18, chromeHeight: 6),
        HeaderMetaItem(text: 'Dr. Smith', leadingIconSize: 14, gapAfterIcon: 4),
      ],
    );
    expect(withMeta, greaterThan(bare));
    expect(bare, greaterThanOrEqualTo(kMinInteractiveDimension + 24));

    final narrow = ResponsiveHeaderExtent.customToolbar(
      context,
      title: 'Mathematics',
      titleStyle: Theme.of(context).textTheme.headlineSmall,
      leadingWidth: 100,
      trailingWidth: 200,
      metaItems: const [
        HeaderMetaItem(text: 'MATH101', chromeWidth: 18, chromeHeight: 6),
        HeaderMetaItem(text: 'Dr. Smith', leadingIconSize: 14, gapAfterIcon: 4),
      ],
    );
    expect(narrow, greaterThanOrEqualTo(withMeta));
  });
}
