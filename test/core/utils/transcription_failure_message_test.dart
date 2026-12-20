import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/utils/transcription_failure_message.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final es = lookupAppLocalizations(const Locale('es'));

  String message(
    TranscriptionErrorCode code, {
    Map<String, Object?> params = const {},
    AppLocalizations? l10n,
  }) => transcriptionFailureMessage(
    TranscriptionFailure(code, params: params),
    l10n,
  );

  group('transcriptionFailureMessage', () {
    test('unavailable services point at Settings', () {
      for (final code in [
        TranscriptionErrorCode.asrNotConfigured,
        TranscriptionErrorCode.llmNotConfigured,
        TranscriptionErrorCode.modelNotConfigured,
      ]) {
        expect(message(code, l10n: en), en.transcriptionUnavailable);
      }
    });

    test('unreadable files are reported as such', () {
      for (final code in [
        TranscriptionErrorCode.audioFileNotFound,
        TranscriptionErrorCode.fileNotFound,
      ]) {
        expect(message(code, l10n: en), en.transcriptionFileUnreadable);
      }
    });

    test('video failures report the missing transcript', () {
      for (final code in [
        TranscriptionErrorCode.youtubeNoCaptions,
        TranscriptionErrorCode.youtubeFetchFailed,
      ]) {
        expect(message(code, l10n: en), en.transcriptionVideoUnavailable);
      }
    });

    test('empty results report no speech', () {
      for (final code in [
        TranscriptionErrorCode.emptyResult,
        TranscriptionErrorCode.chunkedAsrEmpty,
      ]) {
        expect(message(code, l10n: en), en.transcriptionNoSpeech);
      }
    });

    test('chunker failures report the unsupported format', () {
      expect(
        message(TranscriptionErrorCode.audioChunkFailed, l10n: en),
        en.transcriptionUnsupportedFormat,
      );
    });

    test('LLM media format failures report the unsupported format', () {
      expect(
        message(
          TranscriptionErrorCode.llmMediaFormatUnsupported,
          params: const {'format': 'm4a'},
          l10n: en,
        ),
        en.transcriptionUnsupportedFormat,
      );
      expect(
        message(
          TranscriptionErrorCode.llmMediaFormatUnsupported,
          params: const {'format': 'm4a'},
          l10n: es,
        ),
        es.transcriptionUnsupportedFormat,
      );
    });

    test('service failures share one message', () {
      for (final code in [
        TranscriptionErrorCode.asrHttpError,
        TranscriptionErrorCode.asrException,
        TranscriptionErrorCode.llmFailed,
        TranscriptionErrorCode.extractorException,
        TranscriptionErrorCode.downloadFailed,
        TranscriptionErrorCode.chunkedAsrFailed,
        TranscriptionErrorCode.chunkedAsrPartial,
        TranscriptionErrorCode.chunkedAsrException,
      ]) {
        expect(message(code, l10n: en), en.transcriptionServiceFailed);
      }
    });

    test('size limits are formatted for the active locale', () {
      expect(
        message(
          TranscriptionErrorCode.fileTooLarge,
          params: const {'maxFileSizeBytes': 26214400},
          l10n: en,
        ),
        en.transcriptionFileTooLarge('25'),
      );
      expect(
        message(
          TranscriptionErrorCode.fileTooLarge,
          params: const {'maxFileSizeBytes': 26214400},
          l10n: es,
        ),
        es.transcriptionFileTooLarge('25'),
      );
      expect(
        message(
          TranscriptionErrorCode.downloadTooLarge,
          params: const {'maxDownloadBytes': 209715200},
          l10n: en,
        ),
        en.transcriptionDownloadTooLarge('200'),
      );
    });

    test('download timeouts are reported', () {
      expect(
        message(TranscriptionErrorCode.downloadTimeout, l10n: en),
        en.transcriptionDownloadTimeout,
      );
    });

    test('every code renders in every locale', () {
      for (final l10n in [en, es]) {
        for (final code in TranscriptionErrorCode.values) {
          expect(
            message(
              code,
              params: const {'maxFileSizeBytes': 1, 'maxDownloadBytes': 1},
              l10n: l10n,
            ),
            isNotEmpty,
            reason: '${code.name} in ${l10n.localeName}',
          );
        }
      }
    });

    test('every code renders an English fallback without localization', () {
      for (final code in TranscriptionErrorCode.values) {
        expect(message(code), isNotEmpty, reason: code.name);
      }
    });

    test('falls back to English when localization is unavailable', () {
      expect(
        message(TranscriptionErrorCode.chunkedAsrEmpty),
        'No speech was detected in the recording.',
      );
      expect(
        message(TranscriptionErrorCode.fileTooLarge),
        contains('too large'),
      );
      expect(
        message(TranscriptionErrorCode.downloadTooLarge),
        contains('download limit'),
      );
      expect(
        message(TranscriptionErrorCode.audioChunkFailed),
        contains('Unsupported audio format'),
      );
      expect(
        message(TranscriptionErrorCode.asrHttpError),
        'The transcription service failed. Try again later.',
      );
      expect(
        message(TranscriptionErrorCode.youtubeNoCaptions),
        'No transcript is available for this video.',
      );
      expect(
        message(TranscriptionErrorCode.asrNotConfigured),
        contains('Settings'),
      );
      expect(
        message(TranscriptionErrorCode.fileNotFound),
        'The audio file could not be read.',
      );
      expect(
        message(TranscriptionErrorCode.downloadTimeout),
        contains('Timed out'),
      );
    });
  });

  group('TranscriptionFailure identity', () {
    test('equals another failure with the same code and params', () {
      const failure = TranscriptionFailure(
        TranscriptionErrorCode.asrHttpError,
        params: {'statusCode': 429},
        technicalDetail: 'detail',
      );
      const same = TranscriptionFailure(
        TranscriptionErrorCode.asrHttpError,
        params: {'statusCode': 429},
      );

      expect(failure, same);
      expect(failure.hashCode, same.hashCode);
      expect(failure.debugDescription, contains('asrHttpError'));
      expect(failure.toString(), contains('TranscriptionFailure'));
      expect(
        const TranscriptionFailure(
          TranscriptionErrorCode.emptyResult,
        ).debugDescription,
        'emptyResult',
      );
    });

    test('differs when the code or a param differs', () {
      const failure = TranscriptionFailure(
        TranscriptionErrorCode.asrHttpError,
        params: {'statusCode': 429},
      );

      expect(
        failure,
        isNot(const TranscriptionFailure(TranscriptionErrorCode.asrException)),
      );
      expect(
        failure,
        isNot(
          const TranscriptionFailure(
            TranscriptionErrorCode.asrHttpError,
            params: {'statusCode': 500},
          ),
        ),
      );
      expect(
        failure,
        isNot(
          const TranscriptionFailure(
            TranscriptionErrorCode.asrHttpError,
            params: {'statusCode': 429, 'extra': 1},
          ),
        ),
      );
    });
  });
}
