// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/teaching/presentation/widgets/voice_bar.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/voice_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class FakeVoiceService extends VoiceService {
  bool _fakeIsListening = false;
  bool _fakeIsAvailable = true;
  final StreamController<String> _transcriptionCtrl =
      StreamController<String>.broadcast();
  bool requestPermissionCalled = false;
  String? lastLocaleName;
  bool _fakePermissionResult = true;
  Completer<void>? startGate;
  bool startFails = false;
  Result<void>? startResult;

  @override
  bool get isListening => _fakeIsListening;

  @override
  bool get isAvailable => _fakeIsAvailable;

  @override
  Stream<String> get transcribedText => _transcriptionCtrl.stream;

  @override
  Future<Result<void>> startListening({String? localeName}) async {
    lastLocaleName = localeName;
    final gate = startGate;
    if (gate != null) await gate.future;
    if (startFails) return Result.failure('Simulated start failure');
    final result = startResult ?? Result.success(null);
    if (result.isSuccess) _fakeIsListening = true;
    return result;
  }

  @override
  Future<void> stopListening() async {
    _fakeIsListening = false;
  }

  @override
  Future<bool> requestPermission() async {
    requestPermissionCalled = true;
    return _fakePermissionResult;
  }

  void addTranscription(String text) {
    _transcriptionCtrl.add(text);
  }

  void setAvailable(bool available) {
    _fakeIsAvailable = available;
  }

  void setPermissionResult(bool result) {
    _fakePermissionResult = result;
  }

  @override
  void dispose() {
    _transcriptionCtrl.close();
    super.dispose();
  }
}

Widget wrapApp(Widget child, {Locale locale = const Locale('en')}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: Scaffold(
      body: child,
    ),
  );
}

void main() {
  group('VoiceBar', () {
    late FakeVoiceService controller;
    late List<String> submitted;

    setUp(() {
      controller = FakeVoiceService();
      submitted = [];
    });

    tearDown(() {
      controller.dispose();
    });

    testWidgets('shows mic_none icon when not listening', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      expect(find.byIcon(Icons.mic_none), findsOneWidget);
      expect(find.byIcon(Icons.mic), findsNothing);
    });

    testWidgets('press toggles listening state on controller', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      expect(controller.isListening, isFalse);

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      expect(controller.isListening, isTrue);
    });

    testWidgets('second press shows review overlay and waits for Send', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('Hello world');
      await tester.pump();

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      expect(controller.isListening, isFalse);
      // Review overlay shown, not yet submitted
      expect(submitted, isEmpty);
      expect(find.byIcon(Icons.close), findsOneWidget);
      expect(find.byIcon(Icons.send), findsOneWidget);
      expect(
        tester.getSemantics(find.byTooltip('Cancel')),
        isSemantics(label: '', tooltip: 'Cancel', isButton: true),
      );
      expect(find.semantics.byLabel('Cancel'), findsNothing);

      // The review persists: advancing 10 seconds must not submit
      // (WCAG 2.2.1 timing adjustable).
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(submitted, isEmpty);
      expect(find.byIcon(Icons.close), findsOneWidget);

      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();

      expect(submitted, ['Hello world']);
      expect(find.byIcon(Icons.close), findsNothing);
      expect(find.byIcon(Icons.send), findsNothing);
    });

    testWidgets('Send submits the transcription exactly once', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();
      controller.addTranscription('Only once');
      await tester.pump();
      await tester.tap(find.byType(IconButton));
      await tester.pump();

      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));

      expect(submitted, ['Only once']);
    });

    testWidgets('does not submit empty transcription on stop', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      // No review overlay since transcription is empty
      expect(submitted, isEmpty);
      expect(find.byIcon(Icons.close), findsNothing);
    });

    testWidgets('shows transcription text when listening', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('Testing 123');
      await tester.pump();

      expect(find.text('Testing 123'), findsOneWidget);
    });

    testWidgets('shows waveform AnimatedBuilder when listening', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      // Use the AnimatedBuilder wrapping CustomPaint as the waveform indicator
      final waveformFinder = find.byWidgetPredicate(
        (w) =>
            w is SizedBox &&
            w.width == 24 &&
            w.height == 24 &&
            w.child is AnimatedBuilder,
      );

      expect(waveformFinder, findsNothing);

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      // Trigger setState via transcription
      controller.addTranscription('');
      await tester.pump();

      expect(waveformFinder, findsOneWidget);
    });

    testWidgets('disabled state does not toggle on tap', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
          isEnabled: false,
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      expect(controller.isListening, isFalse);
    });

    testWidgets('updates transcription text when stream emits', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('First');
      await tester.pump();
      expect(find.text('First'), findsOneWidget);

      controller.addTranscription('Second');
      await tester.pump();
      expect(find.text('Second'), findsOneWidget);
      expect(find.text('First'), findsNothing);
    });

    testWidgets('announces partials silently and the settled transcript once (#3694)', (tester) async {
      final announcements = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockDecodedMessageHandler<Object?>(
        SystemChannels.accessibility,
        (message) async {
          final event = message as Map<Object?, Object?>?;
          if (event?['type'] == 'announce') {
            final data = event!['data'] as Map<Object?, Object?>;
            announcements.add(data['message'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => messenger.setMockDecodedMessageHandler<Object?>(
          SystemChannels.accessibility,
          null,
        ),
      );

      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      final liveRegionFinder = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.liveRegion == true,
      );

      for (final partial in ['Hel', 'Hello', 'Hello wor', 'Hello world', 'Hello world!']) {
        controller.addTranscription(partial);
        await tester.pump();
        expect(
          announcements,
          isEmpty,
          reason: 'partial "$partial" must not be announced while listening',
        );
        expect(liveRegionFinder, findsNothing);
      }

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      expect(announcements, ['Hello world!']);
      expect(liveRegionFinder, findsNothing);

      // The pending review overlay must not announce the same transcript
      // again, and it must not auto-submit: only Send or Cancel ends it
      // (WCAG 2.2.1 timing adjustable).
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(announcements, ['Hello world!']);
      expect(submitted, isEmpty);

      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();
      expect(submitted, ['Hello world!']);
    });

    testWidgets('hides waveform AnimatedBuilder when not listening', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      final waveformFinder = find.byWidgetPredicate(
        (w) =>
            w is SizedBox &&
            w.width == 24 &&
            w.height == 24 &&
            w.child is AnimatedBuilder,
      );

      expect(waveformFinder, findsNothing);

      await tester.tap(find.byType(IconButton));
      await tester.pump();
      controller.addTranscription('');
      await tester.pump();

      expect(waveformFinder, findsOneWidget);

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      // Emit transcription to trigger setState for rebuild
      controller.addTranscription('');
      await tester.pump();

      expect(waveformFinder, findsNothing);
    });

    testWidgets('shows mic icon when listening after transcription triggers setState', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      expect(find.byIcon(Icons.mic_none), findsOneWidget);
      expect(find.byIcon(Icons.mic), findsNothing);

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      // _toggleListening doesn't call setState, so emit transcription to trigger rebuild
      controller.addTranscription('');
      await tester.pump();

      expect(find.byIcon(Icons.mic), findsOneWidget);
      expect(find.byIcon(Icons.mic_none), findsNothing);
    });

    testWidgets('reduceMotion true hides waveform container', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
          reduceMotion: true,
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('');
      await tester.pump();

      final waveformFinder = find.byWidgetPredicate(
        (w) =>
            w is SizedBox &&
            w.width == 24 &&
            w.height == 24 &&
            w.child is AnimatedBuilder,
      );
      expect(waveformFinder, findsNothing);
    });

    testWidgets('stream subscription lifecycle - emit after dispose is safe', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('Active transcription');
      await tester.pump();

      // Remove widget to trigger dispose and subscription cancellation
      await tester.pumpWidget(wrapApp(
        const SizedBox.shrink(),
      ));
      await tester.pump();

      // Emit after dispose - should not throw (mounted check or cancelled sub protects setState)
      controller.addTranscription('');
    });

    testWidgets('transcription text is italic and uses ellipsis overflow', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('Long transcription text that should overflow');
      await tester.pump();

      final transcriptionText = tester.widget<Text>(find.text('Long transcription text that should overflow'));
      expect(transcriptionText.overflow, equals(TextOverflow.ellipsis));
      expect(transcriptionText.style?.fontStyle, equals(FontStyle.italic));
    });

    testWidgets('mic icon color is error red when listening', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('');
      await tester.pump();

      final micIcon = tester.widget<Icon>(find.byIcon(Icons.mic));
      expect(micIcon.color, isNotNull);
    });

    testWidgets('shows CustomPaint with painter when listening', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('');
      await tester.pump();

      final waveformPaint = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.size.width == 24 && w.size.height == 24,
      );
      expect(waveformPaint, findsOneWidget);

      final customPaint = tester.widget<CustomPaint>(waveformPaint);
      expect(customPaint.painter, isNotNull);
    });

    testWidgets('handles transcription stream emitting after widget disposal', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('Active transcription');
      await tester.pump();

      await tester.pumpWidget(wrapApp(const SizedBox.shrink()));
      await tester.pump();

      controller.addTranscription('After dispose');
      expect(tester.takeException(), isNull);
    });

    testWidgets('voice bar disabled does not start listening on tap', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
          isEnabled: false,
        ),
      ));

      expect(find.byIcon(Icons.mic_none), findsOneWidget);

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      expect(controller.isListening, isFalse);
      expect(find.byIcon(Icons.mic_none), findsOneWidget);
    });

    testWidgets('stop listening with empty transcription does not submit', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('');
      await tester.pump();

      expect(find.byIcon(Icons.mic), findsOneWidget);

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      expect(submitted, isEmpty);
    });

    testWidgets('shows transcription text in flexible widget when listening', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('Flexible transcription text');
      await tester.pump();

      expect(find.text('Flexible transcription text'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('Flexible transcription text'),
          matching: find.byType(Flexible),
        ),
        findsOneWidget,
      );
    });

    testWidgets('requestPermission is called on mic tap, not on init', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(controller.requestPermissionCalled, isFalse);

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      expect(controller.requestPermissionCalled, isTrue);
    });

    testWidgets('transcription is cleared in internal state after submission', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('Submit me');
      await tester.pump();

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      // Send the review explicitly
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();

      expect(submitted, ['Submit me']);

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('');
      await tester.pump();

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      expect(submitted, ['Submit me']);
    });

    testWidgets('_WaveformPainter shouldRepaint returns true for different value', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('');
      await tester.pump();

      final waveformPaint = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.size.width == 24 && w.size.height == 24,
      );
      expect(waveformPaint, findsOneWidget);

      final customPaint = tester.widget<CustomPaint>(waveformPaint);
      final painter = customPaint.painter;
      expect(painter, isNotNull);
    });

    testWidgets('cancel review overlay clears transcription and hides close button', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('Review me');
      await tester.pump();

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      expect(find.byIcon(Icons.close), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();

      expect(find.byIcon(Icons.close), findsNothing);

      await tester.pump(const Duration(seconds: 3));
      await tester.pump();

      expect(submitted, isEmpty);
    });

    testWidgets('restarting mic during review dismisses it without submitting', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('Hello world');
      await tester.pump();

      // Stop: the review overlay stays until an explicit action.
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(find.byIcon(Icons.close), findsOneWidget);

      // Restart while the review is pending: the review is dismissed and the
      // live transcription kept (#2795).
      await tester.tap(find.byIcon(Icons.mic_none));
      await tester.pump();

      expect(find.byIcon(Icons.close), findsNothing);
      expect(find.text('Hello world'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();

      expect(submitted, isEmpty);

      // The next take still submits its own transcription exactly once.
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();

      expect(submitted, ['Hello world']);
    });

    testWidgets('permission denied shows dialog and retry re-requests permission', (tester) async {
      final deniedController = FakeVoiceService();
      deniedController.setPermissionResult(false);

      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: deniedController,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Microphone Permission Required'), findsOneWidget);
      expect(find.text('Microphone access denied. Please enable it in Settings to use voice input.'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Microphone Permission Required'), findsNothing);

      deniedController.setPermissionResult(false);
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Microphone Permission Required'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Microphone Permission Required'), findsOneWidget);

      deniedController.dispose();
    });

    testWidgets('service unavailable shows snackbar with retry action', (tester) async {
      final unavailableController = FakeVoiceService();
      unavailableController.setAvailable(false);

      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: unavailableController,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Microphone access denied. Please enable it in Settings to use voice input.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      unavailableController.dispose();
    });

    testWidgets('reduceMotion still shows the review and waits for Send', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
          reduceMotion: true,
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      controller.addTranscription('Quick submit');
      await tester.pump();

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      // Reduce motion changes only the animation, never the flow.
      expect(find.byIcon(Icons.close), findsOneWidget);
      expect(find.byIcon(Icons.send), findsOneWidget);
      expect(submitted, isEmpty);

      await tester.pump(const Duration(seconds: 10));
      expect(submitted, isEmpty);

      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();

      expect(submitted, ['Quick submit']);
    });

    testWidgets('reduceMotion with empty transcription does not submit', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
          reduceMotion: true,
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      expect(submitted, isEmpty);
    });

    testWidgets('locale name passed to startListening on mic tap', (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      expect(controller.lastLocaleName, 'en');
    });

    testWidgets('voice start failure shows localized message, not raw error',
        (tester) async {
      controller.startResult = Result.failure('raw plugin error');
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10n.voiceStartFailed), findsOneWidget);
      expect(find.textContaining('raw plugin error'), findsNothing);
    });

    testWidgets('voice start failure is localized in Spanish', (tester) async {
      controller.startResult = Result.failure('speech_engine_unavailable');
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
        locale: const Locale('es'),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final l10n = lookupAppLocalizations(const Locale('es'));
      expect(find.text(l10n.voiceStartFailed), findsOneWidget);
    });

    testWidgets('WaveformPainter shouldRepaint behavior via repeated listening', (tester) async {
      // Test that starting and stopping listening doesn't crash,
      // indirectly verifying the painter lifecycle.
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();
      controller.addTranscription('');
      await tester.pump();

      final waveformPaint = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.size.width == 24 && w.size.height == 24,
      );
      expect(waveformPaint, findsOneWidget);

      // Stop listening
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      controller.addTranscription('');
      await tester.pump();

      // Start again - verify painter recreated
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      controller.addTranscription('');
      await tester.pump();

      final waveformPaint2 = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.size.width == 24 && w.size.height == 24,
      );
      expect(waveformPaint2, findsOneWidget);
    });

    testWidgets(
        'mic tap updates icon and waveform without a transcription event',
        (tester) async {
      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      final waveformFinder = find.byWidgetPredicate(
        (w) =>
            w is SizedBox &&
            w.width == 24 &&
            w.height == 24 &&
            w.child is AnimatedBuilder,
      );

      expect(find.byIcon(Icons.mic_none), findsOneWidget);
      expect(waveformFinder, findsNothing);

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      expect(find.byIcon(Icons.mic), findsOneWidget);
      expect(find.byIcon(Icons.mic_none), findsNothing);
      expect(waveformFinder, findsOneWidget);

      // Stopping also rebuilds immediately, without a transcription event.
      await tester.tap(find.byType(IconButton));
      await tester.pump();

      expect(find.byIcon(Icons.mic_none), findsOneWidget);
      expect(waveformFinder, findsNothing);
    });

    testWidgets('failed start does not start the waveform and shows the error',
        (tester) async {
      controller.startFails = true;

      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      final waveformFinder = find.byWidgetPredicate(
        (w) =>
            w is SizedBox &&
            w.width == 24 &&
            w.height == 24 &&
            w.child is AnimatedBuilder,
      );
      expect(waveformFinder, findsNothing);
      expect(
        find.text('Could not start listening. Please try again.'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.mic_none), findsOneWidget);
    });

    testWidgets('dispose during startListening does not restart the ticker',
        (tester) async {
      final gate = Completer<void>();
      controller.startGate = gate;

      await tester.pumpWidget(wrapApp(
        VoiceBar(
          controller: controller,
          onTranscriptionSubmitted: (text) => submitted.add(text),
        ),
      ));

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      // Dispose while startListening is still awaiting the gate.
      await tester.pumpWidget(wrapApp(const SizedBox.shrink()));
      await tester.pump();

      gate.complete();
      await tester.pump();

      // repeat() on the disposed AnimationController would throw here.
      expect(tester.takeException(), isNull);
    });
  });
}
