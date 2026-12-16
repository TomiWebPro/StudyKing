import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/responsive.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../data/repositories/student_availability_repository.dart';
import '../../services/planner_service.dart';

class LessonBookingSheet extends StatefulWidget {
  final String topicId;
  final String topicTitle;
  final String subjectId;
  final Future<void> Function(DateTime scheduledTime, int durationMinutes)
      onSchedule;
  final PlannerService? plannerService;
  final DateTime? initialDate;
  final int? initialDuration;
  final String? excludeSessionId;
  final Clock? clock;

  const LessonBookingSheet({
    super.key,
    required this.topicId,
    required this.topicTitle,
    required this.subjectId,
    required this.onSchedule,
    this.plannerService,
    this.initialDate,
    this.initialDuration,
    this.excludeSessionId,
    this.clock,
  });

  @override
  State<LessonBookingSheet> createState() => _LessonBookingSheetState();
}

class _LessonBookingSheetState extends State<LessonBookingSheet> {
  static final Logger _logger = const Logger('LessonBookingSheet');
  // Mutable: availability defaults (new bookings) and the time picker
  // both update it after initState, so it cannot be `late final`.
  late TimeOfDay _selectedTime;
  // Not final: the date picker callback reassigns it after initState
  // (like _selectedTime above), and a second assignment to a
  // `late final` field throws LateInitializationError.
  late DateTime _selectedDate;
  int _durationMinutes = 30;
  bool _isScheduling = false;
  bool _hasConflict = false;
  bool _conflictCheckFailed = false;
  bool _isCheckingConflict = false;

  @override
  void initState() {
    super.initState();
    final now = _now();
    // Default to one hour from now. Derive both the date and the hour from
    // now + 1h so the composed time is never in the past: at 23:30 it is
    // 12:00 AM of the NEXT day, not midnight of the current one.
    final nextHour = now.add(const Duration(hours: 1));
    var date = DateTime(nextHour.year, nextHour.month, nextHour.day);
    var time = TimeOfDay(hour: nextHour.hour, minute: 0);
    if (widget.initialDate != null) {
      date = widget.initialDate!;
      time = TimeOfDay.fromDateTime(widget.initialDate!);
    }
    _selectedDate = date;
    _selectedTime = time;
    if (widget.initialDuration != null) {
      _durationMinutes = widget.initialDuration!;
    }
    _loadAvailability();
  }

  Clock get _clock => widget.clock ?? SystemClock();

  DateTime _now() => _clock.now();

  DateTime _compose(DateTime date, TimeOfDay time) {
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  Future<void> _loadAvailability() async {
    try {
      final repo = StudentAvailabilityRepository();
      await repo.init();
      final availabilityResult = await repo.getByStudent(
        widget.plannerService?.studentId ?? '',
      );
      final availability = availabilityResult.data;
      if (availability != null && mounted) {
        setState(() {
          // Availability defaults apply only to new bookings. On the
          // reschedule path the lesson's own time/duration (passed via
          // initialDate/initialDuration) must win, so never overwrite a
          // value the caller explicitly provided.
          if (widget.initialDate == null) {
            final preferred = TimeOfDay(
              hour: availability.preferredStartHour,
              minute: 0,
            );
            _selectedTime = preferred;
            // The saved preferred hour may already have elapsed today.
            // Composing it with today's date would book an already-missed
            // lesson (and consume today's cap), so roll to the next day.
            if (!_compose(_selectedDate, preferred).isAfter(_now())) {
              _selectedDate = DateTime(
                _selectedDate.year,
                _selectedDate.month,
                _selectedDate.day + 1,
              );
            }
          }
          if (widget.initialDuration == null) {
            _durationMinutes = availability.defaultSessionDurationMinutes;
          }
        });
      }
    } catch (e) {
      _logger.w('Failed to load availability: $e');
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorOccurred)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ).add(ResponsiveUtils.screenPadding(context)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(AppRadius.mark),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.scheduleLesson,
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            widget.topicTitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 24),
          ListTile(
            leading: const Icon(Icons.calendar_today),
            title: Text(l10n.date),
            subtitle: Text(
              DateFormat.yMd(l10n.localeName).format(_selectedDate)),
            trailing: TextButton(
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _selectedDate,
                  firstDate: DateTime.now(),
                  lastDate: DateTime.now().add(Timeouts.bookingHorizon),
                );
                if (picked != null) {
                  setState(() => _selectedDate = picked);
                  _checkConflicts(_buildScheduledTime());
                }
              },
              child: Text(l10n.change),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.access_time),
            title: Text(l10n.time),
            subtitle: Text(_selectedTime.format(context)),
            trailing: TextButton(
              onPressed: () async {
                final picked = await showTimePicker(
                  context: context,
                  initialTime: _selectedTime,
                );
                if (picked != null) {
                  setState(() => _selectedTime = picked);
                  _checkConflicts(_buildScheduledTime());
                }
              },
              child: Text(l10n.change),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.timer),
            title: Text(l10n.duration),
            subtitle: Text(l10n.minutesValue(_durationMinutes)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  button: true,
                  label: l10n.decreaseDuration,
                  child: IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    tooltip: l10n.decreaseDuration,
                    onPressed: _durationMinutes > 15
                        ? () {
                            setState(() => _durationMinutes -= 15);
                            _checkConflicts(_buildScheduledTime());
                          }
                        : null,
                  ),
                ),
                Semantics(
                  button: true,
                  label: l10n.increaseDuration,
                  child: IconButton(
                    icon: const Icon(Icons.add_circle_outline),
                    tooltip: l10n.increaseDuration,
                    onPressed: _durationMinutes < 120
                        ? () {
                            setState(() => _durationMinutes += 15);
                            _checkConflicts(_buildScheduledTime());
                          }
                        : null,
                  ),
                ),
              ],
            ),
          ),
          if (_hasConflict || _conflictCheckFailed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded,
                        size: AppIconSize.inline, color: theme.colorScheme.onErrorContainer),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _conflictCheckFailed
                            ? l10n.errorOccurred
                            : l10n.timeConflict,
                        style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onErrorContainer),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Semantics(
            liveRegion: true,
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _isScheduling || _isCheckingConflict ? null : _schedule,
                icon: _isScheduling
                    ? ResponsiveUtils.loaderInTouchTarget(size: AppIconSize.inline)
                    : const Icon(Icons.check),
                label: Text(_isScheduling ? l10n.scheduling : l10n.scheduleLesson),
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  DateTime _buildScheduledTime() {
    return _compose(_selectedDate, _selectedTime);
  }

  Future<void> _checkConflicts(DateTime time) async {
    final service = widget.plannerService;
    if (service == null) return;
    setState(() => _isCheckingConflict = true);
    try {
      final conflictResult = await service.hasSchedulingConflict(
        startTime: time,
        durationMinutes: _durationMinutes,
        excludeSessionId: widget.excludeSessionId,
      );
      // Fail closed (#2033/#2048): a failed conflict read is not "no
      // conflict" — block booking until a check succeeds.
      if (conflictResult.isFailure) {
        _logger.w(
          'Failed to check scheduling conflict; blocking booking',
          conflictResult.error,
        );
        if (mounted) {
          setState(() {
            _conflictCheckFailed = true;
            _hasConflict = false;
          });
        }
        return;
      }
      if (mounted) {
        setState(() {
          _conflictCheckFailed = false;
          _hasConflict = conflictResult.data ?? false;
        });
      }
    } catch (e) {
      _logger.w('Failed to check scheduling conflict', e);
      if (mounted) {
        setState(() => _conflictCheckFailed = true);
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorOccurred)),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isCheckingConflict = false);
      }
    }
  }

  Future<void> _schedule() async {
    setState(() => _isScheduling = true);
    try {
      final scheduledTime = _buildScheduledTime();
      // Never book a time that already elapsed: it would land straight in
      // missed lessons and consume that day's study cap.
      if (!scheduledTime.isAfter(_now())) {
        if (mounted) {
          final l10n = AppLocalizations.of(context)!;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.lessonTimeInPast)),
          );
        }
        return;
      }
      if (_conflictCheckFailed || _isCheckingConflict) {
        if (mounted) {
          final l10n = AppLocalizations.of(context)!;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.errorOccurred)),
          );
        }
        setState(() => _isScheduling = false);
        return;
      }
      if (_hasConflict) {
        if (mounted) {
          final l10n = AppLocalizations.of(context)!;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.timeConflict)),
          );
        }
        setState(() => _isScheduling = false);
        return;
      }

      if (widget.initialDate != null && widget.excludeSessionId != null) {
        final l10n = AppLocalizations.of(context)!;
        final fmt = DateFormat.yMd(l10n.localeName).add_jm();
        final oldTime = fmt.format(widget.initialDate!);
        final newTime = fmt.format(scheduledTime);
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.rescheduleLesson),
            content: Text(
              l10n.moveLessonConfirm(widget.topicTitle, oldTime, newTime),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.confirm),
              ),
            ],
          ),
        );
        if (confirmed != true) {
          // The finally block below resets _isScheduling with a mounted guard.
          return;
        }
      }

      await widget.onSchedule(scheduledTime, _durationMinutes);
      if (mounted) {
        Navigator.pop(context);
      }
    } finally {
      if (mounted) {
        setState(() => _isScheduling = false);
      }
    }
  }
}
