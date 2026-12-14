import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

/// Validates speech-to-text transcripts before they enter the tutor
/// conversation, so the duplex voice loop (mic → [ConversationManager])
/// stays honest: blank engine callbacks never become student messages,
/// overlong transcripts are bounded, and listening preconditions surface
/// as machine-readable codes the UI maps to user-visible messages.
///
/// Pure logic (no Flutter, no plugins) so it is unit-testable without
/// platform channels. All public methods return [Result] per AGENTS.md;
/// nothing here throws across UI callbacks.
class VoiceInputService {
  static final Logger _logger = const Logger('VoiceInputService');

  /// Upper bound for a single voice transcript sent as a tutor message.
  /// Conversational turns are short; beyond this the engine likely
  /// accumulated repeated partials, so truncate rather than spam the LLM.
  static const int maxTranscriptLength = 500;

  /// Cleans a raw STT transcript for sending as a tutor message.
  ///
  /// Returns `Result.success(cleaned)` with surrounding whitespace removed,
  /// truncated to [maxTranscriptLength] when overlong, or
  /// `Result.failure('empty')` when nothing speakable remains.
  Result<String> prepareTranscript(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) {
      _logger.w('Rejected empty voice transcript');
      return Result.failure('empty');
    }
    if (cleaned.length > maxTranscriptLength) {
      final truncated = cleaned.substring(0, maxTranscriptLength).trim();
      _logger.w(
        'Truncated overlong voice transcript (${cleaned.length} chars)',
      );
      if (truncated.isEmpty) {
        return Result.failure('empty');
      }
      return Result.success(truncated);
    }
    return Result.success(cleaned);
  }

  /// Checks whether mic listening may start, so the UI can show a
  /// user-visible message instead of silently doing nothing.
  ///
  /// - `isBusy`: a tutor turn is already streaming (`_isSending`).
  /// - `isListening`: the engine already reports listening.
  /// - `isAvailable`: speech recognition is available on this device.
  ///
  /// Returns `Result.success(null)` when listening may start, else
  /// `Result.failure` with one of `busy`, `already_listening`, `unavailable`.
  Result<void> canStartListening({
    required bool isAvailable,
    required bool isListening,
    required bool isBusy,
  }) {
    if (isBusy) {
      _logger.w('Voice input blocked: tutor turn in flight');
      return Result.failure('busy');
    }
    if (isListening) {
      _logger.w('Voice input start ignored: already listening');
      return Result.failure('already_listening');
    }
    if (!isAvailable) {
      _logger.w('Voice input unavailable on this device');
      return Result.failure('unavailable');
    }
    return Result.success(null);
  }
}
