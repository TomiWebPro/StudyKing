import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/voice_service.dart';
import 'mentor_screen_test_helpers.dart';

/// Voice service whose [startListening] stays pending until the test
/// completes it, and which counts real subscriptions to [transcribedText].
class PendingStartVoiceService extends VoiceService {
  PendingStartVoiceService() : super(platform: TargetPlatform.linux);

  final Completer<Result<void>> _startCompleter = Completer<Result<void>>();
  late final StreamController<String> _transcriptionController =
      StreamController<String>.broadcast(
        onListen: () => transcriptionListenCount++,
      );
  int transcriptionListenCount = 0;

  @override
  bool get isAvailable => true;

  @override
  bool get isListening => false;

  @override
  Future<Result<void>> startListening({String? localeName}) =>
      _startCompleter.future;

  void completeStart(Result<void> result) {
    if (!_startCompleter.isCompleted) _startCompleter.complete(result);
  }

  void emitTranscription(String text) => _transcriptionController.add(text);

  @override
  Stream<String> get transcribedText => _transcriptionController.stream;

  Future<void> close() => _transcriptionController.close();
}

void main() {
  group('MentorScreen - Voice Input (#2371)', () {
    testWidgets(
      'disposing while mic start is pending never subscribes or writes',
      (tester) async {
        final voiceService = PendingStartVoiceService();
        addTearDown(voiceService.close);

        await tester.pumpWidget(
          buildMentorTestApp(voiceService: voiceService),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Voice Input'));
        await tester.pump();

        // Tear the screen down while startListening is still in flight
        // (the real service awaits engine/mic initialization here).
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        voiceService.completeStart(Result.success(null));
        await tester.pump();

        // A late subscription would write to the disposed text controller.
        voiceService.emitTranscription('late transcription');
        await tester.pump();

        expect(voiceService.transcriptionListenCount, 0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('failed mic start does not subscribe to transcription', (
      tester,
    ) async {
      final voiceService = PendingStartVoiceService();
      addTearDown(voiceService.close);

      await tester.pumpWidget(buildMentorTestApp(voiceService: voiceService));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Voice Input'));
      await tester.pump();

      voiceService.completeStart(Result.failure('Microphone unavailable'));
      await tester.pumpAndSettle();

      expect(voiceService.transcriptionListenCount, 0);
      // The raw service text is not surfaced (#2112): the screen shows the
      // localized generic message instead.
      expect(find.text('Could not start listening. Please try again.'),
          findsOneWidget);
    });

    testWidgets('successful mic start forwards transcription to the input', (
      tester,
    ) async {
      final voiceService = PendingStartVoiceService();
      addTearDown(voiceService.close);

      await tester.pumpWidget(buildMentorTestApp(voiceService: voiceService));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Voice Input'));
      await tester.pump();

      voiceService.completeStart(Result.success(null));
      await tester.pump();

      expect(voiceService.transcriptionListenCount, 1);

      voiceService.emitTranscription('hello mentor');
      await tester.pump();

      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.controller?.text, 'hello mentor');
    });
  });
}
