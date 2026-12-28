import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'settings_screen_test_helpers.dart';

/// Restore fake that reports the stable invalid-format sentinel, as
/// [DataBackupService.restoreData] does for an undecodable backup (#4078).
class _InvalidFormatBackupService extends FakeDataBackupService {
  @override
  Future<Result<Map<String, List<Map<String, dynamic>>>>> restoreData(
    String filePath, {
    String? encryptionPassword,
  }) async => Result.failure(DataBackupService.invalidBackupFormat);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pickerChannel = MethodChannel(
    'miguelruivo.flutter.plugins.filepicker',
    StandardMethodCodec(),
  );

  Future<void> importInvalidBackup(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
  }) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pickerChannel,
      (call) => call.method == 'custom'
          ? Future.value([
              {'name': 'backup.json', 'path': '/tmp/backup.json', 'size': 1},
            ])
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pickerChannel,
        null,
      ),
    );
    await pumpWithSettings(
      tester,
      backupService: _InvalidFormatBackupService(),
      locale: locale,
      openBackupImport: true,
    );
    final browse = locale.languageCode == 'es' ? 'Explorar archivos' : 'Browse files';
    await tester.tap(find.text(browse));
    await tester.pumpAndSettle();
  }

  testWidgets('an invalid backup format shows the localized en message', (
    tester,
  ) async {
    await importInvalidBackup(tester);

    expect(find.text('Invalid backup file'), findsOneWidget);
    expect(
      find.textContaining('Invalid_backup_format'),
      findsNothing,
      reason: 'the stable sentinel is an internal value, not UI copy',
    );
  });

  testWidgets('an invalid backup format shows the localized es message', (
    tester,
  ) async {
    await importInvalidBackup(tester, locale: const Locale('es'));

    expect(find.text('Archivo de copia no válido'), findsOneWidget);
    expect(find.textContaining('Invalid_backup_format'), findsNothing);
  });
}
