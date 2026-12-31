import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/models/question_model.dart';
import '../../core/errors/result.dart';
import 'csv_encoding.dart';
import 'csv_utils.dart';
import 'logger.dart';
import 'time_utils.dart';
import 'secret_redaction.dart';
import 'share_helper.dart';
import 'share_origin.dart';
import 'share_outcome.dart';

/// An encoded question-bank export.
///
/// [bytes] are always available so the web build can share the export in
/// memory (`XFile.fromData`); [path] is set only when the export was also
/// written to disk on an IO platform (#2001).
class QuestionExportFile {
  final String fileName;
  final String mimeType;
  final Uint8List bytes;
  final String? path;

  const QuestionExportFile({
    required this.fileName,
    required this.mimeType,
    required this.bytes,
    this.path,
  });
}

class QuestionExportUtils {
  static final Logger _logger = const Logger('QuestionExportUtils');

  static const _exportDirPrefix = 'studyking-export-';

  static const csvFileName = 'questions_export.csv';
  static const jsonFileName = 'questions_export.json';
  static const csvMimeType = 'text/csv';
  static const jsonMimeType = 'application/json';

  /// Per-process sequence so two exports started in the same millisecond
  /// still get distinct file names.
  static int _exportSequence = 0;

  /// A collision-free on-disk name for an export (#2206).
  ///
  /// Exports are written to shared temporary storage and a share sheet may
  /// still be reading the previous file when the next export starts, so a
  /// fixed name silently overwrites data that is still in use. The UTC
  /// timestamp plus [_exportSequence] makes every export its own file.
  static String _uniqueFileName(String baseName) {
    final dot = baseName.lastIndexOf('.');
    final stem = dot <= 0 ? baseName : baseName.substring(0, dot);
    final extension = dot <= 0 ? '' : baseName.substring(dot);
    final stamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(RegExp(r'[^0-9]'), '');
    return '${stem}_${stamp}_${_exportSequence++}$extension';
  }

  static String _csvHeader() {
    return 'id,text,type,difficulty,subjectId,topicId,variantIds,sourceIds,options,allowedAnswerTypes,correctAnswer,explanation,tags,model,difficultyText,nextReview,createdAt,updatedAt,srDataJson';
  }

  static String _csvRow(Question q) {
    final correct = q.markscheme?.correctAnswer ?? '';
    final optionsStr = joinCsvList(q.options, '|');
    final sourceIdsStr = joinCsvList(q.sourceIds, '|');
    final variantIdsStr = joinCsvList(q.variantIds, '|');
    final tagsStr = joinCsvList(q.tags, ';');
    return [
      csvCell(q.id),
      csvCell(q.text),
      q.type.index.toString(),
      q.difficulty.toString(),
      csvCell(q.subjectId),
      csvCell(q.topicId),
      csvCell(variantIdsStr),
      csvCell(sourceIdsStr),
      csvCell(optionsStr),
      csvCell(q.allowedAnswerTypes),
      csvCell(correct),
      csvCell(q.explanation ?? ''),
      csvCell(tagsStr),
      csvCell(q.model ?? ''),
      csvCell(q.difficultyText ?? ''),
      q.nextReview == null ? '' : formatExportTimestamp(q.nextReview!),
      formatExportTimestamp(q.createdAt),
      formatExportTimestamp(q.updatedAt),
      csvCell(q.srDataJson ?? ''),
    ].join(',');
  }

  /// Encodes [questions] as CSV without touching the filesystem, so the
  /// encoding is unit-testable on every platform (including web).
  static String buildCsv(List<Question> questions) {
    final buffer = StringBuffer();
    buffer.writeln(_csvHeader());
    for (final q in questions) {
      buffer.writeln(_csvRow(q));
    }
    return buffer.toString();
  }

  /// Encodes [questions] as pretty-printed JSON without touching the
  /// filesystem.
  static String buildJson(List<Question> questions) {
    final jsonList = questions.map((q) => q.toJson()).toList();
    return const JsonEncoder.withIndent('  ').convert(jsonList);
  }

  static Future<Result<QuestionExportFile>> exportAsCsv(
    List<Question> questions, {
    Directory? directory,
  }) {
    return _export(
      csvBytes(buildCsv(questions)),
      fileName: csvFileName,
      mimeType: csvMimeType,
      questionCount: questions.length,
      directory: directory,
    );
  }

  static Future<Result<QuestionExportFile>> exportAsJson(
    List<Question> questions, {
    Directory? directory,
  }) {
    return _export(
      Uint8List.fromList(utf8.encode(buildJson(questions))),
      fileName: jsonFileName,
      mimeType: jsonMimeType,
      questionCount: questions.length,
      directory: directory,
    );
  }

  /// On the web no file can be written, so the encoded bytes are returned
  /// for an in-memory share; on IO platforms the file is written first and
  /// its path returned alongside the bytes.
  static Future<Result<QuestionExportFile>> _export(
    Uint8List bytes, {
    required String fileName,
    required String mimeType,
    required int questionCount,
    Directory? directory,
  }) async {
    if (kIsWeb) {
      _logger.i('Encoded $questionCount questions as $fileName for web share');
      return Result.success(QuestionExportFile(
        fileName: fileName,
        mimeType: mimeType,
        bytes: bytes,
      ));
    }
    try {
      final dir = directory ?? await getTemporaryDirectory();
      final uniqueName = _uniqueFileName(fileName);
      // A private, randomly named directory: the temp root can be shared, and
      // writing to a predictable path there follows planted links (#4115).
      final exportDir = await dir.createTemp(_exportDirPrefix);
      final file = File('${exportDir.path}/$uniqueName');
      await file.writeAsBytes(bytes);
      _logger.i(
        'Exported $questionCount questions to $uniqueName: ${redactPath(file.path)}',
      );
      return Result.success(QuestionExportFile(
        fileName: uniqueName,
        mimeType: mimeType,
        bytes: bytes,
        path: file.path,
      ));
    } catch (e) {
      _logger.w('Failed to export $fileName', e);
      return Result.failure(e.toString());
    }
  }

  /// Shares a previously encoded export through the app's single share
  /// entry point ([ShareHelper.shareWithOutcome]).
  ///
  /// Web shares the bytes with `XFile.fromData` (a filesystem path cannot
  /// be read there); IO platforms share the written file, falling back to
  /// the bytes when no file was produced. The written file carries the
  /// complete question bank - answer key and source ids included - so it
  /// is deleted as soon as the share interaction ends, however it ends
  /// (#3397).
  static Future<Result<ShareOutcome>> shareFile(
    QuestionExportFile export, {
    Rect? sharePositionOrigin,
  }) {
    final origin = sharePositionOrigin ?? defaultSharePositionOrigin();
    final path = export.path;
    final shareablePath = path != null && !kIsWeb ? path : null;
    final file = shareablePath != null
        ? XFile(shareablePath)
        : XFile.fromData(
            export.bytes,
            name: export.fileName,
            mimeType: export.mimeType,
          );
    return ShareHelper.shareWithOutcome(
      ShareParams(files: [file], sharePositionOrigin: origin),
      saveFileName: export.fileName,
      cleanup: shareablePath != null
          ? () => _deleteTempFile(shareablePath)
          : null,
    );
  }

  /// Removes a temporary export file, logging instead of throwing so the
  /// share outcome is never lost to a cleanup failure.
  static Future<void> _deleteTempFile(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
      final parent = file.parent;
      final parentName = parent.path.split(RegExp(r'[/\\]')).last;
      if (parentName.startsWith(_exportDirPrefix) && await parent.exists()) {
        await parent.delete(recursive: true);
      }
    } catch (e) {
      _logger.w('Failed to delete temporary export file', e);
    }
  }
}
