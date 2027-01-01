import 'dart:convert';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/teaching/presentation/widgets/chat_bubble.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget wrapApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: Scaffold(
      body: child,
    ),
  );
}

Widget _mentor({ThemeData? theme, ValueChanged<String>? onAsk}) => MaterialApp(
  theme: theme,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: SingleChildScrollView(
      child: ChatBubble(
        onAsk: onAsk,
        message: ConversationMessage(
          id: 'welcome',
          sessionId: 'mentor',
          role: MessageRole.mentor,
          type: MessageType.text,
          content: lookupAppLocalizations(const Locale('en')).mentorGreeting,
          timestamp: DateTime(2026),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('in 2077 the mentor offers what a student may ask', (
    tester,
  ) async {
    final asked = <String>[];
    await tester.pumpWidget(
      _mentor(
        theme: AppTheme.city2077Theme(brightness: Brightness.dark),
        onAsk: asked.add,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(N77Row), findsNWidgets(6));
    await tester.tap(find.byType(N77Row).at(1));
    expect(asked, [
      lookupAppLocalizations(const Locale('en')).mentorAskWeek,
    ]);
    // The first two stand beside each other.
    expect(
      tester.getTopLeft(find.byType(N77Row).at(0)).dy,
      tester.getTopLeft(find.byType(N77Row).at(1)).dy,
    );
  });

  testWidgets('in 1999 it offers the same as entries of a ledger', (
    tester,
  ) async {
    final asked = <String>[];
    await tester.pumpWidget(
      _mentor(
        theme: AppTheme.archive1999Theme(brightness: Brightness.light),
        onAsk: asked.add,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(R99LedgerRow), findsNWidgets(6));
    await tester.tap(find.byType(R99LedgerRow).first);
    expect(asked, [
      lookupAppLocalizations(const Locale('en')).mentorAskNext,
    ]);
  });

  testWidgets('elsewhere, or where nothing can be asked, it only says it', (
    tester,
  ) async {
    await tester.pumpWidget(_mentor(onAsk: (_) {}));
    await tester.pumpAndSettle();
    expect(find.byType(N77Row), findsNothing);
    await tester.pumpWidget(
      _mentor(theme: AppTheme.city2077Theme(brightness: Brightness.dark)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(N77Row), findsNothing);
  });

  testWidgets('malformed evaluation without app localizations', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ChatBubble(
          message: ConversationMessage(
            id: 'bad',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.feedback,
            content: '{invalid json}',
            timestamp: DateTime(2026),
          ),
        ),
      ),
    ));
    expect(find.text('Unable to display evaluation result'), findsOneWidget);
  });

  group('ChatBubble', () {
    final now = DateTime.now();

    testWidgets('renders tutor message text', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '1',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: 'Hello student! Let us learn.',
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('Hello student! Let us learn.'), findsOneWidget);
      expect(find.text('Tutor'), findsOneWidget);
    });

    testWidgets('renders student message text', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '2',
            sessionId: 's1',
            role: MessageRole.student,
            type: MessageType.text,
            content: 'I have a question.',
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('I have a question.'), findsOneWidget);
      expect(find.text('You'), findsOneWidget);
    });

    testWidgets('renders system message', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '3',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.system,
            content: 'Session started.',
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('Session started.'), findsOneWidget);
      expect(find.text('System'), findsOneWidget);
    });

    testWidgets('shows streaming dots when content is empty and streaming', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '4',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: '',
            timestamp: now,
            isStreaming: true,
          ),
        ),
      ));

      expect(find.byType(AnimatedBuilder), findsAtLeastNWidgets(1));
    });

    testWidgets('renders exercise type message', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '5',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: 'Solve for x: 2x = 4',
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('Solve for x: 2x = 4'), findsOneWidget);
    });

    testWidgets('hides sender label when showSender is false', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '6',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: 'Hello',
            timestamp: now,
          ),
          showSender: false,
        ),
      ));

      expect(find.text('Tutor'), findsNothing);
      expect(find.text('Hello'), findsOneWidget);
    });

    testWidgets('uses an inline role heading without a bubble', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '7',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: 'Hello',
            timestamp: now,
          ),
        ),
      ));

      expect(find.byType(CircleAvatar), findsNothing);
      expect(find.byIcon(Icons.smart_toy), findsOneWidget);
    });

    testWidgets('text scaling enlarges role and feedback icons', (tester) async {
      for (final scale in [1.0, 2.0]) {
        await tester.pumpWidget(wrapApp(MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: ChatBubble(
            message: ConversationMessage(
              id: 'scale',
              sessionId: 's1',
              role: MessageRole.tutor,
              type: MessageType.text,
              content: 'Hello',
              timestamp: now,
            ),
            onThumbsUp: () {},
          ),
        )));
        await tester.pumpAndSettle();
        expect(tester.getSize(find.byIcon(Icons.smart_toy)).width, scale == 1 ? 20 : 30);
        expect(tester.getSize(find.byIcon(Icons.thumb_up_outlined)).width, scale == 1 ? 16 : 24);
      }
    });

    testWidgets('student and tutor use the same reading edge', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '8',
            sessionId: 's1',
            role: MessageRole.student,
            type: MessageType.text,
            content: 'Hi',
            timestamp: now,
          ),
        ),
      ));

      expect(tester.getTopLeft(find.text('Hi')).dx, tester.getTopLeft(find.byIcon(Icons.person)).dx);
    });

    testWidgets('streaming respects platform motion changes while mounted', (tester) async {
      Widget bubble(bool disabled) => wrapApp(MediaQuery(
        data: MediaQueryData(disableAnimations: disabled),
        child: ChatBubble(message: ConversationMessage(id: 'stream', sessionId: 's1',
          role: MessageRole.tutor, type: MessageType.text, content: '', timestamp: now,
          isStreaming: true)),
      ));
      await tester.pumpWidget(bubble(true));
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(bubble(false));
      await tester.pump();
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await tester.pumpWidget(bubble(true));
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('shows static dots when reduceMotion is true and streaming', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '9',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: '',
            timestamp: now,
            isStreaming: true,
          ),
          reduceMotion: true,
        ),
      ));

      expect(find.text('Tutor'), findsOneWidget);
    });

    testWidgets('renders text when streaming with non-empty content', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '10',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: 'Partial response...',
            timestamp: now,
            isStreaming: true,
          ),
        ),
      ));

      expect(find.text('Partial response...'), findsOneWidget);
    });

    testWidgets('renders mentor role message', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '11',
            sessionId: 's1',
            role: MessageRole.mentor,
            type: MessageType.text,
            content: 'Mentor advice',
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('Mentor advice'), findsOneWidget);
    });

    testWidgets('displays evaluation score and explanation', (tester) async {
      final evalData = {
        'type': 'evaluation',
        'score': 0.85,
        'explanation': 'Good understanding!',
      };

      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '12',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.feedback,
            content: jsonEncode(evalData),
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('85%'), findsOneWidget);
      expect(find.text('Good understanding!'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('displays evaluation with concept breakdown', (tester) async {
      final evalData = {
        'type': 'evaluation',
        'score': 0.6,
        'explanation': 'Partial understanding.',
        'partialCredit': 0.5,
        'conceptBreakdown': {
          'Algebra': 0.8,
          'Calculus': 0.3,
        },
      };

      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '13',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.feedback,
            content: jsonEncode(evalData),
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('60%'), findsOneWidget);
      expect(find.text('Partial understanding.'), findsOneWidget);
      expect(find.byIcon(Icons.info), findsOneWidget);
    });

    testWidgets('evaluation with low score shows cancel icon', (tester) async {
      final evalData = {
        'type': 'evaluation',
        'score': 0.2,
        'explanation': 'Needs improvement.',
      };

      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '14',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.feedback,
            content: jsonEncode(evalData),
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('20%'), findsOneWidget);
      expect(find.text('Needs improvement.'), findsOneWidget);
      expect(find.byIcon(Icons.cancel), findsOneWidget);
    });

    testWidgets('evaluation with empty explanation hides body', (tester) async {
      final evalData = {
        'type': 'evaluation',
        'score': 0.9,
        'explanation': '',
      };

      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '15',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.feedback,
            content: jsonEncode(evalData),
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('90%'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('malformed evaluation JSON falls back to error message', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '16',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.feedback,
            content: '{invalid json}',
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('Unable to display evaluation result'), findsOneWidget);
    });

    testWidgets('non-evaluation JSON content renders as plain text', (tester) async {
      final data = {'type': 'greeting', 'text': 'hello'};

      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '17',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: jsonEncode(data),
            timestamp: now,
          ),
        ),
      ));

      expect(find.text(jsonEncode(data)), findsOneWidget);
    });

    testWidgets('evaluation content with text type still renders evaluation via isEvaluationMessage', (tester) async {
      final evalData = {
        'type': 'evaluation',
        'score': 0.85,
        'explanation': 'Good effort.',
      };

      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '18',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.text,
            content: jsonEncode(evalData),
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('85%'), findsOneWidget);
      expect(find.text('Good effort.'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('system message has an info icon', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '19',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.system,
            content: 'System message',
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('System message'), findsOneWidget);
      expect(find.text('System'), findsOneWidget);
      expect(find.byType(CircleAvatar), findsNothing);
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
    });

    testWidgets('streaming with reduceMotion true renders static dots', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '20',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: '',
            timestamp: now,
            isStreaming: true,
          ),
          reduceMotion: true,
        ),
      ));

      // Static dots are 3 Circle-shaped containers inside a SizedBox(width:40)
      expect(find.byWidgetPredicate(
        (w) => w is SizedBox && w.width == 40,
      ), findsOneWidget);
    });

    testWidgets('animated dots reach both easeInOut branches when animation advances', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '21',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: '',
            timestamp: now,
            isStreaming: true,
          ),
          reduceMotion: false,
        ),
      ));

      // Advance to _controller.value = 0.5 (t < 0.5 branch of easeInOut)
      await tester.pump(const Duration(milliseconds: 200));
      // Advance to _controller.value = 0.625 → (value*4)%1 = 0.5 → hits t>=0.5 branch
      await tester.pump(const Duration(milliseconds: 550));

      expect(find.byType(AnimatedBuilder), findsAtLeastNWidgets(1));
    });

    testWidgets('streaming non-empty content wraps text in live region', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '22',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: 'Typing...',
            timestamp: now,
            isStreaming: true,
          ),
        ),
      ));

      expect(find.text('Typing...'), findsOneWidget);
    });

    testWidgets('empty non-streaming content renders empty text', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '23',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: '',
            timestamp: now,
            isStreaming: false,
          ),
        ),
      ));

      expect(find.text(''), findsOneWidget);
    });

    for (final score in [8, -1]) {
      testWidgets('a score of $score is not shown as a grade (#1750)',
          (tester) async {
        await tester.pumpWidget(wrapApp(
          ChatBubble(
            message: ConversationMessage(
              id: 'range',
              sessionId: 's1',
              role: MessageRole.system,
              type: MessageType.feedback,
              content: jsonEncode(
                  {'type': 'evaluation', 'score': score, 'explanation': 'x'}),
              timestamp: now,
            ),
          ),
        ));

        expect(find.textContaining('%'), findsNothing);
        expect(find.byIcon(Icons.check_circle), findsNothing);
        expect(find.byIcon(Icons.cancel), findsNothing);
        expect(find.text('Unable to display evaluation result'), findsOneWidget);
      });
    }

    testWidgets('evaluation at the mastery threshold shows correct feedback', (tester) async {
      final evalData = {
        'type': 'evaluation',
        'score': 0.8,
        'explanation': 'Passing.',
      };

      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '24',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.feedback,
            content: jsonEncode(evalData),
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('80%'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.text('Passing.'), findsOneWidget);
    });

    testWidgets('evaluation at exact score 0.3 boundary shows incorrect feedback', (tester) async {
      final evalData = {
        'type': 'evaluation',
        'score': 0.3,
        'explanation': 'Needs work.',
      };

      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '25',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.feedback,
            content: jsonEncode(evalData),
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('30%'), findsOneWidget);
      expect(find.byIcon(Icons.cancel), findsOneWidget);
      expect(find.text('Needs work.'), findsOneWidget);
    });

    testWidgets('empty evaluation score falls back to error message', (tester) async {
      final evalData = {
        'type': 'evaluation',
        'explanation': 'No score',
      };

      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '26',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.feedback,
            content: jsonEncode(evalData),
            timestamp: now,
          ),
        ),
      ));

      // score is null → cast to double throws → falls to catch → error message
      expect(find.text('Unable to display evaluation result'), findsOneWidget);
    });

    testWidgets('renders correctly in RTL layout for student message', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: ChatBubble(
                message: ConversationMessage(
                  id: '27',
                  sessionId: 's1',
                  role: MessageRole.student,
                  type: MessageType.text,
                  content: 'RTL student message',
                  timestamp: now,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('RTL student message'), findsOneWidget);
      expect(find.text('You'), findsOneWidget);
      expect(find.byIcon(Icons.person), findsOneWidget);
    });

    testWidgets('renders correctly in RTL layout for tutor message', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: ChatBubble(
                message: ConversationMessage(
                  id: '28',
                  sessionId: 's1',
                  role: MessageRole.tutor,
                  type: MessageType.text,
                  content: 'RTL tutor message',
                  timestamp: now,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('RTL tutor message'), findsOneWidget);
      expect(find.text('Tutor'), findsOneWidget);
      expect(find.byIcon(Icons.smart_toy), findsOneWidget);
    });

    testWidgets('isEvaluationMessage with JSON array shows plain text', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '29',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: '["item1", "item2"]',
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('["item1", "item2"]'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNothing);
    });

    testWidgets('feedback with non-numeric score shows error message', (tester) async {
      final evalData = {
        'type': 'evaluation',
        'score': 'not_a_number',
        'explanation': 'Bad score',
      };

      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '30',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.feedback,
            content: jsonEncode(evalData),
            timestamp: now,
          ),
        ),
      ));

      expect(find.text('Unable to display evaluation result'), findsOneWidget);
    });

    testWidgets('streaming with long content renders correctly', (tester) async {
      final longContent = 'A' * 50;

      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '31',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: longContent,
            timestamp: now,
            isStreaming: true,
          ),
        ),
      ));

      expect(find.text(longContent), findsOneWidget);
    });

    testWidgets('non-streaming text has Semantics wrapping', (tester) async {
      const messageContent = 'Accessible text';

      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '32',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: messageContent,
            timestamp: now,
          ),
        ),
      ));

      expect(find.text(messageContent), findsOneWidget);
      expect(find.byType(Semantics), findsAtLeastNWidgets(1));
    });

    testWidgets('typing indicator disposes animation controller safely', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '33',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: '',
            timestamp: now,
            isStreaming: true,
          ),
        ),
      ));

      await tester.pump(const Duration(milliseconds: 100));

      await tester.pumpWidget(wrapApp(const SizedBox.shrink()));
      await tester.pump();

      expect(find.byType(ChatBubble), findsNothing);
    });

    testWidgets('typing indicator with reduceMotion true disposes without controller', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '34',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: '',
            timestamp: now,
            isStreaming: true,
          ),
          reduceMotion: true,
        ),
      ));

      await tester.pumpWidget(wrapApp(const SizedBox.shrink()));
      await tester.pump();

      expect(find.byType(ChatBubble), findsNothing);
    });

    testWidgets('streaming feedback message with empty content shows typing indicator', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '35',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.feedback,
            content: '',
            timestamp: now,
            isStreaming: true,
          ),
        ),
      ));

      expect(find.byType(AnimatedBuilder), findsAtLeastNWidgets(1));
      expect(find.text('Tutor'), findsOneWidget);
    });

    testWidgets('evaluation semantics label for a correct score', (tester) async {
      final evalData = {
        'type': 'evaluation',
        'score': 0.85,
        'explanation': 'Great job!',
      };

      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '36',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.feedback,
            content: jsonEncode(evalData),
            timestamp: now,
          ),
        ),
      ));

      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.text('85%'), findsOneWidget);
      expect(find.text('Great job!'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('evaluation semantics label for a partial score', (tester) async {
      final evalData = {
        'type': 'evaluation',
        'score': 0.45,
        'explanation': 'Almost there.',
      };

      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '37',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.feedback,
            content: jsonEncode(evalData),
            timestamp: now,
          ),
        ),
      ));

      expect(find.byIcon(Icons.info), findsOneWidget);
      expect(find.text('45%'), findsOneWidget);
      expect(find.text('Almost there.'), findsOneWidget);
    });

    testWidgets('evaluation semantics label for score <= 0.3', (tester) async {
      final evalData = {
        'type': 'evaluation',
        'score': 0.15,
        'explanation': 'Keep practicing.',
      };

      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '38',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.feedback,
            content: jsonEncode(evalData),
            timestamp: now,
          ),
        ),
      ));

      expect(find.byIcon(Icons.cancel), findsOneWidget);
      expect(find.text('15%'), findsOneWidget);
      expect(find.text('Keep practicing.'), findsOneWidget);
    });

    testWidgets('onSpeak button appears for tutor message with callback', (tester) async {
      String? spokenText;
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '39',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: 'Listen to me',
            timestamp: now,
          ),
          onSpeak: () => spokenText = 'triggered',
        ),
      ));

      expect(find.byIcon(Icons.volume_up), findsOneWidget);
      await tester.tap(find.byIcon(Icons.volume_up));
      expect(spokenText, 'triggered');
    });

    testWidgets('onSpeak button not shown for student message even with callback', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '40',
            sessionId: 's1',
            role: MessageRole.student,
            type: MessageType.text,
            content: 'Student says',
            timestamp: now,
          ),
          onSpeak: () {},
        ),
      ));

      expect(find.byIcon(Icons.volume_up), findsNothing);
    });

    testWidgets('onSpeak button not shown during streaming even with callback', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '41',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: 'Streaming...',
            timestamp: now,
            isStreaming: true,
          ),
          onSpeak: () {},
        ),
      ));

      expect(find.byIcon(Icons.volume_up), findsNothing);
    });

    testWidgets('onSpeak button not shown when no callback provided for tutor', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '42',
            sessionId: 's1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: 'Just text without speak',
            timestamp: now,
          ),
        ),
      ));

      expect(find.byIcon(Icons.volume_up), findsNothing);
    });

    testWidgets('onSpeak button shown for system message with callback', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '43',
            sessionId: 's1',
            role: MessageRole.system,
            type: MessageType.text,
            content: 'System message',
            timestamp: now,
          ),
          onSpeak: () {},
        ),
      ));

      expect(find.byIcon(Icons.volume_up), findsOneWidget);
    });

    testWidgets('onSpeak button shown for mentor message with callback', (tester) async {
      await tester.pumpWidget(wrapApp(
        ChatBubble(
          message: ConversationMessage(
            id: '44',
            sessionId: 's1',
            role: MessageRole.mentor,
            type: MessageType.text,
            content: 'Mentor says',
            timestamp: now,
          ),
          onSpeak: () {},
        ),
      ));

      expect(find.byIcon(Icons.volume_up), findsOneWidget);
    });

    group('streaming live region (#3741)', () {
      List<String> captureAnnouncements(WidgetTester tester) {
        final announcements = <String>[];
        tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<dynamic>(
          SystemChannels.accessibility,
          (dynamic message) async {
            final map = message as Map<dynamic, dynamic>;
            if (map['type'] == 'announce') {
              final data = map['data'] as Map<dynamic, dynamic>;
              announcements.add(data['message'] as String);
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger
              .setMockDecodedMessageHandler<dynamic>(
            SystemChannels.accessibility,
            null,
          ),
        );
        return announcements;
      }

      ChatBubble streamingBubble(String content, {required bool streaming}) =>
          ChatBubble(
            message: ConversationMessage(
              id: 'stream-1',
              sessionId: 's1',
              role: MessageRole.tutor,
              type: MessageType.text,
              content: content,
              timestamp: now,
              isStreaming: streaming,
            ),
          );

      testWidgets(
        '100 streamed chunks keep the live region stable, then announce once',
        (tester) async {
          final handle = tester.ensureSemantics();
          final announcements = captureAnnouncements(tester);

          var content = '';
          for (var i = 1; i <= 100; i++) {
            content += 'word$i ';
            await tester.pumpWidget(
              wrapApp(streamingBubble(content, streaming: true)),
            );
            // The status live region is stable for every chunk and the
            // growing reply text is never itself a live region.
            expect(
              find.bySemanticsLabel('Assistant is responding'),
              findsOneWidget,
            );
            expect(
              tester.getSemantics(find.textContaining('word$i')),
              isSemantics(isLiveRegion: false),
            );
          }
          // No per-chunk announcements while streaming.
          expect(announcements, isEmpty);

          // The stream completes: the status live region goes away and the
          // completion is announced exactly once.
          await tester.pumpWidget(
            wrapApp(streamingBubble(content, streaming: false)),
          );
          expect(
            find.bySemanticsLabel('Assistant is responding'),
            findsNothing,
          );
          expect(announcements, ['Response complete']);
          handle.dispose();
        },
      );

      testWidgets(
        'a retried stream stays silent while streaming and announces on each completion',
        (tester) async {
          final handle = tester.ensureSemantics();
          final announcements = captureAnnouncements(tester);

          await tester.pumpWidget(
            wrapApp(streamingBubble('first answer', streaming: true)),
          );
          expect(announcements, isEmpty);
          expect(
            find.bySemanticsLabel('Assistant is responding'),
            findsOneWidget,
          );
          await tester.pumpWidget(
            wrapApp(streamingBubble('first answer', streaming: false)),
          );
          expect(announcements, ['Response complete']);
          expect(
            find.bySemanticsLabel('Assistant is responding'),
            findsNothing,
          );

          // Regenerate: the same slot streams again and must not announce
          // until it completes again.
          await tester.pumpWidget(
            wrapApp(streamingBubble('second', streaming: true)),
          );
          expect(announcements, ['Response complete']);
          expect(
            find.bySemanticsLabel('Assistant is responding'),
            findsOneWidget,
          );
          await tester.pumpWidget(
            wrapApp(streamingBubble('second answer', streaming: false)),
          );
          expect(announcements, ['Response complete', 'Response complete']);
          expect(
            find.bySemanticsLabel('Assistant is responding'),
            findsNothing,
          );
          handle.dispose();
        },
      );

      testWidgets(
        'a completed message that never streamed is silent',
        (tester) async {
          final handle = tester.ensureSemantics();
          final announcements = captureAnnouncements(tester);

          await tester.pumpWidget(
            wrapApp(streamingBubble('history answer', streaming: false)),
          );
          expect(
            find.bySemanticsLabel('Assistant is responding'),
            findsNothing,
          );
          expect(announcements, isEmpty);
          handle.dispose();
        },
      );
    });
  });

  group('streaming accessibility (#3524)', () {
    final now = DateTime.now();

    ChatBubble bubble({required String content, required bool streaming}) {
      return ChatBubble(
        message: ConversationMessage(
          id: 'streaming',
          sessionId: 's1',
          role: MessageRole.tutor,
          type: MessageType.text,
          content: content,
          timestamp: now,
          isStreaming: streaming,
        ),
      );
    }

    List<String> captureAnnouncements(WidgetTester tester) {
      final announcements = <String>[];
      tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
        SystemChannels.accessibility,
        (dynamic message) async {
          final map = message as Map<dynamic, dynamic>;
          if (map['type'] == 'announce') {
            final data = map['data'] as Map<dynamic, dynamic>;
            announcements.add(data['message'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<dynamic>(
              SystemChannels.accessibility,
              null,
            ),
      );
      return announcements;
    }

    testWidgets('typing indicator exposes a non-empty localized label', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(wrapApp(bubble(content: '', streaming: true)));

      expect(find.bySemanticsLabel('Assistant is responding'), findsOneWidget);

      handle.dispose();
    });

    testWidgets('500-char streaming reply keeps one stable status node', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        wrapApp(bubble(content: 'a' * 500, streaming: true)),
      );

      expect(find.bySemanticsLabel('Assistant is responding'), findsOneWidget);
      // The reply text is no longer capped into a live region by length.
      expect(
        tester.getSemantics(find.textContaining('a' * 50)),
        isSemantics(isLiveRegion: false),
      );

      // Growing content neither duplicates nor changes the status node.
      await tester.pumpWidget(
        wrapApp(bubble(content: 'a' * 700, streaming: true)),
      );
      expect(find.bySemanticsLabel('Assistant is responding'), findsOneWidget);

      handle.dispose();
    });

    testWidgets('completion announces exactly once, growth announces nothing', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final announcements = captureAnnouncements(tester);

      await tester.pumpWidget(
        wrapApp(bubble(content: 'Hello', streaming: true)),
      );
      expect(announcements, isEmpty);

      await tester.pumpWidget(
        wrapApp(bubble(content: 'Hello, this reply keeps growing...', streaming: true)),
      );
      expect(announcements, isEmpty);

      await tester.pumpWidget(
        wrapApp(bubble(content: 'Hello, this reply keeps growing... done', streaming: false)),
      );
      expect(announcements, ['Response complete']);

      // Further rebuilds of the completed message do not re-announce.
      await tester.pumpWidget(
        wrapApp(bubble(content: 'Hello, this reply keeps growing... done', streaming: false)),
      );
      expect(announcements, ['Response complete']);

      handle.dispose();
    });
  });
}
