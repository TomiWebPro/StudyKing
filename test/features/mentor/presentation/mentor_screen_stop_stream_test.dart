import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/conversation_memory.dart';

import 'mentor_screen_test_helpers.dart';

/// Streams one chunk, then waits until the test releases it: the composer's
/// stop control can be exercised while the reply is still in flight (#3385).
class _ControllableLlmService extends FakeLlmService {
  final Completer<void> release = Completer<void>();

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
    yield 'Partial answer';
    await release.future;
    yield ' more text';
  }
}

void main() {
  group('MentorScreen - stop streaming (#3385)', () {
    testWidgets(
      'stop control cancels the reply, keeps the partial text and re-enables the input',
      (tester) async {
        final llm = _ControllableLlmService();
        await tester.pumpWidget(buildMentorTestApp(llmService: llm));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'Hello mentor');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));

        // First chunk arrives: the spinner turns into an enabled stop button
        // and the composer is locked while streaming.
        for (
          var i = 0;
          i < 40 && find.byIcon(Icons.stop_rounded).evaluate().isEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
        expect(find.textContaining('Partial answer'), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).enabled,
          isFalse,
        );

        await tester.tap(find.byIcon(Icons.stop_rounded));
        for (
          var i = 0;
          i < 40 && find.byIcon(Icons.send_rounded).evaluate().isEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        // Stream cancelled, composer back to idle, partial text kept once and
        // nothing after the stop point.
        expect(find.byIcon(Icons.stop_rounded), findsNothing);
        expect(
          tester.widget<TextField>(find.byType(TextField)).enabled,
          isTrue,
        );
        expect(find.textContaining('Partial answer'), findsOneWidget);
        expect(find.textContaining('more text'), findsNothing);

        llm.release.complete();
        await tester.pump(const Duration(seconds: 3));
      },
    );
  });
}
