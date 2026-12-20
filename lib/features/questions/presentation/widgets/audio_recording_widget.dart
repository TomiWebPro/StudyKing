// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Resolves the app-owned directory recordings are written to.
///
/// App-owned storage (application support) survives OS cache cleanup, unlike
/// `Directory.systemTemp` whose files the OS may purge at any time. The
/// resolver is injectable so widget tests can point it at a temp directory.
typedef RecordingDirectoryResolver = Future<Directory> Function();

Future<Directory> _defaultRecordingDirectory() async {
  final support = await getApplicationSupportDirectory();
  final dir = Directory(p.join(support.path, 'recordings'));
  await dir.create(recursive: true);
  return dir;
}

class AudioRecordingWidget extends StatefulWidget {
  final String? currentAnswer;
  final bool isSubmitted;
  final ValueChanged<String?> onAnswerChanged;

  /// Overrides the app-owned recording directory in tests.
  final RecordingDirectoryResolver? recordingDirectoryResolver;

  const AudioRecordingWidget({
    super.key,
    this.currentAnswer,
    this.isSubmitted = false,
    required this.onAnswerChanged,
    this.recordingDirectoryResolver,
  });

  @override
  State<AudioRecordingWidget> createState() => _AudioRecordingWidgetState();
}

class _AudioRecordingWidgetState extends State<AudioRecordingWidget> {
  static final Logger _logger = const Logger('AudioRecordingWidget');
  final _audioRecorder = AudioRecorder();
  bool _isRecording = false;
  StreamSubscription<Amplitude>? _amplitudeSubscription;
  String? _localAnswer;
  int _recordingSequence = 0;

  Future<Directory> _resolveRecordingDirectory() =>
      (widget.recordingDirectoryResolver ?? _defaultRecordingDirectory)();

  /// Deletes the file of a replaced recording so re-recording does not leave
  /// orphaned audio behind (#1466). Only files inside the app-owned
  /// recordings directory are touched: an answer path that came from
  /// elsewhere is never deleted.
  Future<void> _deleteReplacedRecording(String newPath) async {
    final previous = _localAnswer;
    if (previous == null || previous.isEmpty || previous == newPath) return;
    try {
      final dir = await _resolveRecordingDirectory();
      final file = File(previous);
      if (!p.isWithin(dir.path, file.path)) return;
      if (file.existsSync()) {
        file.deleteSync();
      }
    } catch (e) {
      _logger.w('Failed to delete replaced recording', e);
    }
  }

  @override
  void initState() {
    super.initState();
    _localAnswer = widget.currentAnswer;
  }

  @override
  void didUpdateWidget(covariant AudioRecordingWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentAnswer != widget.currentAnswer) {
      _localAnswer = widget.currentAnswer;
    }
  }

  @override
  void dispose() {
    _amplitudeSubscription?.cancel();
    _audioRecorder.dispose();
    super.dispose();
  }

  Future<void> _toggleRecording() async {
    if (_isRecording) {
      try {
        final path = await _audioRecorder.stop();
        if (!mounted) return;
        _amplitudeSubscription?.cancel();
        _amplitudeSubscription = null;
        setState(() => _isRecording = false);
        if (path != null && path.isNotEmpty) {
          await _deleteReplacedRecording(path);
          if (!mounted) return;
          setState(() => _localAnswer = path);
          widget.onAnswerChanged(path);
        }
      } catch (e) {
        _logger.w('Failed to stop audio recording', e);
        if (mounted) {
          setState(() => _isRecording = false);
        }
      }
    } else {
      try {
        if (await _audioRecorder.hasPermission()) {
          if (!mounted) return;
          final dir = await _resolveRecordingDirectory();
          if (!mounted) return;
          final path =
              '${dir.path}/recording_${DateTime.now().millisecondsSinceEpoch}_${_recordingSequence++}.m4a';
          await _audioRecorder.start(const RecordConfig(), path: path);
          if (!mounted) return;
          setState(() => _isRecording = true);
          _amplitudeSubscription = _audioRecorder.onAmplitudeChanged(const Duration(milliseconds: 100)).listen(
            (amplitude) {
              setState(() {});
            },
          );
        }
      } catch (e) {
        _logger.w('Failed to start audio recording', e);
        if (mounted) {
          setState(() => _isRecording = false);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final hasRecording = _localAnswer != null && _localAnswer!.isNotEmpty;
    // Announced by the live region below when the recorder state changes.
    final statusLabel = _isRecording
        ? l10n.recordingInProgress
        : hasRecording
            ? l10n.recordingComplete
            : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          onPressed: widget.isSubmitted ? null : _toggleRecording,
          icon: _isRecording
              ? const Icon(Icons.stop)
              : Icon(hasRecording ? Icons.mic : Icons.mic_none),
          label: Text(
            _isRecording
                ? l10n.stopRecording
                : hasRecording
                    ? l10n.recordingComplete
                    : l10n.startRecording,
          ),
        ),
        // The button already exposes its own label and tap action; a second
        // button annotation here would only duplicate it with a conflicting
        // name. This separate, always-mounted live region instead announces
        // the recorder state transitions (start, stop/complete) (#3784).
        // It is a 1px strip: a zero-size node is pruned from the semantics
        // tree, while this node stays mounted so every label change is a
        // live-region update. It renders nothing visible.
        Semantics(
          liveRegion: true,
          label: statusLabel,
          child: const SizedBox(width: double.infinity, height: 1),
        ),
        if (_isRecording)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Icon(Icons.waves, size: 16, color: Theme.of(context).colorScheme.error),
                const SizedBox(width: 8),
                Text(
                  l10n.recordingInProgress,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ),
          ),
        if (hasRecording)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _localAnswer!.split('/').last,
              style: Theme.of(context).textTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }
}
