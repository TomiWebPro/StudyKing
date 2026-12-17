import 'dart:async' show TimeoutException;

import '../utils/logger.dart';

/// Structured classification of a failure, decided from the raw (pre-
/// localization) error. Carried on [Result] so downstream retry logic never
/// has to substring-match localized display strings (#1099): the English
/// rate-limited message ("You've been rate-limited...") and the Spanish
/// timeout message ("El servicio de IA superó el tiempo de espera...")
/// match none of the raw markers, yet must still classify as transient.
enum ResultErrorKind {
  rateLimited,
  timeout,
  network,
  auth,
  modelNotFound,
  malformedResponse,
  unreadableFile,
  /// A value was well-formed but outside the range the writer accepts.
  invalidValue,
  unknown,
}

extension ResultErrorKindX on ResultErrorKind {
  /// Whether a failure of this kind is worth an automatic retry.
  bool get isTransient =>
      this == ResultErrorKind.rateLimited ||
      this == ResultErrorKind.timeout ||
      this == ResultErrorKind.network;
}

/// Classifies a raw (non-localized) error into a [ResultErrorKind] from its
/// type and technical message. This is the single place raw markers are
/// inspected; callers must pass the raw error, never a localized display
/// string.
ResultErrorKind classifyResultError(Object? error) {
  if (error is ResultErrorKind) return error;
  if (error is TimeoutException) return ResultErrorKind.timeout;
  final msg = error?.toString() ?? '';
  final typeName = error.runtimeType.toString();
  if (msg.contains('TimeoutException') ||
      msg.contains('timed out') ||
      msg.contains('timeout') ||
      msg.contains('ETIMEDOUT') ||
      msg.contains('etimedout')) {
    return ResultErrorKind.timeout;
  }
  if (msg.contains('429') ||
      msg.contains('rate limit') ||
      msg.contains('rate-limited') ||
      msg.contains('Too many requests') ||
      msg.contains('too many requests')) {
    return ResultErrorKind.rateLimited;
  }
  if (typeName.contains('SocketException') ||
      msg.contains('SocketException') ||
      msg.contains('Failed host lookup') ||
      msg.contains('ECONNREFUSED') ||
      msg.contains('econnrefused')) {
    return ResultErrorKind.network;
  }
  if (msg.contains('401') || msg.contains('API key') || msg.contains('auth')) {
    return ResultErrorKind.auth;
  }
  if (msg.contains('404') ||
      msg.contains('not found') ||
      msg.contains('Model not found')) {
    return ResultErrorKind.modelNotFound;
  }
  if (msg.contains('FormatException') ||
      msg.contains('JSON') ||
      msg.contains('parse')) {
    return ResultErrorKind.malformedResponse;
  }
  if (msg.contains('pdf') || msg.contains('Could not read')) {
    return ResultErrorKind.unreadableFile;
  }
  return ResultErrorKind.unknown;
}

sealed class Result<T> {
  /// Success payload, or null for a failure.
  ///
  /// Reading this without first handling [isFailure] silently turns a failed
  /// read into an empty/default value. Prefer [when] (or [fold]) when the
  /// failure has no meaningful fallback.
  final T? data;
  final String? error;

  /// Structured kind of this failure, when it was classified before
  /// localization. `null` for failures that carry only a raw message.
  final ResultErrorKind? errorKind;

  static final Logger _logger = const Logger('Result');

  const Result({this.data, this.error, this.errorKind});

  factory Result.success(T data) = SuccessResult<T>;
  factory Result.failure(String? error, {ResultErrorKind? errorKind}) =
      FailureResult<T>;

  bool get isSuccess => this is SuccessResult<T>;
  bool get isFailure => this is FailureResult<T>;

  S fold<S>(S Function(T data) onSuccess, S Function(String error) onFailure) {
    if (this is SuccessResult<T>) {
      return onSuccess(data as T);
    }
    return onFailure(error ?? 'Unknown error');
  }

  /// Handles both outcomes explicitly.
  ///
  /// Unlike reading [data] directly, both branches are required, so a failure
  /// can never be dropped on the floor and mistaken for an empty success.
  R when<R>({
    required R Function(T data) success,
    required R Function(String error) failure,
  }) {
    if (this is SuccessResult<T>) {
      return success(data as T);
    }
    return failure(error ?? 'Unknown error');
  }

  Result<S> map<S>(S Function(T data) transform) {
    if (this is SuccessResult<T>) {
      return Result.success(transform(data as T));
    }
    return Result.failure(error, errorKind: errorKind);
  }

  static Future<Result<T>> capture<T>(Future<T> Function() block, {String? context}) async {
    try {
      return Result.success(await block());
    } catch (e) {
      if (context != null) {
        _logger.w('capture failed ($context): $e');
      }
      return Result.failure(e.toString(), errorKind: classifyResultError(e));
    }
  }

  static Result<T> captureSync<T>(T Function() block, {String? context}) {
    try {
      return Result.success(block());
    } catch (e) {
      if (context != null) {
        _logger.w('capture sync failed ($context): $e');
      }
      return Result.failure(e.toString(), errorKind: classifyResultError(e));
    }
  }
}

class SuccessResult<T> extends Result<T> {
  const SuccessResult(T data) : super(data: data);
}

class FailureResult<T> extends Result<T> {
  const FailureResult(String? error, {super.errorKind})
      : super(error: error);
}

/// A read that succeeded overall but could not decode every record.
///
/// A plain [Result.success] cannot distinguish "no data" from "some records
/// were unreadable and got skipped". [failedKeys] carries the identity of the
/// records that were dropped, so callers can decide whether [data] is
/// trustworthy instead of silently treating a partial read as complete.
class PartialResult<T> {
  const PartialResult(this.data, {this.failedKeys = const []});

  final T data;
  final List<String> failedKeys;

  bool get isComplete => failedKeys.isEmpty;
  bool get isPartial => failedKeys.isNotEmpty;
}
