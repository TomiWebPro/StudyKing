import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/system_monitor_service.dart';

void main() {
  group('SystemMonitorService.shouldDeferDueToBattery', () {
    test('returns false when charging, even with low battery', () {
      expect(SystemMonitorService.shouldDeferDueToBattery(15, true), isFalse);
    });

    test(
      'returns false when battery is unknown (-1), regardless of charging',
      () {
        expect(
          SystemMonitorService.shouldDeferDueToBattery(-1, false),
          isFalse,
        );
        expect(SystemMonitorService.shouldDeferDueToBattery(-1, true), isFalse);
      },
    );

    test('returns true when battery is below threshold and not charging', () {
      expect(SystemMonitorService.shouldDeferDueToBattery(19, false), isTrue);
    });

    test('returns false when battery equals threshold and not charging', () {
      expect(SystemMonitorService.shouldDeferDueToBattery(20, false), isFalse);
    });

    test('returns false when battery is above threshold and not charging', () {
      expect(SystemMonitorService.shouldDeferDueToBattery(21, false), isFalse);
      expect(SystemMonitorService.shouldDeferDueToBattery(100, false), isFalse);
    });

    test('respects a custom low-threshold', () {
      expect(
        SystemMonitorService.shouldDeferDueToBattery(
          10,
          false,
          lowThreshold: 15,
        ),
        isTrue,
      );
      expect(
        SystemMonitorService.shouldDeferDueToBattery(
          15,
          false,
          lowThreshold: 15,
        ),
        isFalse,
      );
    });
  });

  group('SystemMonitorService.shouldDeferDueToCpu', () {
    test('returns false when CPU load is unknown (-1)', () {
      expect(SystemMonitorService.shouldDeferDueToCpu(-1), isFalse);
    });

    test('returns true when CPU load exceeds threshold', () {
      expect(SystemMonitorService.shouldDeferDueToCpu(0.81), isTrue);
      expect(SystemMonitorService.shouldDeferDueToCpu(1.0), isTrue);
    });

    test('returns false when CPU load equals threshold (exclusive)', () {
      expect(SystemMonitorService.shouldDeferDueToCpu(0.8), isFalse);
    });

    test('returns false when CPU load is below threshold', () {
      expect(SystemMonitorService.shouldDeferDueToCpu(0.5), isFalse);
      expect(SystemMonitorService.shouldDeferDueToCpu(0.0), isFalse);
    });

    test('respects a custom high-threshold', () {
      expect(
        SystemMonitorService.shouldDeferDueToCpu(0.7, highThreshold: 0.7),
        isFalse,
      );
      expect(
        SystemMonitorService.shouldDeferDueToCpu(0.71, highThreshold: 0.7),
        isTrue,
      );
    });
  });

  group('NoopSystemMonitorService', () {
    test('always reports healthy state (can run heavy prep)', () {
      const monitor = NoopSystemMonitorService();
      expect(monitor.canRunHeavyPrepNow, isTrue);
      expect(monitor.batteryLevel, -1);
      expect(monitor.isCharging, isFalse);
      expect(monitor.cpuLoad, -1);
      expect(monitor.isBatterySaver, isFalse);
      expect(monitor.networkType, isNull);
    });

    test('listener methods do not throw', () {
      const monitor = NoopSystemMonitorService();
      expect(() => monitor.addListener(() {}), returnsNormally);
      expect(() => monitor.removeListener(() {}), returnsNormally);
    });
  });

  group('FakeSystemMonitorService', () {
    test('can configure canRunHeavyPrepNow', () {
      final healthy = FakeSystemMonitorService(
        canRunHeavyPrepNow: true,
        batteryLevel: 80,
        isCharging: false,
        cpuLoad: 0.3,
        isBatterySaver: false,
        networkType: 'wifi',
      );
      expect(healthy.canRunHeavyPrepNow, isTrue);
      expect(healthy.batteryLevel, 80);
      expect(healthy.cpuLoad, 0.3);
      expect(healthy.networkType, 'wifi');

      final stressed = FakeSystemMonitorService(
        canRunHeavyPrepNow: false,
        batteryLevel: 15,
        isCharging: false,
        cpuLoad: 0.95,
        isBatterySaver: true,
        networkType: 'cellular',
      );
      expect(stressed.canRunHeavyPrepNow, isFalse);
      expect(stressed.batteryLevel, 15);
      expect(stressed.cpuLoad, 0.95);
      expect(stressed.isBatterySaver, isTrue);
      expect(stressed.networkType, 'cellular');
    });

    test('defaults to healthy state', () {
      final monitor = FakeSystemMonitorService();
      expect(monitor.canRunHeavyPrepNow, isTrue);
      expect(monitor.batteryLevel, -1);
      expect(monitor.isCharging, false);
      expect(monitor.cpuLoad, -1);
      expect(monitor.memoryLoad, -1);
      expect(monitor.isBatterySaver, false);
      expect(monitor.networkType, null);
    });
  });

  group('SystemMonitorService.shouldDeferDueToMemory', () {
    test('returns false when memory load is unknown (-1)', () {
      expect(SystemMonitorService.shouldDeferDueToMemory(-1), isFalse);
    });

    test('returns true when memory load exceeds the threshold', () {
      expect(SystemMonitorService.shouldDeferDueToMemory(0.91), isTrue);
      expect(SystemMonitorService.shouldDeferDueToMemory(0.95), isTrue);
      expect(SystemMonitorService.shouldDeferDueToMemory(1.0), isTrue);
    });

    test('returns false when memory load equals the threshold (exclusive)', () {
      expect(SystemMonitorService.shouldDeferDueToMemory(0.9), isFalse);
    });

    test('returns false when memory load is below the threshold', () {
      expect(SystemMonitorService.shouldDeferDueToMemory(0.0), isFalse);
      expect(SystemMonitorService.shouldDeferDueToMemory(0.5), isFalse);
    });

    test('respects a custom high-threshold', () {
      expect(
        SystemMonitorService.shouldDeferDueToMemory(0.8, highThreshold: 0.8),
        isFalse,
      );
      expect(
        SystemMonitorService.shouldDeferDueToMemory(0.81, highThreshold: 0.8),
        isTrue,
      );
    });
  });

  group('PlatformSystemMonitorService with an injected sampler', () {
    test('defers when battery-saver is active', () {
      final monitor = PlatformSystemMonitorService(
        sampler: _FixedSampler(const PlatformReadings(batterySaver: true)),
      );
      expect(monitor.isBatterySaver, isTrue);
      expect(monitor.canRunHeavyPrepNow, isFalse);
    });

    test('defers under memory pressure', () {
      final monitor = PlatformSystemMonitorService(
        sampler: _FixedSampler(const PlatformReadings(memoryLoad: 0.95)),
      );
      expect(monitor.memoryLoad, 0.95);
      expect(monitor.canRunHeavyPrepNow, isFalse);
    });

    test('unknown signals never block prep', () {
      final monitor = PlatformSystemMonitorService(
        sampler: _FixedSampler(PlatformReadings.unknown),
      );
      expect(monitor.canRunHeavyPrepNow, isTrue);
      expect(monitor.batteryLevel, -1);
      expect(monitor.cpuLoad, -1);
      expect(monitor.memoryLoad, -1);
      expect(monitor.isBatterySaver, isFalse);
      expect(monitor.networkType, isNull);
    });

    test('exposes every sampled signal through the getters', () {
      final monitor = PlatformSystemMonitorService(
        sampler: _FixedSampler(
          const PlatformReadings(
            batteryLevel: 55,
            isCharging: true,
            cpuLoad: 0.2,
            memoryLoad: 0.4,
            networkType: 'wifi',
          ),
        ),
      );
      expect(monitor.batteryLevel, 55);
      expect(monitor.isCharging, isTrue);
      expect(monitor.cpuLoad, 0.2);
      expect(monitor.memoryLoad, 0.4);
      expect(monitor.networkType, 'wifi');
      expect(monitor.canRunHeavyPrepNow, isTrue);
    });

    test('defers on low battery and high CPU like before', () {
      final lowBattery = PlatformSystemMonitorService(
        sampler: _FixedSampler(const PlatformReadings(batteryLevel: 10)),
      );
      expect(lowBattery.canRunHeavyPrepNow, isFalse);

      final charging = PlatformSystemMonitorService(
        sampler: _FixedSampler(
          const PlatformReadings(batteryLevel: 10, isCharging: true),
        ),
      );
      expect(charging.canRunHeavyPrepNow, isTrue);

      final highCpu = PlatformSystemMonitorService(
        sampler: _FixedSampler(const PlatformReadings(cpuLoad: 0.95)),
      );
      expect(highCpu.canRunHeavyPrepNow, isFalse);
    });

    test('re-reads the sampler on every access (no caching when injected)', () {
      final sampler = _MutableSampler(const PlatformReadings());
      final monitor = PlatformSystemMonitorService(sampler: sampler);
      expect(monitor.canRunHeavyPrepNow, isTrue);
      sampler.readings = const PlatformReadings(batterySaver: true);
      expect(monitor.canRunHeavyPrepNow, isFalse);
    });
  });
}

/// Sampler returning a fixed snapshot, for deterministic policy tests.
class _FixedSampler extends PlatformSensorSampler {
  final PlatformReadings readings;

  const _FixedSampler(this.readings);

  @override
  PlatformReadings read() => readings;
}

/// Sampler whose snapshot can change between reads, proving that an injected
/// sampler is not cached.
class _MutableSampler extends PlatformSensorSampler {
  PlatformReadings readings;

  _MutableSampler(this.readings);

  @override
  PlatformReadings read() => readings;
}

/// Hand-written fake [SystemMonitorService] for deterministic testing.
///
/// Mirrors the pattern documented in
/// `lib/core/services/system_monitor_service.dart` (doc comment references
/// `[FakeSystemMonitorService]` in tests). All values are configurable so
/// tests can drive the deferral logic without platform sensors.
class FakeSystemMonitorService extends SystemMonitorService {
  final bool _canRunHeavyPrepNow;
  final int _batteryLevel;
  final bool _isCharging;
  final double _cpuLoad;
  final bool _isBatterySaver;
  final String? _networkType;

  FakeSystemMonitorService({
    bool canRunHeavyPrepNow = true,
    int batteryLevel = -1,
    bool isCharging = false,
    double cpuLoad = -1,
    bool isBatterySaver = false,
    String? networkType,
  }) : _canRunHeavyPrepNow = canRunHeavyPrepNow,
       _batteryLevel = batteryLevel,
       _isCharging = isCharging,
       _cpuLoad = cpuLoad,
       _isBatterySaver = isBatterySaver,
       _networkType = networkType;

  @override
  bool get canRunHeavyPrepNow => _canRunHeavyPrepNow;

  @override
  int get batteryLevel => _batteryLevel;

  @override
  bool get isCharging => _isCharging;

  @override
  double get cpuLoad => _cpuLoad;

  @override
  bool get isBatterySaver => _isBatterySaver;

  @override
  String? get networkType => _networkType;
}
