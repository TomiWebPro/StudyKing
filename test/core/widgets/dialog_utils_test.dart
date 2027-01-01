import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/dialog_utils.dart';

void main() {
  testWidgets('long confirmations scroll with a visible destructive action', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Builder(
      builder: (context) => TextButton(
        child: const Text('Open'),
        onPressed: () => showConfirmationDialog(context,title: 'Delete?',message: 'Content ' * 500,destructive: true),
      ),
    )));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.widget<AlertDialog>(find.byType(AlertDialog)).scrollable,isTrue);
    expect(find.widgetWithText(FilledButton,'Delete').hitTestable(),findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('destructive button meets enlarged minimum size with large touch targets (#771)', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme(largeTouchTargets: true),
      home: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () => showConfirmationDialog(
            context,
            title: 'Delete?',
            message: 'This cannot be undone.',
            destructive: true,
          ),
          child: const Text('Open'),
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Delete'));
    expect(button.style?.minimumSize?.resolve({}), const Size(56, 56));
    expect(tester.getSize(find.widgetWithText(FilledButton, 'Delete')).height, greaterThanOrEqualTo(56));
  });

  group('showConfirmationDialog', () {
    testWidgets('renders title and message', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showConfirmationDialog(
              context,
              title: 'Test Title',
              message: 'Test Message',
              destructive: false,
            ),
            child: const Text('Open'),
          ),
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Test Title'), findsOneWidget);
      expect(find.text('Test Message'), findsOneWidget);
    });

    testWidgets('confirm button pops with true', (tester) async {
      bool? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showConfirmationDialog(
                context,
                title: 'Title',
                message: 'Message',
                destructive: false,
              );
            },
            child: const Text('Open'),
          ),
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(result, isTrue);
    });

    testWidgets('cancel button pops with false', (tester) async {
      bool? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showConfirmationDialog(
                context,
                title: 'Title',
                message: 'Message',
                destructive: false,
              );
            },
            child: const Text('Open'),
          ),
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(result, isFalse);
    });

    testWidgets('backdrop dismiss returns false', (tester) async {
      bool? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showConfirmationDialog(
                context,
                title: 'Title',
                message: 'Message',
                destructive: false,
              );
            },
            child: const Text('Open'),
          ),
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(0, 0));
      await tester.pumpAndSettle();

      expect(result, isFalse);
    });

    testWidgets('shows custom confirm label', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showConfirmationDialog(
              context,
              title: 'Title',
              message: 'Message',
              confirmLabel: 'Yes',
              destructive: false,
            ),
            child: const Text('Open'),
          ),
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Yes'), findsOneWidget);
    });

    testWidgets('shows custom cancel label', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showConfirmationDialog(
              context,
              title: 'Title',
              message: 'Message',
              cancelLabel: 'No',
              destructive: false,
            ),
            child: const Text('Open'),
          ),
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('No'), findsOneWidget);
    });

    testWidgets(
        'destructive confirmation uses one error-filled anatomy (#283)',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showConfirmationDialog(
              context,
              title: 'Delete account?',
              message: 'This cannot be undone.',
              destructive: true,
            ),
            child: const Text('Open'),
          ),
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final colorScheme =
          Theme.of(tester.element(find.byType(AlertDialog))).colorScheme;
      final button = tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Delete'));
      expect(button.style?.backgroundColor?.resolve({}), colorScheme.error);
      expect(button.style?.foregroundColor?.resolve({}), colorScheme.onError);

      final icon = tester.widget<Icon>(
          find.byIcon(Icons.warning_amber_rounded));
      expect(icon.color, colorScheme.error);
    });

    testWidgets(
        'non-destructive confirmation keeps the neutral anatomy',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showConfirmationDialog(
              context,
              title: 'Redistribute?',
              message: 'Move missed minutes.',
              destructive: false,
            ),
            child: const Text('Open'),
          ),
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextButton, 'Confirm'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
    });

    testWidgets(
        'actions stay right-aligned in cancel -> confirm order',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showConfirmationDialog(
              context,
              title: 'Delete?',
              message: 'This cannot be undone.',
              destructive: true,
            ),
            child: const Text('Open'),
          ),
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final dialogRect = tester.getRect(find.byType(AlertDialog));
      final cancelRect =
          tester.getRect(find.widgetWithText(TextButton, 'Cancel'));
      final deleteRect =
          tester.getRect(find.widgetWithText(FilledButton, 'Delete'));
      expect(cancelRect.left, lessThan(deleteRect.left));
      expect(cancelRect.right, greaterThan(dialogRect.center.dx));
      expect(deleteRect.right, greaterThan(dialogRect.center.dx));
    });
  });

  testWidgets('large text on a phone narrows the dialog margins (#4303)', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 800);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showConfirmationDialog(
            context,
            title: 'Delete?',
            message: 'Gone for good.',
            destructive: true,
          ),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
    expect(
      dialog.insetPadding,
      const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
    );
    expect(tester.takeException(), isNull);
  });
}
