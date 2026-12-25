import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';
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
  String? _cachedId;

  Box? get _activeBox {
    if (_box?.isOpen == true) return _box;
    if (_box != null) {
      _box = null;
      _cachedId = null;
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
  ///
  /// Returns a [Result] so callers can surface a failed write instead of
  /// treating it as success (architect-marker: failure-as-empty).
  Future<Result<void>> persistStudentId(String id) => Result.capture(
    () async {
      _cachedId = id;
      final box = _activeBox;
      if (box != null) {
        await box.put(_idKey, id);
      }
    },
    context: 'persistStudentId',
  );

  /// Awaited replacement for the legacy sync setter.
  Future<Result<void>> setStudentId(String id) => persistStudentId(id);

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

  /// Forgets this device's student identity: deletes the persisted id and the
  /// last-activity timestamp and drops the in-memory caches, so the next
  /// [getStudentId] mints a fresh UUID and absence features start clean.
  ///
  /// Used by Delete Account (#1481): a backup restored afterwards still
  /// carries the old id, so the student-id mismatch dialog is shown instead
  /// of the deleted account's data being silently merged into the next one.
  Future<Result<void>> reset() => Result.capture(() async {
    // Do not call [init] before deleting: it would read the existing id back
    // into the cache and re-persist it. Clear the cache after the deletes so
    // the next getStudentId mints a fresh UUID instead of reusing the old one.
    final box = _activeBox ?? await HiveInitializer.box<dynamic>(_boxName);
    await box.delete(_idKey);
    await box.delete(_lastActivityKey);
    _cachedId = null;
  }, context: 'resetStudentId');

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


