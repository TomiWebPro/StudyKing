import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:studyking/core/utils/share_helper.dart';
import 'package:studyking/core/utils/share_outcome.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Hand-written fake for the share_plus platform interface, in the same
/// shape as the results-screen test: [SharePlatform.instance] is swapped
/// before the first `SharePlus.instance` access so the shared helper can
/// be exercised without any plugin channel or mocking library.
class _FakeSharePlatform extends SharePlatform {
  final List<ShareParams> calls = [];
  ShareResultStatus status = ShareResultStatus.success;
  Object? error;

  @override
  Future<ShareResult> share(ShareParams params) async {
    if (error != null) throw error!;
    calls.add(params);
    return ShareResult('fake', status);
  }
}

/// Hand-written fake for the file_picker platform interface. Mirrors the
/// Linux implementation: when [saveDirectory] is set it writes [bytes] to
/// `<saveDirectory>/<fileName>` and returns that path; otherwise it
/// behaves like a closed dialog and returns null.
class _FakeFilePickerPlatform extends FilePickerPlatform {
  Directory? saveDirectory;
  Object? error;
  int saveCalls = 0;
  String? savedFileName;
  Uint8List? savedBytes;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    saveCalls++;
    if (error != null) throw error!;
    savedFileName = fileName;
    savedBytes = bytes;
    final dir = saveDirectory;
    if (dir == null || fileName == null || bytes == null) return null;
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes);
    return file.path;
  }
}

void main() {
  late _FakeSharePlatform platform;
  late _FakeFilePickerPlatform filePicker;
  late FilePickerPlatform previousFilePicker;

  setUpAll(() {
    // Must happen before the first `SharePlus.instance` access: the
    // singleton captures the platform lazily.
    platform = _FakeSharePlatform();
    SharePlatform.instance = platform;
    previousFilePicker = FilePickerPlatform.instance;
    filePicker = _FakeFilePickerPlatform();
    FilePickerPlatform.instance = filePicker;
  });

  tearDownAll(() {
    FilePickerPlatform.instance = previousFilePicker;
  });

  setUp(() {
    platform.calls.clear();
    platform.status = ShareResultStatus.success;
    platform.error = null;
    filePicker.saveDirectory = null;
    filePicker.error = null;
    filePicker.saveCalls = 0;
    filePicker.savedFileName = null;
    filePicker.savedBytes = null;
  });

  group('ShareHelper.shareWithOutcome', () {
    test('maps a confirmed share to ShareOutcome.shared', () async {
      final result = await ShareHelper.shareWithOutcome(
        ShareParams(text: 'results'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, ShareOutcome.shared);
      expect(platform.calls, hasLength(1));
      expect(platform.calls.single.text, 'results');
    });

    test('maps a dismissed sheet to ShareOutcome.dismissed', () async {
      platform.status = ShareResultStatus.dismissed;

      final result = await ShareHelper.shareWithOutcome(
        ShareParams(text: 'results'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, ShareOutcome.dismissed);
    });

    test('maps an unreportable platform to ShareOutcome.unavailable',
        () async {
      platform.status = ShareResultStatus.unavailable;

      final result = await ShareHelper.shareWithOutcome(
        ShareParams(text: 'results'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, ShareOutcome.unavailable);
    });

    test('returns a failure when the share platform throws', () async {
      platform.error = StateError('share unavailable');

      final result = await ShareHelper.shareWithOutcome(
        ShareParams(text: 'results'),
      );

      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('runs cleanup after the share completes', () async {
      var cleanedUp = false;

      final result = await ShareHelper.shareWithOutcome(
        ShareParams(text: 'results'),
        cleanup: () async {
          cleanedUp = true;
        },
      );

      expect(result.data, ShareOutcome.shared);
      expect(cleanedUp, isTrue,
          reason: 'temp export files must not linger after a share (#2186)');
    });

    test('runs cleanup even when the share fails', () async {
      platform.error = StateError('share unavailable');
      var cleanedUp = false;

      await ShareHelper.shareWithOutcome(
        ShareParams(text: 'results'),
        cleanup: () async {
          cleanedUp = true;
        },
      );

      expect(cleanedUp, isTrue,
          reason: 'the temp file carries student data either way (#2186)');
    });

    test('a throwing cleanup does not lose the share outcome', () async {
      final result = await ShareHelper.shareWithOutcome(
        ShareParams(text: 'results'),
        cleanup: () async => throw StateError('delete failed'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, ShareOutcome.shared);
    });
  });

  group('save-to-disk fallback (#3337)', () {
    late Directory saveDir;

    setUp(() {
      saveDir = Directory.systemTemp.createTempSync('share_fallback_');
      filePicker.saveDirectory = saveDir;
    });

    tearDown(() {
      saveDir.deleteSync(recursive: true);
    });

    test(
      'saves the attached file when the platform cannot share files',
      () async {
        platform.error = UnimplementedError(
          'Sharing files not supported on Linux',
        );
        final bytes = Uint8List.fromList(utf8.encode('id,text\nq1,hello'));

        final result = await ShareHelper.shareWithOutcome(
          ShareParams(
            files: [
              XFile.fromData(
                bytes,
                name: 'questions_export.csv',
                mimeType: 'text/csv',
              ),
            ],
          ),
          // In-memory files lose their name on IO, so callers pass one.
          saveFileName: 'questions_export.csv',
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, ShareOutcome.shared);
        expect(filePicker.saveCalls, 1);
        expect(filePicker.savedFileName, 'questions_export.csv');
        expect(filePicker.savedBytes, bytes);
        final saved = File('${saveDir.path}/questions_export.csv');
        expect(saved.existsSync(), isTrue);
        expect(saved.readAsBytesSync(), bytes);
      },
    );

    test('uses the real file name and content for path-backed files', () async {
      platform.error = UnimplementedError(
        'Sharing files not supported on Linux',
      );
      final source = File('${saveDir.path}/backup.skb')
        ..writeAsBytesSync([1, 2, 3]);

      final result = await ShareHelper.shareWithOutcome(
        ShareParams(files: [XFile(source.path)]),
      );

      expect(result.data, ShareOutcome.shared);
      expect(filePicker.savedFileName, 'backup.skb');
      expect(filePicker.savedBytes, [1, 2, 3]);
    });

    test('a closed save dialog is reported as dismissed', () async {
      platform.error = UnimplementedError('unsupported');
      filePicker.saveDirectory = null;

      final result = await ShareHelper.shareWithOutcome(
        ShareParams(
          files: [
            XFile.fromData(Uint8List.fromList([1]), name: 'x.bin'),
          ],
        ),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, ShareOutcome.dismissed);
    });

    test('a failed save is a failure', () async {
      platform.error = UnimplementedError('unsupported');
      filePicker.error = StateError('no file portal');

      final result = await ShareHelper.shareWithOutcome(
        ShareParams(
          files: [
            XFile.fromData(Uint8List.fromList([1]), name: 'x.bin'),
          ],
        ),
      );

      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('text-only shares still fail where the platform throws', () async {
      platform.error = UnimplementedError('unsupported');

      final result = await ShareHelper.shareWithOutcome(
        ShareParams(text: 'results'),
      );

      expect(result.isFailure, isTrue);
      expect(
        filePicker.saveCalls,
        0,
        reason: 'nothing to save without an attached file',
      );
    });

    test('cleanup runs after a fallback save', () async {
      platform.error = UnimplementedError('unsupported');
      var cleanedUp = false;

      await ShareHelper.shareWithOutcome(
        ShareParams(
          files: [
            XFile.fromData(Uint8List.fromList([1]), name: 'x.bin'),
          ],
        ),
        cleanup: () async {
          cleanedUp = true;
        },
      );

      expect(cleanedUp, isTrue);
    });

    test('does not offer save when the share succeeds', () async {
      await ShareHelper.shareWithOutcome(
        ShareParams(
          files: [
            XFile.fromData(Uint8List.fromList([1]), name: 'x.bin'),
          ],
        ),
      );

      expect(filePicker.saveCalls, 0);
    });
  });

  group('ShareHelper.outcomeMessage', () {
    final l10n = lookupAppLocalizations(const Locale('en'));

    test('a confirmed share shows the caller success copy', () {
      expect(
        ShareHelper.outcomeMessage(
          l10n,
          ShareOutcome.shared,
          sharedMessage: 'Exported',
        ),
        'Exported',
      );
      expect(
        ShareHelper.outcomeMessage(l10n, ShareOutcome.shared),
        isNull,
        reason: 'callers without success copy stay silent on success',
      );
    });

    test('dismissed and unavailable always explain themselves', () {
      expect(
        ShareHelper.outcomeMessage(l10n, ShareOutcome.dismissed),
        l10n.exportCancelled,
      );
      expect(
        ShareHelper.outcomeMessage(l10n, ShareOutcome.unavailable),
        l10n.shareResultUnavailable,
      );
    });
  });
}
