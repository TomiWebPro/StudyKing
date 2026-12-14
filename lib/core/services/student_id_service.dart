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
    if (_activeBox != null) {
      await _ensurePersistedId();
      return;
    }
    _box = await HiveInitializer.box<dynamic>(_boxName);
    await _ensurePersistedId();
  }

  /// Ensures a student id is persisted with an awaited write (no
  /// fire-and-forget). Called from [init] so later [getStudentId] reads never
  /// need an unawaited put.
  Future<void> _ensurePersistedId() async {
    final box = _activeBox;
    if (box == null) return;
    final existing = box.get(_idKey);
    if (existing is String && existing.isNotEmpty) {
      _cachedId = existing;
      return;
    }
    final id = _cachedId?.isNotEmpty == true ? _cachedId! : const Uuid().v4();
    _cachedId = id;
    await box.put(_idKey, id);
  }

  /// Awaited persistence for explicitly assigned ids. No fire-and-forget.
  Future<void> persistStudentId(String id) async {
    _cachedId = id;
    final box = _activeBox;
    if (box != null) {
      await box.put(_idKey, id);
    }
  }

  /// Awaited replacement for the legacy sync setter.
  Future<void> setStudentId(String id) => persistStudentId(id);

  Result<String> getStudentId() {
    return Result.captureSync(() {
      final box = _activeBox;
      final existing = box?.get(_idKey);
      if (existing is String && existing.isNotEmpty) {
        return _cachedId = existing;
      }
      // Read-only fallback: never fire-and-forget a put from a sync getter.
      // After [init] the id is already persisted via [_ensurePersistedId];
      // here we only cache in memory so callers never observe a missing id.
      final id = _cachedId?.isNotEmpty == true ? _cachedId! : const Uuid().v4();
      _cachedId = id;
      return id;
    }, context: 'getStudentId');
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


