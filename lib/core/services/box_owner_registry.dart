import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:studyking/core/utils/logger.dart';

/// Registry of live services that keep a Hive box's contents in memory.
///
/// A backup restore writes boxes directly to Hive, behind the back of the
/// services that own them. Those owners keep their old in-memory copy and
/// their next save clears and rewrites the box from it, permanently dropping
/// the restored records (#557). Owners register a reload callback here keyed
/// by box name; the restore path asks every owner of every restored box to
/// reload instead of the call site hand-maintaining a fixed subset of
/// providers.
///
/// Registrations are made by the owning providers and removed on provider
/// dispose, so only live owners are ever reloaded.
class BoxOwnerRegistry {
  BoxOwnerRegistry._();

  static final Logger _logger = const Logger('BoxOwnerRegistry');

  // Box name -> (owner identity -> reload callback).
  static final Map<String, Map<Object, Future<void> Function()>> _owners = {};

  /// Registers [reload] as the way to refresh [owner] after [boxName] was
  /// written by someone else. [owner] is the identity used by [unregister].
  static void register(
    String boxName,
    Object owner,
    Future<void> Function() reload,
  ) {
    (_owners[boxName] ??= {})[owner] = reload;
  }

  /// Removes [owner]'s registration for [boxName], so a disposed service is
  /// never reloaded.
  static void unregister(String boxName, Object owner) {
    final forBox = _owners[boxName];
    if (forBox == null) return;
    forBox.remove(owner);
    if (forBox.isEmpty) _owners.remove(boxName);
  }

  /// Reloads every registered owner of [boxNames].
  ///
  /// An owner registered for several boxes is reloaded once. A failing
  /// reload is logged and does not stop the remaining owners.
  static Future<void> reloadFor(Iterable<String> boxNames) async {
    // Keyed by owner identity: an owner registered for several boxes (with
    // possibly different callbacks) is reloaded once.
    final reloads = <Object, Future<void> Function()>{};
    for (final boxName in boxNames) {
      final forBox = _owners[boxName];
      if (forBox != null) reloads.addAll(forBox);
    }
    for (final reload in reloads.values) {
      try {
        await reload();
      } catch (e) {
        _logger.w('Failed to reload a restored box owner', e);
      }
    }
  }

  @visibleForTesting
  static int get registeredOwnerCount =>
      _owners.values.fold(0, (total, forBox) => total + forBox.length);

  @visibleForTesting
  static void reset() => _owners.clear();
}
