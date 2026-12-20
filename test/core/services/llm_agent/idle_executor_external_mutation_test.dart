import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';

/// #3773: the executor mirrors the idle-tasks box in memory and saves by
/// clearing and rewriting it. A clear performed behind its back must reload
/// the mirror, or the next save resurrects cleared tasks.
///
/// Kept in its own file so the shared box cannot receive pending saves from
/// unrelated tests while these assertions run.
void main() {
  setUp(() async {
    final box = await Hive.openBox<dynamic>(HiveBoxNames.idleTasks);
    await box.clear();
  });

  test('a clear followed by an enqueue leaves only the new task', () async {
    final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
    await executor.init();
    await executor.enqueuePrepTool(
      'old task',
      () async => {'success': true},
      requiresHeavy: true,
      feature: 'lesson_prep',
      taskType: 'lesson_prep',
    );
    await executor.persistenceComplete;
    final box = Hive.box<dynamic>(HiveBoxNames.idleTasks);
    expect(box.length, 1);

    final backup = DataBackupService(boxOwners: () => [executor]);
    final cleared = await backup.clearStudyData();
    expect(cleared.isSuccess, isTrue);
    expect(executor.queue, isEmpty,
        reason: 'cleared tasks must not stay in the in-memory mirror');

    await executor.enqueuePrepTool(
      'new task',
      () async => {'success': true},
      requiresHeavy: true,
      feature: 'lesson_prep',
      taskType: 'lesson_prep',
    );
    await executor.persistenceComplete;

    expect(box.length, 1,
        reason: 'the next save must not resurrect the cleared tasks');
    expect((box.values.single as Map)['description'], 'new task');
    executor.dispose();
    await executor.persistenceComplete;
  });
}
