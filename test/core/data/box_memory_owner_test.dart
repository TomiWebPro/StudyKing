import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/box_memory_owner.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/features/ingestion/services/bulk_ingestion_service.dart';
import 'package:studyking/features/ingestion/services/content_pipeline.dart';

/// Never runs a pipeline: only the owner contract is under test here.
class _StubPipeline implements ContentPipeline {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// #3773: [DataBackupService] clears and restores every box listed by
/// [BoxMemoryOwner.ownedBoxNames]. An owner that mirrors a box but does not
/// advertise it would leave that mirror stale after a clear/restore, and the
/// next save would resurrect cleared records or overwrite restored ones -
/// exactly the bug this seam exists to prevent. The per-owner reload ordering
/// is covered by the external-mutation suites; this file pins the ownership
/// mapping itself.
void main() {
  test('every box-backed owner advertises exactly the box it mirrors', () {
    final owners = <BoxMemoryOwner>[
      LlmUsageMeter(),
      IdleExecutor(),
      BulkIngestionService(
        pipeline: _StubPipeline(),
        idleExecutor: IdleExecutor(),
      ),
    ];

    expect(owners.map((owner) => owner.ownedBoxNames), [
      {HiveBoxNames.llmUsageRecords},
      {HiveBoxNames.idleTasks},
      {HiveBoxNames.bulkIngestionJobs},
    ]);
  });
}
