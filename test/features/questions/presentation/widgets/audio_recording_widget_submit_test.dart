import 'dart:io';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';
import 'package:studyking/features/questions/presentation/widgets/audio_recording_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildApp(Widget widget) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: Scaffold(body: widget),
  );
}

/// Hand-written fake that grants permission and completes start/stop
/// immediately, counting stop and amplitude calls so tests can observe the
/// recorder's lifecycle.
class FakeActiveRecordPlatform extends RecordPlatform {
  FakeActiveRecordPlatform({required this.recordedPath});

  final String? recordedPath;
  int stopCalls = 0;
  int amplitudeCalls = 0;
  bool started = false;

  @override
  Future<void> create(String recorderId) async {}

  @override
  Future<bool> hasPermission(String recorderId, {bool request = true}) async =>
      true;

  @override
  Future<void> start(
    String recorderId,
    RecordConfig config, {
    required String path,
  }) async {
    started = true;
  }

  @override
  Future<String?> stop(String recorderId) async {
    stopCalls++;
    started = false;
    return recordedPath;
  }

  @override
  Stream<RecordState> onStateChanged(String recorderId) =>
      Stream<RecordState>.empty();

  @override
  Future<bool> isRecording(String recorderId) async => started;

  @override
  Future<Amplitude> getAmplitude(String recorderId) async {
    amplitudeCalls++;
    return Amplitude(current: 0, max: 0);
  }

  @override
  Future<Stream<Uint8List>> startStream(
    String recorderId,
    RecordConfig config,
  ) async =>
      Stream<Uint8List>.empty();

  @override
  Future<void> pause(String recorderId) async {}

  @override
  Future<void> resume(String recorderId) async {}

  @override
  Future<bool> isPaused(String recorderId) async => false;

  @override
  Future<bool> isEncoderSupported(String recorderId, AudioEncoder encoder) async =>
      true;

  @override
  Future<List<InputDevice>> listInputDevices(String recorderId) async =>
      <InputDevice>[];

  @override
  Future<void> cancel(String recorderId) async {}

  @override
  Future<void> dispose(String recorderId) async {}
}

void main() {
  group('AudioRecordingWidget submit while recording', () {
    testWidgets(
        'submitting stops the recorder, cancels amplitude polling and '
        'deletes the temp recording', (tester) async {
      final previousPlatform = RecordPlatform.instance;
      final tempDir = Directory.systemTemp.createTempSync('audio_widget_');
      final recordedPath = '${tempDir.path}/recording.m4a';
      File(recordedPath).writeAsBytesSync([1, 2, 3]);
      final fakeRecord = FakeActiveRecordPlatform(recordedPath: recordedPath);
      RecordPlatform.instance = fakeRecord;
      try {
        String? changedAnswer;
        Widget build({required bool isSubmitted}) => _buildApp(
              AudioRecordingWidget(
                currentAnswer: null,
                isSubmitted: isSubmitted,
                onAnswerChanged: (value) => changedAnswer = value,
                // The real app-owned directory needs path_provider, which is
                // not available in widget tests; point it at the temp dir.
                recordingDirectoryResolver: () async => tempDir,
              ),
            );

        await tester.pumpWidget(build(isSubmitted: false));
        await tester.tap(
          find.widgetWithText(OutlinedButton, 'Start recording'),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('Stop recording'), findsOneWidget);

        // A rebuild that is not a submission must not stop the recorder.
        await tester.pumpWidget(build(isSubmitted: false));
        await tester.pump();
        expect(fakeRecord.stopCalls, 0);
        expect(find.text('Stop recording'), findsOneWidget);

        // Let amplitude polling run a few intervals.
        await tester.pump(const Duration(milliseconds: 350));
        final pollsWhileRecording = fakeRecord.amplitudeCalls;
        expect(pollsWhileRecording, greaterThan(0));

        // Submit while still recording: the stop button is disabled by the
        // rebuild, so the widget itself must stop the recorder.
        await tester.pumpWidget(build(isSubmitted: true));
        await tester.pump();

        expect(fakeRecord.stopCalls, 1);
        expect(
          File(recordedPath).existsSync(),
          isFalse,
          reason: 'the temp recording must be deleted, not orphaned',
        );
        // The already-submitted answer is never mutated by the late stop.
        expect(changedAnswer, isNull);

        // Amplitude subscription is cancelled: no further polls happen.
        await tester.pump(const Duration(milliseconds: 500));
        expect(fakeRecord.amplitudeCalls, pollsWhileRecording);
      } finally {
        RecordPlatform.instance = previousPlatform;
        tempDir.deleteSync(recursive: true);
      }
    });
  });
}
