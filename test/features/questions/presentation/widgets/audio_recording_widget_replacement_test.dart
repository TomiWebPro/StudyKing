import 'dart:io';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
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

/// Fake record platform that writes a real file on [start] and returns the
/// started path from [stop], so re-recording can be observed on disk.
class _WritingRecordPlatform extends RecordPlatform {
  String? _lastPath;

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
    _lastPath = path;
    File(path).writeAsStringSync('audio');
  }

  @override
  Future<String?> stop(String recorderId) async => _lastPath;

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
  testWidgets(
      're-recording deletes the replaced file and keeps only the latest',
      (tester) async {
    final recordingsDir =
        Directory.systemTemp.createTempSync('audio_recording_test_');
    addTearDown(() => recordingsDir.deleteSync(recursive: true));
    final previousPlatform = RecordPlatform.instance;
    RecordPlatform.instance = _WritingRecordPlatform();
    addTearDown(() => RecordPlatform.instance = previousPlatform);

    final answers = <String?>[];
    await tester.pumpWidget(
      _buildApp(
        AudioRecordingWidget(
          currentAnswer: null,
          isSubmitted: false,
          onAnswerChanged: answers.add,
          recordingDirectoryResolver: () async => recordingsDir,
        ),
      ),
    );

    Future<void> tapButton(String label) async {
      await tester.tap(find.widgetWithText(OutlinedButton, label));
      await tester.pump();
      await tester.pumpAndSettle();
    }

    // First recording.
    await tapButton('Start recording');
    await tapButton('Stop recording');
    expect(answers, hasLength(1));

    // Second recording replaces the first.
    await tapButton('Recording complete');
    await tapButton('Stop recording');
    expect(answers, hasLength(2));

    final files = recordingsDir.listSync().whereType<File>().toList();
    expect(files, hasLength(1),
        reason: 'only the latest recording may remain on disk');
    // Normalized because the separators may differ on Windows.
    expect(p.normalize(files.single.path), p.normalize(answers.last!));

    // Dispose so the recorder's amplitude timer is cancelled.
    await tester.pumpWidget(const SizedBox());
  });
}
