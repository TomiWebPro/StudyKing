import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/settings/presentation/widgets/migration_quarantine_tile.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _wrap(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('en'),
  home: Scaffold(body: child),
);

void main() {
  testWidgets('renders nothing when no records are quarantined', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        MigrationQuarantineTile(
          loadEntries: () async => Result.success(const []),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('stays silent without an unlocked vault or a loader', (
    tester,
  ) async {
    // No Hive is initialized here: the real loaders must not be touched.
    await tester.pumpWidget(_wrap(const MigrationQuarantineTile()));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows the preserved record count', (tester) async {
    await tester.pumpWidget(
      _wrap(
        MigrationQuarantineTile(
          loadEntries: () async => Result.success(const [
            HiveQuarantineEntry(boxName: 'topics', recordCount: 2),
          ]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Some study records could not be read during the storage upgrade',
      ),
      findsOneWidget,
    );
    expect(
      find.text('2 records were preserved safely in encrypted quarantine.'),
      findsOneWidget,
    );
  });

  testWidgets('a complete retry clears the warning and reports it', (
    tester,
  ) async {
    var entries = const [
      HiveQuarantineEntry(boxName: 'topics', recordCount: 2),
    ];
    var retried = 0;
    await tester.pumpWidget(
      _wrap(
        MigrationQuarantineTile(
          loadEntries: () async => Result.success(entries),
          retryRepair: () async {
            retried++;
            entries = const [];
            return Result.success(
              const HiveQuarantineRepairReport(repaired: 2, remaining: 0),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(retried, 1);
    expect(find.text('All preserved records were recovered.'), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('a partial retry keeps the warning', (tester) async {
    await tester.pumpWidget(
      _wrap(
        MigrationQuarantineTile(
          loadEntries: () async => Result.success(const [
            HiveQuarantineEntry(boxName: 'topics', recordCount: 2),
          ]),
          retryRepair: () async => Result.success(
            const HiveQuarantineRepairReport(repaired: 1, remaining: 1),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(
      find.text('1 record was recovered; the rest stay in quarantine.'),
      findsOneWidget,
    );
    expect(find.byType(ListTile), findsOneWidget);
  });

  testWidgets('a failed load stays silent and logs no UI error', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        MigrationQuarantineTile(
          loadEntries: () async => Result.failure('hive unavailable'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
