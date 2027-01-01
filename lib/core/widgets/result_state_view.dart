import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/result_ui_state.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Renders the four [ResultUiState]s exhaustively, so a failed read can
/// never fall through to the empty state.
///
/// This is the shared replacement for `result.data ?? []` screens: pass the
/// repository [result], an [isEmpty] predicate for list payloads, an
/// [onRetry] callback and the data/empty builders.
class ResultStateView<T> extends StatelessWidget {
  final Result<T>? result;
  final bool Function(T data)? isEmpty;
  final Widget Function(T data) dataBuilder;
  final Widget Function() emptyBuilder;
  final Widget Function(String? error)? errorBuilder;
  final String? errorTitle;
  final VoidCallback? onRetry;
  final Widget Function()? loadingBuilder;

  const ResultStateView({
    super.key,
    required this.result,
    required this.dataBuilder,
    required this.emptyBuilder,
    this.isEmpty,
    this.errorBuilder,
    this.errorTitle,
    this.onRetry,
    this.loadingBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    switch (ResultUiState.from(result, isEmpty: isEmpty)) {
      case ResultLoading<T>():
        return loadingBuilder?.call() ?? const LoadingIndicator();
      case ResultFailure<T>(:final error):
        return errorBuilder?.call(error) ??
            ErrorRetryWidget(
              title: errorTitle ?? l10n?.somethingWentWrong,
              retryLabel: l10n?.retry,
              onRetry: onRetry,
            );
      case ResultEmpty<T>():
        return emptyBuilder();
      case ResultData<T>(:final data):
        return dataBuilder(data);
    }
  }
}
