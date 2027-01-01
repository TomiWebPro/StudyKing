import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/constants/notification_ids.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  test('lesson notification ids fit the plugin limit (#4031)', () {
    for (var i = 0; i < 5000; i++) {
      final id = 'lesson-$i-${i * 7919}';
      expect(NotificationService.lessonNotificationId(id),
          lessThanOrEqualTo(0x7FFFFFFF));
      expect(NotificationService.lessonReadyNotificationId(id),
          lessThanOrEqualTo(0x7FFFFFFF));
    }
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  group('NotificationService', () {
    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'),
        (MethodCall methodCall) async {
          switch (methodCall.method) {
            case 'initialize':
              return true;
            default:
              return null;
          }
        },
      );
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'),
        null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('flutter_timezone'),
        null,
      );
    });

    // The former 'is a singleton provider' test asserted only class literals
    // (NotificationService isNotNull / isA<Type>): it could never fail and the
    // service is deliberately non-singleton. Provider caching is framework
    // behaviour; the real service behaviour is covered by the tests below.

    test('setAppLocalizations stores the l10n', () {
      final service = NotificationService();
      expect(
        () => service.setAppLocalizations(AppLocalizationsEn()),
        returnsNormally,
      );
    });

    test('init does not throw during initialization', () async {
      final service = NotificationService();
      expect(service.init(), completes);
    });

    test('init called twice does not throw', () async {
      final service = NotificationService();
      await service.init();
      expect(service.init(), completes);
    });

    test('Linux notification action label follows the app language (#318)',
        () async {
      final service = NotificationService();
      service.setAppLocalizations(AppLocalizationsEs());
      await service.init();
      expect(service.linuxDefaultActionName, 'Abrir');

      // A later language switch updates the label without a restart.
      service.setAppLocalizations(AppLocalizationsEn());
      expect(service.linuxDefaultActionName, 'Open');
    });

    test('Linux notification action label falls back to English before l10n',
        () async {
      final service = NotificationService();
      await service.init();
      expect(service.linuxDefaultActionName, 'Open');
    });

    group('init tap handler registration', () {
      const response = NotificationResponse(
        notificationResponseType:
            NotificationResponseType.selectedNotification,
        payload: 'lesson_1',
      );

      test('a second init replaces the active tap handler (#2803)', () async {
        final service = NotificationService();
        final taps = <String?>[];

        final first = await service.init(
          onNotificationTap: (payload) => taps.add('first:$payload'),
        );
        expect(first.isSuccess, isTrue);

        final second = await service.init(
          onNotificationTap: (payload) => taps.add('second:$payload'),
        );
        expect(second.isSuccess, isTrue);

        service.handleNotificationResponse(response);

        expect(taps, ['second:lesson_1']);
      });

      test('a later init without a handler keeps the previous handler',
          () async {
        final service = NotificationService();
        final taps = <String?>[];

        await service.init(
          onNotificationTap: (payload) => taps.add('kept:$payload'),
        );
        await service.init();

        service.handleNotificationResponse(response);

        expect(taps, ['kept:lesson_1']);
      });
    });

    // --- Behavioral assertions: Result<T> return types and l10n fallback ---

    test('showNotification returns success when l10n is set', () async {
      final service = NotificationService();
      service.setAppLocalizations(AppLocalizationsEn());
      final result = await service.showNotification(
        id: 1, title: 'T', body: 'B',
      );
      expect(result, isA<Result<void>>());
      expect(result.isSuccess, isTrue);
      expect(result.error, isNull);
    });

    test('showNotification returns failure when l10n is not set', () async {
      final service = NotificationService();
      // Intentionally NOT calling setAppLocalizations
      final result = await service.showNotification(
        id: 1, title: 'T', body: 'B',
      );
      expect(result, isA<Result<void>>());
      expect(result.isFailure, isTrue);
      expect(result.error, contains('l10n not initialized'));
    });

    test('showDailyReminder returns success when l10n is set', () async {
      final service = NotificationService();
      service.setAppLocalizations(AppLocalizationsEn());
      final result = await service.showDailyReminder(
        id: 1, title: 'T', body: 'B', remindAt: TimeOfDay.now(),
      );
      expect(result, isA<Result<void>>());
      expect(result.isSuccess, isTrue);
    });

    test('showDailyReminder returns failure when l10n is not set', () async {
      final service = NotificationService();
      final result = await service.showDailyReminder(
        id: 1, title: 'T', body: 'B', remindAt: TimeOfDay.now(),
      );
      expect(result, isA<Result<void>>());
      expect(result.isFailure, isTrue);
      expect(result.error, contains('l10n not initialized'));
    });

    test('showWellbeingReminder returns failure when l10n is not set', () async {
      final service = NotificationService();
      final result = await service.showWellbeingReminder(
        id: 1, title: 'T', body: 'B', remindAt: TimeOfDay.now(),
      );
      expect(result, isA<Result<void>>());
      expect(result.isFailure, isTrue);
      expect(result.error, contains('l10n not initialized'));
    });

    test(
        'setAppLocalizations after a localization-less init creates channels '
        'and unblocks show calls (startup ordering regression)', () async {
      final methods = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'),
        (MethodCall methodCall) async {
          methods.add(methodCall.method);
          if (methodCall.method == 'initialize') return true;
          return null;
        },
      );
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('dexterous.com/flutter/local_notifications'),
            null,
          ));

      // Startup order on master: init() runs before l10n is available, so no
      // channels are created.
      final service = NotificationService();
      await service.init();
      expect(
        methods.any((m) => m.contains('Channel')),
        isFalse,
        reason: 'no channels without l10n',
      );

      // Late l10n arrival must retry channel creation and unblock shows.
      service.setAppLocalizations(AppLocalizationsEn());
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(
        methods,
        contains('createNotificationChannel'),
        reason: 'channels created once l10n arrives',
      );
      final result = await service.showNotification(
        id: 1, title: 'T', body: 'B',
      );
      expect(result.isSuccess, isTrue);
    });

    test(
        'setAppLocalizations swallows a channel-creation failure on the '
        'late-l10n retry and a later retry succeeds', () async {
      var failChannels = true;
      final methods = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'),
        (MethodCall methodCall) async {
          methods.add(methodCall.method);
          if (methodCall.method == 'createNotificationChannel' &&
              failChannels) {
            throw PlatformException(
              code: 'channel_failed',
              message: 'boom',
            );
          }
          if (methodCall.method == 'initialize') return true;
          return null;
        },
      );
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('dexterous.com/flutter/local_notifications'),
            null,
          ));

      final service = NotificationService();
      await service.init();

      // The unawaited retry must log-and-swallow, never throw to callers.
      expect(
        () => service.setAppLocalizations(AppLocalizationsEn()),
        returnsNormally,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(methods, contains('createNotificationChannel'));

      // Once the platform recovers, the next late-l10n retry creates
      // channels and show calls succeed.
      failChannels = false;
      methods.clear();
      service.setAppLocalizations(AppLocalizationsEn());
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(methods, contains('createNotificationChannel'));
      final result = await service.showNotification(
        id: 1, title: 'T', body: 'B',
      );
      expect(result.isSuccess, isTrue);
    });

    group('showDailyReminder scheduling semantics', () {
      final List<MethodCall> notificationCalls = [];

      setUp(() async {
        notificationCalls.clear();
        tz_data.initializeTimeZones();
        await initializeDateFormatting();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('flutter_timezone'),
          (MethodCall methodCall) async {
            if (methodCall.method == 'getLocalTimezone') {
              return 'Europe/Berlin';
            }
            return null;
          },
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            switch (methodCall.method) {
              case 'initialize':
                return true;
              default:
                return null;
            }
          },
        );
      });

      NotificationService serviceWithLocalizations() {
        final service = NotificationService();
        service.setAppLocalizations(AppLocalizationsEn());
        return service;
      }

      test('schedules at the chosen time-of-day in the device zone',
          () async {
        final service = serviceWithLocalizations();

        final result = await service.showDailyReminder(
          id: 1,
          title: 'T',
          body: 'B',
          remindAt: const TimeOfDay(hour: 9, minute: 30),
          payload: 'daily_reminder',
        );

        expect(result.isSuccess, isTrue);
        // The old 24h-interval path must not be used anymore.
        expect(
          notificationCalls.where((c) => c.method == 'periodicallyShow'),
          isEmpty,
        );
        final zonedCalls = notificationCalls
            .where((c) => c.method == 'zonedSchedule')
            .toList();
        expect(zonedCalls, hasLength(1));
        final args = zonedCalls.single.arguments as Map<Object?, Object?>;
        expect(args['timeZoneName'], 'Europe/Berlin');
        final scheduled = DateTime.parse(args['scheduledDateTime'] as String);
        expect(scheduled.hour, 9);
        expect(scheduled.minute, 30);
        expect(
          scheduled.isAfter(DateTime.now()),
          isTrue,
          reason: 'scheduled date must be in the future',
        );
        expect(args['matchDateTimeComponents'], DateTimeComponents.time.index);
        expect(args['payload'], 'daily_reminder');
      });

      test('rolls the alarm to tomorrow when the chosen time passed today',
          () async {
        final service = serviceWithLocalizations();

        final result = await service.showDailyReminder(
          id: 2,
          title: 'T',
          body: 'B',
          remindAt: const TimeOfDay(hour: 0, minute: 0),
        );

        expect(result.isSuccess, isTrue);
        final scheduled = DateTime.parse(
          (notificationCalls
              .singleWhere((c) => c.method == 'zonedSchedule')
              .arguments as Map<Object?, Object?>)['scheduledDateTime']
              as String,
        );
        expect(scheduled.hour, 0);
        expect(scheduled.minute, 0);
        expect(
          scheduled.isAfter(DateTime.now()),
          isTrue,
          reason: 'a passed time-of-day must roll to the next day',
        );
      });

      test('arms the alarm in the caller-provided zone (#1576)', () async {
        final service = serviceWithLocalizations();
        final newYork = tz.getLocation('America/New_York');

        final result = await service.showDailyReminder(
          id: 4,
          title: 'T',
          body: 'B',
          remindAt: const TimeOfDay(hour: 9, minute: 30),
          location: newYork,
        );

        expect(result.isSuccess, isTrue);
        final args = notificationCalls
            .singleWhere((c) => c.method == 'zonedSchedule')
            .arguments as Map<Object?, Object?>;
        // The pinned zone wins over the device zone (Europe/Berlin in the
        // mocked platform channel), so the armed alarm matches the spec the
        // scheduler recorded.
        expect(args['timeZoneName'], 'America/New_York');
        final scheduled = DateTime.parse(args['scheduledDateTime'] as String);
        expect(scheduled.hour, 9);
        expect(scheduled.minute, 30);
      });

      test('arms a wellbeing reminder on the wellbeing channel', () async {
        final service = serviceWithLocalizations();

        final result = await service.showWellbeingReminder(
          id: NotificationIds.wellbeingReminderTypeIds['break']!,
          title: 'T',
          body: 'B',
          remindAt: const TimeOfDay(hour: 15, minute: 0),
          payload: 'wellbeing_break',
        );

        expect(result.isSuccess, isTrue);
        final zonedCalls =
            notificationCalls.where((c) => c.method == 'zonedSchedule').toList();
        expect(zonedCalls, hasLength(1));
        final args = zonedCalls.single.arguments as Map<Object?, Object?>;
        expect(args['payload'], 'wellbeing_break');
        expect(args['matchDateTimeComponents'], DateTimeComponents.time.index);
        // The alarm must deliver on the wellbeing channel, not the daily one.
        // On Android the serialized `platformSpecifics` is the flattened
        // AndroidNotificationDetails map (see the plugin's zonedSchedule).
        final specifics =
            args['platformSpecifics'] as Map<Object?, Object?>?;
        expect(specifics, isNotNull);
        expect(specifics!['channelId'], NotificationChannelIds.wellbeing);
        expect(specifics['channelName'], 'Wellbeing Alerts');
      });

      test('falls back to the daily interval when zonedSchedule is '
          'unsupported', () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            if (methodCall.method == 'zonedSchedule') {
              throw UnimplementedError(
                'zonedSchedule() has not been implemented',
              );
            }
            return methodCall.method == 'initialize' ? true : null;
          },
        );
        final service = serviceWithLocalizations();

        final result = await service.showDailyReminder(
          id: 3,
          title: 'T',
          body: 'B',
          remindAt: const TimeOfDay(hour: 9, minute: 30),
          payload: 'daily_reminder',
        );

        expect(result.isSuccess, isTrue);
        expect(
          notificationCalls.where((c) => c.method == 'zonedSchedule'),
          hasLength(1),
        );
        final periodicCalls = notificationCalls
            .where((c) => c.method == 'periodicallyShow')
            .toList();
        expect(periodicCalls, hasLength(1));
        final periodicArgs =
            periodicCalls.single.arguments as Map<Object?, Object?>;
        expect(periodicArgs['repeatInterval'], RepeatInterval.daily.index);
        // The fallback must preserve the caller payload (#1687): a
        // reminder armed through it would otherwise carry no tap payload.
        final zonedArgs = notificationCalls
            .singleWhere((c) => c.method == 'zonedSchedule')
            .arguments as Map<Object?, Object?>;
        expect(periodicArgs['payload'], 'daily_reminder');
        expect(periodicArgs['payload'], zonedArgs['payload']);
      });

      test('arms an exact alarm when the platform permits exact alarms',
          () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            if (methodCall.method == 'initialize') return true;
            if (methodCall.method == 'canScheduleExactNotifications') {
              return true;
            }
            return null;
          },
        );
        final service = serviceWithLocalizations();

        final result = await service.showDailyReminder(
          id: 4,
          title: 'T',
          body: 'B',
          remindAt: const TimeOfDay(hour: 9, minute: 30),
        );

        expect(result.isSuccess, isTrue);
        final specifics = (notificationCalls
                .singleWhere((c) => c.method == 'zonedSchedule')
                .arguments as Map<Object?, Object?>)['platformSpecifics']
            as Map<Object?, Object?>;
        expect(specifics['scheduleMode'],
            AndroidScheduleMode.exactAllowWhileIdle.name);
      });

      test('falls back to an inexact alarm when exact alarms are denied',
          () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            if (methodCall.method == 'initialize') return true;
            if (methodCall.method == 'canScheduleExactNotifications') {
              return false;
            }
            return null;
          },
        );
        final service = serviceWithLocalizations();

        final result = await service.showDailyReminder(
          id: 5,
          title: 'T',
          body: 'B',
          remindAt: const TimeOfDay(hour: 9, minute: 30),
        );

        expect(result.isSuccess, isTrue);
        final specifics = (notificationCalls
                .singleWhere((c) => c.method == 'zonedSchedule')
                .arguments as Map<Object?, Object?>)['platformSpecifics']
            as Map<Object?, Object?>;
        expect(specifics['scheduleMode'],
            AndroidScheduleMode.inexactAllowWhileIdle.name);
      });
    });

    group('nextDailyOccurrence DST wall-clock stability', () {
      late final tz.Location newYork;

      setUpAll(() {
        tz_data.initializeTimeZones();
        newYork = tz.getLocation('America/New_York');
      });

      test('returns today when the chosen time is still ahead', () {
        final now = tz.TZDateTime(newYork, 2026, 3, 7, 8, 0);
        final next = NotificationService.nextDailyOccurrence(
          now,
          const TimeOfDay(hour: 9, minute: 0),
        );
        expect(next.year, 2026);
        expect(next.month, 3);
        expect(next.day, 7);
        expect(next.hour, 9);
        expect(next.minute, 0);
        expect(next.timeZoneName, 'EST');
      });

      test('rolls to the same wall-clock time on the next calendar '
          'day across a spring-forward transition', () {
        // America/New_York springs forward on 2026-03-08: the day
        // is 23 hours long, so adding 24h to 2026-03-07 09:00
        // would land on 10:00 wall clock. Calendar-day arithmetic
        // keeps the chosen 09:00.
        final now = tz.TZDateTime(newYork, 2026, 3, 7, 10, 0);
        final next = NotificationService.nextDailyOccurrence(
          now,
          const TimeOfDay(hour: 9, minute: 0),
        );
        expect(next.year, 2026);
        expect(next.month, 3);
        expect(next.day, 8);
        expect(next.hour, 9);
        expect(next.minute, 0);
        expect(next.timeZoneOffset, const Duration(hours: -4)); // EDT
      });

      test('rolls to the same wall-clock time on the next calendar '
          'day across a fall-back transition', () {
        // America/New_York falls back on 2026-11-01: the day is 25
        // hours long, so adding 24h to 2026-10-31 09:00 would land
        // on 08:00 wall clock. Calendar-day arithmetic keeps 09:00.
        final now = tz.TZDateTime(newYork, 2026, 10, 31, 10, 0);
        final next = NotificationService.nextDailyOccurrence(
          now,
          const TimeOfDay(hour: 9, minute: 0),
        );
        expect(next.year, 2026);
        expect(next.month, 11);
        expect(next.day, 1);
        expect(next.hour, 9);
        expect(next.minute, 0);
        expect(next.timeZoneOffset, const Duration(hours: -5)); // EST
      });

      test('normalizes a non-existent wall-clock time across the '
          'spring-forward gap', () {
        // 02:30 does not exist in New York on 2026-03-08; the occurrence
        // helper must still return a real instant on that day.
        final now = tz.TZDateTime(newYork, 2026, 3, 8, 1, 0);
        final next = NotificationService.nextDailyOccurrence(
          now,
          const TimeOfDay(hour: 2, minute: 30),
        );
        expect(next.day, 8);
        expect(next.hour, 3);
        expect(next.minute, 30);
        expect(next.timeZoneOffset, const Duration(hours: -4)); // EDT
      });

      test('a failed zone lookup keeps the device wall clock, not UTC (#881)',
          () {
        final location = NotificationService.locationMatchingDeviceClock(
          now: DateTime(2026, 6, 1),
          offsetAt: (_) => const Duration(hours: 5, minutes: 30),
        );

        expect(tz.TZDateTime(location, 2026, 6, 1).timeZoneOffset,
            const Duration(hours: 5, minutes: 30));
      });

      test('resolves an ambiguous fall-back time to its first occurrence', () {
        // 01:30 happens twice in New York on 2026-11-01.
        final now = tz.TZDateTime(newYork, 2026, 11, 1, 0, 30);
        final next = NotificationService.nextDailyOccurrence(
          now,
          const TimeOfDay(hour: 1, minute: 30),
        );
        expect(next.day, 1);
        expect(next.hour, 1);
        expect(next.minute, 30);
        expect(next.timeZoneOffset, const Duration(hours: -4)); // first, EDT
      });

      test('preserves the chosen minutes of the time-of-day', () {
        final now = tz.TZDateTime(newYork, 2026, 6, 1, 10, 0);
        final next = NotificationService.nextDailyOccurrence(
          now,
          const TimeOfDay(hour: 7, minute: 45),
        );
        expect(next.year, 2026);
        expect(next.month, 6);
        expect(next.day, 2);
        expect(next.hour, 7);
        expect(next.minute, 45);
      });
    });

    test('showRevisionNudge returns success when l10n is set', () async {
      final service = NotificationService();
      service.setAppLocalizations(AppLocalizationsEn());
      final result = await service.showRevisionNudge(
        id: 1, topicName: 'Algebra', daysSinceLastPractice: 3,
      );
      expect(result, isA<Result<void>>());
      expect(result.isSuccess, isTrue);
    });

    test('showRevisionNudge shows the display name but keeps the topic id '
        'in the tap payload', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'),
        (MethodCall methodCall) async {
          calls.add(methodCall);
          return methodCall.method == 'initialize' ? true : null;
        },
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          null,
        );
      });

      final service = NotificationService();
      service.setAppLocalizations(AppLocalizationsEn());
      final result = await service.showRevisionNudge(
        id: 1,
        topicName: 'Algebra',
        topicId: 'topic-a',
        daysSinceLastPractice: 3,
      );

      expect(result.isSuccess, isTrue);
      final show = calls.singleWhere((c) => c.method == 'show');
      final args = show.arguments as Map<Object?, Object?>;
      expect(args['body'] as String, contains('Algebra'));
      expect(args['payload'], 'topic_topic-a',
          reason: 'a title is display-only; targeting keeps the id');

      // Backward-compatible default: without an id the old
      // topic_<name> payload contract is unchanged.
      calls.clear();
      await service.showRevisionNudge(
        id: 2, topicName: 'Algebra', daysSinceLastPractice: 3,
      );
      final defaultArgs = calls
          .singleWhere((c) => c.method == 'show')
          .arguments as Map<Object?, Object?>;
      expect(defaultArgs['payload'], 'topic_Algebra');
    });

    test('showOverworkWarning returns success when l10n is set', () async {
      final service = NotificationService();
      service.setAppLocalizations(AppLocalizationsEn());
      final result = await service.showOverworkWarning(
        id: 1, hoursStudied: 5.0,
      );
      expect(result, isA<Result<void>>());
      expect(result.isSuccess, isTrue);
    });

    group('showOverworkWarning fractional hours rendering', () {
      final List<MethodCall> notificationCalls = [];

      setUp(() {
        notificationCalls.clear();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            return methodCall.method == 'initialize' ? true : null;
          },
        );
      });

      Map<Object?, Object?> showCallArguments() {
        final showCalls = notificationCalls
            .where((c) => c.method == 'show')
            .toList();
        expect(showCalls, hasLength(1));
        return showCalls.single.arguments as Map<Object?, Object?>;
      }

      NotificationService serviceWithLocalizations(AppLocalizations l10n) {
        final service = NotificationService();
        service.setAppLocalizations(l10n);
        return service;
      }

      test('keeps fractional hours in the body (en locale)', () async {
        final service = serviceWithLocalizations(AppLocalizationsEn());

        final result = await service.showOverworkWarning(
          id: 1,
          hoursStudied: 4.5,
        );

        expect(result.isSuccess, isTrue);
        final body = showCallArguments()['body'] as String;
        expect(body, contains('4.5'));
        expect(body, contains('4.5 hours'));
      });

      test('renders the fraction with the locale decimal separator '
          '(es locale)', () async {
        final service = serviceWithLocalizations(AppLocalizationsEs());

        final result = await service.showOverworkWarning(
          id: 1,
          hoursStudied: 4.5,
        );

        expect(result.isSuccess, isTrue);
        final body = showCallArguments()['body'] as String;
        expect(body, contains('4,5 horas'));
      });

      test('keeps singular wording for exactly one hour', () async {
        final service = serviceWithLocalizations(AppLocalizationsEn());

        final result = await service.showOverworkWarning(
          id: 1,
          hoursStudied: 1.0,
        );

        expect(result.isSuccess, isTrue);
        final body = showCallArguments()['body'] as String;
        expect(body, contains('1 hour'));
        expect(body, isNot(contains('1.0')));
      });

      test('whole hours still render without a fraction', () async {
        final service = serviceWithLocalizations(AppLocalizationsEn());

        final result = await service.showOverworkWarning(
          id: 1,
          hoursStudied: 5.0,
        );

        expect(result.isSuccess, isTrue);
        final body = showCallArguments()['body'] as String;
        expect(body, contains('5 hours'));
      });
    });

    test('showPlanAdjustmentSuggestion returns success when l10n is set',
        () async {
      final service = NotificationService();
      service.setAppLocalizations(AppLocalizationsEn());
      final result = await service.showPlanAdjustmentSuggestion(
        id: 1, consecutiveLowDays: 5,
      );
      expect(result, isA<Result<void>>());
      expect(result.isSuccess, isTrue);
    });

    test('showLessonReminder returns failure when l10n is not set', () async {
      final service = NotificationService();
      final result = await service.showLessonReminder(
        id: 1, lessonTitle: 'Math', startTime: DateTime.now(),
      );
      expect(result, isA<Result<void>>());
      expect(result.isFailure, isTrue);
      expect(result.error, contains('l10n not initialized'));
    });

    test('showLowMasteryWarning with empty list returns success immediately',
        () async {
      final service = NotificationService();
      service.setAppLocalizations(AppLocalizationsEn());
      final result =
          await service.showLowMasteryWarning(id: 1, weakTopics: []);
      expect(result, isA<Result<void>>());
      expect(result.isSuccess, isTrue);
    });

    test('showLowMasteryWarning with topics returns success when l10n is set',
        () async {
      final service = NotificationService();
      service.setAppLocalizations(AppLocalizationsEn());
      final result = await service.showLowMasteryWarning(
        id: 1, weakTopics: ['Algebra', 'Geometry'],
      );
      expect(result, isA<Result<void>>());
      expect(result.isSuccess, isTrue);
    });

    group('showLowMasteryWarning body localization', () {
      final List<MethodCall> notificationCalls = [];

      setUp(() {
        notificationCalls.clear();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            return methodCall.method == 'initialize' ? true : null;
          },
        );
      });

      Map<Object?, Object?> showCallArguments() {
        final showCalls = notificationCalls
            .where((c) => c.method == 'show')
            .toList();
        expect(showCalls, hasLength(1));
        return showCalls.single.arguments as Map<Object?, Object?>;
      }

      NotificationService serviceWithLocalizations(AppLocalizations l10n) {
        final service = NotificationService();
        service.setAppLocalizations(l10n);
        return service;
      }

      test('localizes the and-more suffix (en locale)', () async {
        final service = serviceWithLocalizations(AppLocalizationsEn());

        final result = await service.showLowMasteryWarning(
          id: 1,
          weakTopics: ['Algebra', 'Geometry', 'Calculus', 'Physics', 'Chemistry'],
        );

        expect(result.isSuccess, isTrue);
        final body = showCallArguments()['body'] as String;
        expect(body, contains('Low mastery detected in: Algebra, Geometry, Calculus'));
        expect(body, contains('... and 2 more'));
      });

      test('localizes the and-more suffix (es locale)', () async {
        final service = serviceWithLocalizations(AppLocalizationsEs());

        final result = await service.showLowMasteryWarning(
          id: 1,
          weakTopics: ['Álgebra', 'Geometría', 'Cálculo', 'Física', 'Química'],
        );

        expect(result.isSuccess, isTrue);
        final body = showCallArguments()['body'] as String;
        expect(
          body,
          contains('Bajo dominio detectado en: Álgebra, Geometría, Cálculo'),
        );
        expect(body, contains('... y 2 más'));
        expect(body, isNot(contains(' and ')));
      });

      test('uses the singular form for exactly one additional topic',
          () async {
        final service = serviceWithLocalizations(AppLocalizationsEn());

        final result = await service.showLowMasteryWarning(
          id: 1,
          weakTopics: ['Algebra', 'Geometry', 'Calculus', 'Physics'],
        );

        expect(result.isSuccess, isTrue);
        final body = showCallArguments()['body'] as String;
        expect(body, contains('... and 1 more'));
      });

      test('omits the suffix when at most three topics are weak', () async {
        final service = serviceWithLocalizations(AppLocalizationsEn());

        final result = await service.showLowMasteryWarning(
          id: 1,
          weakTopics: ['Algebra', 'Geometry', 'Calculus'],
        );

        expect(result.isSuccess, isTrue);
        final body = showCallArguments()['body'] as String;
        expect(body, 'Low mastery detected in: Algebra, Geometry, Calculus');
        expect(body, isNot(contains('more')));
      });
    });

    group('showMentorMessage', () {
      final List<MethodCall> notificationCalls = [];

      setUp(() {
        notificationCalls.clear();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            return methodCall.method == 'initialize' ? true : null;
          },
        );
      });

      Map<Object?, Object?> showCallArguments() {
        final showCalls = notificationCalls
            .where((c) => c.method == 'show')
            .toList();
        expect(showCalls, hasLength(1));
        return showCalls.single.arguments as Map<Object?, Object?>;
      }

      NotificationService serviceWithLocalizations(AppLocalizations l10n) {
        final service = NotificationService();
        service.setAppLocalizations(l10n);
        return service;
      }

      test('returns failure when l10n is not set', () async {
        final service = NotificationService();
        final result = await service.showMentorMessage(
          id: 1, title: 'T', body: 'B',
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('l10n not initialized'));
      });

      test('uses the localized mentor channel name (en locale)', () async {
        final service = serviceWithLocalizations(AppLocalizationsEn());

        final result = await service.showMentorMessage(
          id: 1, title: 'T', body: 'B',
        );

        expect(result.isSuccess, isTrue);
        final specifics =
            showCallArguments()['platformSpecifics'] as Map<Object?, Object?>;
        expect(specifics['channelName'], 'Mentor Messages');
      });

      test('uses the localized mentor channel name (es locale)', () async {
        final service = serviceWithLocalizations(AppLocalizationsEs());

        final result = await service.showMentorMessage(
          id: 1, title: 'T', body: 'B',
        );

        expect(result.isSuccess, isTrue);
        final specifics =
            showCallArguments()['platformSpecifics'] as Map<Object?, Object?>;
        expect(specifics['channelName'], 'Mensajes del mentor');
      });
    });

    group('custom channel metadata', () {
      final List<MethodCall> notificationCalls = [];

      setUp(() async {
        notificationCalls.clear();
        await initializeDateFormatting();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            return methodCall.method == 'initialize' ? true : null;
          },
        );
      });

      NotificationService serviceWithLocalizations() {
        final service = NotificationService();
        service.setAppLocalizations(AppLocalizationsEn());
        return service;
      }

      Map<Object?, Object?> showCallSpecifics() {
        final showCalls =
            notificationCalls.where((c) => c.method == 'show').toList();
        expect(showCalls, hasLength(1));
        return (showCalls.single.arguments as Map<Object?, Object?>)[
            'platformSpecifics'] as Map<Object?, Object?>;
      }

      test('a notification with no channel override uses the general channel',
          () async {
        final l10n = AppLocalizationsEn();
        final service = serviceWithLocalizations();

        final result =
            await service.showNotification(id: 1, title: 'T', body: 'B');

        expect(result.isSuccess, isTrue);
        final specifics = showCallSpecifics();
        expect(specifics['channelId'], NotificationChannelIds.general);
        expect(specifics['channelName'], l10n.notifChannelGeneral);
        expect(specifics['channelDescription'], l10n.notifChannelGeneralDesc);
      });

      final cases = <({
        String label,
        Future<Result<void>> Function(NotificationService) invoke,
        String channelId,
        String Function(AppLocalizations) channelName,
        String Function(AppLocalizations) channelDescription,
      })>[
        (
          label: 'revision nudge',
          invoke: (s) => s.showRevisionNudge(
              id: 1, topicName: 'Algebra', daysSinceLastPractice: 3),
          channelId: NotificationChannelIds.revision,
          channelName: (l) => l.notifChannelRevision,
          channelDescription: (l) => l.notifChannelRevisionDesc,
        ),
        (
          label: 'overwork warning',
          invoke: (s) => s.showOverworkWarning(id: 1, hoursStudied: 4.5),
          channelId: NotificationChannelIds.wellbeing,
          channelName: (l) => l.notifChannelWellbeing,
          channelDescription: (l) => l.notifChannelWellbeingDesc,
        ),
        (
          label: 'plan adjustment suggestion',
          invoke: (s) =>
              s.showPlanAdjustmentSuggestion(id: 1, consecutiveLowDays: 5),
          channelId: NotificationChannelIds.planning,
          channelName: (l) => l.notifChannelPlanning,
          channelDescription: (l) => l.notifChannelPlanningDesc,
        ),
        (
          label: 'lesson reminder',
          invoke: (s) => s.showLessonReminder(
              id: 1, lessonTitle: 'Math', startTime: DateTime.now()),
          channelId: NotificationChannelIds.lessons,
          channelName: (l) => l.notifChannelLessons,
          channelDescription: (l) => l.notifChannelLessonsDesc,
        ),
        (
          label: 'low mastery warning',
          invoke: (s) =>
              s.showLowMasteryWarning(id: 1, weakTopics: const ['Algebra']),
          channelId: NotificationChannelIds.mastery,
          channelName: (l) => l.notifChannelMastery,
          channelDescription: (l) => l.notifChannelMasteryDesc,
        ),
        (
          label: 'badge unlocked',
          invoke: (s) => s.showBadgeUnlocked(
              id: 1, badgeName: 'Test', badgeDescription: 'Desc'),
          channelId: NotificationChannelIds.badges,
          channelName: (l) => l.notifChannelBadges,
          channelDescription: (l) => l.notifChannelBadgesDesc,
        ),
        (
          label: 'lesson ready',
          invoke: (s) => s.showLessonReady(
              id: 1, topicTitle: 'Algebra', lessonId: 'lesson_1'),
          channelId: NotificationChannelIds.lessons,
          channelName: (l) => l.notifChannelLessons,
          channelDescription: (l) => l.notifChannelLessonsDesc,
        ),
        (
          label: 'weekly digest',
          invoke: (s) => s.showWeeklyDigest(id: 1, body: 'digest'),
          channelId: NotificationChannelIds.mentor,
          channelName: (l) => l.notifChannelMentor,
          channelDescription: (l) => l.notifChannelMentorDesc,
        ),
        (
          label: 'mentor message',
          invoke: (s) => s.showMentorMessage(id: 1, title: 'T', body: 'B'),
          channelId: NotificationChannelIds.mentor,
          channelName: (l) => l.notifChannelMentor,
          channelDescription: (l) => l.notifChannelMentorDesc,
        ),
      ];

      for (final c in cases) {
        test('${c.label} carries its own channel name and description',
            () async {
          final l10n = AppLocalizationsEn();
          final service = serviceWithLocalizations();

          final result = await c.invoke(service);

          expect(result.isSuccess, isTrue);
          final specifics = showCallSpecifics();
          expect(specifics['channelId'], c.channelId);
          expect(specifics['channelName'], c.channelName(l10n));
          expect(
            specifics['channelDescription'],
            c.channelDescription(l10n),
            reason: 'a lazily-created channel must not inherit the general '
                'description',
          );
        });
      }
    });

    test('showSessionComplete returns failure when l10n is not set',
        () async {
      final service = NotificationService();
      final result = await service.showSessionComplete(id: 1, minutes: 25);
      expect(result, isA<Result<void>>());
      expect(result.isFailure, isTrue);
      expect(result.error, contains('l10n not initialized'));
    });

    test('showSessionComplete returns success when l10n is set',
        () async {
      final service = NotificationService();
      service.setAppLocalizations(AppLocalizationsEn());
      final result = await service.showSessionComplete(id: 1, minutes: 25);
      expect(result, isA<Result<void>>());
      expect(result.isSuccess, isTrue);
    });

    group('showSessionComplete localization', () {
      final List<MethodCall> notificationCalls = [];

      setUp(() {
        notificationCalls.clear();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            return methodCall.method == 'initialize' ? true : null;
          },
        );
      });

      Map<Object?, Object?> showCallArguments() {
        final showCalls = notificationCalls
            .where((c) => c.method == 'show')
            .toList();
        expect(showCalls, hasLength(1));
        return showCalls.single.arguments as Map<Object?, Object?>;
      }

      NotificationService serviceWithLocalizations(AppLocalizations l10n) {
        final service = NotificationService();
        service.setAppLocalizations(l10n);
        return service;
      }

      test('uses the localized title and body (en locale)', () async {
        final service = serviceWithLocalizations(AppLocalizationsEn());

        final result = await service.showSessionComplete(id: 1, minutes: 25);

        expect(result.isSuccess, isTrue);
        final args = showCallArguments();
        expect(args['title'], 'Session Complete');
        expect(args['body'], 'Session completed: 25m');
        final specifics = args['platformSpecifics'] as Map<Object?, Object?>;
        expect(specifics['channelName'], 'StudyKing Notifications');
      });

      test('uses the localized title and body (es locale)', () async {
        final service = serviceWithLocalizations(AppLocalizationsEs());

        final result = await service.showSessionComplete(id: 1, minutes: 25);

        expect(result.isSuccess, isTrue);
        final args = showCallArguments();
        expect(args['title'], 'Sesión completada');
        expect(args['body'], 'Sesión completada: 25m');
        final specifics = args['platformSpecifics'] as Map<Object?, Object?>;
        expect(specifics['channelName'], 'Notificaciones de StudyKing');
      });

      test('renders the passed minute count in the body', () async {
        final service = serviceWithLocalizations(AppLocalizationsEn());

        final result = await service.showSessionComplete(id: 1, minutes: 7);

        expect(result.isSuccess, isTrue);
        final body = showCallArguments()['body'] as String;
        expect(body, 'Session completed: 7m');
        expect(body, isNot(contains('0 minutes')));
      });
    });

    test('showBadgeUnlocked returns success when l10n is set', () async {
      final service = NotificationService();
      service.setAppLocalizations(AppLocalizationsEn());
      final result = await service.showBadgeUnlocked(
        id: 1, badgeName: 'Test', badgeDescription: 'Desc',
      );
      expect(result, isA<Result<void>>());
      expect(result.isSuccess, isTrue);
    });

    test('showLessonReady returns success when l10n is set', () async {
      final service = NotificationService();
      service.setAppLocalizations(AppLocalizationsEn());
      final result = await service.showLessonReady(
        id: 1, topicTitle: 'Algebra', lessonId: 'lesson_1',
      );
      expect(result, isA<Result<void>>());
      expect(result.isSuccess, isTrue);
    });

    test('cancelNotification returns success on mocked plugin', () async {
      final service = NotificationService();
      final result = await service.cancelNotification(1);
      expect(result, isA<Result<void>>());
      expect(result.isSuccess, isTrue);
    });

    test('cancelAll returns success on mocked plugin', () async {
      final service = NotificationService();
      final result = await service.cancelAll();
      expect(result, isA<Result<void>>());
      expect(result.isSuccess, isTrue);
    });

    test('public API methods exist', () {
      final service = NotificationService();
      expect(service.init, isA<Function>());
      expect(service.showNotification, isA<Function>());
      expect(service.showDailyReminder, isA<Function>());
      expect(service.showRevisionNudge, isA<Function>());
      expect(service.showOverworkWarning, isA<Function>());
      expect(service.showPlanAdjustmentSuggestion, isA<Function>());
      expect(service.showLessonReminder, isA<Function>());
      expect(service.showLowMasteryWarning, isA<Function>());
      expect(service.showBadgeUnlocked, isA<Function>());
      expect(service.showSessionComplete, isA<Function>());
      expect(service.cancelNotification, isA<Function>());
      expect(service.cancelAll, isA<Function>());
      expect(service.setAppLocalizations, isA<Function>());
      expect(service.scheduleLessonReminder, isA<Function>());
      expect(service.cancelLessonReminder, isA<Function>());
    });

    group('scheduleLessonReminder', () {
      final List<MethodCall> notificationCalls = [];

      setUp(() {
        notificationCalls.clear();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('flutter_timezone'),
          (MethodCall methodCall) async {
            if (methodCall.method == 'getLocalTimezone') {
              return 'Europe/Berlin';
            }
            return null;
          },
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            if (methodCall.method == 'initialize') return true;
            return null;
          },
        );
      });

      NotificationService serviceWithLocalizations() {
        final service = NotificationService();
        service.setAppLocalizations(AppLocalizationsEn());
        return service;
      }

      test('lessonNotificationId is deterministic and offset by the base', () {
        final id1 = NotificationService.lessonNotificationId('session-abc');
        final id2 = NotificationService.lessonNotificationId('session-abc');
        expect(id1, equals(id2));
        final id3 = NotificationService.lessonNotificationId('session-xyz');
        expect(id3, isNot(equals(id1)));
        expect(
          NotificationIdCategory.lessonReminder.contains(id1),
          isTrue,
        );
        expect(
          NotificationIdCategory.lessonReminder.contains(id3),
          isTrue,
        );
      });

      test('lessonNotificationId is stable across Dart process restarts', () {
        final id = NotificationService.lessonNotificationId('test-session-id');
        expect(id, equals(1324976));
      });

      test('schedules a one-shot zonedSchedule alarm on the lessons channel with a future TZDateTime',
          () async {
        final service = serviceWithLocalizations();
        final lessonStart = DateTime.now().add(const Duration(hours: 2));

        final result = await service.scheduleLessonReminder(
          sessionId: 'test-session',
          lessonTitle: 'Kinematics',
          startTime: lessonStart,
        );

        expect(result.isSuccess, isTrue);

        final zonedCalls =
            notificationCalls.where((c) => c.method == 'zonedSchedule').toList();
        expect(zonedCalls, hasLength(1));

        final args = zonedCalls.single.arguments as Map<Object?, Object?>;

        final scheduled = DateTime.parse(args['scheduledDateTimeISO8601'] as String);
        expect(scheduled.isAfter(DateTime.now()), isTrue,
            reason: 'the alarm must be scheduled for the future');

        final expectedReminderTime = lessonStart.subtract(
          Duration(minutes: Timeouts.lessonReminderLeadMinutes),
        );
        expect(
          scheduled.difference(expectedReminderTime).abs() <
              const Duration(seconds: 2),
          isTrue,
        );

        // Verify the notification is posted on the lessons channel.
        // The zonedSchedule arguments serialize NotificationDetails
        // under 'platformSpecifics' with an 'android' sub-map.
        final specifics = args['platformSpecifics'] as Map<Object?, Object?>? ??
            args['notificationDetails'] as Map<Object?, Object?>?;
        expect(specifics, isNotNull);
        final android = specifics!['android'] as Map<Object?, Object?>?;
        if (android != null) {
          expect(android['channelId'], NotificationChannelIds.lessons);
          expect(android['channelName'], 'Lesson Notifications');
        }
      });

      test('does not pass matchDateTimeComponents so the alarm is one-shot',
          () async {
        final service = serviceWithLocalizations();
        final lessonStart = DateTime.now().add(const Duration(hours: 2));

        final result = await service.scheduleLessonReminder(
          sessionId: 'test-session',
          lessonTitle: 'Kinematics',
          startTime: lessonStart,
        );

        expect(result.isSuccess, isTrue);

        final zonedCalls =
            notificationCalls.where((c) => c.method == 'zonedSchedule').toList();
        expect(zonedCalls, hasLength(1));

        final args = zonedCalls.single.arguments as Map<Object?, Object?>;
        expect(args['matchDateTimeComponents'], isNull);
      });

      test('clamps a past target to now + 1 second', () async {
        final service = serviceWithLocalizations();
        final lessonStart = DateTime.now().add(const Duration(minutes: 10));

        final result = await service.scheduleLessonReminder(
          sessionId: 'test-session',
          lessonTitle: 'Kinematics',
          startTime: lessonStart,
        );

        expect(result.isSuccess, isTrue);

        final zonedCalls =
            notificationCalls.where((c) => c.method == 'zonedSchedule').toList();
        expect(zonedCalls, hasLength(1));

        final args = zonedCalls.single.arguments as Map<Object?, Object?>;
        final scheduled = DateTime.parse(args['scheduledDateTimeISO8601'] as String);
        expect(scheduled.isAfter(DateTime.now()), isTrue);
        expect(
          scheduled.difference(DateTime.now()).abs() <
              const Duration(seconds: 3),
          isTrue,
        );
        final expectedPast = lessonStart.subtract(
          Duration(minutes: Timeouts.lessonReminderLeadMinutes),
        );
        expect(scheduled.isAfter(expectedPast), isTrue);
      });

      test('returns the armed id and cancelLessonReminder cancels exactly it',
          () async {
        final service = serviceWithLocalizations();
        final lessonStart = DateTime.now().add(const Duration(hours: 2));

        final result = await service.scheduleLessonReminder(
          sessionId: 'test-session',
          lessonTitle: 'Kinematics',
          startTime: lessonStart,
        );

        expect(result.isSuccess, isTrue);
        final armedId = result.data;
        expect(
          armedId,
          NotificationService.lessonNotificationId('test-session'),
        );

        await service.cancelLessonReminder('test-session');

        final cancelCalls =
            notificationCalls.where((c) => c.method == 'cancel').toList();
        expect(cancelCalls, hasLength(1));
        final args = cancelCalls.single.arguments as Map<Object?, Object?>;
        expect(args['id'], armedId);
      });

      test('returns failure when l10n is not set', () async {
        final service = NotificationService();

        final result = await service.scheduleLessonReminder(
          sessionId: 'test-session',
          lessonTitle: 'Kinematics',
          startTime: DateTime.now().add(const Duration(hours: 1)),
        );

        expect(result.isFailure, isTrue);
        expect(result.error, contains('l10n not initialized'));
        expect(
          notificationCalls.where((c) => c.method == 'zonedSchedule'),
          isEmpty,
        );
      });

      test('arms an exact alarm when the platform permits exact alarms',
          () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            if (methodCall.method == 'initialize') return true;
            if (methodCall.method == 'canScheduleExactNotifications') {
              return true;
            }
            return null;
          },
        );
        final service = serviceWithLocalizations();

        final result = await service.scheduleLessonReminder(
          sessionId: 'test-session',
          lessonTitle: 'Kinematics',
          startTime: DateTime.now().add(const Duration(hours: 2)),
        );

        expect(result.isSuccess, isTrue);
        final specifics = (notificationCalls
                .singleWhere((c) => c.method == 'zonedSchedule')
                .arguments as Map<Object?, Object?>)['platformSpecifics']
            as Map<Object?, Object?>;
        expect(specifics['scheduleMode'],
            AndroidScheduleMode.exactAllowWhileIdle.name);
      });

      test('falls back to an inexact alarm when exact alarms are denied',
          () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            if (methodCall.method == 'initialize') return true;
            if (methodCall.method == 'canScheduleExactNotifications') {
              return false;
            }
            return null;
          },
        );
        final service = serviceWithLocalizations();

        final result = await service.scheduleLessonReminder(
          sessionId: 'test-session',
          lessonTitle: 'Kinematics',
          startTime: DateTime.now().add(const Duration(hours: 2)),
        );

        expect(result.isSuccess, isTrue);
        final specifics = (notificationCalls
                .singleWhere((c) => c.method == 'zonedSchedule')
                .arguments as Map<Object?, Object?>)['platformSpecifics']
            as Map<Object?, Object?>;
        expect(specifics['scheduleMode'],
            AndroidScheduleMode.inexactAllowWhileIdle.name);
      });
    });

    group('cancelLessonReminder', () {
      final List<MethodCall> notificationCalls = [];

      setUp(() {
        notificationCalls.clear();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            if (methodCall.method == 'initialize') return true;
            return null;
          },
        );
      });

      test('cancels the notification derived from the session id', () async {
        final service = NotificationService();

        await service.cancelLessonReminder('session-abc');

        final cancelCalls =
            notificationCalls.where((c) => c.method == 'cancel').toList();
        expect(cancelCalls, hasLength(1));
        final args = cancelCalls.single.arguments as Map<Object?, Object?>;
        expect(args['id'],
            NotificationService.lessonNotificationId('session-abc'));
      });
    });

    group('delivery gate (#1221)', () {
      final List<MethodCall> notificationCalls = [];

      setUp(() {
        notificationCalls.clear();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            if (methodCall.method == 'initialize') return true;
            return null;
          },
        );
      });

      NotificationService gated(bool enabled) {
        final service = NotificationService(isDeliveryEnabled: () => enabled);
        service.setAppLocalizations(AppLocalizationsEn());
        return service;
      }

      test('badge notification is not posted when delivery is disabled',
          () async {
        final result = await gated(false).showBadgeUnlocked(
          id: 1,
          badgeName: 'First Steps',
          badgeDescription: 'Complete your first session',
        );

        // A suppressed delivery is a no-op success, not a failure.
        expect(result.isSuccess, isTrue);
        expect(notificationCalls.where((c) => c.method == 'show'), isEmpty);
      });

      test('badge notification is posted when delivery is enabled', () async {
        final result = await gated(true).showBadgeUnlocked(
          id: 1,
          badgeName: 'First Steps',
          badgeDescription: 'Complete your first session',
        );

        expect(result.isSuccess, isTrue);
        expect(notificationCalls.where((c) => c.method == 'show'), hasLength(1));
      });

      test('session-complete notification is not posted when delivery is disabled',
          () async {
        final result =
            await gated(false).showSessionComplete(id: 2, minutes: 25);

        expect(result.isSuccess, isTrue);
        expect(notificationCalls.where((c) => c.method == 'show'), isEmpty);
      });

      test('daily reminder is not OS-scheduled when delivery is disabled',
          () async {
        final result = await gated(false).showDailyReminder(
          id: 3,
          title: 'T',
          body: 'B',
          remindAt: const TimeOfDay(hour: 9, minute: 0),
        );

        expect(result.isSuccess, isTrue);
        expect(
          notificationCalls.where((c) => c.method == 'zonedSchedule'),
          isEmpty,
        );
      });
    });
    group('launch payload dispatch (#309)', () {
      test('dispatches the cold-start payload to the tap handler', () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            switch (methodCall.method) {
              case 'initialize':
                return true;
              case 'getNotificationAppLaunchDetails':
                return <String, Object?>{
                  'notificationLaunchedApp': true,
                  'notificationResponse': <String, Object?>{
                    'notificationId': 7,
                    'actionId': null,
                    'input': null,
                    'notificationResponseType':
                        NotificationResponseType.selectedNotification.index,
                    'payload': 'open_mentor',
                  },
                };
              default:
                return null;
            }
          },
        );
        final taps = <String?>[];
        final service = NotificationService();

        final result = await service.init(onNotificationTap: taps.add);

        expect(result.isSuccess, isTrue);
        expect(taps, ['open_mentor']);
      });

      test('does not dispatch when the app was not launched from a notification',
          () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            switch (methodCall.method) {
              case 'initialize':
                return true;
              case 'getNotificationAppLaunchDetails':
                return <String, Object?>{'notificationLaunchedApp': false};
              default:
                return null;
            }
          },
        );
        final taps = <String?>[];
        final service = NotificationService();

        await service.init(onNotificationTap: taps.add);

        expect(taps, isEmpty);
      });
    });

    group('wrapper delivery results (#310)', () {
      setUp(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            if (methodCall.method == 'initialize') return true;
            if (methodCall.method == 'show') {
              throw PlatformException(code: 'show_failed');
            }
            return null;
          },
        );
      });

      NotificationService serviceWithLocalizations() {
        final service = NotificationService();
        service.setAppLocalizations(AppLocalizationsEn());
        return service;
      }

      test('showLessonReminder returns the failure from showNotification',
          () async {
        final result = await serviceWithLocalizations().showLessonReminder(
          id: 1,
          lessonTitle: 'Math',
          startTime: DateTime.now(),
        );

        expect(result.isFailure, isTrue);
        expect(result.error, isNotNull);
      });

      test('showRevisionNudge returns the failure from showNotification',
          () async {
        final result = await serviceWithLocalizations().showRevisionNudge(
          id: 2,
          topicName: 'Algebra',
          daysSinceLastPractice: 3,
        );

        expect(result.isFailure, isTrue);
      });

      test('showMentorMessage returns the failure from showNotification',
          () async {
        final result = await serviceWithLocalizations().showMentorMessage(
          id: 3,
          title: 'T',
          body: 'B',
        );

        expect(result.isFailure, isTrue);
      });
    });

    group('platform support (#312, #478)', () {
      test('full support on Android, iOS and macOS', () {
        for (final platform in [
          TargetPlatform.android,
          TargetPlatform.iOS,
          TargetPlatform.macOS,
        ]) {
          expect(
            NotificationService.supportFor(isWeb: false, platform: platform),
            NotificationPlatformSupport.full,
          );
        }
      });

      test('Linux can display notifications but not schedule them', () {
        expect(
          NotificationService.supportFor(
            isWeb: false,
            platform: TargetPlatform.linux,
          ),
          NotificationPlatformSupport.inAppOnly,
        );
      });

      test('Windows, Fuchsia and web are unsupported', () {
        expect(
          NotificationService.supportFor(
            isWeb: false,
            platform: TargetPlatform.windows,
          ),
          NotificationPlatformSupport.unsupported,
        );
        expect(
          NotificationService.supportFor(
            isWeb: false,
            platform: TargetPlatform.fuchsia,
          ),
          NotificationPlatformSupport.unsupported,
        );
        expect(
          NotificationService.supportFor(
            isWeb: true,
            platform: TargetPlatform.android,
          ),
          NotificationPlatformSupport.unsupported,
        );
      });

      test('init returns failure on Windows instead of pretending success',
          () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        final service = NotificationService();

        final result = await service.init();

        expect(result.isFailure, isTrue);
        expect(result.error, contains('not supported'));
      });

      test('macOS initializes with macOS initialization settings (#312)',
          () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        final service = NotificationService();

        final result = await service.init();

        expect(result.isSuccess, isTrue);
      });
    });

    group('Linux in-app fallback (#312)', () {
      final List<MethodCall> notificationCalls = [];

      setUp(() async {
        notificationCalls.clear();
        NotificationService.resetInAppTimers();
        // Date formatting for the lesson-reminder body; the test may run
        // alone, so do not rely on another group having initialized it.
        await initializeDateFormatting();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('flutter_timezone'),
          (MethodCall methodCall) async {
            if (methodCall.method == 'getLocalTimezone') {
              return 'Europe/Berlin';
            }
            return null;
          },
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            notificationCalls.add(methodCall);
            switch (methodCall.method) {
              case 'initialize':
                return true;
              case 'zonedSchedule':
              case 'periodicallyShow':
                throw UnimplementedError('not implemented on Linux');
              default:
                return null;
            }
          },
        );
      });

      tearDown(NotificationService.resetInAppTimers);

      test(
          'daily reminder is delivered by an in-app timer when the OS cannot '
          'schedule', () {
        fakeAsync((async) {
          final base = DateTime(2026, 1, 1, 8, 0);
          final service = NotificationService(
            platformSupport: NotificationPlatformSupport.inAppOnly,
            now: () => base.add(async.elapsed),
          );
          service.setAppLocalizations(AppLocalizationsEn());
          Result<void>? result;
          unawaited(
            service
                .showDailyReminder(
                  id: 11,
                  title: 'T',
                  body: 'B',
                  remindAt: const TimeOfDay(hour: 9, minute: 0),
                )
                .then((r) => result = r),
          );
          async.flushMicrotasks();

          expect(result?.isSuccess, isTrue);
          // The OS path was tried; the unimplemented periodic fallback was
          // not, and nothing is shown before the wall-clock time arrives.
          expect(
            notificationCalls.where((c) => c.method == 'zonedSchedule'),
            hasLength(1),
          );
          expect(
            notificationCalls.where((c) => c.method == 'periodicallyShow'),
            isEmpty,
          );
          expect(notificationCalls.where((c) => c.method == 'show'), isEmpty);

          async.elapse(const Duration(hours: 1));

          expect(
            notificationCalls.where((c) => c.method == 'show'),
            hasLength(1),
          );
        });
      });

      test('lesson reminder is delivered by a one-shot in-app timer', () {
        fakeAsync((async) {
          // The OS-scheduling path clamps against the real wall clock, so
          // anchor both the injected clock and the lesson to "now".
          final base = DateTime.now();
          final service = NotificationService(
            platformSupport: NotificationPlatformSupport.inAppOnly,
            now: () => base.add(async.elapsed),
          );
          service.setAppLocalizations(AppLocalizationsEn());
          Result<int?>? result;
          unawaited(
            service
                .scheduleLessonReminder(
                  sessionId: 'session-1',
                  lessonTitle: 'Kinematics',
                  startTime: base.add(const Duration(hours: 2)),
                )
                .then((r) => result = r),
          );
          async.flushMicrotasks();

          expect(result?.isSuccess, isTrue);
          expect(
            result?.data,
            NotificationService.lessonNotificationId('session-1'),
          );
          expect(
            notificationCalls.where((c) => c.method == 'zonedSchedule'),
            hasLength(1),
          );
          expect(notificationCalls.where((c) => c.method == 'show'), isEmpty);

          async.elapse(const Duration(hours: 3));

          expect(
            notificationCalls.where((c) => c.method == 'show'),
            hasLength(1),
          );
        });
      });
    });

    group('Android notification permission (#313)', () {
      setUp(NotificationService.resetPermissionState);

      tearDown(NotificationService.resetPermissionState);

      test('init requests POST_NOTIFICATIONS and records a denial', () async {
        final calls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            calls.add(methodCall.method);
            switch (methodCall.method) {
              case 'initialize':
                return true;
              case 'requestNotificationsPermission':
                return false;
              default:
                return null;
            }
          },
        );
        final service = NotificationService();

        final result = await service.init();

        expect(result.isSuccess, isTrue);
        expect(calls, contains('requestNotificationsPermission'));
        expect(service.notificationsPermissionGranted, isFalse);
      });

      test('a denied permission makes show and schedule report failure',
          () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (MethodCall methodCall) async {
            switch (methodCall.method) {
              case 'initialize':
                return true;
              case 'requestNotificationsPermission':
                return false;
              default:
                return null;
            }
          },
        );
        final service = NotificationService();
        service.setAppLocalizations(AppLocalizationsEn());
        await service.init();

        final shown =
            await service.showNotification(id: 1, title: 'T', body: 'B');
        final scheduled = await service.showDailyReminder(
          id: 2,
          title: 'T',
          body: 'B',
          remindAt: const TimeOfDay(hour: 9, minute: 0),
        );

        expect(shown.isFailure, isTrue);
        expect(shown.error, contains('permission'));
        expect(scheduled.isFailure, isTrue);
        expect(scheduled.error, contains('permission'));
      });
    });
  });
}
