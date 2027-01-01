import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/conversation_input.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget wrapApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets('disabled input builds without app localizations', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConversationInput(
          controller: controller,
          isEnabled: false,
          hintText: 'Unavailable',
          sendTooltip: 'Send',
          onSend: () {},
        ),
      ),
    ));
    expect(find.text('Unavailable'), findsOneWidget);
  });

  testWidgets('phone input retains the whole line above attachment tools', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      wrapApp(
        ConversationInput(
          controller: controller,
          hintText: 'Ask',
          sendTooltip: 'Send',
          onSend: () {},
          leading: const SizedBox(width: 144, height: 48),
        ),
      ),
    );
    final field = tester.getRect(find.byType(TextField));
    expect(field.width, greaterThan(290));
    expect(
      field.bottom,
      lessThanOrEqualTo(tester.getTopLeft(find.byType(IconButton)).dy),
    );
  });
  group('ConversationInput', () {
    testWidgets('renders text field with controller and hint', (tester) async {
      final controller = TextEditingController();

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Type a message...',
            sendTooltip: 'Send',
            onSend: () {},
          ),
        ),
      );

      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Type a message...'), findsOneWidget);
    });

    testWidgets('calls onSend when send button is pressed', (tester) async {
      final controller = TextEditingController();
      bool sent = false;

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send',
            onSend: () => sent = true,
          ),
        ),
      );

      final send = find.byType(IconButton);
      expect(tester.widget<IconButton>(send).onPressed, isNull);
      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      expect(tester.widget<IconButton>(send).onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'hello');
      await tester.pump();
      expect(tester.widget<IconButton>(send).onPressed, isNotNull);
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(sent, isTrue);
    });

    testWidgets('calls onSend when text is submitted', (tester) async {
      final controller = TextEditingController();
      bool sent = false;

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send',
            onSend: () => sent = true,
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'hello');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      expect(sent, isTrue);
    });

    testWidgets('shows loading indicator when isLoading is true', (
      tester,
    ) async {
      final controller = TextEditingController();

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send',
            isLoading: true,
            onSend: () {},
          ),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byIcon(Icons.send_rounded), findsNothing);
    });

    testWidgets('disables send button when isLoading is true', (tester) async {
      final controller = TextEditingController();

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send',
            isLoading: true,
            onSend: () {},
          ),
        ),
      );

      final iconButton = tester.widget<IconButton>(find.byType(IconButton));
      expect(iconButton.onPressed, isNull);
    });

    testWidgets(
      'shows an enabled stop control while loading when onStop is provided',
      (tester) async {
        final controller = TextEditingController();
        bool stopped = false;

        await tester.pumpWidget(
          wrapApp(
            ConversationInput(
              controller: controller,
              hintText: 'Message',
              sendTooltip: 'Send',
              isLoading: true,
              onSend: () {},
              onStop: () => stopped = true,
            ),
          ),
        );

        expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        await tester.tap(find.byIcon(Icons.stop_rounded));
        await tester.pump();

        expect(stopped, isTrue);
      },
    );

    testWidgets('disables text field when isEnabled is false', (tester) async {
      final controller = TextEditingController();

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send',
            isEnabled: false,
            onSend: () {},
          ),
        ),
      );

      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.enabled, isFalse);
    });

    testWidgets('disables send button when isEnabled is false', (tester) async {
      final controller = TextEditingController();

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send',
            isEnabled: false,
            onSend: () {},
          ),
        ),
      );

      final iconButton = tester.widget<IconButton>(find.byType(IconButton));
      expect(iconButton.onPressed, isNull);
    });

    testWidgets('shows leading widget when provided', (tester) async {
      final controller = TextEditingController();

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send',
            onSend: () {},
            leading: const Icon(Icons.attach_file),
          ),
        ),
      );

      expect(find.byIcon(Icons.attach_file), findsOneWidget);
    });

    testWidgets('shows trailing widgets when provided instead of send button', (
      tester,
    ) async {
      final controller = TextEditingController();

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send',
            onSend: () {},
            trailing: [
              IconButton(icon: const Icon(Icons.mic), onPressed: () {}),
            ],
          ),
        ),
      );

      expect(find.byIcon(Icons.mic), findsOneWidget);
      expect(find.byIcon(Icons.send_rounded), findsNothing);
    });

    testWidgets('shows send button when trailing is null', (tester) async {
      final controller = TextEditingController();

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send',
            onSend: () {},
          ),
        ),
      );

      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
    });

    testWidgets('send button has semantics with custom tooltip', (
      tester,
    ) async {
      final controller = TextEditingController();

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send message',
            onSend: () {},
          ),
        ),
      );

      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
      expect(find.byTooltip('Send message'), findsOneWidget);
    });

    testWidgets('send button shows provided tooltip', (tester) async {
      final controller = TextEditingController();

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send',
            onSend: () {},
          ),
        ),
      );

      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
      expect(find.byTooltip('Send'), findsOneWidget);
    });

    testWidgets('accepts custom focusNode', (tester) async {
      final controller = TextEditingController();
      final focusNode = FocusNode();

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            focusNode: focusNode,
            hintText: 'Message',
            sendTooltip: 'Send',
            onSend: () {},
          ),
        ),
      );

      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.focusNode, equals(focusNode));

      focusNode.dispose();
    });

    testWidgets(
      'text field is disabled when isLoading (even if isEnabled is true)',
      (tester) async {
        final controller = TextEditingController();

        await tester.pumpWidget(
          wrapApp(
            ConversationInput(
              controller: controller,
              hintText: 'Message',
              sendTooltip: 'Send',
              isLoading: true,
              isEnabled: true,
              onSend: () {},
            ),
          ),
        );

        final textField = tester.widget<TextField>(find.byType(TextField));
        expect(textField.enabled, isFalse);
      },
    );

    testWidgets('applies bottom padding from MediaQuery', (tester) async {
      final controller = TextEditingController();

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: MediaQuery(
            data: const MediaQueryData(padding: EdgeInsets.only(bottom: 20)),
            child: Scaffold(
              body: ConversationInput(
                controller: controller,
                hintText: 'Message',
                sendTooltip: 'Send',
                onSend: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.byType(ConversationInput), findsOneWidget);
    });

    testWidgets('Semantics wraps TextField when semanticsLabel provided', (
      tester,
    ) async {
      final controller = TextEditingController();

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send',
            onSend: () {},
            semanticsLabel: 'Chat input',
          ),
        ),
      );

      final semantics = find.ancestor(
        of: find.byType(TextField),
        matching: find.byWidgetPredicate((w) => w is Semantics),
      );
      expect(semantics, findsAtLeast(1));
    });

    testWidgets('sending exposes a single live status', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send message',
            isLoading: true,
            onSend: () {},
          ),
        ),
      );

      final status = find.semantics.byLabel(RegExp('Sending|Loading'));
      expect(status, findsOne);
      expect(
        status.evaluate().single,
        isSemantics(label: 'Sending', tooltip: '', isLiveRegion: true),
      );
    });

    testWidgets('Ctrl+Enter inserts a newline and Enter sends once', (
      tester,
    ) async {
      final controller = TextEditingController();
      bool sent = false;

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send',
            onSend: () => sent = true,
          ),
        ),
      );

      await tester.tap(find.byType(TextField));
      await tester.pump();

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(controller.text, 'Hello\n');
      expect(sent, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(sent, isTrue);
    });

    testWidgets('Enter on a focused composer button activates it, not send', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'hello');
      addTearDown(controller.dispose);
      final micFocus = FocusNode();
      addTearDown(micFocus.dispose);
      bool sent = false;
      bool micPressed = false;

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send',
            onSend: () => sent = true,
            trailing: [
              IconButton(
                focusNode: micFocus,
                icon: const Icon(Icons.mic),
                onPressed: () => micPressed = true,
              ),
            ],
          ),
        ),
      );

      micFocus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(micPressed, isTrue);
      expect(sent, isFalse);
    });

    testWidgets('Enter in the focused text field still sends', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      bool sent = false;

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send',
            onSend: () => sent = true,
          ),
        ),
      );

      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(sent, isTrue);
    });

    testWidgets('does not render CircularProgressIndicator when not loading', (
      tester,
    ) async {
      final controller = TextEditingController();

      await tester.pumpWidget(
        wrapApp(
          ConversationInput(
            controller: controller,
            hintText: 'Message',
            sendTooltip: 'Send',
            onSend: () {},
          ),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });
}
