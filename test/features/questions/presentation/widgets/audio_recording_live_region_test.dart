import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';
import 'package:studyking/features/questions/presentation/widgets/audio_recording_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget buildApp(Widget widget) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: Scaffold(body: widget),
  );
}

/// Labels of every live-region node currently in the semantics tree.
List<String> liveRegionLabels(WidgetTester tester) {
  final labels = <String>[];
  void visit(SemanticsNode node) {
    if (node.flagsCollection.isLiveRegion) labels.add(node.label);
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return labels;
}

/// Hand-written fake that keeps permission/start/stop in flight until the
/// test completes them.
///
/// Extends (not implements) [RecordPlatform] so the platform
/// interface token check passes.
class FakePendingRecordPlatform extends RecordPlatform {
  final Completer<bool> _hasPermission = Completer<bool>();
  final Completer<void> _start = Completer<void>();
  final Completer<String?> _stop = Completer<String?>();

  void completeHasPermission(bool granted) => _hasPermission.complete(granted);

  void completeStart() => _start.complete();

  void completeStop(String? path) => _stop.complete(path);

  @override
  Future<void> create(String recorderId) async {}

  @override
  Future<bool> hasPermission(String recorderId, {bool request = true}) =>
      _hasPermission.future;

  @override
  Future<void> start(
    String recorderId,
    RecordConfig config, {
    required String path,
  }) => _start.future;

  @override
  Future<String?> stop(String recorderId) => _stop.future;

  @override
  Stream<RecordState> onStateChanged(String recorderId) =>
      Stream<RecordState>.empty();

  @override
  Future<bool> isRecording(String recorderId) async => false;

  @override
  Future<Amplitude> getAmplitude(String recorderId) async =>
      Amplitude(current: 0, max: 0);

  @override
  Future<Stream<Uint8List>> startStream(
    String recorderId,
    RecordConfig config,
  ) async => Stream<Uint8List>.empty();

  @override
  Future<void> pause(String recorderId) async {}

  @override
  Future<void> resume(String recorderId) async {}

  @override
  Future<bool> isPaused(String recorderId) async => false;

  @override
  Future<bool> isEncoderSupported(
    String recorderId,
    AudioEncoder encoder,
  ) async => true;

  @override
  Future<List<InputDevice>> listInputDevices(String recorderId) async =>
      <InputDevice>[];

  @override
  Future<void> cancel(String recorderId) async {}

  @override
  Future<void> dispose(String recorderId) async {}
}

void main() {
  setUp(() {
    // The record plugin guards every platform call with a single global
    // semaphore shared by all AudioRecorder instances; mock the channel so
    // real calls complete in the test environment.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.llfbandit.record/messages'),
          (MethodCall call) async => null,
        );
  });

  testWidgets(
    'announces recording start and stop through a live region (#3784)',
    (tester) async {
      final handle = tester.ensureSemantics();
      final previousPlatform = RecordPlatform.instance;
      final fakeRecord = FakePendingRecordPlatform();
      RecordPlatform.instance = fakeRecord;
      final recordingsDir = Directory.systemTemp.createTempSync(
        'audio_live_region_test_',
      );
      addTearDown(() => recordingsDir.deleteSync(recursive: true));
      try {
        await tester.pumpWidget(
          buildApp(
            AudioRecordingWidget(
              currentAnswer: null,
              isSubmitted: false,
              onAnswerChanged: (_) {},
              recordingDirectoryResolver: () async => recordingsDir,
            ),
          ),
        );

        expect(
          liveRegionLabels(tester).where((label) => label.isNotEmpty),
          isEmpty,
          reason: 'nothing to announce before recording',
        );

        await tester.tap(
          find.widgetWithText(OutlinedButton, 'Start recording'),
        );
        await tester.pump();
        fakeRecord.completeHasPermission(true);
        await tester.pump();
        fakeRecord.completeStart();
        // Let the async continuation run before settling the frames.
        await tester.pump();
        await tester.pumpAndSettle();

        expect(liveRegionLabels(tester), contains('Recording in progress'));

        await tester.tap(find.widgetWithText(OutlinedButton, 'Stop recording'));
        await tester.pump();
        fakeRecord.completeStop('${recordingsDir.path}/recording.m4a');
        await tester.pump();
        await tester.pumpAndSettle();

        expect(liveRegionLabels(tester), contains('Recording complete'));
        expect(
          liveRegionLabels(tester),
          isNot(contains('Recording in progress')),
        );
      } finally {
        RecordPlatform.instance = previousPlatform;
        handle.dispose();
      }
    },
  );
}
