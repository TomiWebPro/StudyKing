import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Surfaces records preserved in quarantine by the Hive encryption migration
/// and retries moving them back into their boxes (#3817).
///
/// Renders nothing when there is nothing to report. The load and retry
/// callbacks are injectable so widget tests do not need a real Hive vault.
class MigrationQuarantineTile extends StatefulWidget {
  const MigrationQuarantineTile({
    super.key,
    this.loadEntries,
    this.retryRepair,
  });

  /// Overrides [HiveInitializer.quarantinedBoxes] in tests.
  @visibleForTesting
  final Future<Result<List<HiveQuarantineEntry>>> Function()? loadEntries;

  /// Overrides [HiveInitializer.retryQuarantinedRecords] in tests.
  @visibleForTesting
  final Future<Result<HiveQuarantineRepairReport>> Function()? retryRepair;

  @override
  State<MigrationQuarantineTile> createState() =>
      _MigrationQuarantineTileState();
}

class _MigrationQuarantineTileState extends State<MigrationQuarantineTile> {
  static final Logger _logger = const Logger('MigrationQuarantineTile');
  List<HiveQuarantineEntry> _entries = const [];
  bool _retrying = false;

  @override
  void initState() {
    super.initState();
    // Before startup (and in widget tests without a vault) there is nothing
    // to inspect, so the tile stays silent instead of touching Hive.
    if (widget.loadEntries != null || HiveInitializer.storageIsUnlocked) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final load = widget.loadEntries ?? HiveInitializer.quarantinedBoxes;
    final result = await load();
    if (!mounted) return;
    result.when(
      success: (entries) => setState(() => _entries = entries),
      failure: (error) =>
          _logger.w('Failed to read the Hive quarantine state: $error'),
    );
  }

  Future<void> _retry() async {
    setState(() => _retrying = true);
    final retry = widget.retryRepair ?? HiveInitializer.retryQuarantinedRecords;
    final result = await retry();
    if (!mounted) return;
    setState(() => _retrying = false);
    final l10n = AppLocalizations.of(context)!;
    result.when(
      success: (report) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              report.isComplete
                  ? l10n.storageRecoveryComplete
                  : l10n.storageRecoveryPartial(report.repaired),
            ),
          ),
        );
      },
      failure: (error) {
        _logger.w('Failed to retry quarantined Hive records: $error');
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(l10n.somethingWentWrong)));
      },
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_entries.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final total = _entries.fold<int>(0, (sum, e) => sum + e.recordCount);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: Icon(Icons.shield_outlined, color: theme.colorScheme.error),
        title: Text(l10n.storageRecoveryNeeded),
        subtitle: Text(l10n.storageRecoveryDescription(total)),
        trailing: _retrying
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : TextButton(onPressed: _retry, child: Text(l10n.retry)),
      ),
    );
  }
}
