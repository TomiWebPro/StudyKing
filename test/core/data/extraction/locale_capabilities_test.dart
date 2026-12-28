import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:studyking/core/data/extraction/locale_capabilities.dart';

void main() {
  group('primaryLanguageSubtag', () {
    test('extracts the language from every locale spelling', () {
      expect(primaryLanguageSubtag('en'), 'en');
      expect(primaryLanguageSubtag('zh_CN'), 'zh');
      expect(primaryLanguageSubtag('zh-Hans-CN'), 'zh');
      expect(primaryLanguageSubtag('PT-br'), 'pt');
      expect(primaryLanguageSubtag('  KO  '), 'ko');
    });

    test('falls back to en for empty or missing input', () {
      expect(primaryLanguageSubtag(''), 'en');
      expect(primaryLanguageSubtag('   '), 'en');
    });
  });

  group('ocrScriptForLocale', () {
    test('maps supported languages to their ML Kit script model', () {
      expect(ocrScriptForLocale('zh'), TextRecognitionScript.chinese);
      expect(ocrScriptForLocale('zh_CN'), TextRecognitionScript.chinese);
      expect(ocrScriptForLocale('ja'), TextRecognitionScript.japanese);
      expect(ocrScriptForLocale('ko'), TextRecognitionScript.korean);
      expect(ocrScriptForLocale('hi'), TextRecognitionScript.devanagiri);
      expect(ocrScriptForLocale('mr'), TextRecognitionScript.devanagiri);
      expect(ocrScriptForLocale('ne'), TextRecognitionScript.devanagiri);
    });

    test('keeps Latin for en and unknown locales', () {
      expect(ocrScriptForLocale('en'), TextRecognitionScript.latin);
      expect(ocrScriptForLocale('en_US'), TextRecognitionScript.latin);
      expect(ocrScriptForLocale('es'), TextRecognitionScript.latin);
      expect(ocrScriptForLocale('xx'), TextRecognitionScript.latin);
      expect(ocrScriptForLocale(''), TextRecognitionScript.latin);
    });
  });

  group('asrLanguageForLocale', () {
    test('returns the primary subtag Whisper expects', () {
      expect(asrLanguageForLocale('en_US'), 'en');
      expect(asrLanguageForLocale('zh-Hant'), 'zh');
      expect(asrLanguageForLocale(''), 'en');
    });
  });
}
