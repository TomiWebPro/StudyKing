import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';

/// #3773: the meter mirrors its box in memory and saves by clearing and
/// rewriting the whole box. A clear/restore performed behind its back must
/// reload the mirror, or the next save resurrects cleared records (privacy)
/// or replaces restored ones (restore fidelity).
///
/// Kept in its own file so the shared usage box cannot receive pending saves
/// from unrelated tests while these assertions run.
void main() {
  LlmUsageRecord usageRecord(String id) => LlmUsageRecord(
        id: id,
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 1,
        outputTokens: 1,
        cost: 0.0,
        timestamp: DateTime(2026, 1, 1),
      );

  // The box also holds the lifetime/window aggregate entries (master);
  // record keys are everything else.
  Set<dynamic> recordKeys(Box<dynamic> box) => box.keys.toSet()
    ..removeAll({
      LlmUsageMeter.lifetimeAggregatesKey,
      LlmUsageMeter.windowAggregatesKey,
    });

  setUp(() async {
    final box = await Hive.openBox<dynamic>(HiveBoxNames.llmUsageRecords);
    await box.clear();
  });

  test('a clear followed by a save leaves only the new record', () async {
    final box = Hive.box<dynamic>(HiveBoxNames.llmUsageRecords);
    await box.put('old-1', usageRecord('old-1').toJson());
    final meter = LlmUsageMeter();
    await meter.init();
    expect(meter.getRecords().map((r) => r.id), ['old-1']);

    final backup = DataBackupService(boxOwners: () => [meter]);
    final cleared = await backup.clearStudyData();
    expect(cleared.isSuccess, isTrue);
    expect(meter.getRecords(), isEmpty,
        reason: 'cleared records must not stay in the in-memory mirror');

    meter.recordUsage(
      id: 'new-1',
      feature: 'chat',
      modelId: 'gpt-4',
      inputTokens: 1,
      outputTokens: 1,
    );
    await meter.persistenceComplete;

    expect(recordKeys(box), {'new-1'},
        reason: 'the next save must not resurrect the cleared records');
  });

  test('a save queued before the clear cannot resurrect records', () async {
    final box = Hive.box<dynamic>(HiveBoxNames.llmUsageRecords);
    final meter = LlmUsageMeter();
    await meter.init();

    // Fire-and-forget save still pending when the clear starts.
    meter.recordUsage(
      id: 'pending-1',
      feature: 'chat',
      modelId: 'gpt-4',
      inputTokens: 1,
      outputTokens: 1,
    );
    final backup = DataBackupService(boxOwners: () => [meter]);
    final cleared = await backup.clearStudyData();
    expect(cleared.isSuccess, isTrue);
    await meter.persistenceComplete;

    expect(recordKeys(box), isEmpty,
        reason: 'the queued save must finish before the clear, not after');
  });

  test('a restore followed by a save keeps restored and new records',
      () async {
    final box = Hive.box<dynamic>(HiveBoxNames.llmUsageRecords);
    await box.put('old-1', usageRecord('old-1').toJson());
    final meter = LlmUsageMeter();
    await meter.init();

    final backup = DataBackupService(boxOwners: () => [meter]);
    final applied = await backup.applyRestore(
      {
        HiveBoxNames.llmUsageRecords: [usageRecord('restored-1').toJson()],
      },
      merge: false,
      deserialize: (_, record) => record,
    );
    expect(applied.isSuccess, isTrue);
    expect(meter.getRecords().map((r) => r.id), ['restored-1'],
        reason: 'the mirror must follow the restored box, not the old one');

    meter.recordUsage(
      id: 'new-1',
      feature: 'chat',
      modelId: 'gpt-4',
      inputTokens: 1,
      outputTokens: 1,
    );
    await meter.persistenceComplete;

    expect(recordKeys(box), {'restored-1', 'new-1'},
        reason: 'the save after a restore must not drop restored records');
  });
}
