import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/settings/presentation/widgets/backup_restore_section.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  group('BackupRestoreSection (#1502)', () {
    testWidgets('on web shows a single disabled tile with an explanation',
        (tester) async {
      var exportTapped = false;
      var importTapped = false;
      var autoBackupTapped = false;

      await tester.pumpWidget(_wrap(BackupRestoreSection(
        isWeb: true,
        onExportBackup: () => exportTapped = true,
        onImportBackup: () => importTapped = true,
        onAutoBackup: () => autoBackupTapped = true,
      )));

      // No actionable backup entries.
      expect(find.text('Export Backup'), findsNothing);
      expect(find.text('Import Backup'), findsNothing);
      expect(find.text('Automatic Backup'), findsNothing);

      // One disabled entry explains why.
      final tileFinder = find.byType(ListTile);
      expect(tileFinder, findsOneWidget);
      final tile = tester.widget<ListTile>(tileFinder);
      expect(tile.enabled, isFalse);
      expect(
        find.text('Backup and restore are not available in the web app. '
            'Use the mobile or desktop app.'),
        findsOneWidget,
      );

      await tester.tap(tileFinder, warnIfMissed: false);
      await tester.pump();
      expect(exportTapped, isFalse);
      expect(importTapped, isFalse);
      expect(autoBackupTapped, isFalse);
    });

    testWidgets('off web shows the three actions and wires their callbacks',
        (tester) async {
      var exportTapped = false;
      var importTapped = false;
      var autoBackupTapped = false;

      await tester.pumpWidget(_wrap(BackupRestoreSection(
        isWeb: false,
        onExportBackup: () => exportTapped = true,
        onImportBackup: () => importTapped = true,
        onAutoBackup: () => autoBackupTapped = true,
      )));

      expect(find.text('Export Backup'), findsOneWidget);
      expect(find.text('Import Backup'), findsOneWidget);
      expect(find.text('Automatic Backup'), findsOneWidget);

      await tester.tap(find.text('Export Backup'));
      await tester.tap(find.text('Import Backup'));
      await tester.tap(find.text('Automatic Backup'));
      await tester.pump();

      expect(exportTapped, isTrue);
      expect(importTapped, isTrue);
      expect(autoBackupTapped, isTrue);
    });

    testWidgets('on web renders the Spanish explanation in es locale',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('es'),
        home: Scaffold(
          body: BackupRestoreSection(
            isWeb: true,
            onExportBackup: () {},
            onImportBackup: () {},
            onAutoBackup: () {},
          ),
        ),
      ));

      expect(
        find.text('La copia de seguridad y la restauración no están '
            'disponibles en la versión web. Use la app móvil o de escritorio.'),
        findsOneWidget,
      );
    });
  });
}
