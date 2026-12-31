import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:file_picker/file_picker.dart';
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/utils/question_export_utils.dart';
import 'package:studyking/core/utils/question_import_utils.dart';
import 'package:studyking/core/utils/share_outcome.dart';

import 'csv_utils_test.dart' show parseCsvRow;

/// Captures the [ShareParams] the export utilities hand to share_plus.
class _CapturingSharePlatform extends SharePlatform {
  final calls = <ShareParams>[];
  Object? error;
  ShareResultStatus status = ShareResultStatus.success;

  @override
  Future<ShareResult> share(ShareParams params) async {
    if (error != null) throw error!;
    calls.add(params);
    return ShareResult('shared', status);
  }
}

/// Hand-written fake for the file_picker platform interface: mirrors the
/// Linux implementation by writing the offered bytes to
/// `<saveDirectory>/<fileName>` and returning that path.
class _SavingFilePickerPlatform extends FilePickerPlatform {
  Directory? saveDirectory;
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
  late Directory tmpDir;
  late _CapturingSharePlatform sharePlatform;
  late _SavingFilePickerPlatform filePicker;
  late FilePickerPlatform previousFilePicker;

  setUpAll(() {
    // SharePlus.instance is a singleton bound on first use, so install the
    // fake platform before any test shares anything.
    sharePlatform = _CapturingSharePlatform();
    SharePlatform.instance = sharePlatform;
    previousFilePicker = FilePickerPlatform.instance;
    filePicker = _SavingFilePickerPlatform();
    FilePickerPlatform.instance = filePicker;
  });

  tearDownAll(() {
    FilePickerPlatform.instance = previousFilePicker;
  });

  setUp(() {
    sharePlatform.calls.clear();
    sharePlatform.error = null;
    sharePlatform.status = ShareResultStatus.success;
    filePicker.saveDirectory = null;
    filePicker.savedFileName = null;
    filePicker.savedBytes = null;
    tmpDir = Directory.systemTemp.createTempSync('q_export_test_');
  });

  tearDown(() {
    tmpDir.deleteSync(recursive: true);
  });

  final sampleQuestion = Question(
    id: 'q_test_1',
    text: 'What is 2+2?',
    type: QuestionType.singleChoice,
    difficulty: 1,
    subjectId: 'subj_math',
    topicId: 'topic_arithmetic',
    variantIds: ['v1', 'v2'],
    sourceIds: ['src_textbook'],
    options: ['3', '4', '5'],
    allowedAnswerTypes: 'text',
    markscheme: Markscheme(correctAnswer: '4'),
    tags: ['math', 'basic'],
    model: null,
    difficultyText: 'easy',
    nextReview: DateTime(2026, 6, 1),
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 5, 20),
  );

  final aiQuestion = Question(
    id: 'q_ai_2',
    text: 'Explain photosynthesis',
    type: QuestionType.typedAnswer,
    difficulty: 2,
    subjectId: 'subj_bio',
    topicId: 'topic_plants',
    sourceIds: [],
    options: [],
    markscheme: null,
    model: 'gpt-4',
    tags: ['biology'],
    difficultyText: null,
    createdAt: DateTime(2026, 3, 1),
    updatedAt: DateTime(2026, 3, 1),
  );

  group('export safety and round trip', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('q_export_safe_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    final tricky = Question(
      id: 'q-1',
      text: 'Line one\nLine "two", with a comma\rand a CR',
      type: QuestionType.multiChoice,
      subjectId: 's,1',
      topicId: 't1',
      options: const ['a, b', 'x | y', '-5', "'-5", '[z]'],
      tags: const ['algebra, linear', 'semi;colon'],
      markscheme: Markscheme(correctAnswer: '-5'),
      createdAt: DateTime.utc(2024),
      updatedAt: DateTime.utc(2024),
    );

    test('CSV export then import keeps every value (#586)', () async {
      final export =
          await QuestionExportUtils.exportAsCsv([tricky], directory: tmp);

      final imported =
          await QuestionImportUtils.importFromCsv(export.data!.path!);

      final q = imported.data!.questions.single;
      expect(q.text, tricky.text);
      expect(q.subjectId, tricky.subjectId);
      expect(q.options, tricky.options);
      expect(q.tags, tricky.tags);
      expect(q.markscheme?.correctAnswer, '-5');
      expect(q.createdAt, tricky.createdAt);
    });

    test('writes into a private directory, never a path that can be planted '
        '(#4115)', () async {
      final first =
          await QuestionExportUtils.exportAsCsv([tricky], directory: tmp);
      final second =
          await QuestionExportUtils.exportAsJson([tricky], directory: tmp);

      final parents = [first, second]
          .map((r) => File(r.data!.path!).parent.path)
          .toSet();
      expect(parents, hasLength(2));
      expect(parents, isNot(contains(tmp.path)));
      expect(tmp.listSync().whereType<File>(), isEmpty);
    });
  });

  group('QuestionExportUtils', () {
    test('buildCsv produces header and one row per question', () {
      final csv = QuestionExportUtils.buildCsv([sampleQuestion, aiQuestion]);
      final lines = csv.trim().split('\n');
      expect(lines.length, 3);
      expect(lines[0], contains('variantIds'));
      expect(lines[1], contains('q_test_1'));
      expect(lines[2], contains('q_ai_2'));
    });

    test('buildCsv appends srDataJson as an escaped trailing column', () {
      final question = Question(
        id: 'q_sr_1',
        text: 'SR question',
        type: QuestionType.singleChoice,
        subjectId: 'subj_1',
        topicId: 'topic_1',
        srDataJson: '{"repetitions":2,"easeFactor":2.5}',
        nextReview: DateTime(2026, 6, 1),
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 5, 20),
      );
      final lines = QuestionExportUtils.buildCsv([question]).trim().split('\n');
      expect(lines[0].split(',').last, 'srDataJson');
      expect(lines[1], endsWith(',"{""repetitions"":2,""easeFactor"":2.5}"'));
    });

    test('buildCsv serializes timestamps as explicit UTC (Z)', () {
      final csv = QuestionExportUtils.buildCsv([sampleQuestion]);
      final row = parseCsvRow(csv.trim().split('\n')[1]);
      // nextReview, createdAt and updatedAt precede the trailing srDataJson
      // column (#3426).
      final timestamps = row.sublist(row.length - 4, row.length - 1);
      expect(timestamps, hasLength(3));
      for (final ts in timestamps) {
        expect(ts, endsWith('Z'), reason: 'offsetless export timestamp: $ts');
      }
    });

    test('buildJson produces a decodable JSON array', () {
      final decoded =
          jsonDecode(QuestionExportUtils.buildJson([sampleQuestion])) as List;
      expect(decoded.length, 1);
      expect(decoded.first['id'], 'q_test_1');
    });

    test('exportAsCsv writes a file and returns its bytes', () async {
      final result = await QuestionExportUtils.exportAsCsv(
        [sampleQuestion, aiQuestion],
        directory: tmpDir,
      );
      expect(result.isSuccess, true);
      final export = result.data!;
      expect(export.fileName, startsWith('questions_export'));
      expect(export.fileName, endsWith('.csv'));
      expect(export.mimeType, QuestionExportUtils.csvMimeType);
      expect(export.path, isNotNull);

      final file = File(export.path!);
      expect(await file.exists(), true);
      // #2406: the bytes handed to the web share and written to disk carry
      // the UTF-8 BOM so Excel detects the encoding.
      final fileBytes = await file.readAsBytes();
      expect(fileBytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
      expect(fileBytes, export.bytes);
      final content = utf8.decode(fileBytes.sublist(3));
      final lines = content.trim().split('\n');
      expect(lines.length, 3);
      expect(lines[0], contains('id'));
      expect(lines[0], contains('allowedAnswerTypes'));
      expect(lines[1], contains('What is 2+2?'));
      expect(lines[1], contains('v1|v2'));
      expect(lines[1], contains('math;basic'));
    });

    test('exportAsCsv keeps Spanish-accented text round-trippable', () async {
      final accented = Question(
        id: 'q_es',
        text: '¿Cuánto es 2+2? ¡Respondió!',
        type: QuestionType.typedAnswer,
        subjectId: '',
        topicId: '',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );

      final result = await QuestionExportUtils.exportAsCsv(
        [accented],
        directory: tmpDir,
      );

      expect(result.isSuccess, true);
      final bytes = await File(result.data!.path!).readAsBytes();
      expect(bytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
      expect(utf8.decode(bytes.sublist(3)),
          contains('¿Cuánto es 2+2? ¡Respondió!'));
    });

    test('exportAsJson writes a file and returns its bytes', () async {
      final result = await QuestionExportUtils.exportAsJson(
        [sampleQuestion],
        directory: tmpDir,
      );
      expect(result.isSuccess, true);
      final export = result.data!;
      expect(export.fileName, startsWith('questions_export'));
      expect(export.fileName, endsWith('.json'));
      expect(export.mimeType, QuestionExportUtils.jsonMimeType);
      expect(export.path, isNotNull);

      final bytes = await File(export.path!).readAsBytes();
      // JSON is not opened by Excel, so it must stay BOM-free.
      expect(bytes.take(3).toList(), isNot(equals([0xEF, 0xBB, 0xBF])));
      expect(bytes.first, '['.codeUnitAt(0));
      final content = utf8.decode(bytes);
      expect(content, contains('"id": "q_test_1"'));
      expect(content, contains('"allowedAnswerTypes": "text"'));
    });

    test('exportAsCsv handles empty list', () async {
      final result = await QuestionExportUtils.exportAsCsv([], directory: tmpDir);
      expect(result.isSuccess, true);
      final content = await File(result.data!.path!).readAsString();
      final lines = content.trim().split('\n');
      expect(lines.length, 1);
    });

    test('exportAsJson handles empty list', () async {
      final result = await QuestionExportUtils.exportAsJson([], directory: tmpDir);
      expect(result.isSuccess, true);
      final content = await File(result.data!.path!).readAsString();
      expect(content, '[]');
    });

    // #2206: a fire-and-forget second export used to overwrite the file a
    // first share sheet might still be reading, sending the wrong dataset.
    test('consecutive CSV exports use distinct paths and keep the first file',
        () async {
      final first = await QuestionExportUtils.exportAsCsv(
        [sampleQuestion],
        directory: tmpDir,
      );
      final firstContent = await File(first.data!.path!).readAsString();
      final second = await QuestionExportUtils.exportAsCsv(
        [aiQuestion],
        directory: tmpDir,
      );

      expect(second.isSuccess, true);
      expect(second.data!.path, isNot(first.data!.path));
      expect(await File(first.data!.path!).readAsString(), firstContent);
      expect(firstContent, contains('What is 2+2?'));
      expect(firstContent, isNot(contains('Explain photosynthesis')));
      expect(
        await File(second.data!.path!).readAsString(),
        contains('Explain photosynthesis'),
      );
    });

    test('consecutive JSON exports use distinct paths and keep the first file',
        () async {
      final first = await QuestionExportUtils.exportAsJson(
        [sampleQuestion],
        directory: tmpDir,
      );
      final firstContent = await File(first.data!.path!).readAsString();
      final second = await QuestionExportUtils.exportAsJson(
        [aiQuestion],
        directory: tmpDir,
      );

      expect(second.isSuccess, true);
      expect(second.data!.path, isNot(first.data!.path));
      expect(await File(first.data!.path!).readAsString(), firstContent);
      expect(firstContent, contains('q_test_1'));
      expect(firstContent, isNot(contains('q_ai_2')));
      expect(await File(second.data!.path!).readAsString(), contains('q_ai_2'));
    });

    test('exportAsCsv escapes commas and quotes in text', () async {
      final qWithComma = Question(
        id: 'q_comma',
        text: 'Hello, world',
        type: QuestionType.typedAnswer,
        subjectId: '',
        topicId: '',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      final result = await QuestionExportUtils.exportAsCsv(
        [qWithComma],
        directory: tmpDir,
      );
      expect(result.isSuccess, true);
      final content = await File(result.data!.path!).readAsString();
      expect(content, contains('"Hello, world"'));
    });

    test('exportAsCsv neutralizes formula injection in text cells', () async {
      final q = Question(
        id: 'q_evil',
        text: '=HYPERLINK("http://evil","x")',
        type: QuestionType.typedAnswer,
        subjectId: '',
        topicId: '',
        tags: ['=evil', '+plus', '-minus', '@at'],
        explanation: '+cmd|\'/C calc\'!A0',
        model: '@malicious',
        difficultyText: '-hard',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      final result = await QuestionExportUtils.exportAsCsv([q], directory: tmpDir);
      expect(result.isSuccess, true);
      final content = await File(result.data!.path!).readAsString();
      final row = content.trim().split('\n')[1];
      final cells = parseCsvRow(row);
      // text(1), explanation(11), tags(12), model(13), difficultyText(14)
      // parse back to the original text with a leading quote only.
      expect(cells[1], "'=HYPERLINK(\"http://evil\",\"x\")");
      expect(cells[11], "'+cmd|'/C calc'!A0");
      expect(cells[12], "'=evil;+plus;-minus;@at");
      expect(cells[13], "'@malicious");
      expect(cells[14], "'-hard");
      // No raw cell still starts with a formula trigger.
      for (final c in [cells[1], cells[11], cells[12], cells[13], cells[14]]) {
        expect(RegExp(r"^[=+\-@\t\r]").hasMatch(c), isFalse);
      }
    });

    test('exportAsCsv returns failure for a nonexistent directory', () async {
      final result = await QuestionExportUtils.exportAsCsv(
        [sampleQuestion],
        directory: Directory('/nonexistent/path/that/does/not/exist'),
      );
      expect(result.isFailure, true);
      expect(result.error, isNotEmpty);
    });

    group('shareFile (#2001 web path, #2205 origin)', () {
      test('shares bytes with XFile.fromData when no file path exists',
          () async {
        final export = QuestionExportFile(
          fileName: QuestionExportUtils.csvFileName,
          mimeType: QuestionExportUtils.csvMimeType,
          bytes: Uint8List.fromList(utf8.encode('id,text\nq1,hello')),
        );

        final result = await QuestionExportUtils.shareFile(export);

        expect(result.isSuccess, true);
        expect(sharePlatform.calls, hasLength(1));
        final params = sharePlatform.calls.single;
        final file = params.files!.single;
        // `XFile.name` is only preserved on web; the bytes and mime type
        // are what the receiving app gets on every platform.
        expect(file.mimeType, QuestionExportUtils.csvMimeType);
        expect(await file.readAsBytes(), export.bytes);
        expect(params.sharePositionOrigin, isNotNull);
        expect(params.sharePositionOrigin!.width, greaterThan(0));
        expect(params.sharePositionOrigin!.height, greaterThan(0));
      });

      test('shares the written file when a path exists', () async {
        final export = QuestionExportFile(
          fileName: QuestionExportUtils.jsonFileName,
          mimeType: QuestionExportUtils.jsonMimeType,
          bytes: Uint8List.fromList(utf8.encode('[]')),
          path: '${tmpDir.path}/questions_export.json',
        );
        await File(export.path!).writeAsString('[]');

        final result = await QuestionExportUtils.shareFile(
          export,
          sharePositionOrigin: const Rect.fromLTWH(10, 20, 30, 40),
        );

        expect(result.isSuccess, true);
        final params = sharePlatform.calls.single;
        expect(params.files!.single.path, export.path);
        expect(params.sharePositionOrigin, const Rect.fromLTWH(10, 20, 30, 40));
        // The written export is removed once the share sheet is done.
        expect(await File(export.path!).exists(), false);
      });

      test(
        'reports the platform outcome instead of assuming success',
        () async {
          sharePlatform.status = ShareResultStatus.dismissed;
          final export = QuestionExportFile(
            fileName: QuestionExportUtils.csvFileName,
            mimeType: QuestionExportUtils.csvMimeType,
            bytes: Uint8List.fromList(utf8.encode('id')),
          );

          final result = await QuestionExportUtils.shareFile(export);

          expect(result.isSuccess, true);
          expect(result.data, ShareOutcome.dismissed);
        },
      );

      test('returns failure when the share platform throws', () async {
        sharePlatform.error = StateError('share platform unavailable');

        final export = QuestionExportFile(
          fileName: QuestionExportUtils.csvFileName,
          mimeType: QuestionExportUtils.csvMimeType,
          bytes: Uint8List.fromList(utf8.encode('id')),
        );
        final result = await QuestionExportUtils.shareFile(export);

        expect(result.isFailure, true);
        expect(result.error, isNotEmpty);
      });

      Future<QuestionExportFile> writeExport() async {
        final result = await QuestionExportUtils.exportAsJson([
          sampleQuestion,
        ], directory: tmpDir);
        expect(result.isSuccess, true);
        return result.data!;
      }

      test(
        'deletes the written temp file after a successful share (#3397)',
        () async {
          final export = await writeExport();
          expect(File(export.path!).existsSync(), isTrue);

          final result = await QuestionExportUtils.shareFile(export);

          expect(result.data, ShareOutcome.shared);
          expect(
            File(export.path!).existsSync(),
            isFalse,
            reason: 'the export carries answer-key data and must not linger',
          );
        },
      );

      test('deletes the written temp file after a dismissed share', () async {
        sharePlatform.status = ShareResultStatus.dismissed;
        final export = await writeExport();

        await QuestionExportUtils.shareFile(export);

        expect(File(export.path!).existsSync(), isFalse);
      });

      test('deletes the written temp file when the share fails', () async {
        sharePlatform.error = StateError('share platform unavailable');
        final export = await writeExport();

        final result = await QuestionExportUtils.shareFile(export);

        expect(result.isFailure, true);
        expect(File(export.path!).existsSync(), isFalse);
      });

      test(
        'saves to disk when the platform cannot share files (#3337)',
        () async {
          sharePlatform.error = UnimplementedError(
            'Sharing files not supported on Linux',
          );
          final export = await writeExport();
          final saveDir = Directory.systemTemp.createTempSync('q_export_save_');
          addTearDown(() => saveDir.deleteSync(recursive: true));
          filePicker.saveDirectory = saveDir;

          final result = await QuestionExportUtils.shareFile(export);

          expect(result.isSuccess, true);
          expect(result.data, ShareOutcome.shared);
          expect(
            File(export.path!).existsSync(),
            isFalse,
            reason: 'temp file removed after the fallback save',
          );
          final saved = File('${saveDir.path}/${export.fileName}');
          expect(saved.existsSync(), isTrue);
          expect(saved.readAsBytesSync(), export.bytes);
        },
      );

      test('no filesystem write when there is no path (web share)', () async {
        final export = QuestionExportFile(
          fileName: QuestionExportUtils.csvFileName,
          mimeType: QuestionExportUtils.csvMimeType,
          bytes: Uint8List.fromList(utf8.encode('id')),
        );

        await QuestionExportUtils.shareFile(export);

        expect(filePicker.savedFileName, isNull);
      });
    });
  });
}
