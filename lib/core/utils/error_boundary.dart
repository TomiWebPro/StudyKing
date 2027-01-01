import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/scheduler.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Catches build-phase errors in [child] and swaps in a retryable fallback
/// while ancestors (e.g. the app shell navigation) keep working (#856).
///
/// Flutter offers no synchronous try/catch around a subtree's build: when a
/// descendant's `build` throws, the framework catches it at that element and
/// inflates `ErrorWidget.builder` in its place. [AppErrorWidgetBuilder]
/// therefore returns a widget that, on the next frame, notifies the nearest
/// ancestor [ErrorBoundary] so this boundary can replace the broken subtree
/// with its fallback. Retry remounts [child] under a fresh key so a fixed
/// subtree renders again.
class ErrorBoundary extends StatefulWidget {
  final Widget child;
  final Widget Function(FlutterErrorDetails details)? fallbackBuilder;

  const ErrorBoundary({super.key, required this.child, this.fallbackBuilder});

  @override
  State<ErrorBoundary> createState() => _ErrorBoundaryState();
}

class _ErrorBoundaryState extends State<ErrorBoundary> {
  static final Logger _logger = const Logger('ErrorBoundary');
  FlutterErrorDetails? _error;
  int _retryEpoch = 0;

  /// Called (post-frame) by the error widget inflated for a failed
  /// descendant build.
  void _handleError(FlutterErrorDetails details) {
    if (!mounted || _error != null) return;
    _logger.w('Error caught by ErrorBoundary', details.exception, details.stack);
    setState(() => _error = details);
  }

  void _retry() {
    setState(() {
      _error = null;
      _retryEpoch++;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      if (widget.fallbackBuilder != null) {
        return widget.fallbackBuilder!(_error!);
      }
      return _AppErrorWidget(details: _error!, onRetry: _retry);
    }
    return KeyedSubtree(key: ValueKey(_retryEpoch), child: widget.child);
  }
}

class AppErrorWidgetBuilder {
  static final Logger _logger = const Logger('ErrorBoundary');

  static Widget build(FlutterErrorDetails details) {
    // Keep the full exception + stack in the log (#2284); the widget
    // itself only shows [sanitizedSummary].
    _logger.w(
      'Displaying error widget',
      details.exception,
      details.stack,
    );
    return _BoundaryErrorWidget(details: details);
  }

  /// One-line, length-capped summary of [exception] that is safe and
  /// short enough to show to the user (#2284). Only the first line is
  /// used, whitespace runs are collapsed, and the result is truncated
  /// so multi-line framework errors and stray secrets in later lines
  /// never reach the UI. The full exception/stack stays in the log.
  static String sanitizedSummary(Object? exception) {
    const unknown = 'Unknown error';
    if (exception == null) return unknown;
    final raw = exception.toString().trim();
    if (raw.isEmpty) return unknown;
    final collapsed =
        raw.split('\n').first.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (collapsed.isEmpty) return unknown;
    const maxLength = 120;
    if (collapsed.length <= maxLength) return collapsed;
    return '${collapsed.substring(0, maxLength - 1).trimRight()}…';
  }
}

/// Error widget installed via `ErrorWidget.builder`. Forwards the error to
/// the nearest ancestor [ErrorBoundary] (if any) on the next frame so the
/// boundary can show its retryable fallback; without a boundary ancestor it
/// renders the plain global error UI.
class _BoundaryErrorWidget extends StatefulWidget {
  final FlutterErrorDetails details;

  const _BoundaryErrorWidget({required this.details});

  @override
  State<_BoundaryErrorWidget> createState() => _BoundaryErrorWidgetState();
}

class _BoundaryErrorWidgetState extends State<_BoundaryErrorWidget> {
  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final boundary =
          context.findAncestorStateOfType<_ErrorBoundaryState>();
      boundary?._handleError(widget.details);
    });
  }

  @override
  Widget build(BuildContext context) {
    return _AppErrorWidget(details: widget.details);
  }
}

class _AppErrorWidget extends StatelessWidget {
  final FlutterErrorDetails details;
  final VoidCallback? onRetry;

  const _AppErrorWidget({required this.details, this.onRetry});

  /// Names the failure: the concrete exception in debug builds, where it
  /// is actionable; a generic localized message in release builds, where
  /// raw exception text could leak internals. Without localizations the
  /// English fallback is used (#1625).
  String _errorDescription(AppLocalizations? l10n) {
    final summary = AppErrorWidgetBuilder.sanitizedSummary(details.exception);
    if (l10n == null) return 'An unexpected error occurred: $summary';
    if (kDebugMode) return l10n.errorWithMessage(summary);
    return l10n.errorUnexpected;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // #2284: never render `errorWithMessage('')` ("Error: " with no
    // detail) — the description is a sanitized, non-empty summary.
    final theme = Theme.of(context);
    // This widget can be inflated above MaterialApp (#2702), where no
    // Directionality ancestor exists; Icon/Text assert in that case.
    // Preserve an ambient direction when present, otherwise fall back
    // to LTR so the last-resort error UI renders standalone.
    final textDirection =
        Directionality.maybeOf(context) ?? TextDirection.ltr;
    return Directionality(
      textDirection: textDirection,
      child: Material(
        color: theme.colorScheme.surface,
        child: Center(
          // Scrollable so large text on short viewports overflows into
          // a scroll instead of painting RenderFlex overflow (#2675),
          // matching ErrorRetryWidget.
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 64,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(height: 16),
                Text(
                  l10n?.somethingWentWrong ?? 'Something went wrong',
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  _errorDescription(l10n),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                if (onRetry != null)
                  FilledButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh),
                    label: Text(l10n?.retry ?? 'Retry'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
