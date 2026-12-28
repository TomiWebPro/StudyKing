// ignore_for_file: discarded_futures, unawaited_futures
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';

/// Calendar-day difference `a - b` in whole days. Both
/// arguments are local timestamps; the computation is done
/// on UTC-normalized dates so a DST transition (a 23h or
/// 25h calendar day) cannot shift the result the way
/// elapsed-time `difference().inDays` does.
int _calendarDayDiff(DateTime a, DateTime b) {
  final utcA = DateTime.utc(a.year, a.month, a.day);
  final utcB = DateTime.utc(b.year, b.month, b.day);
  return utcA.difference(utcB).inDays;
}

class StudentIdService {
  static final Logger _logger = const Logger('StudentIdService');

  StudentIdService({Clock? clock}) : _clock = clock ?? SystemClock();

  static final StudentIdService shared = StudentIdService();

  static const _boxName = HiveBoxNames.studentId;
  static const _idKey = 'id';
  static const _lastActivityKey = 'lastActivityAt';
  final Clock _clock;
  Box? _box;
  // Hive exposes optimistic writes before the put future settles. Readers
  // across all service instances must not publish that identity yet (#588).
  static final _writing = <Box<dynamic>, Future<Result<void>>>{};

  @visibleForTesting
  StudentIdService.withBox(Box<dynamic> box)
      : _box = box, _clock = SystemClock();

  Box? get _activeBox {
    if (_box?.isOpen == true) return _box;
    if (_box != null) {
      _box = null;
    }
    if (Hive.isBoxOpen(_boxName)) _box = Hive.box(_boxName);
    return _box;
  }

  Future<Result<void>> init() async {
    final opened = await Result.capture(
      () async => _activeBox ?? await HiveInitializer.box<dynamic>(_boxName),
      context: 'StudentIdService.init',
    );
    if (opened.isFailure) return Result.failure(opened.error);
    final box = _box = opened.data!;
    final pending = _writing[box];
    if (pending != null) return pending;
    final stored = Result.captureSync(() => box.get(_idKey),
        context: 'StudentIdService.read');
    if (stored.isFailure) return Result.failure(stored.error);
    final id = stored.data;
    if (id is String && id.isNotEmpty) return Result.success(null);
    return setStudentId(const Uuid().v4());
  }

  Result<String> getStudentId() {
    final box = _activeBox;
    if (box == null || _writing.containsKey(box)) {
      return Result.failure('Student identity is not ready');
    }
    final stored = Result.captureSync(() => box.get(_idKey),
        context: 'getStudentId');
    final id = stored.data;
    return id is String && id.isNotEmpty
        ? Result.success(id)
        : Result.failure(stored.error ?? 'No persisted student identity');
  }

  /// The current student id for call sites that must not proceed without
  /// an identity (#2208).
  ///
  /// Unlike [getStudentId], which callers too often collapsed with
  /// `.data ?? ''` into an empty owner, this never returns an empty id: an
  /// unavailable id store or an empty id is an explicit [Result] failure
  /// the caller must handle by aborting the write and surfacing the error.
  Result<String> requireStudentId() {
    final result = getStudentId();
    if (result.isFailure) return Result.failure(result.error);
    final id = result.data;
    if (id == null || id.isEmpty) {
      return Result.failure('Student id is empty');
    }
    return Result.success(id);
  }

  Future<Result<void>> setStudentId(String id) async {
    final box = _activeBox;
    if (box == null || _writing.containsKey(box) || id.trim().isEmpty) {
      return Result.failure('Cannot persist student identity');
    }
    final write = Result.capture(() => box.put(_idKey, id),
        context: 'StudentIdService.setStudentId');
    _writing[box] = write;
    try {
      return await write;
    } finally {
      _writing.remove(box);
    }
  }

  /// Compatibility alias for callers that name the awaited persistence path
  /// explicitly (#588).
  Future<Result<void>> persistStudentId(String id) => setStudentId(id);

  /// Forgets this device's student identity: deletes the persisted id and the
  /// last-activity timestamp and drops the in-memory caches, so the next
  /// [getStudentId] mints a fresh UUID and absence features start clean.
  ///
  /// Used by Delete Account (#1481): a backup restored afterwards still
  /// carries the old id, so the student-id mismatch dialog is shown instead
  /// of the deleted account's data being silently merged into the next one.
  Future<Result<void>> reset() async {
    final started = await init();
    if (started.isFailure) return started;
    return Result.capture(() async {
      final box = _activeBox;
      await box?.delete(_idKey);
      await box?.delete(_lastActivityKey);
    }, context: 'resetStudentId');
  }

  DateTime? getLastActivityAt() {
    final raw = _activeBox?.get(_lastActivityKey);
    if (raw is String) return DateTime.tryParse(raw);
    if (raw is DateTime) return raw;
    return null;
  }

  /// Records real activity (session completion, app resume, or the
  /// periodic in-use heartbeat) as of the current clock.
  ///
  /// Callers must NOT invoke this at app launch: the launch-time
  /// absence gates (welcome-back banner, plan auto-extension,
  /// adherence deviation) read [getDaysSinceLastActivity] against
  /// the previous session's timestamp, and overwriting it at
  /// launch would report every launch as "active today".
  ///
  /// The stored value stays a local ISO string (not an export):
  /// [getDaysSinceLastActivity] counts calendar days on local
  /// dates, so the local wall-clock fields must be preserved.
  Future<void> updateLastActivity() async {
    // Bookkeeping: a failed write must not turn a finished session or a
    // recorded answer into an error (#3989).
    try {
      final now = _clock.now();
      await _activeBox?.put(_lastActivityKey, now.toIso8601String());
    } catch (e, st) {
      _logger.w('Failed to record the last activity', e, st);
    }
  }

  int getDaysSinceLastActivity() {
    // Always computed from the current clock against the latest
    // recorded activity. The previous implementation froze the
    // launch-time value for the whole process lifetime, so a
    // long-running session kept reporting the pre-launch absence
    // (firing the welcome-back banner and absence deviations) no
    // matter how much the user studied in the meantime.
    final last = getLastActivityAt();
    if (last == null) return -1;
    // Calendar-day count, not elapsed 24h periods:
    // `difference().inDays` truncates a 23h/25h DST day,
    // so a 3-calendar-day absence spanning a spring-forward
    // computes as 2 days and every absence gate that reads
    // this value (dashboard banner, adherence deviation,
    // plan auto-extension, redistribution window) fires a
    // full day late. UTC normalization makes the day count
    // exact in every timezone.
    final now = _clock.now();
    return _calendarDayDiff(now, last);
  }
}


