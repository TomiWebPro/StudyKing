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

  // #1182: one structured redactor at the Logger boundary. Every level must
  // scrub API key material before it reaches debugPrint, whatever shape the
  // payload has (nested JSON, escaped quotes, single quotes, query string).
  group('secret redaction at the Logger boundary (#1182)', () {
    const rawKey = 'sk-live-SENTINEL-0123456789abcdef';
    const redacted = '[REDACTED]';

    late Logger logger;
    late List<String> logs;

    setUp(() {
      logger = const Logger('RedactionTest');
      logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      addTearDown(() => debugPrint = originalDebugPrint);
      Logger.setVerbose(true);
      addTearDown(() => Logger.setVerbose(false));
    });

    void logAllLevels(String payload) {
      logger.d(payload);
      logger.i(payload);
      logger.w(payload);
      logger.e(payload);
    }

    test('nested JSON API keys are redacted at every level', () {
      logAllLevels('{"request":{"headers":{"API_KEY":"$rawKey"}},"model":"m1"}');

      expect(logs, hasLength(4));
      expect(logs.join('\n'), isNot(contains(rawKey)));
      expect(logs.join('\n'), contains(redacted));
      expect(logs.join('\n'), contains('m1'));
    });

    test('escaped quotes in JSON and in plain text are fully redacted', () {
      logAllLevels('{"apiKey":"ab\\"cd$rawKey"}');
      logAllLevels('prefix "apiKey": "ab\\"cd$rawKey" suffix');

      expect(logs.join('\n'), isNot(contains(rawKey)));
      expect(logs.join('\n'), isNot(contains('cd$rawKey')));
    });

    test('single-quoted and query-string forms are redacted', () {
      logAllLevels("{'api_key': '$rawKey'}");
      logAllLevels('GET https://example.test/v1?api_key=$rawKey&model=m1');

      expect(logs.join('\n'), isNot(contains(rawKey)));
    });

    test('case variants are redacted', () {
      logAllLevels('{"Api-Key":"$rawKey"}');

      expect(logs.join('\n'), isNot(contains(rawKey)));
    });

    test('a malformed JSON payload with key material does not recurse', () {
      // Trailing comma: jsonDecode throws, so the redactor logs a debug line
      // from inside redaction. The boundary must not re-enter itself.
      logger.d('{"apiKey": "$rawKey",}');

      expect(logs.join('\n'), isNot(contains(rawKey)));
    });

    test('messages without key-like tokens are logged unchanged', () {
      logger.i('hello world');

      expect(logs.single, endsWith('hello world'));
    });

    // #4034: the cheap prefilter in Logger must know every shape the shared
    // pattern list in secret_redaction.dart scrubs. Each sample below matches
    // one credential prefix from that list; if a prefix is dropped from the
    // prefilter, Logger short-circuits before redaction and the raw value
    // reaches debugPrint unredacted, failing these tests.
    const syntheticSecrets = <String, String>{
      'sk-': 'sk-live-SENTINEL-0123456789abcdef',
      'AIza': 'AIzaSyA-SENTINEL-0123456789',
      'ghp_': 'ghp_SENTINEL0123456789',
      'github_pat_': 'github_pat_SENTINEL_0123456789',
      'AKIA': 'AKIASENTINEL0123456789',
      'xoxb-': 'xoxb-SENTINEL-0123456789',
    };

    for (final entry in syntheticSecrets.entries) {
      final prefix = entry.key;
      final secret = entry.value;

      test('$prefix credential is redacted at i and w', () {
        logger.i('info payload $secret');
        logger.w('warn payload $secret');

        expect(logs, hasLength(2));
        for (final line in logs) {
          expect(line, contains(redacted));
          expect(line, isNot(contains(secret)));
        }
      });

      test('$prefix credential is redacted in warn error and stack', () {
        logger.w(
          'warn payload $secret',
          Exception('boom $secret'),
          StackTrace.fromString('explicit-trace $secret'),
        );

        expect(logs, hasLength(1));
        final line = logs.single;
        expect(line, contains('Error:'));
        expect(line, contains('Stack:'));
        expect(line, isNot(contains(secret)));
        // One marker for the message, one for the exception, one for the
        // explicit stack.
        expect(redacted.allMatches(line), hasLength(3));
      });
    }

    test('ordinary bearer prose survives unchanged', () {
      logger.i('the bearer of bad news arrived');
      logger.w('the bearer of bad news', Exception('boom'));

      expect(logs, hasLength(2));
      expect(logs.first, endsWith('the bearer of bad news arrived'));
      expect(logs.last, contains('the bearer of bad news'));
    });
  });
}
