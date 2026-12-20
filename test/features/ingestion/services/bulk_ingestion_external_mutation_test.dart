import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/features/ingestion/services/bulk_ingestion_service.dart';
import 'package:studyking/features/ingestion/services/content_pipeline.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';

/// Never runs a pipeline: jobs are enqueued while quiet hours defer them.
class _StubPipeline implements ContentPipeline {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// #3773: the service mirrors the bulk-jobs box in memory and saves from that
/// mirror. A clear performed behind its back must reload the mirror, or the
/// next save resurrects cleared jobs.
///
/// Kept in its own file so the shared box cannot receive pending saves from
/// unrelated tests while these assertions run.
void main() {
  setUp(() async {
    await Hive.openBox<dynamic>(HiveBoxNames.bulkIngestionJobs);
    await Hive.box<dynamic>(HiveBoxNames.bulkIngestionJobs).clear();
    await Hive.openBox<dynamic>(HiveBoxNames.idleTasks);
    await Hive.box<dynamic>(HiveBoxNames.idleTasks).clear();
  });

  test('a clear followed by an enqueue leaves only the new job', () async {
    final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
    await executor.init();
    final service = BulkIngestionService(
      pipeline: _StubPipeline(),
      idleExecutor: executor,
    );
    await service.init();

    const oldFile = BulkUploadFile(
      filePath: '/test/old.pdf',
      fileName: 'old.pdf',
      title: 'Old',
      sourceType: SourceType.pdf,
    );
    await service.enqueueBulk(
      files: const [oldFile],
      studentId: 'student-1',
      classificationModelId: 'clf',
      summarizationModelId: 'sum',
      generationModelId: 'gen',
    );
    await service.persistenceComplete;
    final box = Hive.box<dynamic>(HiveBoxNames.bulkIngestionJobs);
    expect(box.length, 1);

    final backup = DataBackupService(boxOwners: () => [executor, service]);
    final cleared = await backup.clearStudyData();
    expect(cleared.isSuccess, isTrue);
    expect(service.jobs, isEmpty,
        reason: 'cleared jobs must not stay in the in-memory mirror');

    const newFile = BulkUploadFile(
      filePath: '/test/new.pdf',
      fileName: 'new.pdf',
      title: 'New',
      sourceType: SourceType.pdf,
    );
    final enqueued = await service.enqueueBulk(
      files: const [newFile],
      studentId: 'student-1',
      classificationModelId: 'clf',
      summarizationModelId: 'sum',
      generationModelId: 'gen',
    );
    await service.persistenceComplete;

    expect(box.keys.toSet(), {enqueued.single.id},
        reason: 'the next save must not resurrect the cleared jobs');
    service.dispose();
    executor.dispose();
    await executor.persistenceComplete;
  });
}
