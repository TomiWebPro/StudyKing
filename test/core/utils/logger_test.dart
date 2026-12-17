import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/logger.dart';

void main() {
  group('Logger', () {
    late Logger logger;

    setUp(() {
      logger = const Logger('TestTag');
    });

    test('has correct tag', () {
      expect(logger.tag, equals('TestTag'));
    });

    test('debug logging defaults to the build mode (#1378)', () {
      // Runs first: no setVerbose call has changed the default yet. Debug
      // logs must be on in debug builds and off in release builds.
      expect(Logger.shouldLog(LogLevel.debug), kDebugMode);
    });

    test('setVerbose changes verbose state', () {
      Logger.setVerbose(true);
      expect(Logger.shouldLog(LogLevel.debug), isTrue);
      expect(Logger.shouldLog(LogLevel.info), isTrue);
      expect(Logger.shouldLog(LogLevel.warn), isTrue);
      expect(Logger.shouldLog(LogLevel.error), isTrue);

      Logger.setVerbose(false);
      expect(Logger.shouldLog(LogLevel.debug), isFalse);
      expect(Logger.shouldLog(LogLevel.info), isTrue);
    });

    test('error and warn always log regardless of verbose', () {
      Logger.setVerbose(false);
      expect(Logger.shouldLog(LogLevel.error), isTrue);
      expect(Logger.shouldLog(LogLevel.warn), isTrue);
    });

    test('debug only logs when verbose; info and warn always log', () {
      Logger.setVerbose(false);
      expect(Logger.shouldLog(LogLevel.debug), isFalse);
      expect(Logger.shouldLog(LogLevel.info), isTrue);

      Logger.setVerbose(true);
      expect(Logger.shouldLog(LogLevel.debug), isTrue);
      expect(Logger.shouldLog(LogLevel.info), isTrue);
    });

    test('log methods do not throw', () {
      Logger.setVerbose(false);
      logger.d('debug message');
      logger.i('info message');
      logger.w('warn message');
      logger.e('error message');
      logger.w('warn with error', Exception('test error'));
      logger.e('error with stack', Exception('test'), StackTrace.current);
    });

    test('log methods do not throw when verbose', () {
      Logger.setVerbose(true);
      logger.d('debug message');
      logger.i('info message');
    });
  });
}
