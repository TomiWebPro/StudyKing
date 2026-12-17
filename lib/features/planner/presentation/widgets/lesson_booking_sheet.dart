import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/responsive.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../data/models/student_availability_model.dart';
import '../../data/repositories/student_availability_repository.dart';
import '../../services/planner_service.dart';

class LessonBookingSheet extends StatefulWidget {
  final String topicId;
  final String topicTitle;
  final String subjectId;
  final Future<void> Function(DateTime scheduledTime, int durationMinutes)
      onSchedule;
  final PlannerService? plannerService;
  /// Test hook: injects the availability repository. Production builds use
  /// the Hive-backed [StudentAvailabilityRepository] when this is null.
  final StudentAvailabilityRepository? availabilityRepository;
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
    this.availabilityRepository,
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

  /// The student's saved availability, once loaded. Null means "unknown":
  /// no availability constraint is invented when the read failed (#2552).
  StudentAvailabilityModel? _availability;

  /// True when the selected date/time falls outside the saved availability
  /// (non-study day, blackout date, or outside preferred hours).
  bool _outsideAvailability = false;

  @override
  void initState() {
    super.initState();
    final now = (widget.clock ?? SystemClock()).now();
    var date = now;
    // Default to one hour from now, wrapping past midnight so the hour stays
    // within 0–23. TimeOfDay performs no validation, so hour 24 would render
    // as "12:00 PM" in 12-hour locales and "24:00" in 24-hour locales even
    // though the scheduled time is actually midnight.
    var time = TimeOfDay(
      hour: (now.hour + 1) % TimeOfDay.hoursPerDay,
      minute: 0,
    );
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

  Future<void> _loadAvailability() async {
    try {
      final repo =
          widget.availabilityRepository ?? StudentAvailabilityRepository();
      final initResult = await repo.init();
      if (initResult.isFailure) {
        // The sheet keeps its initial time/duration; never pretend the
        // saved availability was read.
        _logger.w(
          'Failed to initialize availability repository',
          initResult.error,
        );
        return;
      }
      final availabilityResult = await repo.getByStudent(
        widget.plannerService?.studentId ?? '',
      );
      if (availabilityResult.isFailure) {
        _logger.w('Failed to load availability', availabilityResult.error);
        if (mounted) {
          final l10n = AppLocalizations.of(context)!;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.errorOccurred)),
          );
        }
        // Skip applying defaults: they would silently book on invented
        // availability (#2552).
        return;
      }
      final availability = availabilityResult.data;
      if (availability != null && mounted) {
        setState(() {
          _availability = availability;
          // Availability defaults apply only to new bookings. On the
          // reschedule path the lesson's own time/duration (passed via
          // initialDate/initialDuration) must win, so never overwrite a
          // value the caller explicitly provided.
          if (widget.initialDate == null) {
            _selectedDate = _nextAvailableDate(_selectedDate, availability);
            _selectedTime = TimeOfDay(
              hour: availability.preferredStartHour,
              minute: 0,
            );
          }
          if (widget.initialDuration == null) {
            _durationMinutes = availability.defaultSessionDurationMinutes;
          }
          _outsideAvailability = _computeOutsideAvailability();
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

  /// First date on/after [date] the student is available (study day and not
  /// a blackout date), bounded so a fully-unavailable week still terminates.
  DateTime _nextAvailableDate(
    DateTime date,
    StudentAvailabilityModel availability,
  ) {
    var candidate = date;
    for (var i = 0; i < 366 && !availability.isAvailableOn(candidate); i++) {
      candidate = candidate.add(const Duration(days: 1));
    }
    return candidate;
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Whether the selected date/time violates the saved availability.
  bool _computeOutsideAvailability() {
    final availability = _availability;
    if (availability == null) return false;
    if (!availability.isAvailableOn(_selectedDate)) return true;
    final hour = _selectedTime.hour;
    return hour < availability.preferredStartHour ||
        hour >= availability.preferredEndHour;
  }

  String _outsideWarningText(AppLocalizations l10n) {
    final availability = _availability!;
    if (!availability.isAvailableOn(_selectedDate)) {
      return l10n.availabilityUnavailableDay;
    }
    return l10n.availabilityOutsideHours(
      availability.preferredStartHour,
      availability.preferredEndHour,
    );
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
                  setState(() {
                    _selectedDate = picked;
                    _outsideAvailability = _computeOutsideAvailability();
                  });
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
                  setState(() {
                    _selectedTime = picked;
                    _outsideAvailability = _computeOutsideAvailability();
                  });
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
          if (_outsideAvailability)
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
                    Icon(Icons.event_busy,
                        size: AppIconSize.inline,
                        color: theme.colorScheme.onErrorContainer),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _outsideWarningText(l10n),
                        style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onErrorContainer),
                      ),
                    ),
                  ],
                ),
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
    return DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      _selectedTime.hour,
      _selectedTime.minute,
    );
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
    final l10n = AppLocalizations.of(context)!;
    if (_outsideAvailability) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_outsideWarningText(l10n))),
      );
      return;
    }
    final availability = _availability;
    if (availability != null && widget.plannerService != null) {
      final lessonsResult =
          await widget.plannerService!.getScheduledLessons();
      if (lessonsResult.isSuccess) {
        final sameDayCount = (lessonsResult.data ?? [])
            .where((s) =>
                _sameDay(s.startTime, _selectedDate) &&
                !s.completed &&
                s.id != widget.excludeSessionId)
            .length;
        if (sameDayCount >= availability.maxSessionsPerDay) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  l10n.availabilityMaxSessionsReached(
                    availability.maxSessionsPerDay,
                  ),
                ),
              ),
            );
          }
          return;
        }
      }
    }
    if (!mounted) return;
    setState(() => _isScheduling = true);
    try {
      final scheduledTime = DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day,
        _selectedTime.hour,
        _selectedTime.minute,
      );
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
