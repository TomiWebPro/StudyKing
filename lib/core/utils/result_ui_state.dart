import 'package:studyking/core/errors/result.dart';

/// The UI states a repository [Result] maps to.
///
/// Every screen that reads data has to distinguish four outcomes:
/// still loading, failed, succeeded with nothing to show, and succeeded
/// with data. Collapsing a failure into "empty" tells the user their data
/// does not exist, so this mapping keeps failure and empty apart and is
/// meant to be consumed instead of hand-checking `.data ?? []`.
sealed class ResultUiState<T> {
  const ResultUiState();

  /// Maps [result] to its UI state.
  ///
  /// A null [result] means the read has not completed yet (loading).
  /// [isEmpty] decides when a successful payload is a genuine empty state;
  /// without it every non-null payload counts as data.
  static ResultUiState<T> from<T>(
    Result<T>? result, {
    bool Function(T data)? isEmpty,
  }) {
    if (result == null) return const ResultLoading();
    if (result.isFailure) return ResultFailure(result.error);
    final data = result.data;
    if (data == null) return const ResultEmpty();
    if (isEmpty != null && isEmpty(data)) return const ResultEmpty();
    return ResultData(data);
  }
}

/// The read has not completed yet.
final class ResultLoading<T> extends ResultUiState<T> {
  const ResultLoading();
}

/// The read failed; [error] is the repository's message, if any.
final class ResultFailure<T> extends ResultUiState<T> {
  final String? error;

  const ResultFailure(this.error);
}

/// The read succeeded but there is genuinely nothing to show.
final class ResultEmpty<T> extends ResultUiState<T> {
  const ResultEmpty();
}

/// The read succeeded with [data].
final class ResultData<T> extends ResultUiState<T> {
  final T data;

  const ResultData(this.data);
}
