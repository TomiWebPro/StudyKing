import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Runs `scripts/check_i18n_dead_keys.sh` against a fixture ARB, Dart
/// snippet and baseline, and returns the process result.
Future<ProcessResult> runDeadKeyCheck({
  required Directory fixture,
  required Map<String, Object?> arb,
  required String dartSource,
  required Map<String, Object?> baseline,
}) async {
  final arbFile = File('${fixture.path}/app_en.arb')
    ..writeAsStringSync(jsonEncode(arb));
  final scanDir = Directory('${fixture.path}/src')..createSync();
  File('${scanDir.path}/snippet.dart').writeAsStringSync(dartSource);
  final baselineFile = File('${fixture.path}/baseline.json')
    ..writeAsStringSync(jsonEncode(baseline));

  return Process.run(
    'bash',
    <String>['scripts/check_i18n_dead_keys.sh'],
    workingDirectory: Directory.current.path,
    environment: <String, String>{
      'ARB_FILE': arbFile.path,
      'SCAN_DIR': scanDir.path,
      'BASELINE_FILE': baselineFile.path,
    },
  );
}

void main() {
  group('i18n dead-key scan (#907)', () {
    late Directory fixture;

    setUp(() {
      fixture = Directory.systemTemp.createTempSync('i18n_dead_key_');
    });

    tearDown(() {
      if (fixture.existsSync()) fixture.deleteSync(recursive: true);
    });

    // Every receiver spelling must keep its key alive; only the key that is
    // referenced nowhere may be reported.
    const dartSource = '''
void demo(
  AppLocalizations l10n,
  AppLocalizations? maybe,
  AppLocalizations _l10n,
  AppLocalizations loc,
  BuildContext context,
) {
  print(l10n.usedDot);
  print(maybe?.usedOpt);
  print(_l10n.usedPrivate);
  print(loc.renamedReceiver);
  print(AppLocalizations.of(context)!.usedDirect);
}
''';

    const arb = <String, Object?>{
      '@@locale': 'en',
      'usedDot': 'a',
      'usedOpt': 'b',
      'usedPrivate': 'c',
      'renamedReceiver': 'd',
      'usedDirect': 'e',
      'trulyDead': 'f',
      '@trulyDead': <String, Object?>{'description': 'never referenced'},
    };

    test('reports only the truly dead key', () async {
      final result = await runDeadKeyCheck(
        fixture: fixture,
        arb: arb,
        dartSource: dartSource,
        baseline: <String, Object?>{'reserved': <String, Object?>{}},
      );

      expect(result.exitCode, 1, reason: '${result.stdout}${result.stderr}');
      final output = '${result.stdout}';
      expect(output, contains('new dead key \'trulyDead\''));
      for (final live in <String>[
        'usedDot',
        'usedOpt',
        'usedPrivate',
        'renamedReceiver',
        'usedDirect',
      ]) {
        expect(
          output,
          isNot(contains("new dead key '$live'")),
          reason: '$live is referenced and must not be reported dead',
        );
      }
    });

    test('passes when the dead key is baselined', () async {
      final result = await runDeadKeyCheck(
        fixture: fixture,
        arb: arb,
        dartSource: dartSource,
        baseline: <String, Object?>{
          'reserved': <String, Object?>{'trulyDead': 'documented reason'},
        },
      );

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect('${result.stdout}', contains('PASS'));
    });

    test('fails on a stale baseline entry', () async {
      final result = await runDeadKeyCheck(
        fixture: fixture,
        arb: arb,
        dartSource: dartSource,
        baseline: <String, Object?>{
          'reserved': <String, Object?>{
            'trulyDead': 'documented reason',
            'usedDot': 'no longer dead',
          },
        },
      );

      expect(result.exitCode, 1, reason: '${result.stdout}${result.stderr}');
      expect('${result.stdout}', contains("stale baseline entry 'usedDot'"));
    });

    test('is deterministic across runs', () async {
      Future<String> run() async =>
          '${(await runDeadKeyCheck(fixture: fixture, arb: arb, dartSource: dartSource, baseline: <String, Object?>{'reserved': <String, Object?>{}})).stdout}';

      expect(await run(), equals(await run()));
    });
  });
}
