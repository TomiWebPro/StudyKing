import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:studyking/features/dashboard/presentation/widgets/export_section.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';

void main() {
  final l10nEn = AppLocalizationsEn();
  final l10nEs = AppLocalizationsEs();
  final now = DateTime(2026, 2, 3, 10, 30);
  // What the old `toIso8601String().substring(0, 10)` share text leaked.
  final isoDay = RegExp(r'\d{4}-\d{2}-\d{2}');

  setUpAll(() async {
    // DateFormat needs the locale date symbols outside a MaterialApp.
    await initializeDateFormatting('en');
    await initializeDateFormatting('es');
  });

  group('buildBackupShareText (#379 a)', () {
    test('uses the locale date order instead of an ISO timestamp', () {
      final en = buildBackupShareText(l10n: l10nEn, fileSize: 2048, now: now);
      final es = buildBackupShareText(l10n: l10nEs, fileSize: 2048, now: now);

      // Same day, locale-specific order: en month-first, es day-first.
      expect(en, contains(DateFormat.yMd('en').format(now)));
      expect(es, contains(DateFormat.yMd('es').format(now)));
      expect(en, isNot(matches(isoDay)));
      expect(es, isNot(matches(isoDay)));
      expect(en, startsWith(l10nEn.exportBackup));
      expect(es, startsWith(l10nEs.exportBackup));
    });

    test('formats sizes with the locale decimal separator', () {
      // 1.5 MiB crosses the MB branch and has a fractional part.
      expect(
        buildBackupShareText(l10n: l10nEn, fileSize: 1572864, now: now),
        contains('1.5 MB'),
      );
      expect(
        buildBackupShareText(l10n: l10nEs, fileSize: 1572864, now: now),
        contains('1,5 MB'),
      );
      expect(
        buildBackupShareText(l10n: l10nEn, fileSize: 20480, now: now),
        contains('20 KB'),
      );
      expect(
        buildBackupShareText(l10n: l10nEn, fileSize: 512, now: now),
        contains('512 B'),
      );
    });
  });
}
