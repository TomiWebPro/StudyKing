import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/source_filter_chip.dart';

void main() {
  Widget host({bool largeTouchTargets = false, VoidCallback? onDeleted}) =>
      MaterialApp(
        theme: AppTheme.lightTheme(largeTouchTargets: largeTouchTargets),
        home: Scaffold(
          body: Center(
            child: SourceFilterChip(
              label: 'Physics notes',
              labelStyle: const TextStyle(fontSize: 12),
              deleteIconSize: 16,
              onDeleted: onDeleted ?? () {},
            ),
          ),
        ),
      );

  testWidgets('delete hit band meets the 48dp minimum at 1.0x', (tester) async {
    await tester.pumpWidget(host());

    final Rect chip = tester.getRect(find.byType(SourceFilterChip));
    expect(chip.height, greaterThanOrEqualTo(48));
  });

  testWidgets('a tap on the top edge of the delete zone removes the chip', (
    tester,
  ) async {
    var deleted = 0;
    await tester.pumpWidget(host(onDeleted: () => deleted++));
    await tester.pumpAndSettle();

    final Rect chip = tester.getRect(find.byType(SourceFilterChip));
    // Top edge of the 48dp band, inside the delete x-zone: proves the hit
    // area is redirected to the delete affordance, not just that it exists.
    await tester.tapAt(Offset(chip.right - 10, chip.top + 2));
    await tester.pump();

    expect(deleted, 1);
  });

  testWidgets('a tap on the label does not delete the chip', (tester) async {
    var deleted = 0;
    await tester.pumpWidget(host(onDeleted: () => deleted++));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Physics notes'));
    await tester.pump();

    expect(deleted, 0);
  });

  testWidgets('keeps the label and delete icon at their visual size', (
    tester,
  ) async {
    await tester.pumpWidget(host());

    final Rect chip = tester.getRect(find.byType(SourceFilterChip));
    final Rect icon = tester.getRect(find.byIcon(Icons.close));
    final Rect label = tester.getRect(find.text('Physics notes'));

    // The 48dp band is hit area only: the painted content stays small and
    // centered instead of being stretched to the tap target.
    expect(icon.size, const Size(16, 16));
    expect(label.height, lessThan(24));
    expect(icon.center.dy, moreOrLessEquals(chip.center.dy));
    expect(label.center.dy, moreOrLessEquals(chip.center.dy));
  });

  testWidgets('large touch targets grow the chip beyond the minimum', (
    tester,
  ) async {
    await tester.pumpWidget(host(largeTouchTargets: true));
    await tester.pumpAndSettle();

    final Rect chip = tester.getRect(find.byType(SourceFilterChip));
    expect(chip.height, greaterThanOrEqualTo(56));
  });
}
