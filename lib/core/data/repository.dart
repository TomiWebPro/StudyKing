import 'package:studyking/core/data/hive_initializer.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../errors/data_failure.dart';
import '../errors/result.dart';
import '../utils/logger.dart';

/// All repositories MUST wrap their public method return types in [Result].
/// See [Result] in `core/errors/result.dart`.
/// This ensures consistent error handling across all feature repositories.
class Repository<T> {
  static final Logger _logger = const Logger('Repository');
  Box<T>? _box;
  String? _boxName;

  Repository({String? boxName}) {
    _boxName = boxName;
  }

  /// Whether this repository can read right now: either its own handle is
  /// open, or the named box is already open globally and [_requireBox] can
  /// attach to it lazily.
  bool get isOpen =>
      _box?.isOpen == true || (_boxName != null && Hive.isBoxOpen(_boxName!));

  Box<T> _requireBox() {
    if (_box?.isOpen == true) return _box!;
    if (_boxName != null && Hive.isBoxOpen(_boxName!)) {
      _box = Hive.box<T>(_boxName!);
      return _box!;
    }
    if (_boxName != null) {
      throw StateError('Box "$_boxName" is not open. Ensure HiveInitializer.initialize() has been called.');
    }
    throw StateError('Repository not initialized. Call openBox(boxName) or attachBox() first.');
  }

  /// Opens [boxName] and attaches it to this repository.
  ///
  /// A type mismatch is a configuration error. Never invalidate another
  /// repository's live handle to try to recover; report the failure instead
  /// so every caller can handle it without an escaping Hive exception.
  Future<Result<void>> openBox(String boxName) async {
    try {
      final box = await HiveInitializer.box<T>(boxName);
      _boxName = boxName;
      _box = box;
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to open box "$boxName"', e);
      return Result.dataFailure(
        DataFailure(DataFailureCode.storageInit,
            params: {'box': boxName},
            technicalDetail: 'Failed to open box "$boxName": $e'),
        errorKind: classifyResultError(e),
      );
    }
  }

  /// Opens the backing box if needed, reporting failure through [Result]
  /// instead of letting [openBox] throw across the repository boundary.
  ///
  /// This is the single shared guard for repositories whose public methods
  /// must honour the [Result] contract (architect `repository-result-boundary`).
  /// A repository without a box name cannot be opened lazily: that is a
  /// failure too, never a throw.
  Future<Result<void>> ensureOpen() async {
    if (isOpen) return Result.success(null);
    final boxName = _boxName;
    if (boxName == null) {
      _logger.w('Cannot open box: repository has no box name');
      return Result.dataFailure(DataFailure(DataFailureCode.storageInit, technicalDetail: 'Repository not initialized: no box name'));
    }
    // openBox captures and logs failures itself; propagate its Result
    // instead of discarding it and reporting success.
    return openBox(boxName);
  }

  void attachBox(Box<T> box) {
    _box = box;
  }

  Future<Result<void>> save(String key, T item) async {
    return put(key, item);
  }

  Future<Result<void>> put(String key, T item) async {
    try {
      await _requireBox().put(key, item);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to put: $e', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storagePut,
        params: {'box': _boxName},
        technicalDetail: e.toString(),
      ));
    }
  }

  Future<Result<T?>> get(String key) async {
    try {
      final item = _requireBox().get(key);
      return Result.success(item);
    } catch (e) {
      _logger.w('Failed to get: $e', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageGet,
        params: {'box': _boxName},
        technicalDetail: e.toString(),
      ));
    }
  }

  Future<Result<List<T>>> getAll() async {
    try {
      final items = _requireBox().values.toList();
      return Result.success(items);
    } catch (e) {
      _logger.w('Failed to get all: $e', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageGetAll,
        params: {'box': _boxName},
        technicalDetail: e.toString(),
      ));
    }
  }

  Future<Result<void>> delete(String key) async {
    try {
      await _requireBox().delete(key);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to delete: $e', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageDelete,
        params: {'box': _boxName},
        technicalDetail: e.toString(),
      ));
    }
  }

  @protected
  List<T> filterBy<K>(K Function(T) getter, K value) {
    return _requireBox().values.where((item) => getter(item) == value).toList();
  }

  Box<T> get box => _requireBox();
}
