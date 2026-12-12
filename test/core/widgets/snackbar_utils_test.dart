import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/snackbar_utils.dart';

Widget _buildApp(Widget widget) {
  return MaterialApp(
    home: Scaffold(
      body: Builder(builder: (context) => Center(child: widget)),
    ),
  );
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('all messages have readable contrast in $brightness', (
      tester,
    ) async {
      for (final show in [
        showSuccessSnackBar,
        showErrorSnackBar,
        showInfoSnackBar,
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: ThemeData(brightness: brightness),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => show(context, 'Message'),
                  child: const Text('Show'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Show'));
        await tester.pumpAndSettle();
        final snack = tester.widget<SnackBar>(find.byType(SnackBar));
        final lightness = [
          snack.backgroundColor!.computeLuminance(),
          (snack.content as Text).style!.color!.computeLuminance(),
        ]..sort();
        expect(
          (lightness.last + .05) / (lightness.first + .05),
          greaterThanOrEqualTo(4.5),
        );
      }
    });
  }

  group('SnackBar utilities', () {
    testWidgets('showSuccessSnackBar uses primaryContainer background', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showSuccessSnackBar(context, 'Success!'),
              child: const Text('Go'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Go'));
      await tester.pump();

      final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
      final theme = Theme.of(tester.element(find.byType(SnackBar)));

      expect(snackBar.backgroundColor, theme.colorScheme.primaryContainer);
      expect(snackBar.behavior, SnackBarBehavior.floating);
    });

    testWidgets('showErrorSnackBar uses errorContainer background', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showErrorSnackBar(context, 'Error!'),
              child: const Text('Go'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Go'));
      await tester.pump();

      final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
      final theme = Theme.of(tester.element(find.byType(SnackBar)));

      expect(snackBar.backgroundColor, theme.colorScheme.errorContainer);
      expect(snackBar.behavior, SnackBarBehavior.floating);
    });

    testWidgets('showInfoSnackBar uses tertiaryContainer background', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showInfoSnackBar(context, 'Info!'),
              child: const Text('Go'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Go'));
      await tester.pump();

      final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
      final theme = Theme.of(tester.element(find.byType(SnackBar)));

      expect(snackBar.backgroundColor, theme.colorScheme.tertiaryContainer);
      expect(snackBar.behavior, SnackBarBehavior.floating);
    });

    testWidgets('each variant displays the correct message', (tester) async {
      await tester.pumpWidget(
        _buildApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showSuccessSnackBar(context, 'Success msg'),
              child: const Text('S'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('S'));
      await tester.pump();
      expect(find.text('Success msg'), findsOneWidget);
    });
  });
}
