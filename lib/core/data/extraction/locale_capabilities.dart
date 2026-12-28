import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Single source of truth for locale -> on-device engine capabilities
/// (ML Kit OCR script, Whisper ASR language).
///
/// Engines must not carry their own capability defaults: every construction
/// site resolves what the current locale supports here, so supporting a new
/// language is one mapping instead of a per-engine fix. Unknown or
/// unsupported locales fall back to Latin script / English - the baseline
/// every engine understands - rather than guessing.

/// Primary language subtag of [localeName]: `'zh_CN'`, `'zh-Hans-CN'` and
/// `'ZH'` all yield `'zh'`. Returns `'en'` when no language can be parsed.
String primaryLanguageSubtag(String localeName) {
  final normalized = localeName.normalized;
  if (normalized.isEmpty) return 'en';
  return normalized.split(RegExp(r'[_-]')).first;
}

/// ML Kit text-recognition script for [localeName].
///
/// Maps the language subtag onto the script models the plugin ships; every
/// unmapped language keeps the Latin default so OCR still runs rather than
/// failing on an unknown locale.
TextRecognitionScript ocrScriptForLocale(String localeName) {
  switch (primaryLanguageSubtag(localeName)) {
    case 'zh':
      return TextRecognitionScript.chinese;
    case 'ja':
      return TextRecognitionScript.japanese;
    case 'ko':
      return TextRecognitionScript.korean;
    case 'hi':
    case 'mr':
    case 'ne':
      return TextRecognitionScript.devanagiri;
    default:
      return TextRecognitionScript.latin;
  }
}

/// ASR (Whisper) language hint for [localeName], or `'en'` for unknown
/// locales. Kept beside [ocrScriptForLocale] so OCR and ASR agree on one
/// locale parsing.
String asrLanguageForLocale(String localeName) =>
    primaryLanguageSubtag(localeName);
