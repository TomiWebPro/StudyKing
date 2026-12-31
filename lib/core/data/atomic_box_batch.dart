import 'package:hive/hive.dart';

import '../utils/logger.dart';

/// Minimal writable box surface for [runAtomicBoxBatch].
///
/// Implemented by restore targets and, when a repository needs an all-or-
/// nothing batch delete, by a thin adapter over its own `Box`.
abstract interface class AtomicBoxTarget {
  Map<dynamic, dynamic> readAll();
  Future<void> writeAll(Map<dynamic, dynamic> records);
  Future<void> deleteKeys(Iterable<dynamic> keys);

  /// Makes the writes so far durable.
  Future<void> flush();
}

/// [AtomicBoxTarget] over a plain Hive [Box], for repository batches that
/// need all-or-nothing writes/deletes on one box (#331).
class BoxAtomicTarget implements AtomicBoxTarget {
  const BoxAtomicTarget(this._box);

  final Box<dynamic> _box;

  @override
  Map<dynamic, dynamic> readAll() => Map<dynamic, dynamic>.from(_box.toMap());

  @override
  Future<void> writeAll(Map<dynamic, dynamic> records) => _box.putAll(records);

  @override
  Future<void> deleteKeys(Iterable<dynamic> keys) =>
      _box.deleteAll(keys.toList());

  @override
  Future<void> flush() => _box.flush();
}

/// One step of an atomic multi-box batch.
class AtomicBoxStep {
  const AtomicBoxStep(this.boxName, this.target, this.run, {this.writtenKeys});

  /// Box name used in failure messages.
  final String boxName;
  final AtomicBoxTarget target;
  final Future<void> Function() run;

  /// Keys this step may write or delete, when known.
  ///
  /// When every step touching a box provides it, a rollback undoes only
  /// changes to those keys (deleting the ones the step added and writing the
  /// snapshot values back where they differ) instead of deleting every key
  /// missing from the snapshot. A record another async writer added while the
  /// batch was in flight then survives the rollback (#1483).
  final Set<dynamic>? writtenKeys;
}

/// Structured failure of an atomic batch: the originating error, the box
/// whose step failed, and the boxes whose snapshot could not be restored.
class AtomicBoxBatchFailure {
  const AtomicBoxBatchFailure({
    required this.error,
    required this.failedBox,
    required this.unrecoveredBoxes,
  });

  final Object error;
  final String? failedBox;
  final List<String> unrecoveredBoxes;

  /// Names the failing box and every box that could not be recovered so the
  /// caller never reports a bare "something went wrong".
  String get message {
    final details = [
      if (failedBox != null) 'failed at box $failedBox',
      if (unrecoveredBoxes.isEmpty)
        'all boxes rolled back'
      else
        'could not recover boxes: ${unrecoveredBoxes.join(', ')}',
    ];
    return '$error (${details.join('; ')})';
  }
}

final Logger _logger = const Logger('AtomicBoxBatch');

/// Runs [steps] as one atomic batch over the boxes they touch: every box is
/// snapshotted before the first step and every touched box is restored from
/// its snapshot when any step throws. Touched boxes are flushed before the
/// batch reports success, and after a rollback.
///
/// Shared by backup restore, the destructive clear, and any repository batch
/// delete so a mid-way storage failure never leaves some boxes changed and
/// others untouched silently.
///
/// Returns null on success, otherwise an [AtomicBoxBatchFailure] naming the
/// box whose snapshot could not be read or whose step failed, and the boxes
/// whose rollback itself failed.
Future<AtomicBoxBatchFailure?> runAtomicBoxBatch(
  List<AtomicBoxStep> steps,
) async {
  final snapshots = <AtomicBoxTarget, Map<dynamic, dynamic>>{};
  final writtenKeys = <AtomicBoxTarget, Set<dynamic>?>{};
  final order = <({String boxName, AtomicBoxTarget target})>[];
  for (final step in steps) {
    if (!snapshots.containsKey(step.target)) {
      // A snapshot failure happens before any step runs, so there is nothing
      // to roll back: report it as a structured failure instead of letting the
      // exception escape a caller whose contract is a Result (#3549).
      try {
        snapshots[step.target] = Map<dynamic, dynamic>.from(
          step.target.readAll(),
        );
      } catch (e, stackTrace) {
        _logger.w(
          'Could not snapshot box ${step.boxName} before atomic batch',
          e,
          stackTrace,
        );
        return AtomicBoxBatchFailure(
          error: e,
          failedBox: step.boxName,
          unrecoveredBoxes: const [],
        );
      }
      order.add((boxName: step.boxName, target: step.target));
    }
    final keys = step.writtenKeys;
    final previous = writtenKeys[step.target];
    if (keys == null) {
      // One open-ended step forces the full rollback for the whole box.
      writtenKeys[step.target] = null;
    } else if (!writtenKeys.containsKey(step.target) || previous != null) {
      writtenKeys[step.target] = {...?previous, ...keys};
    }
  }
  AtomicBoxStep? failing;
  try {
    for (final step in steps) {
      failing = step;
      await step.run();
      failing = null;
    }
    // Success means on disk, not only written to the open file (#1804).
    for (final entry in order) {
      failing = steps.firstWhere((step) => step.target == entry.target);
      await entry.target.flush();
    }
    return null;
  } catch (e, stackTrace) {
    final unrecovered = <String>[];
    for (final entry in order) {
      try {
        await _rollback(
          entry.target,
          snapshots[entry.target]!,
          writtenKeys: writtenKeys[entry.target],
        );
        await entry.target.flush();
      } catch (rollbackError, rollbackStack) {
        unrecovered.add(entry.boxName);
        _logger.w(
          'Could not roll back box ${entry.boxName} after failed batch',
          rollbackError,
          rollbackStack,
        );
      }
    }
    _logger.w('Atomic batch failed', e, stackTrace);
    return AtomicBoxBatchFailure(
      error: e,
      failedBox: failing?.boxName,
      unrecoveredBoxes: unrecovered,
    );
  }
}

/// Restores a single box to [before].
///
/// Without [writtenKeys] every key added by the failed operation is removed
/// and the whole snapshot is written back. With [writtenKeys] only the keys
/// the operation could have touched are undone: keys it added are deleted and
/// snapshot entries that differ from the current value are written back, so
/// concurrent writes to other keys are left intact (#1483).
Future<void> _rollback(
  AtomicBoxTarget target,
  Map<dynamic, dynamic> before, {
  Set<dynamic>? writtenKeys,
}) async {
  final current = target.readAll();
  if (writtenKeys == null) {
    final added = current.keys
        .where((key) => !before.containsKey(key))
        .toList();
    if (added.isNotEmpty) await target.deleteKeys(added);
    if (before.isNotEmpty) await target.writeAll(before);
    return;
  }
  final added = writtenKeys
      .where((key) => !before.containsKey(key) && current.containsKey(key))
      .toList();
  if (added.isNotEmpty) await target.deleteKeys(added);
  final overwritten = <dynamic, dynamic>{
    for (final key in writtenKeys)
      if (before.containsKey(key) && current[key] != before[key])
        key: before[key],
  };
  if (overwritten.isNotEmpty) await target.writeAll(overwritten);
}
