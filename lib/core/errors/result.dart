import '../utils/logger.dart';
import 'data_failure.dart';

sealed class Result<T> {
  final T? data;

  /// Legacy string failure, kept for callers that still build one.
  ///
  /// New data-layer code must return [failure] instead of an English
  /// literal; see [DataFailure].
  final String? error;

  /// Structured data-layer failure (code + params), localized only by the UI.
  final DataFailure? failure;

  static final Logger _logger = const Logger('Result');

  const Result({this.data, this.error, this.failure});

  factory Result.success(T data) = SuccessResult<T>;
  factory Result.failure(String? error) = FailureResult<T>;
  factory Result.dataFailure(DataFailure failure) = DataFailureResult<T>;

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
    if (failure != null) return Result.dataFailure(failure);
    return Result.failure(source.error);
  }

  S fold<S>(S Function(T data) onSuccess, S Function(String error) onFailure) {
    if (this is SuccessResult<T>) {
      return onSuccess(data as T);
    }
    return onFailure(errorMessage);
  }

  Result<S> map<S>(S Function(T data) transform) {
    if (this is SuccessResult<T>) {
      return Result.success(transform(data as T));
    }
    return Result.propagate<S>(this);
  }

  static Future<Result<T>> capture<T>(Future<T> Function() block, {String? context}) async {
    try {
      return Result.success(await block());
    } catch (e) {
      if (context != null) {
        _logger.w('capture failed ($context): $e');
      }
      return Result.dataFailure(
        DataFailure(DataFailureCode.unknown, technicalDetail: e.toString()),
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
      );
    }
  }
}

class SuccessResult<T> extends Result<T> {
  const SuccessResult(T data) : super(data: data);
}

class FailureResult<T> extends Result<T> {
  const FailureResult(String? error) : super(error: error);
}

/// A failure carrying a structured [DataFailure] instead of English prose.
class DataFailureResult<T> extends Result<T> {
  const DataFailureResult(DataFailure failure) : super(failure: failure);
}
