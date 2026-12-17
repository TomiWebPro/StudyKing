import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';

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
  int? _capturedDaysSinceLastActivity;

  Box? get _activeBox {
    if (_box?.isOpen == true) return _box;
    if (_box != null) {
      _box = null;
      _capturedDaysSinceLastActivity = null;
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

  DateTime? getLastActivityAt() {
    final raw = _activeBox?.get(_lastActivityKey);
    if (raw is String) return DateTime.tryParse(raw);
    if (raw is DateTime) return raw;
    return null;
  }

  Future<void> updateLastActivity() async {
    _capturedDaysSinceLastActivity = getDaysSinceLastActivity();
    final now = _clock.now();
    await _activeBox?.put(_lastActivityKey, now.toIso8601String());
  }

  int getDaysSinceLastActivity() {
    if (_capturedDaysSinceLastActivity != null) {
      return _capturedDaysSinceLastActivity!;
    }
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


