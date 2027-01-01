import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';

import 'package:studyking/core/services/llm/llm_chat_service.dart';

import 'mentor_screen_test_helpers.dart';

/// #237: the retry and throttling bands must follow the content gutter
/// (12 px on phones, 32 px at desktop inside the 840 px form column) instead
/// of a fixed 16 px inset, so their fill matches the app bar and their content
/// lines up with chat bubbles and cards.
class _ThrottlingLlmService extends FakeLlmService {
  @override
  bool get wasThrottleActive => true;
}

const _retryBand = ValueKey('mentorRetryBand');
const _throttleBand = ValueKey('mentorThrottleBand');

Future<void> _pumpMentorAt(
  WidgetTester tester,
  Size size, {
  LlmService? llmService,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(buildMentorTestApp(llmService: llmService));
  await tester.pumpAndSettle();
}

Future<void> _sendMessage(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField), 'Hello mentor');
  await tester.pump();
  await tester.tap(find.byIcon(Icons.send_rounded));
}

/// Pumps frames until [finder] matches (the LLM fake resolves the send turn).
Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  int maxFrames = 100,
}) async {
  for (var i = 0; i < maxFrames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    final found = finder.evaluate().isNotEmpty;
    if (found) return;
  }
}

void main() {
  group('MentorScreen - inline status bands (#237)', () {
    testWidgets('retry band uses the content gutter at desktop width', (
      tester,
    ) async {
      await _pumpMentorAt(
        tester,
        const Size(1200, 800),
        llmService: FakeLlmService(shouldThrow: true),
      );
      await _sendMessage(tester);
      await _pumpUntilFound(tester, find.byKey(_retryBand));

      final band = find.byKey(_retryBand);
      expect(band, findsOneWidget);

      // 1200 px: 904 px padded column starts at x=148, gutter 32 -> 180.
      final bandRect = tester.getRect(band);
      expect(bandRect.left, closeTo(180, 0.5));
      expect(bandRect.width, closeTo(840, 0.5));

      final iconX = tester
          .getTopLeft(
            find.descendant(
              of: band,
              matching: find.byIcon(Icons.error_outline),
            ),
          )
          .dx;
      expect(iconX, closeTo(180, 0.5));

      // The retry action keeps its >= 48 dp target and the band's semantics.
      final retryButton = find.descendant(
        of: band,
        matching: find.byType(TextButton),
      );
      expect(tester.getSize(retryButton).height, greaterThanOrEqualTo(48));
      expect(tester.getSemantics(band).label, contains('could not be sent'));

      // Settle the post-chat timers before the test ends.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
    });

    testWidgets('retry band uses the phone gutter at 375 px', (tester) async {
      await _pumpMentorAt(
        tester,
        const Size(375, 800),
        llmService: FakeLlmService(shouldThrow: true),
      );
      await _sendMessage(tester);
      await _pumpUntilFound(tester, find.byKey(_retryBand));

      final band = find.byKey(_retryBand);
      expect(band, findsOneWidget);

      // 375 px: xs gutter 12 -> fill 351 px, content at x=12.
      final bandRect = tester.getRect(band);
      expect(bandRect.left, closeTo(12, 0.5));
      expect(bandRect.width, closeTo(351, 0.5));

      final iconX = tester
          .getTopLeft(
            find.descendant(
              of: band,
              matching: find.byIcon(Icons.error_outline),
            ),
          )
          .dx;
      expect(iconX, closeTo(12, 0.5));

      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
    });

    testWidgets('throttle band uses the content gutter at desktop width', (
      tester,
    ) async {
      await _pumpMentorAt(
        tester,
        const Size(1200, 800),
        llmService: _ThrottlingLlmService(),
      );
      await _sendMessage(tester);
      await _pumpUntilFound(tester, find.byKey(_throttleBand));

      final wait = find.bySemanticsLabel('Please wait…');
      expect(wait, findsOneWidget);
      final node = tester.getSemantics(wait);
      expect(node, isSemantics(isLiveRegion: true));
      expect(node.hasChildren, isFalse);

      final band = find.byKey(_throttleBand);
      expect(band, findsOneWidget);

      final bandRect = tester.getRect(band);
      expect(bandRect.left, closeTo(180, 0.5));
      expect(bandRect.width, closeTo(840, 0.5));

      // The 2 s auto-hide timer must be drained.
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
    });

    testWidgets('throttle band uses the phone gutter at 375 px', (
      tester,
    ) async {
      await _pumpMentorAt(
        tester,
        const Size(375, 800),
        llmService: _ThrottlingLlmService(),
      );
      await _sendMessage(tester);
      await _pumpUntilFound(tester, find.byKey(_throttleBand));

      final band = find.byKey(_throttleBand);
      expect(band, findsOneWidget);

      final bandRect = tester.getRect(band);
      expect(bandRect.left, closeTo(12, 0.5));
      expect(bandRect.width, closeTo(351, 0.5));

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
    });
  });
}
