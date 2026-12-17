import 'package:flutter/foundation.dart';

import 'log_file_sink.dart';

enum LogLevel { debug, info, warn, error }

class Logger {
  final String tag;

  const Logger(this.tag);

  void d(String message) => _log(LogLevel.debug, message);
  void i(String message) => _log(LogLevel.info, message);
  void w(String message, [Object? error, StackTrace? stack]) => _log(LogLevel.warn, message, error, stack);
  void e(String message, [Object? error, StackTrace? stack]) => _log(LogLevel.error, message, error, stack);

  static LogFileSink? _persistentSink;

  /// Installs the persistent sink that keeps warn/error entries across app
  /// restarts (#2285). Pass `null` to clear it (e.g. in tests).
  static void configurePersistentSink(LogFileSink? sink) => _persistentSink = sink;

  @visibleForTesting
  static LogFileSink? get persistentSink => _persistentSink;

  void _log(LogLevel level, String message, [Object? error, StackTrace? stack]) {
    if (!shouldLog(level)) return;
    final prefix = _prefix(level);
    final ts = DateTime.now().toIso8601String();
    final buffer = StringBuffer('[$ts][$prefix][$tag] $message');
    if (error != null) {
      buffer.write('\nError: $error');
      if (stack != null) {
        buffer.write('\nStack: $stack');
      }
    }
    final output = buffer.toString();
    // Warn/error survive a restart through the persistent sink; the
    // console keeps every level in debug builds.
    if (level == LogLevel.warn || level == LogLevel.error) {
      _persistentSink?.write(output);
    }
    if (kDebugMode) {
      debugPrint(output);
    }
  }

  String _prefix(LogLevel level) {
    switch (level) {
      case LogLevel.debug: return 'D';
      case LogLevel.info:  return 'I';
      case LogLevel.warn:  return 'W';
      case LogLevel.error: return 'E';
    }
  }

  static bool _verbose = false;

  static void setVerbose(bool v) => _verbose = v;

  static bool shouldLog(LogLevel level) {
    if (level == LogLevel.error) return true;
    if (level == LogLevel.warn) return true;
    if (level == LogLevel.info) return true;
    return _verbose;
  }
}
