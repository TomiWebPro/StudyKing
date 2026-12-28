import 'dart:async' show TimeoutException;

import '../utils/logger.dart';
import 'data_failure.dart';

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

  /// The file is a valid document but its content is encrypted (e.g. a
  /// password-protected PDF), so it cannot be read without a password.
  encryptedFile,

  /// The file was read fine but contains no extractable text (e.g. a
  /// scanned/image-only PDF without OCR).
  noTextFound,

  /// The peer sent more bytes than the caller's ceiling allows; the read was
  /// cut off and the body was never fully materialised (#3764).
  responseTooLarge,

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
  if (msg.contains('encrypted') || msg.contains('/Encrypt')) {
    return ResultErrorKind.encryptedFile;
  }
  if (msg.contains('no extractable text') ||
      msg.contains('no readable text') ||
      msg.contains('no_text_found')) {
    return ResultErrorKind.noTextFound;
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

  /// Legacy string failure, kept for callers that still build one.
  ///
  /// New data-layer code must return [failure] instead of an English
  /// literal; see [DataFailure].
  final String? error;

  /// Structured data-layer failure (code + params), localized only by the UI.
  final DataFailure? failure;

  /// Structured kind of this failure, when it was classified before
  /// localization. `null` for failures that carry only a raw message.
  final ResultErrorKind? errorKind;

  static final Logger _logger = const Logger('Result');

  const Result({this.data, this.error, this.failure, this.errorKind});

  factory Result.success(T data) = SuccessResult<T>;
  factory Result.failure(String? error, {ResultErrorKind? errorKind}) =
      FailureResult<T>;
  factory Result.dataFailure(
    DataFailure failure, {
    ResultErrorKind? errorKind,
  }) = DataFailureResult<T>;

  bool get isSuccess => this is SuccessResult<T>;
  bool get isFailure => !isSuccess;

  /// Legacy string view of the failure. For a structured failure this is the
  /// machine code, never English prose; UI must prefer [failure] and
  /// localize it. Technical detail stays in [DataFailure.technicalDetail].
  String get errorMessage => error ?? failure?.code.name ?? 'Unknown error';

  /// Re-wraps a failure from another [Result] without flattening its
  /// structure (a structured failure stays structured).
  static Result<T> propagate<T>(Result<Object?> source) {
    assert(source.isFailure, 'propagate() requires a failed Result');
    final failure = source.failure;
    if (failure != null) {
      return Result.dataFailure(failure, errorKind: source.errorKind);
    }
    return Result.failure(source.error, errorKind: source.errorKind);
  }

  S fold<S>(S Function(T data) onSuccess, S Function(String error) onFailure) {
    if (this is SuccessResult<T>) {
      return onSuccess(data as T);
    }
    return onFailure(errorMessage);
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
    return Result.propagate<S>(this);
  }

  static Future<Result<T>> capture<T>(
    Future<T> Function() block, {
    String? context,
  }) async {
    try {
      return Result.success(await block());
    } catch (e) {
      if (context != null) {
        _logger.w('capture failed ($context): $e');
      }
      return Result.dataFailure(
        DataFailure(DataFailureCode.unknown, technicalDetail: e.toString()),
        errorKind: classifyResultError(e),
      );
    }
  }

  static Result<T> captureSync<T>(T Function() block, {String? context}) {
    try {
      return Result.success(block());
    } catch (e) {
      if (context != null) {
        _logger.w('capture sync failed ($context): $e');
      }
      return Result.dataFailure(
        DataFailure(DataFailureCode.unknown, technicalDetail: e.toString()),
        errorKind: classifyResultError(e),
      );
    }
  }
}

class SuccessResult<T> extends Result<T> {
  const SuccessResult(T data) : super(data: data);
}

class FailureResult<T> extends Result<T> {
  const FailureResult(String? error, {super.errorKind}) : super(error: error);
}

/// Resolves a repository read without collapsing its failure into a domain
/// value.
///
/// Reading [Result.data] directly makes a failed read indistinguishable from a
/// successful empty one (`null`, `[]`, `0`), which callers then report as
/// "not found" or "nothing to do". This helper keeps the outcomes apart:
///
/// - failure: the same error (and [errorKind]) is propagated, logged with
///   [context] when a [logger] is given;
/// - success without a value: [onMissing] is used, so a domain "not found" can
///   only come from a read that actually succeeded;
/// - success with a value: the value is returned.
///
/// Because a successful read of a nullable payload is treated as missing, only
/// use this for reads whose [data] is optional by nature (a lookup by id), not
/// for reads where a null payload is a legitimate value.
extension ResultReadX<T> on Result<T> {
  Result<T> resolveRead({
    required String Function() onMissing,
    Logger? logger,
    String? context,
  }) {
    if (this is FailureResult<T>) {
      final message = error ?? 'Unknown error';
      logger?.w(context ?? 'Repository read failed', message);
      return Result.failure(message, errorKind: errorKind);
    }
    final value = data;
    if (value == null) {
      return Result.failure(onMissing());
    }
    return Result.success(value);
  }

  /// Requires a successful read, propagating a failure as an error.
  ///
  /// This is the provider-boundary companion to [resolveRead]: instead of
  /// mapping a failure onto a domain fallback, it throws a [ResultReadError]
  /// so Riverpod exposes the failure as `AsyncError` and the UI can render a
  /// retry state instead of an empty one. The thrown error keeps [errorKind]
  /// for downstream classification, and the failure is logged with [context]
  /// when a [logger] is given.
  ///
  /// A successful read returns [Result.data] as-is, including a legitimate
  /// `null` when `T` is nullable.
  T requireData({Logger? logger, String? context}) {
    if (this is FailureResult<T>) {
      final message = error ?? 'Unknown error';
      logger?.w(context ?? 'Repository read failed', message);
      throw ResultReadError(message, errorKind: errorKind);
    }
    return data as T;
  }
}

/// The error thrown by [ResultReadX.requireData] for a failed read.
///
/// Extends [StateError] so existing error classification keeps treating a
/// failed storage read as a database error, while [errorKind] stays available
/// for retry logic instead of being flattened into the message.
class ResultReadError extends StateError {
  ResultReadError(super.message, {this.errorKind});

  /// Structured kind of the underlying failure, when it was classified.
  final ResultErrorKind? errorKind;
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

/// A failure carrying a structured [DataFailure] instead of English prose.
class DataFailureResult<T> extends Result<T> {
  const DataFailureResult(DataFailure failure, {super.errorKind})
    : super(failure: failure);
}
