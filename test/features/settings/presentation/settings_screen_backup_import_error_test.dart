import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/data_failure.dart';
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

/// Restore fake for an encrypted backup: the first call (no password) fails,
/// the second one echoes back the password the dialog supplied.
class _PasswordRequiredBackupService extends FakeDataBackupService {
  _PasswordRequiredBackupService({required this.structured});

  /// True mimics the magic format (structured [DataFailure]); false the
  /// legacy CBC format that still returns the stable sentinel.
  final bool structured;
  final List<String?> passwords = [];

  @override
  Future<Result<Map<String, List<Map<String, dynamic>>>>> restoreData(
    String filePath, {
    String? encryptionPassword,
  }) async {
    passwords.add(encryptionPassword);
    if (encryptionPassword == null) {
      return structured
          ? Result.dataFailure(
              DataFailure(DataFailureCode.backupPasswordRequired),
            )
          : Result.failure(DataBackupService.passwordRequired);
    }
    return Result.success(<String, List<Map<String, dynamic>>>{});
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pickerChannel = MethodChannel(
    'miguelruivo.flutter.plugins.filepicker',
    StandardMethodCodec(),
  );

  Future<void> importBackup(
    WidgetTester tester,
    FakeDataBackupService backupService, {
    Locale locale = const Locale('en'),
  }) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pickerChannel,
      (call) => call.method == 'custom'
          ? Future.value([
              {'name': 'backup.skbak', 'path': '/tmp/backup.skbak', 'size': 1},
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
      backupService: backupService,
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
    await importBackup(tester, _InvalidFormatBackupService());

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
    await importBackup(
      tester,
      _InvalidFormatBackupService(),
      locale: const Locale('es'),
    );

    expect(find.text('Archivo de copia no válido'), findsOneWidget);
    expect(find.textContaining('Invalid_backup_format'), findsNothing);
  });

  group('encrypted restore re-prompts for both failure shapes (#2954)', () {
    Future<void> expectPromptAndRetry(
      WidgetTester tester,
      _PasswordRequiredBackupService backup,
    ) async {
      await importBackup(tester, backup);

      expect(
        find.byType(AlertDialog),
        findsOneWidget,
        reason: 'the password dialog must open for this failure shape',
      );
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'secret',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Import Backup'));
      await tester.pumpAndSettle();
    }

    testWidgets('legacy passwordRequired sentinel', (tester) async {
      final backup = _PasswordRequiredBackupService(structured: false);
      await expectPromptAndRetry(tester, backup);
      expect(backup.passwords, [null, 'secret']);
    });

    testWidgets('structured backupPasswordRequired failure', (tester) async {
      final backup = _PasswordRequiredBackupService(structured: true);
      await expectPromptAndRetry(tester, backup);
      expect(backup.passwords, [null, 'secret']);
    });
  });
}
