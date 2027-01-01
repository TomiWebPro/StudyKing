import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/student_availability_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Planner card that shows the student's saved availability and opens an
/// editor for it. The editor is the only production caller of
/// [StudentAvailabilityRepository.saveAvailability], so availability can
/// actually be configured instead of only arriving via a backup restore.
class AvailabilityEditorCard extends ConsumerStatefulWidget {
  final String studentId;

  const AvailabilityEditorCard({super.key, required this.studentId});

  @override
  ConsumerState<AvailabilityEditorCard> createState() =>
      _AvailabilityEditorCardState();
}

class _AvailabilityEditorCardState extends ConsumerState<AvailabilityEditorCard> {
  static final Logger _logger = const Logger('AvailabilityEditorCard');

  StudentAvailabilityModel? _availability;
  bool _loading = true;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    final repo = ref.read(studentAvailabilityRepositoryProvider);
    try {
      final initResult = await repo.init();
      if (initResult.isFailure) {
        _logger.w('Failed to initialize availability repository', initResult.error);
        if (mounted) setState(() { _loading = false; _loadFailed = true; });
        return;
      }
      final result = await repo.getByStudent(widget.studentId);
      if (result.isFailure) {
        _logger.w('Failed to load availability', result.error);
        if (mounted) setState(() { _loading = false; _loadFailed = true; });
        return;
      }
      if (mounted) {
        setState(() {
          _availability = result.data;
          _loading = false;
        });
      }
    } catch (e) {
      _logger.w('Failed to load availability', e);
      if (mounted) setState(() { _loading = false; _loadFailed = true; });
    }
  }

  Future<void> _edit() async {
    final l10n = AppLocalizations.of(context)!;
    final current = _availability ?? StudentAvailabilityModel(studentId: widget.studentId);
    final clock = ref.read(clockProvider);
    final edited = await showDialog<StudentAvailabilityModel>(
      context: context,
      builder: (ctx) => _AvailabilityEditorDialog(initial: current, now: clock.now),
    );
    if (edited == null || !mounted) return;

    final repo = ref.read(studentAvailabilityRepositoryProvider);
    final saveResult = await repo.saveAvailability(edited);
    if (!mounted) return;
    if (saveResult.isFailure) {
      _logger.w('Failed to save availability', saveResult.error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.availabilitySaveFailed)),
      );
      return;
    }
    setState(() => _availability = edited);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.availabilitySaved)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final availability = _availability;

    Widget subtitle;
    if (_loading) {
      subtitle = const Text('…');
    } else if (_loadFailed) {
      subtitle = Text(l10n.availabilityLoadFailed);
    } else if (availability == null) {
      subtitle = Text(l10n.availabilityNone);
    } else {
      final dayLabels = _selectedDayLabels(availability, l10n.localeName);
      subtitle = Text(
        l10n.availabilitySummary(
          dayLabels.isEmpty ? l10n.availabilityNone : dayLabels,
          availability.preferredStartHour,
          availability.preferredEndHour,
          availability.maxSessionsPerDay,
        ),
      );
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(Icons.event_available, color: theme.colorScheme.primary),
        title: Text(l10n.studentAvailabilityTitle),
        subtitle: subtitle,
        trailing: _loading
            ? Text(
                '…',
                style: theme.textTheme.titleLarge,
              )
            : TextButton(
                onPressed: _loadFailed ? _load : _edit,
                child: Text(_loadFailed ? l10n.retry : l10n.availabilityEdit),
              ),
      ),
    );
  }

  static String _selectedDayLabels(
    StudentAvailabilityModel availability,
    String localeName,
  ) {
    // 2024-01-01 is a Monday; index weekday-1 gives each day's short label.
    final monday = DateTime(2024, 1, 1);
    final format = DateFormat.E(localeName);
    final labels = <String>[];
    for (final weekday in [1, 2, 3, 4, 5, 6, 7]) {
      if (availability.preferredStudyDays.contains(weekday)) {
        labels.add(format.format(monday.add(Duration(days: weekday - 1))));
      }
    }
    return labels.join(', ');
  }
}

/// Editor for every availability field [StudentAvailabilityModel] carries:
/// study days, preferred hour window, max sessions per day, default session
/// duration and blackout dates.
class _AvailabilityEditorDialog extends StatefulWidget {
  final StudentAvailabilityModel initial;

  final DateTime Function() now;

  const _AvailabilityEditorDialog({required this.initial, required this.now});

  @override
  State<_AvailabilityEditorDialog> createState() =>
      _AvailabilityEditorDialogState();
}

class _AvailabilityEditorDialogState extends State<_AvailabilityEditorDialog> {
  late Set<int> _studyDays;
  late int _startHour;
  late int _endHour;
  late int _maxSessions;
  late int _durationMinutes;
  late List<DateTime> _blackoutDates;
  String? _hoursError;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _studyDays = initial.preferredStudyDays.toSet();
    _startHour = initial.preferredStartHour;
    _endHour = initial.preferredEndHour;
    _maxSessions = initial.maxSessionsPerDay;
    _durationMinutes = initial.defaultSessionDurationMinutes;
    _blackoutDates = List<DateTime>.from(initial.blackoutDates);
  }

  Future<void> _addBlackoutDate() async {
    final now = widget.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      currentDate: now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final exists = _blackoutDates.any((d) =>
          d.year == picked.year && d.month == picked.month && d.day == picked.day);
      if (!exists) _blackoutDates.add(picked);
    });
  }

  void _save() {
    if (_endHour <= _startHour) {
      setState(() => _hoursError = AppLocalizations.of(context)!.availabilityInvalidHours);
      return;
    }
    Navigator.pop(
      context,
      StudentAvailabilityModel(
        studentId: widget.initial.studentId,
        preferredStudyDays: _studyDays.toList()..sort(),
        preferredStartHour: _startHour,
        preferredEndHour: _endHour,
        maxSessionsPerDay: _maxSessions,
        defaultSessionDurationMinutes: _durationMinutes,
        blackoutDates: _blackoutDates,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final monday = DateTime(2024, 1, 1);
    final dayFormat = DateFormat.E(l10n.localeName);
    final dateFormat = DateFormat.yMd(l10n.localeName);

    Widget stepper({
      required String label,
      required String decrease,
      required String increase,
      required int value,
      required int min,
      required int max,
      required int step,
      required ValueChanged<int> onChanged,
      String Function(int)? display,
    }) {
      return Row(
        children: [
          Expanded(child: Text(label)),
          IconButton(
            tooltip: decrease,
            icon: const Icon(Icons.remove_circle_outline),
            onPressed: value > min ? () => onChanged(value - step) : null,
          ),
          Text(display?.call(value) ?? '$value'),
          IconButton(
            tooltip: increase,
            icon: const Icon(Icons.add_circle_outline),
            onPressed: value < max ? () => onChanged(value + step) : null,
          ),
        ],
      );
    }

    return AlertDialog(
      title: Text(l10n.studentAvailabilityTitle),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.availabilityStudyDays,
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final weekday in [1, 2, 3, 4, 5, 6, 7])
                    FilterChip(
                      label: Text(
                        dayFormat.format(monday.add(Duration(days: weekday - 1))),
                      ),
                      selected: _studyDays.contains(weekday),
                      onSelected: (selected) => setState(() {
                        if (selected) {
                          _studyDays.add(weekday);
                        } else {
                          _studyDays.remove(weekday);
                        }
                      }),
                    ),
                ],
              ),
              const Divider(),
              Text(l10n.availabilityPreferredHours,
                  style: Theme.of(context).textTheme.titleSmall),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _startHour,
                      decoration: InputDecoration(labelText: l10n.availabilityStartHour),
                      items: [
                        for (var h = 0; h < 24; h++)
                          DropdownMenuItem(value: h, child: Text('$h:00')),
                      ],
                      onChanged: (v) => setState(() => _startHour = v ?? _startHour),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _endHour,
                      decoration: InputDecoration(labelText: l10n.availabilityEndHour),
                      items: [
                        for (var h = 1; h <= 24; h++)
                          DropdownMenuItem(value: h, child: Text('$h:00')),
                      ],
                      onChanged: (v) => setState(() {
                        _endHour = v ?? _endHour;
                        _hoursError = null;
                      }),
                    ),
                  ),
                ],
              ),
              if (_hoursError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _hoursError!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              stepper(
                label: l10n.availabilityMaxSessionsPerDay,
                decrease: l10n.decreaseDailySessionLimit,
                increase: l10n.increaseDailySessionLimit,
                value: _maxSessions,
                min: 1,
                max: 8,
                step: 1,
                onChanged: (v) => setState(() => _maxSessions = v),
              ),
              stepper(
                label: l10n.availabilitySessionDuration,
                decrease: l10n.decreaseDuration,
                increase: l10n.increaseDuration,
                value: _durationMinutes,
                min: 15,
                max: 180,
                step: 15,
                onChanged: (v) => setState(() => _durationMinutes = v),
              ),
              const Divider(),
              Row(
                children: [
                  Expanded(
                    child: Text(l10n.availabilityBlackoutDates,
                        style: Theme.of(context).textTheme.titleSmall),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.add),
                    label: Text(l10n.availabilityAddBlackoutDate),
                    onPressed: _addBlackoutDate,
                  ),
                ],
              ),
              if (_blackoutDates.isEmpty)
                Text(l10n.availabilityNone)
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final date in _blackoutDates)
                      InputChip(
                        label: Text(dateFormat.format(date)),
                        onDeleted: () => setState(() => _blackoutDates.remove(date)),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(l10n.availabilitySave),
        ),
      ],
    );
  }
}
