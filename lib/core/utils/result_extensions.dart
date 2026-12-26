import '../errors/result.dart';
import 'logger.dart';

/// Helpers for [Result] values consumed only for their side effect.
extension ResultVoidFutureX on Future<Result<void>> {
  /// Awaits this write and logs [message] with the failure through [logger]
  /// when it failed.
  ///
  /// A write whose [Result] is discarded cannot report failure; going through
  /// this helper keeps the call site one line while the failure is always
  /// logged instead of silently dropped (#547).
  Future<void> logFailure(Logger logger, String message) async {
    final result = await this;
    if (result.isFailure) {
      logger.w(message, result.error);
    }
  }
}
