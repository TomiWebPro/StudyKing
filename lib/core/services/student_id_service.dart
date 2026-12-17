import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';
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
  String? _cachedId;
  int? _capturedDaysSinceLastActivity;

  Box? get _activeBox {
    if (_box?.isOpen == true) return _box;
    if (_box != null) {
      _box = null;
      _cachedId = null;
      _capturedDaysSinceLastActivity = null;
    }
    if (Hive.isBoxOpen(_boxName)) _box = Hive.box(_boxName);
    return _box;
  }

  Future<void> init() async {
    if (_activeBox != null) return;
    _box = await HiveInitializer.box<dynamic>(_boxName);
  }

  Result<String> getStudentId() {
    return Result.captureSync(() {
      final box = _activeBox;
      final existing = box?.get(_idKey);
      if (existing is String && existing.isNotEmpty) {
        return _cachedId = existing;
      }
      final id = _cachedId?.isNotEmpty == true ? _cachedId! : const Uuid().v4();
      _cachedId = id;
      box?.put(_idKey, id);
      return id;
    }, context: 'getStudentId');
  }

  void setStudentId(String id) {
    final box = _activeBox;
    _cachedId = id;
    box?.put(_idKey, id);
  }

  /// Forgets this device's student identity: deletes the persisted id and the
  /// last-activity timestamp and drops the in-memory caches, so the next
  /// [getStudentId] mints a fresh UUID and absence features start clean.
  ///
  /// Used by Delete Account (#1481): a backup restored afterwards still
  /// carries the old id, so the student-id mismatch dialog is shown instead
  /// of the deleted account's data being silently merged into the next one.
  Future<Result<void>> reset() => Result.capture(() async {
    _cachedId = null;
    _capturedDaysSinceLastActivity = null;
    await init();
    final box = _activeBox;
    await box?.delete(_idKey);
    await box?.delete(_lastActivityKey);
  }, context: 'resetStudentId');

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


