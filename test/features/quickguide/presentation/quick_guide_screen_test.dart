import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show selectedModelProvider, settingsProvider;
import 'package:studyking/core/providers/llm_providers.dart'
    show llmServiceProvider;
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/quickguide/presentation/quick_guide_screen.dart';
import 'package:studyking/features/quickguide/presentation/widgets/message_list_widget.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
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
    String? imageDataUrl,
    bool cacheable = true,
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
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    yield 'Reply';
  }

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
    String? imageDataUrl,
    bool cacheable = true,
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
    String? imageDataUrl,
    bool cacheable = true,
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
  final scrollable = tester.state<ScrollableState>(
    find.byType(Scrollable).first,
  );
  return scrollable.position;
}

/// Hand-written fake whose [chat] records the model id it was called with
/// and returns a fixed summary, so conversation-memory compression can be
/// observed end to end.
class _SummarizerLlmService extends FakeLlmService {
  final List<String> chatModelIds = [];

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
    String? imageDataUrl,
    bool cacheable = true,
  }) async {
    chatModelIds.add(modelId);
    return Result.success('Earlier topics: fractions and decimals.');
  }
}

/// Hand-written fake that records summarizer calls and returns a summary,
/// so a test can tell which LlmService instance history compression used.
class _CountingChatLlmService extends FakeLlmService {
  int chatCalls = 0;
  String? lastModelId;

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
    String? imageDataUrl,
    bool cacheable = true,
  }) async {
    chatCalls++;
    lastModelId = modelId;
    return Result.success('summary');
  }
}

/// Hand-written fake whose [chat] succeeds only after [chatDelay], so an
/// in-flight history compression can still be running when the user clears
/// the conversation.
class _DelayedSuccessChatLlmService extends FakeLlmService {
  _DelayedSuccessChatLlmService({required this.chatDelay});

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
    bool cacheable = true,
  }) async {
    chatCalls++;
    await Future<void>.delayed(chatDelay);
    return Result.success('summary');
  }
}

/// Hand-written fake whose [chatStream] emits `Hello` and then throws,
/// simulating a connection drop after part of the answer streamed.
class _PartialThenErrorLlmService extends FakeLlmService {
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
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    yield 'Hello';
    throw Exception('Simulated mid-stream error');
  }
}

/// Hand-written fake recording the model id used for memory compression
/// and returning a successful summary, so the summarizer path is exercised
/// end to end (#420).
class _SummaryCapturingLlmService extends FakeLlmService {
  final List<String> chatModelIds = [];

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
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    capturedMemory = memory;
    yield 'Reply';
  }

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
    String? imageDataUrl,
    bool cacheable = true,
  }) async {
    chatModelIds.add(modelId);
    return Result.success('Compressed summary of earlier turns');
  }
}

/// Hand-written fake capturing what the screen composes for a chat turn:
/// the `message` argument and the memory history at call time (#421).
class _RequestCapturingLlmService extends FakeLlmService {
  ConversationMemory? capturedMemoryAtCall;
  List<String> memoryContentsAtCall = [];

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
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    capturedMessage = message;
    capturedMemoryAtCall = memory;
    memoryContentsAtCall =
        memory?.getHistory().map((m) => m.content).toList() ?? const [];
    yield 'Captured reply';
  }
}

/// Hand-written fake that ends the turn with a typed provider-setup error,
/// simulating a configuration change after the screen's pre-check (#1904).
class _SetupErrorLlmService extends FakeLlmService {
  _SetupErrorLlmService(this.issue);

  final LlmProviderSetupIssue issue;

  @override
  Stream<LlmStreamEvent> chatStreamEvents({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    capturedMemory = memory;
    yield LlmStreamSetupError(issue);
  }
}

/// Hand-written fake exposing the stream so a test can emit chunks and
/// observe cancellation by the stop action or dispose (#613).
class _ControllableStreamLlmService extends FakeLlmService {
  StreamController<String>? _controller;
  bool cancelled = false;

  StreamController<String> get controller => _controller!;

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
    String? imageDataUrl,
    bool cacheable = true,
  }) {
    final controller = StreamController<String>(
      onCancel: () => cancelled = true,
    );
    _controller = controller;
    return controller.stream;
  }
}

/// Hand-written fake memory whose assistant writes fail
/// [remainingFailures] times before succeeding, simulating a persistence
/// failure the screen must surface (#1615).
class _FailingAssistantMemory extends ConversationMemory {
  int remainingFailures = 1;
  int assistantWriteAttempts = 0;

  @override
  Future<Result<void>> addAssistantMessage(String content) async {
    assistantWriteAttempts++;
    if (remainingFailures > 0) {
      remainingFailures--;
      return Result.failure('simulated memory write failure');
    }
    return super.addAssistantMessage(content);
  }
}

void main() {
  group('QuickGuideScreen', () {
    testWidgets('renders the message list for the seeded welcome message', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // The welcome message is always seeded, so the message list is what
      // renders on first build; there is no separate empty-state branch
      // that could never be reached (#2676).
      expect(find.byType(MessageListWidget), findsOneWidget);
      expect(find.text('Quick Guide'), findsOneWidget);
      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
    });

    testWidgets('shows welcome message on initial render', (tester) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.textContaining(
          'Hello! I\'m StudyKing\'s Quick Guide. Ask me anything',
        ),
        findsOneWidget,
      );
    });

    testWidgets('suggested prompt chips render with correct labels', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final chips = find.byType(ActionChip);
      expect(chips, findsAtLeastNWidgets(1));
    });

    testWidgets('suggested prompts section is visible before interaction', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Suggested prompts'), findsOneWidget);
      expect(find.byType(ActionChip), findsAtLeastNWidgets(1));
    });

    testWidgets('help dialog opens and displays content', (tester) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byIcon(Icons.help_outline));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('help dialog contains title and content', (tester) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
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
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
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
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Ask anything...'), findsAtLeastNWidgets(1));
    });

    testWidgets('TextField is rendered within conversation input', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('text field accepts input and shows it', (tester) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Test query');
      expect(find.text('Test query'), findsOneWidget);
    });

    testWidgets('semantics labels are present on key elements', (tester) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.bySemanticsLabel('Quick Guide help'), findsOneWidget);
    });

    testWidgets('send button has tooltip', (tester) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byTooltip('Send message'), findsOneWidget);
    });

    testWidgets('help button has tooltip', (tester) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byTooltip('Help'), findsOneWidget);
    });
  });

  group('QuickGuideScreen - Navigation', () {
    testWidgets(
      'mode navigation cards are rendered when showModeNavigation is true',
      (tester) async {
        await tester.pumpWidget(
          buildTestApp(
            screen: const QuickGuideScreen(showModeNavigation: true),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('AI Tutor'), findsOneWidget);
        expect(find.text('Mentor'), findsOneWidget);
        expect(find.text('Choose a study mode'), findsOneWidget);
      },
    );

    testWidgets('mode navigation Mentor card navigates to mentor route', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: true)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Mentor'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Mentor Screen'), findsOneWidget);
    });

    testWidgets('AI Tutor card tap opens the tutor-needs-subject dialog',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        screen: const QuickGuideScreen(showModeNavigation: true),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('AI Tutor'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.text('Please create a subject and study plan first before '
            'using the AI Tutor. The tutor needs a topic context to '
            'provide effective lessons.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('mode navigation cards are present before interaction', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: true)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Choose a study mode'), findsOneWidget);
      expect(find.text('AI Tutor'), findsOneWidget);
      expect(find.text('Mentor'), findsOneWidget);
    });
  });

  group('QuickGuideScreen - send/receive message flow', () {
    testWidgets('does not send empty or whitespace-only messages', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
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

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

    testWidgets('streaming response updates message content progressively', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('First part... ');
      llm.chunks.add('Second part.');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

    testWidgets('multiple chunks update message content progressively', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Start. ');
      llm.chunks.add('Middle. ');
      llm.chunks.add('End.');
      llm.chunkDelay = Duration.zero;

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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
      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

    testWidgets('send button re-appears after streaming completes', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Final response');
      llm.chunkDelay = const Duration(milliseconds: 200);

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

    testWidgets(
      'stop control cancels a streaming answer and keeps the partial text',
      (tester) async {
        final llm = FakeLlmService();
        llm.chunks.addAll(['First part. ', 'Second part.']);
        llm.chunkDelay = const Duration(milliseconds: 100);

        await tester.pumpWidget(
          buildTestApp(
            screen: QuickGuideScreen(
              llmService: llm,
              showModeNavigation: false,
            ),
            llmService: llm,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        await tester.enterText(find.byType(TextField), 'Tell me a story');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.textContaining('First part.'), findsOneWidget);
        expect(find.byIcon(Icons.stop_rounded), findsOneWidget);

        await tester.tap(find.byIcon(Icons.stop_rounded));
        await tester.pump();

        // The partial answer is kept and the input re-enables.
        expect(find.textContaining('First part.'), findsOneWidget);
        expect(find.byIcon(Icons.send_rounded), findsOneWidget);

        // The cancelled stream never delivers the second chunk.
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.textContaining('Second part.'), findsNothing);
      },
    );
  });

  group('QuickGuideScreen - fallback responses', () {
    testWidgets('LLM exception is caught and fallback response is shown', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.shouldThrow = true;

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Explain gravity');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.textContaining('That\'s an interesting question'),
        findsOneWidget,
      );
    });

    testWidgets('empty API key shows key-required message without calling LLM stream',
        (tester) async {
      // The fake would throw if chatStream were reached: a regression that
      // drops the empty-key branch surfaces as the fallback answer instead
      // of the key-required message.
      final llm = FakeLlmService(apiKey: '')..shouldThrow = true;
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

      expect(llm.chatStreamCalls, 0);
      expect(find.textContaining('needs an API key'), findsOneWidget);
      expect(
        find.textContaining('That\'s an interesting question'),
        findsNothing,
      );
    });

    testWidgets('keyless local provider sends without an API key', (
      tester,
    ) async {
      final llm = FakeLlmService(apiKey: '', provider: LlmProvider.ollama);
      llm.chunks.add('Local answer');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // The key banner is for cloud providers only (#1348).
      expect(find.byIcon(Icons.key), findsNothing);

      await tester.enterText(find.byType(TextField), 'Explain fractions');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.streamConsumed, isTrue);
      expect(find.text('Local answer'), findsOneWidget);
    });

    testWidgets('cloud provider without a key shows the API key banner', (
      tester,
    ) async {
      final llm = FakeLlmService(apiKey: '');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byIcon(Icons.key), findsOneWidget);
    });

    testWidgets('API key banner Configure Now meets the 48dp tap target',
        (tester) async {
      final llm = FakeLlmService(apiKey: '');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(
          llmService: llm,
          showModeNavigation: false,
        ),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final button = find.widgetWithText(TextButton, 'Configure Now');
      expect(button, findsOneWidget);
      final size = tester.getSize(button);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    });

    testWidgets('fallback maps general query correctly', (tester) async {
      final llm = FakeLlmService()..shouldThrow = true;
      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        ),
      );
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

    testWidgets(
      'mid-stream error keeps the partial answer with an interruption notice (#2528)',
      (tester) async {
        final llm = _PartialThenErrorLlmService();
        await tester.pumpWidget(
          buildTestApp(
            screen: QuickGuideScreen(
              llmService: llm,
              showModeNavigation: false,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        await tester.enterText(find.byType(TextField), 'Explain gravity');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // The partial answer survives, followed by the interruption notice.
        expect(
          find.textContaining('Hello\n\nResponse interrupted'),
          findsOneWidget,
        );
        // The canned fallback is never concatenated onto the partial answer.
        expect(
          find.textContaining('Sure! I can help explain concepts'),
          findsNothing,
        );
      },
    );
  });

  group('QuickGuideScreen - custom configuration', () {
    testWidgets('custom system prompt is passed to LLM service', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Custom prompt response');
      const customPrompt = 'You are a custom test assistant.';

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(
            llmService: llm,
            systemPrompt: customPrompt,
            showModeNavigation: false,
          ),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.capturedSystemPrompt, equals(customPrompt));
    });

    testWidgets('custom default model ID is passed to LLM service', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Model response');
      const customModelId = 'custom/test-model';

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(
            llmService: llm,
            defaultModelId: customModelId,
            showModeNavigation: false,
          ),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.capturedModelId, equals(customModelId));
    });

    testWidgets(
      'chatStream call passes feature containing tutor for token attribution',
      (tester) async {
        final llm = FakeLlmService();
        llm.chunks.add('Token classification response');

        await tester.pumpWidget(
          buildTestApp(
            screen: QuickGuideScreen(
              llmService: llm,
              showModeNavigation: false,
            ),
            llmService: llm,
          ),
        );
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
      },
    );
  });

  group('QuickGuideScreen - provider path', () {
    testWidgets('sends message via provider-injected FakeLlmService', (
      tester,
    ) async {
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
    testWidgets('clear conversation button appears after interaction', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');
      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

    testWidgets('clear conversation resets messages and state', (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response text');
      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

    testWidgets('clear conversation resets to welcome message', (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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
          'Hello! I\'m StudyKing\'s Quick Guide. Ask me anything',
        ),
        findsOneWidget,
      );
    });

    testWidgets('clear conversation resets hasInteracted and shows mode nav', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: true),
          llmService: llm,
        ),
      );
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

    testWidgets('clear is disabled while streaming and does not corrupt the '
        'welcome message or resurrect the streamed answer', (tester) async {
      final llm = FakeLlmService();
      llm.chunks.addAll(['Partial answer', ' rest.']);
      // Long per-chunk delay keeps the stream in flight while the
      // test attempts to clear (the proven pattern in this file).
      llm.chunkDelay = const Duration(milliseconds: 400);

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Stream question');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      // Still inside the first chunk delay: streaming is in flight.
      await tester.pump(const Duration(milliseconds: 100));

      // Clear is present (interaction happened) but disabled
      // mid-stream; tapping it must not clear anything.
      final clearButton = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.refresh),
      );
      expect(clearButton.onPressed, isNull);
      await tester.tap(find.byIcon(Icons.refresh), warnIfMissed: false);
      await tester.pump();

      expect(find.text('Stream question'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Partial answer rest.'), findsOneWidget);
      final enabledClear = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.refresh),
      );
      expect(enabledClear.onPressed, isNotNull);

      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Stream question'), findsNothing);
      expect(find.text('Partial answer rest.'), findsNothing);
      expect(
        find.textContaining(
          'Hello! I\'m StudyKing\'s Quick Guide. Ask me anything',
        ),
        findsOneWidget,
      );

      // No late stream write resurrects the cleared answer over the
      // welcome message.
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Partial answer rest.'), findsNothing);
      expect(
        find.textContaining(
          'Hello! I\'m StudyKing\'s Quick Guide. Ask me anything',
        ),
        findsOneWidget,
      );
    });
  });

  group('QuickGuideScreen - suggestions chips', () {
    testWidgets('suggested prompt chips disappear after sending a message', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

    testWidgets(
      'suggested prompts chips reappear after clearing conversation',
      (tester) async {
        final llm = FakeLlmService();
        llm.chunks.add('Response');

        await tester.pumpWidget(
          buildTestApp(
            screen: QuickGuideScreen(
              llmService: llm,
              showModeNavigation: false,
            ),
            llmService: llm,
          ),
        );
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
      },
    );
  });

  group('QuickGuideScreen - mode navigation visibility', () {
    testWidgets('mode navigation cards disappear after first interaction', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(
        buildTestApp(
          screen: const QuickGuideScreen(showModeNavigation: true),
          llmService: llm,
        ),
      );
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
    testWidgets('user and tutor messages both appear in chat', (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Tutor reply');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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
    testWidgets('AI Tutor and Mentor cards render with correct icons', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: true)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byIcon(Icons.smart_toy), findsAtLeastNWidgets(1));
      expect(find.byIcon(Icons.auto_awesome), findsAtLeastNWidgets(1));
      expect(find.text('AI Tutor'), findsOneWidget);
      expect(find.text('Mentor'), findsOneWidget);
      expect(find.text('Interactive conversational lessons'), findsOneWidget);
      expect(find.text('Personal study assistant & planner'), findsOneWidget);
    });

    testWidgets('mode cards have correct semantics', (tester) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: true)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.bySemanticsLabel('AI Tutor: Interactive conversational lessons'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Mentor: Personal study assistant & planner'),
        findsOneWidget,
      );
    });
  });

  group('QuickGuideScreen - app bar actions', () {
    testWidgets('app bar has help button and no clear before interaction', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byIcon(Icons.help_outline), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsNothing);
    });
  });

  group('QuickGuideScreen - semantics and accessibility', () {
    testWidgets('clear conversation button has proper semantics label', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

    testWidgets('clear conversation button has correct tooltip', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

    testWidgets('renders FocusTraversalGroup for keyboard navigation', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: true)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(FocusTraversalGroup), findsAtLeastNWidgets(2));
    });

    testWidgets('body contains SafeArea widget', (tester) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(SafeArea), findsAtLeastNWidgets(1));
    });

    testWidgets('Semantics wrappers around app bar buttons exist', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.pumpWidget(Container());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('can be created without localization context then removed', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('QuickGuideScreen - mounted check', () {
    testWidgets('mounted check prevents setState after dispose', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.addAll(['First', 'Second', 'Third']);
      llm.chunkDelay = const Duration(milliseconds: 50);

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      expect(llm.chatStreamCalls, 1);
      // First chunk arrives; two more are still in flight.
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('First'), findsOneWidget);

      // Dispose the screen while the stream is still delivering.
      await tester.pumpWidget(const SizedBox.shrink());

      // _sendMessage catches the setState-after-dispose error, so
      // takeException cannot see it - only the log line proves the mounted
      // guard ran. Capture debugPrint while the remaining chunks land.
      final logged = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logged.add(message);
      };
      await tester.pump(const Duration(milliseconds: 200));
      debugPrint = originalDebugPrint;

      expect(
        logged.where((m) => m.contains('setState') || m.contains('dispose')),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('QuickGuideScreen - streaming with fallback', () {
    testWidgets('LLM streaming error shows general fallback', (tester) async {
      final llm = FakeLlmService();
      llm.shouldThrow = true;

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Explain stars');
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

  group('QuickGuideScreen - suggested prompt selection', () {
    testWidgets('tapping suggested prompt chip sends the message', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response to photosynthesis prompt');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Explain photosynthesis'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Explain photosynthesis'), findsOneWidget);
      expect(find.text('Response to photosynthesis prompt'), findsOneWidget);
    });

    testWidgets('tapping suggestion chip hides mode nav and suggestions', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: true),
          llmService: llm,
        ),
      );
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

  group('QuickGuideScreen - memory compression', () {
    testWidgets(
      'summarizer uses the resolved model id and compression keeps context',
      (tester) async {
        final llm = _SummarizerLlmService();
        llm.chunks.add('Answer.');

        await tester.pumpWidget(
          buildTestApp(
            screen: QuickGuideScreen(
              llmService: llm,
              showModeNavigation: false,
            ),
            llmService: llm,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // 16 exchanges = 32 memory messages, the 80% compression
        // threshold for ConversationMemory's default 20 turns.
        for (var i = 0; i < 16; i++) {
          await tester.enterText(find.byType(TextField), 'Message $i');
          await tester.pump();
          await tester.tap(find.byIcon(Icons.send_rounded));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 100));
        }

        // The summarizer must never be called with the empty model id
        // that LlmService rejects outright (#2014).
        expect(llm.chatModelIds, isNotEmpty);
        expect(llm.chatModelIds.every((id) => id.isNotEmpty), isTrue);

        final history = llm.capturedMemory!.getHistory();
        expect(
          history.any(
            (m) => m.content.contains('[Earlier conversation summary]'),
          ),
          isTrue,
          reason:
              'compression should have replaced old messages with a summary',
        );
        expect(
          history.any(
            (m) => m.content.contains('Older messages are no longer visible'),
          ),
          isFalse,
          reason: 'successful compression must not fall back to truncation',
        );
      },
    );
  });

  group('QuickGuideScreen - reduce motion', () {
    testWidgets('renders with reduceMotion enabled without error', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Reduce motion response');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
          settingsBox: SettingsBox(reduceMotion: true),
        ),
      );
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

    testWidgets('MessageListWidget receives reduceMotion from settings', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
          settingsBox: SettingsBox(reduceMotion: true),
        ),
      );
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

    testWidgets('MessageListWidget receives reduceMotion false by default', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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
    testWidgets('widget.llmService takes precedence over provider', (
      tester,
    ) async {
      final widgetLlm = FakeLlmService();
      widgetLlm.chunks.add('From widget service');

      final providerLlm = FakeLlmService();
      providerLlm.chunks.add('From provider service');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(
            llmService: widgetLlm,
            showModeNavigation: false,
          ),
          llmService: providerLlm,
        ),
      );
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
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Ask anything...'), findsAtLeastNWidgets(1));
    });

    testWidgets('conversation input has send button tooltip', (tester) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byTooltip('Send message'), findsOneWidget);
    });
  });

  group('QuickGuideScreen - stream completion', () {
    testWidgets('streaming message content updates to final response', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Part One ');
      llm.chunks.add('Part Two ');
      llm.chunks.add('Part Three');
      llm.chunkDelay = Duration.zero;

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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
    testWidgets('uses savedModel from selectedModelProvider when non-empty', (
      tester,
    ) async {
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

    testWidgets('falls back to defaultModelForProvider when both empty', (
      tester,
    ) async {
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

      expect(llm.capturedModelId, equals('google/gemini-3.5-flash'));
    });
  });

  group('QuickGuideScreen - localization guard', () {
    testWidgets(
      'didChangeDependencies guard prevents message duplication on rebuild',
      (tester) async {
        final llm = FakeLlmService();
        llm.chunks.add('Response');

        await tester.pumpWidget(
          buildTestApp(
            screen: QuickGuideScreen(
              llmService: llm,
              showModeNavigation: false,
            ),
            llmService: llm,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.textContaining(
            'Hello! I\'m StudyKing\'s Quick Guide. Ask me anything',
          ),
          findsOneWidget,
        );

        await tester.pumpWidget(
          buildTestApp(
            screen: QuickGuideScreen(
              llmService: llm,
              showModeNavigation: false,
            ),
            llmService: llm,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.textContaining(
            'Hello! I\'m StudyKing\'s Quick Guide. Ask me anything',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('didChangeDependencies does not duplicate suggested prompts', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(ActionChip), findsAtLeastNWidgets(1));

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(ActionChip), findsAtLeastNWidgets(1));
    });
  });

  group('QuickGuideScreen - memory management', () {
    testWidgets('ConversationMemory is passed to chatStream', (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Memory test response');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm2, showModeNavigation: false),
          llmService: llm2,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Message after clear');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // The State is reused across the re-pump, so capturedMemory is the
      // same instance the refresh cleared: neither the earlier user
      // message nor its answer may remain in it.
      final contents =
          llm2.capturedMemory!.messages.map((m) => m.content).toList();
      expect(contents.first, 'Message after clear');
      expect(contents, isNot(contains('Hello')));
      expect(contents, isNot(contains('Response')));
    });

    testWidgets('injected memory is cleared on conversation reset',
        (tester) async {
      // An embedder or test can inject a ConversationMemory. In that case
      // _memory stays null, so Clear must clear the injected instance:
      // clearing only _memory left the history in place and the next turn
      // still sent the cleared turns to the LLM.
      final llm = FakeLlmService();
      llm.chunks.add('Response');
      final injected = ConversationMemory(sessionId: 'injected-memory');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(
            llmService: llm, memory: injected, showModeNavigation: false),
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

      expect(injected.messages, isNotEmpty);
      expect(llm.capturedMemory, same(injected));

      expect(find.byIcon(Icons.refresh), findsOneWidget);
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(injected.messages, isEmpty);

      final llm2 = _RequestCapturingLlmService();
      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(
            llmService: llm2, memory: injected, showModeNavigation: false),
        llmService: llm2,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'After clear');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm2.memoryContentsAtCall, isNot(contains('Hello')));
      expect(llm2.memoryContentsAtCall, isNot(contains('Response')));
    });

    testWidgets(
      'summarizer resolves the current LlmService after a provider change',
      (tester) async {
        final first = _CountingChatLlmService();
        first.chunks.add('First service response');
        final second = _CountingChatLlmService();
        second.chunks.add('Second service response');
        var current = first;

        final container = ProviderContainer(
          overrides: [
            llmServiceProvider.overrideWith((ref) => current),
            settingsProvider.overrideWith(
              (ref) => FakeSettingsController(SettingsBox()),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const QuickGuideScreen(showModeNavigation: false),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // 15 exchanges = 30 memory messages, below the 32-message
        // compression threshold, so no summary has happened yet.
        for (var i = 0; i < 15; i++) {
          await tester.enterText(find.byType(TextField), 'Message $i');
          await tester.pump();
          await tester.tap(find.byIcon(Icons.send_rounded));
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(first.chatCalls, 0);
        expect(second.chatCalls, 0);

        // A settings change (API key/model) rebuilds llmServiceProvider
        // while the same ConversationMemory stays alive.
        current = second;
        container.invalidate(llmServiceProvider);

        // The next exchange crosses the compression threshold; the
        // summarizer must call the new service, not the one captured when
        // the memory was first created.
        await tester.enterText(find.byType(TextField), 'Trigger compression');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump(const Duration(milliseconds: 100));

        expect(first.chatCalls, 0);
        expect(second.chatCalls, 1);
      },
    );

    testWidgets(
        'failed assistant-message write is surfaced, not silently discarded '
        '(#1615)', (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Reply that cannot be persisted');
      final memory = _FailingAssistantMemory();

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(
          llmService: llm,
          memory: memory,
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
      await tester.pump(const Duration(milliseconds: 500));

      expect(memory.assistantWriteAttempts, 1);
      // The reply is still shown, but its failed persistence is visible
      // instead of the user being told an unsaved reply is saved.
      expect(find.text('Reply that cannot be persisted'), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        find.textContaining('couldn\'t be saved to the conversation memory'),
        findsOneWidget,
      );

      // Let the snack bar auto-dismiss so no timer outlives the test.
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('QuickGuideScreen - memory compression model resolution', () {
    testWidgets(
        'summarizer is called with the same non-empty model id as the chat stream',
        (tester) async {
      final llm = _CountingChatLlmService();
      llm.chunks.add('Answer');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // 16 exchanges = 32 memory messages: the threshold that triggers
      // history compression through the LLM-backed summarizer.
      for (var i = 0; i < 16; i++) {
        await tester.enterText(find.byType(TextField), 'Message $i');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(llm.chatCalls, greaterThan(0));
      expect(llm.lastModelId, isNotNull);
      expect(llm.lastModelId, isNotEmpty);
      // Same resolution order as _sendMessage, so the summarizer never
      // hits LlmChatService's "No model selected" rejection.
      expect(llm.lastModelId, equals(llm.capturedModelId));

      // The successful summary replaced the oldest turns.
      final history = llm.capturedMemory!.getHistory();
      expect(
        history.any(
          (m) => m.content.startsWith('[Earlier conversation summary]'),
        ),
        isTrue,
      );
      expect(history.length, lessThan(32));
    });
  });

  group('QuickGuideScreen - keyless local provider', () {
    testWidgets('keyless Ollama can send and shows no API key banner',
        (tester) async {
      final llm = FakeLlmService(apiKey: '', provider: LlmProvider.ollama);
      llm.chunks.add('Local answer');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('API Key Required'), findsNothing);

      await tester.enterText(find.byType(TextField), 'Hello local model');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(llm.streamConsumed, isTrue);
      expect(find.text('Local answer'), findsOneWidget);
      expect(
        find.text('StudyKing needs an API key to use AI features. '
            'Configure one now.'),
        findsNothing,
      );
    });

    testWidgets(
        'cloud provider without a key still shows the banner and blocks send',
        (tester) async {
      final llm = FakeLlmService(apiKey: '');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('API Key Required'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Hello cloud');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(llm.streamConsumed, isFalse);
      expect(llm.capturedModelId, isNull);
      expect(
        find.text('StudyKing needs an API key to use AI features. '
            'Configure one now.'),
        findsOneWidget,
      );
      expect(find.text('Please configure your API key first.'), findsOneWidget);
    });
  });

  group('QuickGuideScreen - clear vs in-flight compression', () {
    testWidgets('clear during an in-flight summary does not re-prime memory',
        (tester) async {
      final llm = _DelayedSuccessChatLlmService(
        chatDelay: const Duration(milliseconds: 300),
      );
      llm.chunks.add('Answer');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // 15 exchanges = 30 memory messages, below the compression threshold.
      for (var i = 0; i < 15; i++) {
        await tester.enterText(find.byType(TextField), 'Message $i');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(llm.chatCalls, 0);

      // The 16th answer crosses the threshold; the summarizer is still in
      // flight while the stream itself has already completed.
      await tester.enterText(find.byType(TextField), 'Trigger compression');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump(const Duration(milliseconds: 100));
      expect(llm.chatCalls, 1);

      // Clear is enabled again once the stream completed.
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();

      // Let the in-flight summary land on the orphaned memory.
      await tester.pump(const Duration(milliseconds: 400));

      // The next send must use a memory that was never re-primed with the
      // orphaned summary after the clear.
      await tester.enterText(find.byType(TextField), 'After clear');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump(const Duration(milliseconds: 100));

      final history = llm.capturedMemory!.getHistory();
      expect(
        history.any(
          (m) => m.content.startsWith('[Earlier conversation summary]'),
        ),
        isFalse,
      );
      expect(history.first.content, 'After clear');
    });
  });

  group('QuickGuideScreen - scroll behavior', () {
    testWidgets('scrolling works with reduceMotion enabled', (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');
      llm.chunkDelay = Duration.zero;

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
          settingsBox: SettingsBox(reduceMotion: true),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Test');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Test'), findsOneWidget);
    });

    testWidgets('scrolling works with reduceMotion disabled', (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');
      llm.chunkDelay = Duration.zero;

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
          settingsBox: SettingsBox(reduceMotion: false),
        ),
      );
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
    testWidgets('_getLlmService returns widget service when provided', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Widget service response');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Test');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(llm.streamConsumed, isTrue);
    });

    testWidgets('_sendMessage sets hasInteracted and hides suggestions', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: true),
          llmService: llm,
        ),
      );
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

    testWidgets('placeholder message appears while streaming starts', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Stream response');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

  group('QuickGuideScreen - fallback response is locale-independent', () {
    Future<String> expectGeneralFallback(
        WidgetTester tester, String prompt) async {
      final llm = FakeLlmService()..shouldThrow = true;
      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), prompt);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      // One localized fallback for every prompt: no keyword in English or
      // Spanish, explicit, mentioned, negated or ambiguous, selects a
      // different canned answer (#2015).
      expect(
        find.textContaining('That\'s an interesting question'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Sure! I can help explain concepts'),
        findsNothing,
      );
      expect(find.textContaining('I can help with questions'), findsNothing);
      expect(find.textContaining('happy to help with math'), findsNothing);
      return tester
          .widget<Text>(find.textContaining('That\'s an interesting question'))
          .data!;
    }

    testWidgets('explicit intent gets the general fallback', (tester) async {
      expect(
        await expectGeneralFallback(tester, 'Explain photosynthesis'),
        "That's an interesting question! Let me help you understand it better.",
      );
    });

    testWidgets('mention-only gets the general fallback', (tester) async {
      expect(
        await expectGeneralFallback(tester, 'The quiz in chapter 3 was hard'),
        "That's an interesting question! Let me help you understand it better.",
      );
    });

    testWidgets('negation gets the general fallback', (tester) async {
      expect(
        await expectGeneralFallback(
            tester, "I don't need math help, just a summary"),
        "That's an interesting question! Let me help you understand it better.",
      );
    });

    testWidgets('ambiguous prompt gets the general fallback', (tester) async {
      expect(
        await expectGeneralFallback(tester, 'Explain or quiz me?'),
        "That's an interesting question! Let me help you understand it better.",
      );
    });

    testWidgets('Spanish prompt gets the same general fallback',
        (tester) async {
      expect(
        await expectGeneralFallback(tester, 'Explica la fotosíntesis'),
        "That's an interesting question! Let me help you understand it better.",
      );
    });
  });

  group('QuickGuideScreen - mode widget toggle', () {
    testWidgets('mode navigation hidden when showModeNavigation is false', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: false)),
      );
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
        await tester.pumpWidget(
          buildTestApp(
            screen: QuickGuideScreen(
              llmService: llm,
              showModeNavigation: false,
            ),
            llmService: llm,
          ),
        );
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
      },
    );

    testWidgets(
      'memory writes after the stream are safe when popped mid-await',
      (tester) async {
        final llm = _DelayedChatLlmService(
          chatDelay: const Duration(milliseconds: 50),
        );

        await tester.pumpWidget(
          buildTestApp(
            screen: QuickGuideScreen(
              llmService: llm,
              showModeNavigation: false,
            ),
            llmService: llm,
          ),
        );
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

        // The 17th send's post-stream user-message write crosses the
        // compression threshold, so that memory write awaits the
        // delayed chat call.
        final chatCallsBefore = llm.chatCalls;
        await tester.enterText(find.byType(TextField), 'Hello');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        expect(llm.chatCalls, chatCallsBefore + 1);

        // Dispose the screen while the compression's LLM call is
        // still in flight.
        await tester.pumpWidget(const SizedBox.shrink());
        // Let the awaited write complete on the disposed State, then
        // advance past the input's 100ms re-enable timer (which is
        // itself mounted-guarded).
        await tester.pump(const Duration(milliseconds: 500));

        // The async tail of _sendMessage must not setState or touch the
        // disposed State's scroll controller/ref.
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('QuickGuideScreen - locale switch', () {
    testWidgets('welcome message re-resolves after locale switch', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestApp(
          screen: const QuickGuideScreen(showModeNavigation: false),
          locale: const Locale('en'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.textContaining('Hello! I\'m StudyKing\'s Quick Guide'),
        findsOneWidget,
      );

      // Simulate the Profile-screen language change: MaterialApp
      // rebuilds with the new locale while the screen's State
      // survives (per-tab Navigators keep the route mounted).
      await tester.pumpWidget(
        buildTestApp(
          screen: const QuickGuideScreen(showModeNavigation: false),
          locale: const Locale('es'),
        ),
      );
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

    testWidgets('suggested prompts re-resolve after locale switch', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestApp(
          screen: const QuickGuideScreen(showModeNavigation: false),
          locale: const Locale('en'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Explain photosynthesis'), findsOneWidget);
      expect(find.text('Quiz me on history'), findsOneWidget);
      expect(find.text('Help with math problems'), findsOneWidget);

      await tester.pumpWidget(
        buildTestApp(
          screen: const QuickGuideScreen(showModeNavigation: false),
          locale: const Locale('es'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Explain photosynthesis'), findsNothing);
      expect(find.text('Explica la fotosíntesis'), findsOneWidget);
      expect(find.text('Examíname de historia'), findsOneWidget);
      expect(find.text('Ayuda con problemas de matemáticas'), findsOneWidget);
    });

    testWidgets('in-progress conversation survives a locale switch', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Respuesta');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
          locale: const Locale('en'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Explain fractions');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Explain fractions'), findsOneWidget);

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
          locale: const Locale('es'),
        ),
      );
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

    testWidgets(
        'clear after a locale switch rebuilds welcome message and prompt '
        'chips in the new locale (#1614)', (tester) async {
      final llm = FakeLlmService();
      llm.chunks.add('Response');

      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
        locale: const Locale('en'),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      // Locale switch while the conversation has content: the pristine
      // regeneration is intentionally skipped for interacted content.
      await tester.pumpWidget(buildTestApp(
        screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
        llmService: llm,
        locale: const Locale('es'),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.textContaining('¡Hola! Soy la Guía Rápida de StudyKing'),
        findsOneWidget,
      );
      expect(find.text('Explica la fotosíntesis'), findsOneWidget);
      expect(find.text('Examíname de historia'), findsOneWidget);
      expect(
        find.text('Ayuda con problemas de matemáticas'),
        findsOneWidget,
      );
      expect(find.text('Explain photosynthesis'), findsNothing);
    });
  });

  group('QuickGuideScreen - provider-aware API key gate (#419)', () {
    // Table: provider × key presence (× custom base URL). The screen must
    // give the same answer as LlmConfiguration.canUseProvider for the
    // banner and the send gate.
    final cases =
        <({LlmProvider provider, String apiKey, String baseUrl, bool canUse})>[
          (provider: LlmProvider.ollama, apiKey: '', baseUrl: '', canUse: true),
          (
            provider: LlmProvider.ollama,
            apiKey: 'key',
            baseUrl: '',
            canUse: true,
          ),
          (
            provider: LlmProvider.openRouter,
            apiKey: '',
            baseUrl: '',
            canUse: false,
          ),
          (
            provider: LlmProvider.openRouter,
            apiKey: 'key',
            baseUrl: '',
            canUse: true,
          ),
          (
            provider: LlmProvider.openAI,
            apiKey: '',
            baseUrl: '',
            canUse: false,
          ),
          (
            provider: LlmProvider.openAI,
            apiKey: 'key',
            baseUrl: '',
            canUse: true,
          ),
          (
            provider: LlmProvider.custom,
            apiKey: 'key',
            baseUrl: '',
            canUse: false,
          ),
          (
            provider: LlmProvider.custom,
            apiKey: 'key',
            baseUrl: 'https://local.example/v1',
            canUse: true,
          ),
        ];

    for (final c in cases) {
      testWidgets('${c.provider.name} key="${c.apiKey}" baseUrl="${c.baseUrl}" '
          '-> canUse=${c.canUse}', (tester) async {
        final llm = FakeLlmService(
          apiKey: c.apiKey,
          provider: c.provider,
          baseUrl: c.baseUrl,
        );
        llm.chunks.add('Answer');

        await tester.pumpWidget(
          buildTestApp(
            screen: QuickGuideScreen(
              llmService: llm,
              showModeNavigation: false,
            ),
            llmService: llm,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.text('API Key Required'),
          c.canUse ? findsNothing : findsOneWidget,
        );

        await tester.enterText(find.byType(TextField), 'Hello model');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        if (c.canUse) {
          expect(llm.capturedModelId, isNotNull);
          expect(llm.streamConsumed, isTrue);
          expect(find.text('Answer'), findsOneWidget);
        } else {
          expect(llm.capturedModelId, isNull);
          expect(llm.streamConsumed, isFalse);
          expect(
            find.textContaining('StudyKing needs an API key'),
            findsOneWidget,
          );
        }
      });
    }
  });

  group('QuickGuideScreen - memory summarizer model (#420)', () {
    testWidgets(
      'compression calls chat with a non-empty model id and keeps context',
      (tester) async {
        final llm = _SummaryCapturingLlmService();

        await tester.pumpWidget(
          buildTestApp(
            screen: QuickGuideScreen(
              llmService: llm,
              showModeNavigation: false,
            ),
            llmService: llm,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // 17 turns push the memory past the compression threshold
        // (maxTurns * 2 * 0.8 = 32 messages).
        for (var i = 0; i < 17; i++) {
          await tester.enterText(find.byType(TextField), 'Message $i');
          await tester.pump();
          await tester.tap(find.byIcon(Icons.send_rounded));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
        }

        expect(llm.chatModelIds, isNotEmpty);
        expect(llm.chatModelIds.every((id) => id.isNotEmpty), isTrue);
        final history = llm.capturedMemory!.getHistory();
        expect(
          history.any(
            (m) => m.content.contains('Compressed summary of earlier turns'),
          ),
          isTrue,
          reason: 'older turns must be summarised, not silently dropped',
        );
      },
    );
  });

  group('QuickGuideScreen - no duplicated user turn (#421)', () {
    testWidgets(
      'current user message is not already in the memory passed to chatStream',
      (tester) async {
        final llm = _RequestCapturingLlmService();

        await tester.pumpWidget(
          buildTestApp(
            screen: QuickGuideScreen(
              llmService: llm,
              showModeNavigation: false,
            ),
            llmService: llm,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // First turn primes the memory.
        await tester.enterText(find.byType(TextField), 'First question');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        await tester.enterText(find.byType(TextField), 'Second question');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();

        // At call time the current turn is only the `message` argument,
        // never also part of the memory history.
        expect(llm.capturedMessage, 'Second question');
        expect(
          llm.memoryContentsAtCall.where((c) => c == 'Second question'),
          isEmpty,
        );

        await tester.pump(const Duration(milliseconds: 500));

        // The turn is still recorded exactly once after the stream.
        expect(
          llm.capturedMemoryAtCall!
              .getHistory()
              .where((m) => m.content == 'Second question')
              .length,
          1,
        );
      },
    );
  });

  group('QuickGuideScreen - stream cancellation (#613)', () {
    testWidgets(
      'stop action cancels the visible stream and keeps the partial answer',
      (tester) async {
        final llm = _ControllableStreamLlmService();

        await tester.pumpWidget(
          buildTestApp(
            screen: QuickGuideScreen(
              llmService: llm,
              showModeNavigation: false,
            ),
            llmService: llm,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        await tester.enterText(find.byType(TextField), 'Stream question');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();

        llm.controller.add('Partial answer');
        await tester.pump();
        expect(find.text('Partial answer'), findsOneWidget);
        expect(find.byIcon(Icons.stop_rounded), findsOneWidget);

        await tester.tap(find.byIcon(Icons.stop_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(llm.cancelled, isTrue);
        expect(find.textContaining('Partial answer'), findsOneWidget);
        expect(find.byIcon(Icons.send_rounded), findsOneWidget);

        llm.controller.add(' late chunk');
        await tester.pump();
        expect(find.textContaining('late chunk'), findsNothing);
      },
    );

    testWidgets('popping the screen mid-stream cancels the stream', (
      tester,
    ) async {
      final llm = _ControllableStreamLlmService();

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Stream question');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();

      llm.controller.add('First chunk');
      await tester.pump();
      expect(find.text('First chunk'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(llm.cancelled, isTrue);
      expect(llm.controller.hasListener, isFalse);

      // Late chunks are not processed by the disposed State.
      llm.controller.add('late chunk');
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('QuickGuideScreen - typed provider setup errors (#1904)', () {
    for (final locale in const [Locale('en'), Locale('es')]) {
      testWidgets('setup error is localized in the UI and never persisted '
          '(${locale.languageCode})', (tester) async {
        final llm = _SetupErrorLlmService(LlmProviderSetupIssue.missingApiKey);

        await tester.pumpWidget(buildTestApp(llmService: llm, locale: locale));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        await tester.enterText(find.byType(TextField), 'Hello');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        final expected = locale.languageCode == 'es'
            ? 'Clave API no configurada'
            : 'API key not configured';
        expect(find.textContaining(expected), findsOneWidget);
        // The setup notice is UI text, not an assistant answer: nothing
        // from this turn may enter conversation memory.
        expect(llm.capturedMemory?.getHistory() ?? const [], isEmpty);
      });
    }

    testWidgets('custom base URL issue is localized in the UI', (tester) async {
      final llm = _SetupErrorLlmService(
        LlmProviderSetupIssue.missingCustomBaseUrl,
      );

      await tester.pumpWidget(
        buildTestApp(llmService: llm, locale: const Locale('es')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.textContaining('URL base no configurada'), findsOneWidget);
      expect(llm.capturedMemory?.getHistory() ?? const [], isEmpty);
    });
  });
  group('QuickGuideScreen - duplicate user turn (#2760)', () {
    testWidgets('one send reaches the LLM with exactly one user turn', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Reply about fractions.');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

    testWidgets('follow-up turn still contains the earlier turns', (
      tester,
    ) async {
      final llm = FakeLlmService();
      llm.chunks.add('Reply one.');

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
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

      await tester.enterText(find.byType(TextField), 'Second unique question');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        llm.capturedSentMessages,
        equals([
          {'role': 'user', 'content': 'First unique question'},
          {'role': 'assistant', 'content': 'Reply one.'},
          {'role': 'user', 'content': 'Second unique question'},
        ]),
      );
    });
  });

  group('QuickGuideScreen - keyless local provider (#2699)', () {
    testWidgets(
      'Ollama with an empty key reaches chatStream and shows no banner',
      (tester) async {
        final llm = FakeLlmService(apiKey: '', provider: LlmProvider.ollama);
        llm.chunks.add('Ollama reply.');

        await tester.pumpWidget(
          buildTestApp(
            screen: QuickGuideScreen(
              llmService: llm,
              showModeNavigation: false,
            ),
            llmService: llm,
          ),
        );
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
      },
    );

    testWidgets(
      'cloud provider with an empty key still shows message and banner, '
      'and the input leaves the loading state',
      (tester) async {
        final llm = FakeLlmService(apiKey: '');

        await tester.pumpWidget(
          buildTestApp(
            screen: QuickGuideScreen(
              llmService: llm,
              showModeNavigation: false,
            ),
            llmService: llm,
          ),
        );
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
      },
    );
  });

  group('QuickGuideScreen - streaming auto-scroll (#2685)', () {
    testWidgets('scrolling up during streaming stays where the user put it', (
      tester,
    ) async {
      final llm = _GatedChunkLlmService([
        _tallChunk('Chunk A', 30),
        _tallChunk('Chunk B', 30),
        _tallChunk('Chunk C', 30),
      ]);

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Stream a long answer');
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
      // Let the 100 ms auto-scroll animation run to completion: without the
      // gate the position jumps to the bottom here, so the assertion below
      // is red-first (#2685).
      await tester.pump(const Duration(milliseconds: 200));

      expect(position.pixels, closeTo(scrolledUpPixels, 1));
      expect(position.maxScrollExtent - position.pixels, greaterThan(48));
      expect(llm.streamConsumed, isTrue);
    });

    testWidgets('new streamed chunks scroll into view when at the bottom', (
      tester,
    ) async {
      final llm = _GatedChunkLlmService([
        _tallChunk('Chunk A', 30),
        _tallChunk('Chunk B', 30),
        _tallChunk('Chunk C', 30),
      ]);

      await tester.pumpWidget(
        buildTestApp(
          screen: QuickGuideScreen(llmService: llm, showModeNavigation: false),
          llmService: llm,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Stream a long answer');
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

  group('QuickGuideScreen - short viewports', () {
    testWidgets('no overflow at 640x360 landscape', (tester) async {
      tester.view.physicalSize = const Size(640, 360);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: true)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Pre-message content scrolls with the list instead of
      // overflowing the Column (#1613).
      expect(tester.takeException(), isNull);
    });

    testWidgets('no overflow at 360x640 with 2x text scale', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(() {
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        tester.view.reset();
      });

      await tester.pumpWidget(
        buildTestApp(screen: const QuickGuideScreen(showModeNavigation: true)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.takeException(), isNull);
    });
  });
}
