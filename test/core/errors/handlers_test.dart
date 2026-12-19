import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/exceptions.dart';
import 'package:studyking/core/errors/handlers.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

class _SpyLogger extends Logger {
  final List<String> warnMessages = [];
  final List<String> errorMessages = [];

  _SpyLogger() : super('AppErrorHandler');

  @override
  void w(String message, [Object? error, StackTrace? stack]) {
    warnMessages.add(message);
  }

  @override
  void e(String message, [Object? error, StackTrace? stack]) {
    errorMessages.add(message);
  }
}

final _en = AppLocalizationsEn();

void main() {
  group('AppErrorHandler.getRetryText', () {
    test('returns "Retry Connection" for NetworkException', () {
      const exception = AppException(message: 'test', type: ExceptionType.network);
      expect(AppErrorHandler.getRetryText(exception, _en), equals('Retry Connection'));
    });

    test('returns "Retry After Wait" for ApiRateLimitException', () {
      const exception = AppException(message: 'test', type: ExceptionType.apiRateLimit);
      expect(AppErrorHandler.getRetryText(exception, _en), equals('Retry After Wait'));
    });

    test('returns "Try again" for ApiInternalServerError', () {
      const exception = AppException(message: 'test', type: ExceptionType.apiInternalServer);
      expect(AppErrorHandler.getRetryText(exception, _en), equals('Try again'));
    });

    test('returns "Retry" for other exception types', () {
      expect(AppErrorHandler.getRetryText(const AppException(message: 'test', type: ExceptionType.apiAuth), _en), equals('Retry'));
      expect(AppErrorHandler.getRetryText(const AppException(message: 'test', type: ExceptionType.database), _en), equals('Retry'));
      expect(AppErrorHandler.getRetryText(const AppException(message: 'test', type: ExceptionType.validation), _en), equals('Retry'));
      expect(AppErrorHandler.getRetryText(const AppException(message: 'test', type: ExceptionType.llm), _en), equals('Retry'));
      expect(AppErrorHandler.getRetryText(const AppException(message: 'test', type: ExceptionType.apiNotFound), _en), equals('Retry'));
      expect(AppErrorHandler.getRetryText(const AppException(message: 'test', type: ExceptionType.contentGeneration), _en), equals('Retry'));
      expect(AppErrorHandler.getRetryText(const AppException(message: 'test', type: ExceptionType.apiKeyMissing), _en), equals('Retry'));
      expect(AppErrorHandler.getRetryText(const AppException(message: 'test', type: ExceptionType.invalidApiKey), _en), equals('Retry'));
      expect(AppErrorHandler.getRetryText(const AppException(message: 'test', type: ExceptionType.pdfParse), _en), equals('Retry'));
    });
  });

  group('AppErrorHandler.convertToAppException', () {
    test('passes through existing AppException without conversion', () {
      const original = AppException(message: 'network error', type: ExceptionType.network);
      final result = AppErrorHandler.convertToAppException(original, _en);
      expect(result, same(original));
      expect(result.type, ExceptionType.network);
    });

    test('converts ConnectionFailedError to AppException(network)', () {
      final error = Exception('ConnectionFailedError: timeout');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.network);
    });

    test('converts SocketException to AppException(network)', () {
      final error = Exception('SocketException: connection refused');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.network);
    });

    test('converts error with Network keyword to AppException(network)', () {
      final error = Exception('Network timeout');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.network);
    });

    test('converts error with "401" to AppException(invalidApiKey)', () {
      final error = Exception('401 Unauthorized');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.invalidApiKey);
    });

    test('converts error with "unauthorized" to AppException(invalidApiKey)', () {
      final error = Exception('unauthorized access');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.invalidApiKey);
    });

    test('converts error with "invalid" keyword to AppException(invalidApiKey)', () {
      final error = Exception('invalid credentials');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.invalidApiKey);
    });

    test('converts error with "403" to AppException(apiAuth)', () {
      final error = Exception('403 Forbidden');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.apiAuth);
    });

    test('converts error with "forbidden" keyword to AppException(apiAuth)', () {
      final error = Exception('forbidden access');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.apiAuth);
    });

    test('converts error with "404" to AppException(apiNotFound)', () {
      final error = Exception('404 Not Found');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.apiNotFound);
    });

    test('converts error with "not found" to AppException(apiNotFound)', () {
      final error = Exception('resource not found');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.apiNotFound);
    });

    test('converts error with "500" to AppException(apiInternalServer)', () {
      final error = Exception('500 Internal Server Error');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.apiInternalServer);
    });

    test('converts error with "502" to AppException(apiInternalServer)', () {
      final error = Exception('502 Bad Gateway');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.apiInternalServer);
    });

    test('converts error with "503" to AppException(apiInternalServer)', () {
      final error = Exception('503 Service Unavailable');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.apiInternalServer);
    });

    test('converts FormatException to AppException(validation)', () {
      final error = const FormatException('Invalid data format');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.validation);
    });

    test('converts StateError to AppException(database)', () {
      final error = StateError('Bad state');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.database);
    });

    test('converts AssertionError to AppException(unknown), not database', () {
      final error = AssertionError('assertion failed');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.unknown);
    });

    test('converts unknown generic error to AppException(unknown)', () {
      final error = Exception('Some random error');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.unknown);
    });

    test('priority: Network keyword takes precedence over invalid keyword', () {
      final error = Exception('Network invalid request');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.network);
    });

    test('error with "501" maps to AppException(apiInternalServer) via 5xx range', () {
      final error = Exception('501 Not Implemented');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.apiInternalServer);
    });

    test('error with status 400 maps to default AppException(unknown)', () {
      final error = Exception('HTTP 400 Bad Request');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.unknown);
    });

    test('TypeError is converted to default AppException(unknown)', () {
      final error = TypeError();
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.type, ExceptionType.unknown);
    });
  });

  group('AppErrorHandler.convertToAppException - runtime type beats string match (#1066)', () {
    test('StateError with "not found" message maps to database, not apiNotFound', () {
      final result = AppErrorHandler.convertToAppException(StateError('Box not found'), _en);
      expect(result.type, ExceptionType.database);
    });

    test('FormatException with "invalid" message maps to validation, not invalidApiKey', () {
      final result = AppErrorHandler.convertToAppException(const FormatException('invalid json'), _en);
      expect(result.type, ExceptionType.validation);
      expect(result.message, equals('invalid json'));
    });

    test('FormatException with HTTP status in message still maps to validation', () {
      final result = AppErrorHandler.convertToAppException(const FormatException('401 unauthorized'), _en);
      expect(result.type, ExceptionType.validation);
    });

    test('StateError mimicking network/server keywords still maps to database', () {
      final result = AppErrorHandler.convertToAppException(
        StateError('SocketException: 500 Internal Server Error: network unreachable'),
        _en,
      );
      expect(result.type, ExceptionType.database);
    });

    test('AssertionError mimicking database keywords maps to unknown, not database', () {
      final result = AppErrorHandler.convertToAppException(AssertionError('database box not open'), _en);
      expect(result.type, ExceptionType.unknown);
    });

    test('TimeoutException maps to network by type', () {
      final result = AppErrorHandler.convertToAppException(TimeoutException('connection timed out'), _en);
      expect(result.type, ExceptionType.network);
    });

    test('plain Exception with "1500ms" maps to unknown, not apiInternalServer', () {
      final result = AppErrorHandler.convertToAppException(Exception('timeout after 1500ms'), _en);
      expect(result.type, ExceptionType.unknown);
    });

    test('plain Exception with lowercase "network" maps to network', () {
      final result = AppErrorHandler.convertToAppException(Exception('network unreachable'), _en);
      expect(result.type, ExceptionType.network);
    });

    test('plain Exception with word-bounded 503 still maps to apiInternalServer', () {
      final result = AppErrorHandler.convertToAppException(Exception('HTTP 503 Service Unavailable'), _en);
      expect(result.type, ExceptionType.apiInternalServer);
    });
  });

  group('AppErrorHandler.convertToAppException - edge cases', () {
    test('converts plain String to unknown AppException', () {
      final result = AppErrorHandler.convertToAppException('some plain error', _en);
      expect(result.type, ExceptionType.unknown);
      expect(result.originalError, equals('some plain error'));
    });

    test('preserves originalError in converted exceptions', () {
      final original = Exception('SocketException: timeout');
      final result = AppErrorHandler.convertToAppException(original, _en);
      expect(result.type, ExceptionType.network);
      expect(result.originalError, same(original));
    });

    test('converts int error to unknown AppException', () {
      final result = AppErrorHandler.convertToAppException(42, _en);
      expect(result.type, ExceptionType.unknown);
      expect(result.originalError, equals(42));
    });

    test('message matches exception type for network', () {
      final error = Exception('SocketException');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.message, equals('Unable to connect to the server. Please check your internet connection and try again.'));
    });

    test('message matches exception type for database', () {
      final error = StateError('Bad state');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.message, equals('A database error occurred. Please try again.'));
    });

    test('message matches exception type for validation', () {
      final error = const FormatException('Invalid input');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.message, equals('Invalid input'));
    });

    test('message matches exception type for unknown', () {
      final error = Exception('random error');
      final result = AppErrorHandler.convertToAppException(error, _en);
      expect(result.message, equals('An unexpected error occurred. Please try again.'));
    });
  });

  group('AppErrorHandler.logError (via logger spy)', () {
    test('logs handled error at warn level with correct tag and message', () {
      final spy = _SpyLogger();
      final originalLogger = AppErrorHandler.logger;
      AppErrorHandler.logger = spy;

      AppErrorHandler.logError(
        AppException(message: 'connection failed', type: ExceptionType.network),
        'TEST_OP',
      );

      AppErrorHandler.logger = originalLogger;

      expect(spy.warnMessages, isNotEmpty);
      expect(spy.warnMessages.first, contains('TEST_OP'));
      expect(spy.warnMessages.first, contains('connection failed'));
    });

    test('does not log handled errors at error level', () {
      final spy = _SpyLogger();
      final originalLogger = AppErrorHandler.logger;
      AppErrorHandler.logger = spy;

      AppErrorHandler.logError(
        AppException(message: 'connection failed', type: ExceptionType.network),
        'TEST_OP',
      );

      AppErrorHandler.logger = originalLogger;

      expect(spy.errorMessages, isEmpty);
    });

    test('logs correct context name for different operations', () {
      final spy = _SpyLogger();
      final originalLogger = AppErrorHandler.logger;
      AppErrorHandler.logger = spy;

      AppErrorHandler.logError(AppException(message: 'bad input', type: ExceptionType.validation), 'VALIDATION');

      AppErrorHandler.logger = originalLogger;

      expect(spy.warnMessages, isNotEmpty);
      expect(spy.warnMessages.first, contains('VALIDATION'));
    });
  });

  group('AppErrorHandler - null l10n fallbacks', () {
    test('convertToAppException uses English fallback for network errors', () {
      final error = Exception('SocketException: timeout');
      final result = AppErrorHandler.convertToAppException(error, null);
      expect(result.type, ExceptionType.network);
      expect(
        result.message,
        equals(
          'Unable to connect to the server. Please check your internet connection and try again.',
        ),
      );
    });

    test('convertToAppException uses English fallback for invalid API key errors', () {
      final error = Exception('401 unauthorized');
      final result = AppErrorHandler.convertToAppException(error, null);
      expect(result.type, ExceptionType.invalidApiKey);
      expect(
        result.message,
        equals('Invalid API key. Please check your credentials in Settings.'),
      );
    });

    test('convertToAppException uses English fallback for database errors', () {
      final error = StateError('Bad state: no element');
      final result = AppErrorHandler.convertToAppException(error, null);
      expect(result.type, ExceptionType.database);
      expect(
        result.message,
        equals('A database error occurred. Please try again.'),
      );
    });

    test('convertToAppException uses English fallback for unknown errors', () {
      final result = AppErrorHandler.convertToAppException(Exception('boom'), null);
      expect(result.type, ExceptionType.unknown);
      expect(
        result.message,
        equals('An unexpected error occurred. Please try again.'),
      );
    });

    test('getRetryText uses English fallbacks for every retry variant', () {
      expect(
        AppErrorHandler.getRetryText(
          const AppException(message: 't', type: ExceptionType.network),
          null,
        ),
        equals('Retry Connection'),
      );
      expect(
        AppErrorHandler.getRetryText(
          const AppException(message: 't', type: ExceptionType.apiRateLimit),
          null,
        ),
        equals('Retry After Wait'),
      );
      expect(
        AppErrorHandler.getRetryText(
          const AppException(message: 't', type: ExceptionType.apiInternalServer),
          null,
        ),
        equals('Try again'),
      );
      expect(
        AppErrorHandler.getRetryText(
          const AppException(message: 't', type: ExceptionType.unknown),
          null,
        ),
        equals('Retry'),
      );
    });
  });
}
