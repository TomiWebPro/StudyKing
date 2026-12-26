import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:studyking/core/errors/result.dart';

/// File-backed, size-bounded sink for [Logger] warn/error entries (#2285).
///
/// `debugPrint` output disappears on release builds, so failures from
/// background services (scheduler, sync, persistence) left no trail after
/// the fact. This sink appends each entry to `<directory>/<fileName>` and
/// rotates to a single `<fileName>.1` backup once [maxBytes] is exceeded,
/// keeping the on-disk footprint bounded at roughly `2 * maxBytes`.
class LogFileSink {
  LogFileSink({
    required this.directory,
    this.fileName = defaultFileName,
    this.maxBytes = defaultMaxBytes,
  }) : assert(maxBytes > 0, 'maxBytes must be positive');

  static const String defaultFileName = 'studyking.log';
  static const int defaultMaxBytes = 256 * 1024;

  final Directory directory;
  final String fileName;
  final int maxBytes;

  File get currentFile => File('${directory.path}/$fileName');
  File get rotatedFile => File('${directory.path}/$fileName.1');

  /// Appends [line] as one entry, rotating first when the current file is
  /// full. Never throws: a logging failure must not take the app down.
  Result<void> write(String line) {
    try {
      directory.createSync(recursive: true);
      final entry = '${line.trimRight()}\n';
      final entryBytes = utf8.encode(entry).length;
      if (currentFile.existsSync() &&
          currentFile.lengthSync() + entryBytes > maxBytes) {
        _rotate();
      }
      currentFile.writeAsStringSync(entry, mode: FileMode.append, flush: true);
      return Result.success(null);
    } catch (e, stackTrace) {
      // A logging sink must never throw into its caller; surface the
      // failure on the console when one is available.
      debugPrint('[LogFileSink] Failed to persist log entry: $e\n$stackTrace');
      return Result.failure('Failed to persist log entry: $e');
    }
  }

  /// All persisted entries, oldest first (rotated backup, then current).
  Result<List<String>> readAll() {
    try {
      final entries = <String>[];
      for (final file in [rotatedFile, currentFile]) {
        if (!file.existsSync()) continue;
        entries.addAll(
          file
              .readAsLinesSync()
              .where((line) => line.trim().isNotEmpty),
        );
      }
      return Result.success(entries);
    } catch (e) {
      debugPrint('[LogFileSink] Failed to read log entries: $e');
      return Result.failure('Failed to read log entries: $e');
    }
  }

  /// Removes both the current file and its rotated backup.
  Result<void> clear() {
    try {
      if (currentFile.existsSync()) currentFile.deleteSync();
      if (rotatedFile.existsSync()) rotatedFile.deleteSync();
      return Result.success(null);
    } catch (e) {
      debugPrint('[LogFileSink] Failed to clear log entries: $e');
      return Result.failure('Failed to clear log entries: $e');
    }
  }

  void _rotate() {
    if (rotatedFile.existsSync()) rotatedFile.deleteSync();
    if (currentFile.existsSync()) currentFile.renameSync(rotatedFile.path);
  }
}
