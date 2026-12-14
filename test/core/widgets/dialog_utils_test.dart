import 'package:flutter/material.dart';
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
            ),
            child: const Text('Open'),
          ),
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('No'), findsOneWidget);
    });
  });
}
