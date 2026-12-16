import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show selectedModelProvider, settingsProvider;
import 'package:studyking/core/providers/llm_providers.dart' show llmServiceProvider;
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/quickguide/presentation/quick_guide_screen.dart';
import 'package:studyking/features/quickguide/presentation/widgets/message_list_widget.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/navigator_observer_helper.dart';
import 'shared_screen_test_helpers.dart';

/// Hand-written fake whose [chatStream] errors only after [errorDelay],
/// simulating an LLM stream that fails while the user has already
/// popped the screen (a real event-loop async gap, unlike a microtask).
class _DelayedErrorLlmService extends FakeLlmService {
  _DelayedErrorLlmService({required this.errorDelay});

  final Duration errorDelay;

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) async* {
    await Future<void>.delayed(errorDelay);
    throw Exception('Simulated stream error after delay');
  }
}

/// Hand-written fake whose [chat] completes only after [chatDelay],
/// so conversation-memory compression (which awaits the LLM-backed
/// summarizer) stays in flight across a real event-loop gap — unlike
/// a microtask, which would complete before the test could pop the
/// screen.
class _DelayedChatLlmService extends FakeLlmService {
  _DelayedChatLlmService({required this.chatDelay});

  final Duration chatDelay;
  int chatCalls = 0;

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) async {
    chatCalls++;
    await Future<void>.delayed(chatDelay);
    return Result.failure('Simulated summarizer failure after delay');
  }
}

/// Hand-written fake that yields [gatedChunks] one at a time, pausing
/// after each chunk on a test-controlled gate, so a test can move the
/// transcript scroll position between streamed chunks (#2685).
class _GatedChunkLlmService extends FakeLlmService {
  _GatedChunkLlmService(this.gatedChunks)
      : gates = List<Completer<void>>.generate(
          gatedChunks.length - 1,
          (_) => Completer<void>(),
        );

  final List<String> gatedChunks;
  final List<Completer<void>> gates;

  void openGate(int index) => gates[index].complete();

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) async* {
    capturedMessage = message;
    for (var i = 0; i < gatedChunks.length; i++) {
      yield gatedChunks[i];
      if (i < gates.length) await gates[i].future;
    }
    streamConsumed = true;
  }
}

String _tallChunk(String label, int lines) => List.generate(
      lines,
      (i) => '$label line $i with streamed text to read',
    ).join('\n');

ScrollPosition _transcriptPosition(WidgetTester tester) {
  final scrollable =
      tester.state<ScrollableState>(find.byType(Scrollable).first);
  return scrollable.position;
}

void main() {
  group('QuickGuideScreen', () {
    testWidgets('renders empty state when no messages exist', (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Quick Guide'), findsOneWidget);
      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
    });

    testWidgets('shows welcome message on initial render', (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.textContaining(
            'Hello! I\'m StudyKing\'s Quick Guide. Ask me anything'),
        findsOneWidget,
      );
    });

    testWidgets('suggested prompt chips render with correct labels',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final chips = find.byType(ActionChip);
      expect(chips, findsAtLeastNWidgets(1));
    });

    testWidgets('suggested prompts section is visible before interaction',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Suggested prompts'), findsOneWidget);
      expect(find.byType(ActionChip), findsAtLeastNWidgets(1));
    });

    testWidgets('help dialog opens and displays content', (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byIcon(Icons.help_outline));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('help dialog contains title and content', (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byIcon(Icons.help_outline));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Quick Guide Help'), findsOneWidget);
      expect(
        find.textContaining('Quick Guide is your AI study assistant'),
        findsOneWidget,
      );
      expect(find.text('Got it'), findsOneWidget);
    });

    testWidgets('help dialog dismisses on Got it tap', (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byIcon(Icons.help_outline));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.tap(find.text('Got it'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('conversation input has correct hint text', (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Ask anything...'), findsAtLeastNWidgets(1));
    });

    testWidgets('TextField is rendered within conversation input',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('text field accepts input and shows it', (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Test query');
      expect(find.text('Test query'), findsOneWidget);
    });

    testWidgets('semantics labels are present on key elements',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.bySemanticsLabel('Quick Guide help'), findsOneWidget);
    });

    testWidgets('send button has tooltip', (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byTooltip('Send message'), findsOneWidget);
    });

    testWidgets('help button has tooltip', (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byTooltip('Help'), findsOneWidget);
    });
  });

  group('QuickGuideScreen - Navigation', () {
    testWidgets(
        'mode navigation cards are rendered when showModeNavigation is true',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: true),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('AI Tutor'), findsOneWidget);
      expect(find.text('Mentor'), findsOneWidget);
      expect(find.text('Choose a study mode'), findsOneWidget);
    });

    testWidgets('mode navigation Mentor card navigates to mentor route',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: true),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Mentor'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Mentor Screen'), findsOneWidget);
    });

    testWidgets('AI Tutor navigation card tap pushes route',
        (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: true),
        observer: observer,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('AI Tutor'));
      await tester.pump();

      expect(observer.pushedRoutes, isNotEmpty);
      tester.takeException();
    });

    testWidgets(
        'mode navigation cards are present before interaction',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: true),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Choose a study mode'), findsOneWidget);
      expect(find.text('AI Tutor'), findsOneWidget);
      expect(find.text('Mentor'), findsOneWidget);
    });
  });

  group('QuickGuideScreen - send/receive message flow', () {
    testWidgets('does not send empty or whitespace-only messages',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Quick Guide'), findsOneWidget);
    });

    testWidgets('sends message via mocked FakeLlmService', (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Here is an explanation of fractions.');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(
          llmService: llm,
          showModeNavigation: false,
        ),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Explain fractions');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Explain fractions'), findsOneWidget);
      expect(find.text('Here is an explanation of fractions.'), findsOneWidget);
    });

    testWidgets('streaming response updates message content progressively',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('First part... ');
      llm.chunks.add('Second part.');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(
          llmService: llm,
          showModeNavigation: false,
        ),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Tell me something');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.textContaining('First part...'), findsOneWidget);
      expect(find.textContaining('Second part.'), findsOneWidget);
    });

    testWidgets('multiple chunks update message content progressively',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Start. ');
      llm.chunks.add('Middle. ');
      llm.chunks.add('End.');
      llm.chunkDelay = Duration.zero;

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Chunks');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('Start. Middle. End.'), findsOneWidget);
    });

    testWidgets('submits from keyboard action', (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Gravity response.');
      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(
          llmService: llm,
          showModeNavigation: false,
        ),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'Explain gravity');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Explain gravity'), findsOneWidget);
    });

    testWidgets('send button is disabled while streaming', (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('response');
      llm.chunkDelay = const Duration(milliseconds: 100);

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(
          llmService: llm,
          showModeNavigation: false,
        ),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Test message');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();

      final sendButton = find.byIcon(Icons.send_rounded);
      expect(sendButton, findsNothing);

      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('send button re-appears after streaming completes',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Final response');
      llm.chunkDelay = const Duration(milliseconds: 200);

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byIcon(Icons.send_rounded), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Teach me something');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();

      expect(find.byIcon(Icons.send_rounded), findsNothing);

      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
    });
  });

  group('QuickGuideScreen - fallback responses', () {
    testWidgets('LLM exception is caught and fallback response is shown',
        (tester) async {
      final llm = FakeLlmService();
      llm.shouldThrow = true;

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(
          llmService: llm,
          showModeNavigation: false,
        ),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Explain gravity');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.textContaining('explain'), findsAtLeastNWidgets(1));
    });

    testWidgets('empty API key uses fallback without calling LLM stream',
        (tester) async {
      final llm = FakeLlmService()..shouldThrow = true;
      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(
          llmService: llm,
          showModeNavigation: false,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Explain photosynthesis');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.streamConsumed, isFalse);
      expect(
        find.textContaining('Sure! I can help explain concepts'),
        findsOneWidget,
      );
    });

    testWidgets('fallback maps "explain" keyword correctly', (tester) async {
      final llm = FakeLlmService()..shouldThrow = true;
      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Explain quantum physics');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.textContaining('Sure! I can help explain concepts'),
        findsOneWidget,
      );
    });

    testWidgets('fallback maps "quiz" keyword correctly', (tester) async {
      final llm = FakeLlmService()..shouldThrow = true;
      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Quiz me on history');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.textContaining('I can help with questions'),
        findsOneWidget,
      );
    });

    testWidgets('fallback maps "question" keyword to quiz response',
        (tester) async {
      final llm = FakeLlmService()..shouldThrow = true;
      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(
          find.byType(TextField), 'I have a question about biology');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.textContaining('I can help with questions'),
        findsOneWidget,
      );
    });

    testWidgets('fallback maps "math" keyword correctly', (tester) async {
      final llm = FakeLlmService()..shouldThrow = true;
      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Help with math problem');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.textContaining('happy to help with math'),
        findsOneWidget,
      );
    });

    testWidgets('fallback maps "calculate" keyword to math response',
        (tester) async {
      final llm = FakeLlmService()..shouldThrow = true;
      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Calculate 2+2');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.textContaining('happy to help with math'),
        findsOneWidget,
      );
    });

    testWidgets('fallback maps general query correctly', (tester) async {
      final llm = FakeLlmService()..shouldThrow = true;
      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello there');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.textContaining('That\'s an interesting question'),
        findsOneWidget,
      );
    });
  });

  group('QuickGuideScreen - custom configuration', () {
    testWidgets('custom system prompt is passed to LLM service',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Custom prompt response');
      const customPrompt = 'You are a custom test assistant.';

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(
          llmService: llm,
          systemPrompt: customPrompt,
          showModeNavigation: false,
        ),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.capturedSystemPrompt, equals(customPrompt));
    });

    testWidgets('custom default model ID is passed to LLM service',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Model response');
      const customModelId = 'custom/test-model';

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(
          llmService: llm,
          defaultModelId: customModelId,
          showModeNavigation: false,
        ),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.capturedModelId, equals(customModelId));
    });

    testWidgets('chatStream call passes feature containing tutor for token attribution',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Token classification response');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(
          llmService: llm,
          showModeNavigation: false,
        ),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Explain fractions');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // The feature parameter must contain 'tutor' so that LlmTaskType.fromFeature
      // classifies quick-guide tokens under the 'tutor' task type instead of 'unknown'.
      expect(llm.capturedFeature, contains('tutor'));
      expect(llm.capturedFeature, equals('tutor_quick_guide'));
    });
  });

  group('QuickGuideScreen - provider path', () {
    testWidgets('sends message via provider-injected FakeLlmService',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Provider response');

      await tester.pumpWidget(buildTestAppWithProvider(llmService: llm));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello from provider');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.streamConsumed, isTrue);
      expect(find.text('Hello from provider'), findsOneWidget);
      expect(find.text('Provider response'), findsOneWidget);
    });
  });

  group('QuickGuideScreen - clear conversation', () {
    testWidgets('clear conversation button appears after interaction',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');
      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byIcon(Icons.refresh), findsNothing);

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byIcon(Icons.refresh), findsOneWidget);
    });

    testWidgets('clear conversation resets messages and state',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response text');
      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Explain fractions');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Explain fractions'), findsNothing);
    });

    testWidgets('clear conversation resets to welcome message',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byIcon(Icons.refresh), findsOneWidget);

      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Hello'), findsNothing);
      expect(
        find.textContaining(
            'Hello! I\'m StudyKing\'s Quick Guide. Ask me anything'),
        findsOneWidget,
      );
    });

    testWidgets(
        'clear conversation resets hasInteracted and shows mode nav',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: true),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byIcon(Icons.refresh), findsNothing);
      expect(find.text('Choose a study mode'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'First message');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byIcon(Icons.refresh), findsOneWidget);
      expect(find.text('Choose a study mode'), findsNothing);

      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byIcon(Icons.refresh), findsNothing);
      expect(find.text('Choose a study mode'), findsOneWidget);
    });
  });

  group('QuickGuideScreen - suggestions chips', () {
    testWidgets('suggested prompt chips disappear after sending a message',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(ActionChip), findsAtLeastNWidgets(1));

      await tester.enterText(find.byType(TextField), 'Test message');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(ActionChip), findsNothing);
    });

    testWidgets('suggested prompts chips reappear after clearing conversation',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Say something');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(ActionChip), findsNothing);

      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(ActionChip), findsAtLeastNWidgets(1));
    });
  });

  group('QuickGuideScreen - mode navigation visibility', () {
    testWidgets('mode navigation cards disappear after first interaction',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: true),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Choose a study mode'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'What is AI?');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Choose a study mode'), findsNothing);
    });
  });

  group('QuickGuideScreen - message rendering', () {
    testWidgets('user and tutor messages both appear in chat',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Tutor reply');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'User question');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('User question'), findsOneWidget);
      expect(find.text('Tutor reply'), findsOneWidget);
    });

    testWidgets('displays multiple messages in the list', (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('First response');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Message one');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Message one'), findsOneWidget);
      expect(find.text('First response'), findsOneWidget);

      llm.chunks.clear();
      llm.chunks.add('Second response');

      await tester.enterText(find.byType(TextField), 'Message two');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Message two'), findsOneWidget);
      expect(find.text('Message one'), findsOneWidget);
      expect(find.text('Second response'), findsOneWidget);
    });
  });

  group('QuickGuideScreen - mode card rendering', () {
    testWidgets('AI Tutor and Mentor cards render with correct icons',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: true),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byIcon(Icons.smart_toy), findsAtLeastNWidgets(1));
      expect(find.byIcon(Icons.auto_awesome), findsAtLeastNWidgets(1));
      expect(find.text('AI Tutor'), findsOneWidget);
      expect(find.text('Mentor'), findsOneWidget);
      expect(find.text('Interactive conversational lessons'), findsOneWidget);
      expect(
        find.text('Personal study assistant & planner'),
        findsOneWidget,
      );
    });

    testWidgets('mode cards have correct semantics', (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: true),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.bySemanticsLabel(
          'AI Tutor: Interactive conversational lessons',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Mentor: Personal study assistant & planner',
        ),
        findsOneWidget,
      );
    });
  });

  group('QuickGuideScreen - app bar actions', () {
    testWidgets('app bar has help button and no clear before interaction',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byIcon(Icons.help_outline), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsNothing);
    });
  });

  group('QuickGuideScreen - semantics and accessibility', () {
    testWidgets('clear conversation button has proper semantics label',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.bySemanticsLabel('Clear conversation'), findsOneWidget);
    });

    testWidgets('clear conversation button has correct tooltip',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byTooltip('Clear conversation'), findsOneWidget);
    });

    testWidgets('renders FocusTraversalGroup for keyboard navigation',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: true),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(FocusTraversalGroup), findsAtLeastNWidgets(2));
    });

    testWidgets('body contains SafeArea widget', (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(SafeArea), findsAtLeastNWidgets(1));
    });

    testWidgets('Semantics wrappers around app bar buttons exist',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.bySemanticsLabel('Clear conversation'), findsOneWidget);
      expect(find.bySemanticsLabel('Quick Guide help'), findsOneWidget);
    });
  });

  group('QuickGuideScreen - widget lifecycle', () {
    testWidgets('dispose does not throw', (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.pumpWidget(Container());
      await tester.pump();
    });

    testWidgets('can be created without localization context then removed',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });

  group('QuickGuideScreen - mounted check', () {
    testWidgets('mounted check prevents setState after dispose',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');
      llm.chunkDelay = const Duration(milliseconds: 50);

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();

      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(llm.streamConsumed, isTrue);
    });
  });

  group('QuickGuideScreen - streaming with fallback', () {
    testWidgets('LLM streaming error shows general fallback',
        (tester) async {
      final llm = FakeLlmService();
      llm.shouldThrow = true;

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Explain stars');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.textContaining('Sure! I can help explain concepts'),
        findsOneWidget,
      );
    });
  });

  group('QuickGuideScreen - suggested prompt selection', () {
    testWidgets('tapping suggested prompt chip sends the message',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response to photosynthesis prompt');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Explain photosynthesis'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Explain photosynthesis'), findsOneWidget);
      expect(find.text('Response to photosynthesis prompt'), findsOneWidget);
    });

    testWidgets('tapping suggestion chip hides mode nav and suggestions',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: true),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Choose a study mode'), findsOneWidget);
      expect(find.byType(ActionChip), findsAtLeastNWidgets(1));

      await tester.tap(find.text('Quiz me on history'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Choose a study mode'), findsNothing);
      expect(find.byType(ActionChip), findsNothing);
    });
  });

  group('QuickGuideScreen - reduce motion', () {
    testWidgets('renders with reduceMotion enabled without error',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Reduce motion response');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
        settingsBox: SettingsBox(reduceMotion: true),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Reduce motion response'), findsOneWidget);
    });

    testWidgets('MessageListWidget receives reduceMotion from settings',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
        settingsBox: SettingsBox(reduceMotion: true),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      final messageList = tester.widget<MessageListWidget>(
        find.byType(MessageListWidget),
      );
      expect(messageList.reduceMotion, isTrue);
    });

    testWidgets('MessageListWidget receives reduceMotion false by default',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      final messageList = tester.widget<MessageListWidget>(
        find.byType(MessageListWidget),
      );
      expect(messageList.reduceMotion, isFalse);
    });
  });

  group('QuickGuideScreen - llm service precedence', () {
    testWidgets('widget.llmService takes precedence over provider',
        (tester) async {
      final widgetLlm = FakeLlmService();
      widgetLlm.chunks.add('From widget service');

      final providerLlm = FakeLlmService();
      providerLlm.chunks.add('From provider service');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(
          llmService: widgetLlm,
          showModeNavigation: false,
        ),
        llmService: providerLlm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('From widget service'), findsOneWidget);
      expect(find.text('From provider service'), findsNothing);
      expect(widgetLlm.streamConsumed, isTrue);
      expect(providerLlm.streamConsumed, isFalse);
    });
  });

  group('QuickGuideScreen - input widget', () {
    testWidgets('conversation input hint text is rendered', (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Ask anything...'), findsAtLeastNWidgets(1));
    });

    testWidgets('conversation input has send button tooltip',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byTooltip('Send message'), findsOneWidget);
    });
  });

  group('QuickGuideScreen - stream completion', () {
    testWidgets('streaming message content updates to final response',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Part One ');
      llm.chunks.add('Part Two ');
      llm.chunks.add('Part Three');
      llm.chunkDelay = Duration.zero;

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Stream test');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Part One Part Two Part Three'), findsOneWidget);
    });
  });

  group('QuickGuideScreen - model selection logic', () {
    testWidgets('uses savedModel from selectedModelProvider when non-empty',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Saved model response');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            llmServiceProvider.overrideWith((ref) => llm),
            selectedModelProvider.overrideWith((ref) => 'saved-gpt-model'),
            settingsProvider.overrideWith(
              (ref) => FakeSettingsController(SettingsBox()),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const QuickGuideScreen(showModeNavigation: false),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.capturedModelId, equals('saved-gpt-model'));
    });

    testWidgets(
        'falls back to defaultModelForProvider when both empty',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Fallback response');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            llmServiceProvider.overrideWith((ref) => llm),
            selectedModelProvider.overrideWith((ref) => ''),
            settingsProvider.overrideWith(
              (ref) => FakeSettingsController(SettingsBox()),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const QuickGuideScreen(showModeNavigation: false),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.capturedModelId, equals('gemini-2.0-flash'));
    });
  });

  group('QuickGuideScreen - localization guard', () {
    testWidgets(
        'didChangeDependencies guard prevents message duplication on rebuild',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.textContaining(
            'Hello! I\'m StudyKing\'s Quick Guide. Ask me anything'),
        findsOneWidget,
      );

      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.textContaining(
            'Hello! I\'m StudyKing\'s Quick Guide. Ask me anything'),
        findsOneWidget,
      );
    });

    testWidgets('didChangeDependencies does not duplicate suggested prompts',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(ActionChip), findsAtLeastNWidgets(1));

      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(ActionChip), findsAtLeastNWidgets(1));
    });
  });

  group('QuickGuideScreen - memory management', () {
    testWidgets('ConversationMemory is passed to chatStream',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Memory test response');

      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Remember this');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.capturedMemory, isNotNull);
    });

    testWidgets('memory is cleared on conversation reset', (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byIcon(Icons.refresh), findsOneWidget);

      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final llm2 = FakeLlmService();
      llm2.chunks.add('Second message response');

      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm2, showModeNavigation: false),
        llmService: llm2,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(
          find.byType(TextField), 'Message after clear');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm2.capturedMemory, isNotNull);
    });
  });

  group('QuickGuideScreen - scroll behavior', () {
    testWidgets('scrolling works with reduceMotion enabled',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');
      llm.chunkDelay = Duration.zero;

      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
        settingsBox: SettingsBox(reduceMotion: true),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Test');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Test'), findsOneWidget);
    });

    testWidgets('scrolling works with reduceMotion disabled',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');
      llm.chunkDelay = Duration.zero;

      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
        settingsBox: SettingsBox(reduceMotion: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Scroll test');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Scroll test'), findsOneWidget);
    });
  });

  group('QuickGuideScreen - send flow edge cases', () {
    testWidgets('_getLlmService returns widget service when provided',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Widget service response');

      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Test');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.streamConsumed, isTrue);
    });

    testWidgets('_sendMessage sets hasInteracted and hides suggestions',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm, showModeNavigation: true),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(ActionChip), findsAtLeastNWidgets(1));
      expect(find.text('Choose a study mode'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Message');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(ActionChip), findsNothing);
      expect(find.text('Choose a study mode'), findsNothing);
    });

    testWidgets('placeholder message appears while streaming starts',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Stream response');

      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Stream test');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Stream test'), findsOneWidget);
      expect(find.text('Stream response'), findsOneWidget);
    });
  });

  group('QuickGuideScreen - fallback response edge cases', () {
    testWidgets(
        'fallback handles case-insensitive keyword matching for Explain',
        (tester) async {
      final llm = FakeLlmService()..shouldThrow = true;
      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm, showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'EXPLAIN everything');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.textContaining('Sure! I can help explain concepts'),
        findsOneWidget,
      );
    });

    testWidgets(
        'fallback handles case-insensitive keyword matching for Math',
        (tester) async {
      final llm = FakeLlmService()..shouldThrow = true;
      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm, showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'MATH problem');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.textContaining('happy to help with math'),
        findsOneWidget,
      );
    });

    testWidgets('fallback handles uppercase keyword CALCULATE',
        (tester) async {
      final llm = FakeLlmService()..shouldThrow = true;
      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm, showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'CALCULATE 5+3');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.textContaining('happy to help with math'),
        findsOneWidget,
      );
    });

    testWidgets('fallback handles uppercase QUIZ keyword',
        (tester) async {
      final llm = FakeLlmService()..shouldThrow = true;
      await tester.pumpWidget(buildTestApp(
        screen:
            QuickGuideScreen(llmService: llm, showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'QUIZ me');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.textContaining('I can help with questions'),
        findsOneWidget,
      );
    });
  });

  group('QuickGuideScreen - mode widget toggle', () {
    testWidgets('mode navigation hidden when showModeNavigation is false',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Choose a study mode'), findsNothing);
    });
  });

  group('QuickGuideScreen - async gap guards', () {
    testWidgets(
        'stream error after pop does not look up l10n on the deactivated screen',
        (tester) async {
      final llm = _DelayedErrorLlmService(
        errorDelay: const Duration(milliseconds: 50),
      );
      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Explain fractions');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();

      // Pop the screen while the LLM stream is still in flight.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // The stream errors after the pop, so the catch block runs on the
      // disposed State. The fallback response must use the l10n captured
      // before the first await, not AppLocalizations.of(context)!.
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'placeholder added after memory write is guarded when popped mid-await',
        (tester) async {
      final llm = _DelayedChatLlmService(
        chatDelay: const Duration(milliseconds: 50),
      );

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Send enough messages to fill the conversation memory
      // (maxTurns * 2 * 0.8 = 32) so the next user-message write
      // triggers history compression, which awaits the LLM-backed
      // summarizer — a real event-loop gap, not a microtask.
      for (var i = 0; i < 16; i++) {
        await tester.enterText(find.byType(TextField), 'Message $i');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump(const Duration(milliseconds: 100));
      }

      // The 17th send's addUserMessage crosses the compression
      // threshold, so its memory write awaits the delayed chat call.
      final chatCallsBefore = llm.chatCalls;
      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      expect(llm.chatCalls, chatCallsBefore + 1);

      // Dispose the screen while the compression's LLM call is
      // still in flight — before the streaming placeholder's
      // setState runs.
      await tester.pumpWidget(const SizedBox.shrink());
      // Let the awaited write complete on the disposed State, then
      // advance past the input's 100ms re-enable timer (which is
      // itself mounted-guarded).
      await tester.pump(const Duration(milliseconds: 500));

      // The post-await setState that adds the streaming placeholder
      // must be mounted-guarded, like the later setState calls in
      // _sendMessage.
      expect(tester.takeException(), isNull);
    });
  });

  group('QuickGuideScreen - locale switch', ()
  {
    testWidgets('welcome message re-resolves after locale switch',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
        locale: const Locale('en'),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.textContaining('Hello! I\'m StudyKing\'s Quick Guide'),
        findsOneWidget,
      );

      // Simulate the Profile-screen language change: MaterialApp
      // rebuilds with the new locale while the screen's State
      // survives (per-tab Navigators keep the route mounted).
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
        locale: const Locale('es'),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.textContaining('Hello! I\'m StudyKing\'s Quick Guide'),
        findsNothing,
      );
      expect(
        find.textContaining('¡Hola! Soy la Guía Rápida de StudyKing'),
        findsOneWidget,
      );
    });

    testWidgets('suggested prompts re-resolve after locale switch',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
        locale: const Locale('en'),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Explain photosynthesis'), findsOneWidget);
      expect(find.text('Quiz me on history'), findsOneWidget);
      expect(find.text('Help with math problems'), findsOneWidget);

      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: false),
        locale: const Locale('es'),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Explain photosynthesis'), findsNothing);
      expect(find.text('Explica la fotosíntesis'), findsOneWidget);
      expect(find.text('Examíname de historia'), findsOneWidget);
      expect(
        find.text('Ayuda con problemas de matemáticas'),
        findsOneWidget,
      );
    });

    testWidgets('in-progress conversation survives a locale switch',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Respuesta');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
        locale: const Locale('en'),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Explain fractions');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Explain fractions'), findsOneWidget);

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
        locale: const Locale('es'),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Re-resolution on a locale switch must only touch the
      // pristine pre-interaction content; an ongoing conversation
      // keeps the user's messages.
      expect(find.text('Explain fractions'), findsOneWidget);
      expect(
        find.textContaining('Hello! I\'m StudyKing\'s Quick Guide'),
        findsOneWidget,
      );
      expect(
        find.textContaining('¡Hola! Soy la Guía Rápida de StudyKing'),
        findsNothing,
      );
    });
  });

  group('QuickGuideScreen - duplicate user turn (#2760)', () {
    testWidgets('one send reaches the LLM with exactly one user turn',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Reply about fractions.');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Unique alpha question');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.capturedMessage, equals('Unique alpha question'));
      final sent = llm.capturedSentMessages!;
      expect(
        sent.where(
          (m) => m['role'] == 'user' && m['content'] == 'Unique alpha question',
        ),
        hasLength(1),
      );
      expect(sent, hasLength(1));
    });

    testWidgets('follow-up turn still contains the earlier turns',
        (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Reply one.');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'First unique question');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      llm.chunks
        ..clear()
        ..add('Reply two.');

      await tester.enterText(
          find.byType(TextField), 'Second unique question');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.capturedSentMessages, equals([
        {'role': 'user', 'content': 'First unique question'},
        {'role': 'assistant', 'content': 'Reply one.'},
        {'role': 'user', 'content': 'Second unique question'},
      ]));
    });
  });

  group('QuickGuideScreen - keyless local provider (#2699)', () {
    testWidgets(
        'Ollama with an empty key reaches chatStream and shows no banner',
        (tester) async {
      final llm = FakeLlmService(apiKey: '', provider: LlmProvider.ollama);
      llm.chunks.add('Ollama reply.');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('API Key Required'), findsNothing);

      await tester.enterText(find.byType(TextField), 'Local question');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.streamConsumed, isTrue);
      expect(llm.capturedMessage, equals('Local question'));
      expect(find.text('Ollama reply.'), findsOneWidget);
    });

    testWidgets(
        'cloud provider with an empty key still shows message and banner, '
        'and the input leaves the loading state', (tester) async {
      final llm = FakeLlmService(apiKey: '');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('API Key Required'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Blocked question');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.streamConsumed, isFalse);
      expect(
        find.textContaining('StudyKing needs an API key'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
    });
  });

  group('QuickGuideScreen - streaming auto-scroll (#2685)', () {
    testWidgets('scrolling up during streaming stays where the user put it',
        (tester) async {
      final llm = _GatedChunkLlmService([
        _tallChunk('Chunk A', 30),
        _tallChunk('Chunk B', 30),
        _tallChunk('Chunk C', 30),
      ]);

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(
          find.byType(TextField), 'Stream a long answer');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      llm.openGate(0);
      // Fixed pumps (not pumpAndSettle): the streaming bubble animates
      // continuously while the stream is open.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      final position = _transcriptPosition(tester);
      expect(position.maxScrollExtent, greaterThan(48));
      // Drag the transcript up, away from the bottom, as a reader
      // scrolling back to re-read earlier text would.
      await tester.drag(find.byType(ListView), const Offset(0, 300));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      final scrolledUpPixels = position.pixels;
      expect(position.maxScrollExtent - position.pixels, greaterThan(48));

      llm.openGate(1);
      // Fixed pumps (not pumpAndSettle): the streaming bubble animates
      // continuously while the stream is open.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(position.pixels, closeTo(scrolledUpPixels, 1));
      expect(position.maxScrollExtent - position.pixels, greaterThan(48));
      expect(llm.streamConsumed, isTrue);
    });

    testWidgets('new streamed chunks scroll into view when at the bottom',
        (tester) async {
      final llm = _GatedChunkLlmService([
        _tallChunk('Chunk A', 30),
        _tallChunk('Chunk B', 30),
        _tallChunk('Chunk C', 30),
      ]);

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(
          find.byType(TextField), 'Stream a long answer');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      llm.openGate(0);
      // Fixed pumps (not pumpAndSettle): the streaming bubble animates
      // continuously while the stream is open.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      llm.openGate(1);
      // Fixed pumps (not pumpAndSettle): the streaming bubble animates
      // continuously while the stream is open.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      final position = _transcriptPosition(tester);
      expect(position.pixels, closeTo(position.maxScrollExtent, 1));
      expect(find.textContaining('Chunk C line 29'), findsOneWidget);
      expect(llm.streamConsumed, isTrue);
    });
  });
}
