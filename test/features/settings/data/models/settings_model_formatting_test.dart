import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:studyking/features/settings/data/models/settings_model.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

void main() {
  late UsageRecord record;
  late UsageRecord zeroRecord;

  setUpAll(() async {
    Intl.defaultLocale = 'en';
  });

  setUp(() {
    record = UsageRecord(
      id: 'fmt-test',
      timestamp: DateTime(2026, 5, 11, 10, 30),
      provider: 'openrouter',
      modelId: 'model-x',
      inputTokens: 1000,
      outputTokens: 500,
      totalCost: 0.012345,
      cachedTokensCost: 0.001,
    );
    zeroRecord = UsageRecord(
      id: 'zero-test',
      timestamp: DateTime(2026, 5, 11),
      provider: 'openrouter',
      modelId: 'model-x',
      inputTokens: 0,
      outputTokens: 0,
      totalCost: 0,
    );
  });

  group('UsageRecord.priceDisplayWithLocale', () {
    test('formats with en locale', () {
      expect(record.priceDisplayWithLocale('en'), 'USD0.0123');
    });

    test('handles zero cost', () {
      expect(zeroRecord.priceDisplayWithLocale('en'), 'USD0.0000');
    });
  });

  group('UsageRecord.priceDisplayWithLocale', () {
    test('formats with en locale', () {
      expect(record.priceDisplayWithLocale('en'), 'USD0.0123');
    });

    test('handles zero cost', () {
      expect(zeroRecord.priceDisplayWithLocale('en'), 'USD0.0000');
    });
  });

  group('UsageRecord.formattedTextWithLocale', () {
    test('includes date, price, and cost per token', () {
      final formatted = record.formattedTextWithLocale('en');
      expect(formatted, contains('2026-05-11'));
      expect(formatted, contains('USD0.0123'));
      expect(formatted, contains('cost/tk'));
    });

    test('handles zero tokens gracefully', () {
      final formatted = zeroRecord.formattedTextWithLocale('en');
      expect(formatted, contains('2026-05-11'));
      expect(formatted, contains('USD0.0000'));
      expect(formatted, contains('cost/tk: 0'));
      expect(formatted, isNot(contains('NaN')));
      expect(formatted, isNot(contains('Infinity')));
    });
  });

  group('UsageRecord.formattedTextWithL10n', () {
    test('includes date, price, and cost per token', () {
      final formatted = record.formattedTextWithL10n(AppLocalizationsEn());
      expect(formatted, contains('2026-05-11'));
      expect(formatted, contains('USD0.0123'));
      expect(formatted, contains('cost/tk'));
    });

    test('handles zero tokens gracefully', () {
      final formatted = zeroRecord.formattedTextWithL10n(AppLocalizationsEn());
      expect(formatted, contains('cost/tk: 0'));
      expect(formatted, isNot(contains('NaN')));
      expect(formatted, isNot(contains('Infinity')));
    });
  });

  group('UsageRecord.formattedTextWithLocale', () {
    test('includes date, price, and cost per token', () {
      final formatted = record.formattedTextWithLocale('en');
      expect(formatted, contains('2026-05-11'));
      expect(formatted, contains('USD0.0123'));
      expect(formatted, contains('cost/tk'));
    });
  });

  group('UsageRecord.cachedTokensCost', () {
    test('defaults to null when not provided', () {
      final r = UsageRecord(
        id: 'null-cache',
        timestamp: DateTime.now(),
        provider: 'p',
        modelId: 'm',
        inputTokens: 100,
        outputTokens: 50,
        totalCost: 0.01,
      );
      expect(r.cachedTokensCost, isNull);
    });

    test('stores cachedTokensCost when provided', () {
      expect(record.cachedTokensCost, 0.001);
    });
  });

  group('UsageRecord.calculateTotalCost', () {
    test('falls back to the default table for unknown models', () {
      final cost = UsageRecord.calculateTotalCost(100, 50, 10);
      expect(cost, greaterThanOrEqualTo(0));
    });
  });

  group('UsageRecord.toString', () {
    test('includes UsageRecord marker', () {
      final str = record.toString();
      expect(str, startsWith('UsageRecord'));
    });
  });
}
