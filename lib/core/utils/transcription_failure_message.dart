import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Renders a structured [TranscriptionFailure] as user-facing text.
///
/// The extraction layer only returns codes and parameters; this is the
/// boundary where they become a message. Every string goes through [l10n]
/// (with an English fallback when localization is not available yet), and
/// sizes use the active locale so comma-decimal languages read `25,0`.
String transcriptionFailureMessage(
  TranscriptionFailure failure,
  AppLocalizations? l10n,
) {
  final localeName = l10n?.localeName ?? 'en';
  String megabytes(Object? bytes) => formatDecimal(
    ((bytes as int?) ?? 0) / (1024 * 1024),
    localeName,
    maxFractionDigits: 1,
  );

  return switch (failure.code) {
    TranscriptionErrorCode.asrNotConfigured ||
    TranscriptionErrorCode.llmNotConfigured ||
    TranscriptionErrorCode.modelNotConfigured =>
      l10n?.transcriptionUnavailable ??
          'Transcription is not available. Configure a speech-recognition '
              'or AI model in Settings.',
    TranscriptionErrorCode.audioFileNotFound ||
    TranscriptionErrorCode.fileNotFound =>
      l10n?.transcriptionFileUnreadable ?? 'The audio file could not be read.',
    TranscriptionErrorCode.youtubeNoCaptions ||
    TranscriptionErrorCode.youtubeFetchFailed =>
      l10n?.transcriptionVideoUnavailable ??
          'No transcript is available for this video.',
    TranscriptionErrorCode.emptyResult ||
    TranscriptionErrorCode.chunkedAsrEmpty =>
      l10n?.transcriptionNoSpeech ?? 'No speech was detected in the recording.',
    TranscriptionErrorCode.audioChunkFailed ||
    TranscriptionErrorCode.llmMediaFormatUnsupported =>
      l10n?.transcriptionUnsupportedFormat ??
          'Unsupported audio format. Convert the recording to MP3 or WAV, '
              'or split it into shorter segments.',
    TranscriptionErrorCode.fileTooLarge =>
      l10n?.transcriptionFileTooLarge(
            megabytes(failure.params['maxFileSizeBytes']),
          ) ??
          'The audio file is too large to transcribe safely. Split the '
              'recording into shorter segments or configure an ASR key in '
              'Settings.',
    TranscriptionErrorCode.downloadTooLarge =>
      l10n?.transcriptionDownloadTooLarge(
            megabytes(failure.params['maxDownloadBytes']),
          ) ??
          'The audio URL is larger than the download limit. Download a '
              'shorter segment or import the file locally.',
    TranscriptionErrorCode.downloadTimeout =>
      l10n?.transcriptionDownloadTimeout ??
          'Timed out downloading the audio. Try again, or download the file '
              'locally and import it.',
    TranscriptionErrorCode.asrHttpError ||
    TranscriptionErrorCode.asrException ||
    TranscriptionErrorCode.llmFailed ||
    TranscriptionErrorCode.extractorException ||
    TranscriptionErrorCode.downloadFailed ||
    TranscriptionErrorCode.chunkedAsrFailed ||
    TranscriptionErrorCode.chunkedAsrPartial ||
    TranscriptionErrorCode.chunkedAsrException =>
      l10n?.transcriptionServiceFailed ??
          'The transcription service failed. Try again later.',
  };
}
