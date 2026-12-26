import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, VoidCallback;
import 'package:studyking/core/utils/logger.dart';

/// Vision-next-term §4.3 — CPU / system monitoring for off-period prep.
///
/// Heavy off-period preparation (embeddings, question-variant generation,
/// lesson pre-generation) must defer when the device is stressed — e.g.
/// CPU > 80%, battery < 20%, memory pressure, or battery-saver active — so
/// preparation never janks the student's screen or drains their battery.
///
/// All reads are **best-effort**: when a sensor is unavailable on a given
/// platform the service reports a *healthy* state, because we must never
/// silently block prep we cannot measure. The [IdleExecutor] consults
/// [canRunHeavyPrepNow] before running a heavy task; tests inject a
/// hand-written fake ([FakeSystemMonitorService] in tests) to drive the
/// deferral logic deterministically, so this real implementation is never
/// exercised by the unit-test suite.
abstract class SystemMonitorService {
  const SystemMonitorService();

  /// True when the device can currently run a heavy prep job without risk of
  /// jank, heat, or excessive battery drain. Heavy tasks must call this before
  /// starting and defer (leave themselves in the queue) when it is false.
  bool get canRunHeavyPrepNow;

  /// Battery level 0..100, or -1 when unknown/unavailable.
  int get batteryLevel;

  /// Whether the device is currently plugged in / charging.
  bool get isCharging;

  /// Current CPU load as a fraction 0..1, or -1 when unknown/unavailable.
  double get cpuLoad;

  /// Memory load as a fraction 0..1 (roughly `1 - MemAvailable / MemTotal`),
  /// or -1 when unknown/unavailable.
  ///
  /// Concrete default so existing fakes keep compiling; the platform
  /// implementation overrides it. Unknown never triggers a deferral.
  double get memoryLoad => -1;

  /// True when a system battery-saver / low-power mode is engaged.
  bool get isBatterySaver;

  /// Network class: `'wifi'`, `'cellular'`, or `null` when undeterminable.
  String? get networkType;

  void addListener(VoidCallback listener) {}
  void removeListener(VoidCallback listener) {}

  // ------------------------------------------------------------------
  // Pure, side-effect-free threshold helpers. These encode the gating
  // policy and are unit-tested directly so the policy is never implicit.
  // ------------------------------------------------------------------

  /// Defer heavy work while on battery with a charge below [lowThreshold].
  /// Unknown battery (-1) or a charging device never triggers this deferral.
  static bool shouldDeferDueToBattery(
    int batteryLevel,
    bool isCharging, {
    int lowThreshold = 20,
  }) {
    if (isCharging) return false;
    if (batteryLevel < 0) return false;
    return batteryLevel < lowThreshold;
  }

  /// Defer heavy work while the CPU is saturated above [highThreshold].
  /// Unknown load (-1) never triggers this deferral.
  static bool shouldDeferDueToCpu(
    double cpuLoad, {
    double highThreshold = 0.8,
  }) {
    if (cpuLoad < 0) return false;
    return cpuLoad > highThreshold;
  }

  /// Defer heavy work while memory pressure is above [highThreshold].
  /// Unknown load (-1) never triggers this deferral.
  static bool shouldDeferDueToMemory(
    double memoryLoad, {
    double highThreshold = 0.9,
  }) {
    if (memoryLoad < 0) return false;
    return memoryLoad > highThreshold;
  }
}

/// A monitor that always reports a healthy state.
///
/// Used on web (where Flutter exposes no battery/CPU sensors) and as the
/// fallback when platform monitoring is unavailable, so heavy prep is never
/// blocked purely because monitoring cannot run.
class NoopSystemMonitorService extends SystemMonitorService {
  const NoopSystemMonitorService();

  @override
  bool get canRunHeavyPrepNow => true;

  @override
  int get batteryLevel => -1;

  @override
  bool get isCharging => false;

  @override
  double get cpuLoad => -1;

  @override
  double get memoryLoad => -1;

  @override
  bool get isBatterySaver => false;

  @override
  String? get networkType => null;
}

/// One best-effort snapshot of the platform sensors consumed by the
/// [PlatformSystemMonitorService].
///
/// Every field defaults to its *unknown / healthy* value, so a partially
/// readable device never blocks prep on a signal we cannot measure.
class PlatformReadings {
  /// Battery level 0..100, or -1 when unknown.
  final int batteryLevel;

  /// Whether the device is plugged in / charging.
  final bool isCharging;

  /// CPU load 0..1, or -1 when unknown.
  final double cpuLoad;

  /// Memory load 0..1, or -1 when unknown.
  final double memoryLoad;

  /// Whether battery-saver / low-power mode is engaged.
  final bool batterySaver;

  /// `'wifi'`, `'cellular'`, or null when undeterminable.
  final String? networkType;

  const PlatformReadings({
    this.batteryLevel = -1,
    this.isCharging = false,
    this.cpuLoad = -1,
    this.memoryLoad = -1,
    this.batterySaver = false,
    this.networkType,
  });

  /// All sensors unknown; the healthy fallback.
  static const PlatformReadings unknown = PlatformReadings();
}

/// Owns every OS read behind [PlatformSystemMonitorService]: one place to
/// inject a deterministic sampler in tests instead of hitting real sensors
/// (CI load must never flake the deferral policy).
///
/// Reads are best-effort and individually guarded: a failing sensor degrades
/// to its unknown value (never blocks prep) and is logged at [w].
class PlatformSensorSampler {
  static final Logger _logger = const Logger('PlatformSensorSampler');

  const PlatformSensorSampler();

  /// Reads all sensors once. Never throws: an unexpected failure yields
  /// [PlatformReadings.unknown].
  PlatformReadings read() {
    try {
      final battery = _readBattery();
      return PlatformReadings(
        batteryLevel: battery.level,
        isCharging: battery.charging,
        cpuLoad: _readCpuLoad(),
        memoryLoad: _readMemoryLoad(),
        batterySaver: _readBatterySaver(),
        networkType: _readNetworkType(),
      );
    } catch (e) {
      _logger.w('Failed to sample system state; reporting healthy', e);
      return PlatformReadings.unknown;
    }
  }

  /// Linux 1-minute load average divided by processor count (0..1).
  double _readCpuLoad() {
    if (kIsWeb) return -1;
    try {
      final loadavg = File('/proc/loadavg').readAsStringSync();
      final load = double.parse(loadavg.split(' ').first);
      final cores = Platform.numberOfProcessors;
      if (cores > 0) {
        final v = load / cores;
        return v < 0 ? 0.0 : (v > 1 ? 1.0 : v);
      }
      return -1;
    } catch (e) {
      _logger.w('Could not read CPU load average', e);
      return -1;
    }
  }

  /// Memory load as `1 - MemAvailable / MemTotal` from `/proc/meminfo`
  /// (0..1), or -1 when the file or a field is unavailable.
  double _readMemoryLoad() {
    try {
      final meminfo = File('/proc/meminfo').readAsStringSync();
      var totalKb = -1.0;
      var availableKb = -1.0;
      for (final line in meminfo.split('\n')) {
        if (line.startsWith('MemTotal:')) {
          totalKb = _kbValue(line);
        } else if (line.startsWith('MemAvailable:')) {
          availableKb = _kbValue(line);
        }
      }
      if (totalKb <= 0 || availableKb < 0) return -1;
      final load = 1 - (availableKb / totalKb);
      return load < 0 ? 0.0 : (load > 1 ? 1.0 : load);
    } catch (e) {
      _logger.w('Could not read memory info', e);
      return -1;
    }
  }

  double _kbValue(String meminfoLine) {
    final parts = meminfoLine.split(RegExp(r'\s+'));
    if (parts.length < 2) return -1;
    return double.tryParse(parts[1]) ?? -1;
  }

  /// True when the OS reports a low-power platform profile.
  ///
  /// Linux exposes this through the ACPI `platform_profile` (`low-power`);
  /// Android's battery-saver flag has no pure-Dart source, so it needs a
  /// plugin/channel and stays unknown (false = healthy) for now.
  bool _readBatterySaver() {
    if (kIsWeb || !Platform.isLinux) return false;
    try {
      final profile = File('/sys/firmware/acpi/platform_profile');
      if (!profile.existsSync()) return false;
      return profile.readAsStringSync().trim() == 'low-power';
    } catch (e) {
      _logger.w('Could not read ACPI platform profile', e);
      return false;
    }
  }

  /// `'wifi'` when a wireless interface is up, else `'cellular'` when a
  /// mobile data interface is up, else null (e.g. ethernet or unreadable).
  String? _readNetworkType() {
    try {
      final dir = Directory('/sys/class/net');
      if (!dir.existsSync()) return null;
      var wifi = false;
      var cellular = false;
      for (final entry in dir.listSync()) {
        final segments = entry.uri.pathSegments.where((s) => s.isNotEmpty);
        if (segments.isEmpty) continue;
        final name = segments.last.toLowerCase();
        final operstate = File('${entry.path}/operstate');
        final state = operstate.existsSync()
            ? operstate.readAsStringSync().trim()
            : 'up';
        final up = state == 'up' || state == 'unknown';
        if (!up) continue;
        if (name.startsWith('wl')) {
          wifi = true;
        } else if (name.startsWith('rmnet') ||
            name.startsWith('ccmni') ||
            name.startsWith('pdp')) {
          cellular = true;
        }
      }
      if (wifi) return 'wifi';
      if (cellular) return 'cellular';
      return null;
    } catch (e) {
      _logger.w('Could not read network interfaces', e);
      return null;
    }
  }

  /// Reads `/sys/class/power_supply/BAT0|BAT1` capacity + status.
  _BatterySample _readBattery() {
    if (kIsWeb) return const _BatterySample(level: -1, charging: false);
    for (final name in ['BAT0', 'BAT1']) {
      final base = '/sys/class/power_supply/$name';
      if (!Directory(base).existsSync()) continue;
      try {
        int level = -1;
        var charging = false;
        final cap = File('$base/capacity');
        if (cap.existsSync()) {
          level = int.parse(cap.readAsStringSync().trim());
        }
        final status = File('$base/status');
        if (status.existsSync()) {
          final s = status.readAsStringSync().trim();
          charging = s == 'Charging' || s == 'Full';
        }
        return _BatterySample(level: level, charging: charging);
      } catch (e) {
        _logger.w('Failed to read battery info for $name', e);
      }
    }
    return const _BatterySample(level: -1, charging: false);
  }
}

/// A best-effort, cross-platform implementation that samples battery, CPU,
/// memory, battery-saver and network state through [PlatformSensorSampler].
///
/// Any read failure degrades to a healthy signal (never blocks prep) and is
/// logged at [w]; decisions are logged at [d]. On web, or on platforms other
/// than Linux/Android, it reports the healthy default so prep proceeds.
///
/// Tests inject a [sampler] (e.g. a fixed [PlatformReadings]) so the deferral
/// policy runs deterministically without touching real sensors; an injected
/// sampler is read on every access (no caching).
class PlatformSystemMonitorService extends SystemMonitorService {
  static final Logger _logger = const Logger('PlatformSystemMonitorService');

  static const Duration _cacheTtl = Duration(seconds: 2);

  static const PlatformSensorSampler _platformSampler = PlatformSensorSampler();

  final PlatformSensorSampler? _injectedSampler;

  PlatformReadings? _cached;
  DateTime? _cachedAt;

  PlatformSystemMonitorService({PlatformSensorSampler? sampler})
    : _injectedSampler = sampler;

  @override
  bool get canRunHeavyPrepNow {
    final sample = _readings();
    if (SystemMonitorService.shouldDeferDueToBattery(
      sample.batteryLevel,
      sample.isCharging,
    )) {
      _logger.d(
        'Deferring heavy prep: battery low (${sample.batteryLevel}%) on battery',
      );
      return false;
    }
    if (sample.batterySaver) {
      _logger.d('Deferring heavy prep: battery-saver active');
      return false;
    }
    if (SystemMonitorService.shouldDeferDueToMemory(sample.memoryLoad)) {
      _logger.d(
        'Deferring heavy prep: memory pressure (${(sample.memoryLoad * 100).toStringAsFixed(0)}%)',
      );
      return false;
    }
    if (SystemMonitorService.shouldDeferDueToCpu(sample.cpuLoad)) {
      _logger.d(
        'Deferring heavy prep: CPU load high (${(sample.cpuLoad * 100).toStringAsFixed(0)}%)',
      );
      return false;
    }
    return true;
  }

  @override
  int get batteryLevel => _readings().batteryLevel;

  @override
  bool get isCharging => _readings().isCharging;

  @override
  double get cpuLoad => _readings().cpuLoad;

  @override
  double get memoryLoad => _readings().memoryLoad;

  @override
  bool get isBatterySaver => _readings().batterySaver;

  @override
  String? get networkType => _readings().networkType;

  PlatformReadings _readings() {
    final injected = _injectedSampler;
    if (injected != null) return injected.read();
    if (kIsWeb || (!Platform.isLinux && !Platform.isAndroid)) {
      return PlatformReadings.unknown;
    }
    final now = DateTime.now();
    if (_cached != null &&
        _cachedAt != null &&
        now.difference(_cachedAt!) < _cacheTtl) {
      return _cached!;
    }
    final fresh = _platformSampler.read();
    _cached = fresh;
    _cachedAt = now;
    return fresh;
  }
}

class _BatterySample {
  final int level;
  final bool charging;

  const _BatterySample({required this.level, required this.charging});
}
