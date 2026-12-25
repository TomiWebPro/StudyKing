import 'package:studyking/core/utils/logger.dart';

/// Shared init gate for services that are handed out through synchronous
/// providers before their box-backed initialization completes (#2282,
/// architect-marker: init-window-hand-rolled-per-service).
///
/// One implementation instead of a copy per service:
/// - [initOnce] is idempotent: concurrent and later calls share the first
///   in-flight future, so a box is never reloaded over newer in-memory state.
/// - A throwing init body is logged through [initLogger] and recorded in
///   [initFailed]; [ready] completes normally, so fire-and-forget callers
///   never produce an unhandled async error.
/// - [ready] lets persistence chains serialize behind the in-flight init.
///
/// The gate deliberately owns no merge policy: how a box load combines with
/// state created during the init window (merge by id, defer writes, ...)
/// stays documented and tested in each service.
mixin InitGate {
  Future<void>? _initFuture;
  bool _initFailed = false;

  /// Logger used to report init failures; each service keeps its own
  /// `static final Logger`.
  Logger get initLogger;

  /// Short service name used in log messages, e.g. `LlmTaskManager`.
  String get initLabel;

  /// Message logged when the init body throws; services may override it to
  /// describe what is lost (e.g. persistence disabled).
  String get initFailureMessage =>
      '$initLabel init failed; continuing with in-memory state only (#2282)';

  /// Whether [initOnce] has been called. The gate never retries, so once
  /// [ready] completes the attempt is final.
  bool get initStarted => _initFuture != null;

  /// Whether the single init attempt failed; saves can then explain why they
  /// are no-ops instead of dropping data silently.
  bool get initFailed => _initFailed;

  /// Completes once the in-flight [initOnce] (if any) has finished.
  Future<void> get ready => _initFuture ?? Future<void>.value();

  /// Runs [doInit] at most once: concurrent and later calls share the first
  /// future. A throwing [doInit] is logged and recorded in [initFailed]
  /// instead of completing [ready] with an error.
  Future<void> initOnce(Future<void> Function() doInit) =>
      _initFuture ??= _runInit(doInit);

  /// Clears a failed attempt so the next [initOnce] runs again.
  ///
  /// The gate itself never retries implicitly; a service whose init can
  /// recover once an external dependency becomes available (e.g. Hive being
  /// opened later) calls this from its own init entry point before retrying
  /// (issue #2400). No-op semantics: after this, [initStarted] is false and
  /// [initFailed] reports the outcome of the next attempt only.
  void resetInitForRetry() {
    _initFuture = null;
    _initFailed = false;
  }

  Future<void> _runInit(Future<void> Function() doInit) async {
    try {
      await doInit();
    } catch (e, stackTrace) {
      _initFailed = true;
      initLogger.w(initFailureMessage, e, stackTrace);
    }
  }
}
