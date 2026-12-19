import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/logger.dart';

void main() {
  group('Logger', () {
    late Logger logger;
    late List<String> logs;

    setUp(() {
      logger = const Logger('TestTag');
      logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      addTearDown(() => debugPrint = originalDebugPrint);
    });

    test('has correct tag', () {
      expect(logger.tag, equals('TestTag'));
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

    // #208: info is diagnostic chatter and must not print outside debug
    // builds (debugPrint does) unless verbose logging was explicitly enabled.
    test('info is suppressed outside debug mode unless verbose', () {
      Logger.setVerbose(false);
      Logger.setDebugMode(false);
      addTearDown(() {
        Logger.setDebugMode(kDebugMode);
        Logger.setVerbose(false);
      });

      expect(Logger.shouldLog(LogLevel.info), isFalse);
      expect(Logger.shouldLog(LogLevel.warn), isTrue);
      expect(Logger.shouldLog(LogLevel.error), isTrue);

      logger.i('hidden in release');
      expect(logs, isEmpty);

      Logger.setVerbose(true);
      expect(Logger.shouldLog(LogLevel.info), isTrue);
      logger.i('visible when verbose');
      expect(logs.single, contains('visible when verbose'));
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

    // #1283: a caught exception logged as `logger.w('msg', e)` must not lose
    // the stack trace just because the caller did not pass one.
    test('warn with error but no stack falls back to the current stack', () {
      logger.w('warn with error', Exception('boom'));

      expect(logs, hasLength(1));
      expect(logs.single, contains('Error: Exception: boom'));
      expect(logs.single, contains('Stack:'));
    });

    test('error with an explicit stack keeps that stack', () {
      final trace = StackTrace.fromString('explicit-trace-marker');

      logger.e('error with stack', Exception('boom'), trace);

      expect(logs, hasLength(1));
      expect(logs.single, contains('Error: Exception: boom'));
      expect(logs.single, contains('Stack: explicit-trace-marker'));
    });

    test('logging without an error does not print a stack', () {
      logger.w('plain warning');

      expect(logs, hasLength(1));
      expect(logs.single, isNot(contains('Stack:')));
    });
  });
}
