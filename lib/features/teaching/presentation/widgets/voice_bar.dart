import 'dart:async';
import 'package:flutter/material.dart';
import 'package:studyking/core/services/voice_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/teaching/services/voice_input_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class VoiceBar extends StatefulWidget {
  final VoiceService controller;
  final ValueChanged<String> onTranscriptionSubmitted;
  final bool isEnabled;
  final bool reduceMotion;
  final VoiceInputService? inputService;

  const VoiceBar({
    super.key,
    required this.controller,
    required this.onTranscriptionSubmitted,
    this.isEnabled = true,
    this.reduceMotion = false,
    this.inputService,
  });

  @override
  State<VoiceBar> createState() => _VoiceBarState();
}

class _VoiceBarState extends State<VoiceBar> with SingleTickerProviderStateMixin {
  static final Logger _logger = const Logger('VoiceBar');

  StreamSubscription<String>? _transcriptionSubscription;
  StreamSubscription<bool>? _listeningSubscription;
  StreamSubscription<String?>? _errorSubscription;
  String _currentTranscription = '';
  bool _isListening = false;
  late final VoiceInputService _inputService;
  late AnimationController _waveController;
  Timer? _reviewTimer;
  bool _showReviewOverlay = false;

  static const Duration _reviewOverlayDuration = Duration(seconds: 2);

  @override
  void initState() {
    super.initState();
    _inputService = widget.inputService ?? VoiceInputService();
    _isListening = widget.controller.isListening;
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _transcriptionSubscription = widget.controller.transcribedText.listen(
      (text) {
        if (mounted) setState(() => _currentTranscription = text);
      },
    );
    // Mirror engine-side listening changes (auto-stop on pause timeout,
    // "done"/error status) so the mic icon never goes stale when the
    // engine stops without a second tap.
    _listeningSubscription = widget.controller.listeningState.listen((listening) {
      if (!mounted) return;
      final wasListening = _isListening;
      setState(() => _isListening = listening);
      if (listening && !widget.reduceMotion) {
        _waveController.repeat();
      } else {
        _waveController.stop();
      }
      // Engine stopped on its own with a pending partial: surface the same
      // review/submit path as a manual stop so the transcript is not
      // stranded and the duplex loop closes.
      if (wasListening && !listening && !_showReviewOverlay) {
        _submitAfterStop();
      }
    });
    // Surface engine errors where the student can see them.
    _errorSubscription = widget.controller.lastError.listen((error) {
      if (!mounted || error == null || error.isEmpty) return;
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            error.isNotEmpty
                ? error
                : (l10n?.micPermissionDenied ??
                    'Microphone access denied. Please enable it in Settings to use voice input.'),
          ),
        ),
      );
    });
  }

  @override
  void dispose() {
    _reviewTimer?.cancel();
    _transcriptionSubscription?.cancel();
    _listeningSubscription?.cancel();
    _errorSubscription?.cancel();
    _waveController.dispose();
    super.dispose();
  }

  /// Validates the pending partial and forwards it as a tutor message.
  /// Blank engine callbacks are dropped silently (no empty student message).
  void _submitCurrentTranscription() {
    final raw = _currentTranscription;
    _currentTranscription = '';
    final result = _inputService.prepareTranscript(raw);
    if (result.isFailure) {
      return;
    }
    widget.onTranscriptionSubmitted(result.data!);
  }

  /// Shared tail of both manual and engine-auto stops: review overlay
  /// (motion allowed) or immediate submit (reduce-motion / empty guard).
  void _submitAfterStop() {
    if (!mounted) return;
    if (!widget.reduceMotion && _currentTranscription.isNotEmpty) {
      setState(() => _showReviewOverlay = true);
      _reviewTimer?.cancel();
      _reviewTimer = Timer(_reviewOverlayDuration, () {
        if (!mounted || !_showReviewOverlay) return;
        setState(() => _showReviewOverlay = false);
        _submitCurrentTranscription();
      });
    } else {
      if (_currentTranscription.isNotEmpty) {
        _submitCurrentTranscription();
      }
    }
  }

  void _showVoiceError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _toggleListening() async {
    if (!widget.isEnabled) return;
    try {
      if (_isListening || widget.controller.isListening) {
        try {
          await widget.controller.stopListening();
        } catch (e) {
          _logger.w('Failed to stop listening', e);
        }
        if (!mounted) return;
        setState(() => _isListening = false);
        _waveController.stop();
        _submitAfterStop();
      } else {
        final granted = await widget.controller.requestPermission();
        if (!mounted) return;
        if (!granted) {
          _showPermissionDeniedDialog();
          return;
        }
        final gate = _inputService.canStartListening(
          isAvailable: widget.controller.isAvailable,
          isListening:
              _isListening || widget.controller.isListening,
          isBusy: false,
        );
        if (gate.isFailure) {
          final l10n = AppLocalizations.of(context);
          if (gate.error == 'unavailable') {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(
                content: Text(
                  l10n?.micPermissionDenied ??
                      'Microphone access denied. Please enable it in Settings to use voice input.',
                ),
                action: SnackBarAction(
                  label: l10n?.retry ?? 'Retry',
                  onPressed: _toggleListening,
                ),
              ),
            );
          } else {
            _logger.w('Voice start blocked: ${gate.error}');
          }
          return;
        }
        if (!mounted) return;
        final l10n = AppLocalizations.of(context);
        final localeName = l10n?.localeName ?? 'en';
        final listenResult =
            await widget.controller.startListening(localeName: localeName);
        if (!mounted) return;
        if (listenResult.isFailure) {
          _showVoiceError(
            listenResult.error ??
                (l10n?.micPermissionDenied ??
                    'Microphone access denied. Please enable it in Settings to use voice input.'),
          );
          return;
        }
        setState(() => _isListening = true);
        if (!widget.reduceMotion) {
          _waveController.repeat();
        }
      }
    } catch (e) {
      _logger.w('Voice toggle failed', e);
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      _showVoiceError(
        l10n?.micPermissionDenied ??
            'Microphone access denied. Please enable it in Settings to use voice input.',
      );
    }
  }

  void _showPermissionDeniedDialog() {
    final l10n = AppLocalizations.of(context);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          l10n?.microphonePermissionRequired ??
              'Microphone Permission Required',
        ),
        content: Text(
          l10n?.micPermissionDenied ??
              'Microphone access denied. Please enable it in Settings to use voice input.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n?.cancel ?? 'Cancel'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _toggleListening();
            },
            child: Text(l10n?.retry ?? 'Retry'),
          ),
        ],
      ),
    );
  }

  void _cancelReview() {
    _reviewTimer?.cancel();
    _reviewTimer = null;
    setState(() {
      _showReviewOverlay = false;
      _currentTranscription = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isListening = _isListening;

    return Semantics(
      container: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isListening && _currentTranscription.isNotEmpty)
            Flexible(
              child: Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: Text(
                    _currentTranscription,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontStyle: FontStyle.italic,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          if (isListening && !widget.reduceMotion)
            Semantics(
              excludeSemantics: true,
              child: SizedBox(
                width: 24,
                height: 24,
                child: AnimatedBuilder(
                  animation: _waveController,
                  builder: (context, child) {
                    return CustomPaint(
                      size: const Size(24, 24),
                      painter: _WaveformPainter(
                        value: _waveController.value,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    );
                  },
                ),
              ),
            ),
          IconButton(
            icon: Icon(
              isListening ? Icons.mic : Icons.mic_none,
              color: isListening ? Theme.of(context).colorScheme.error : null,
            ),
            onPressed: widget.isEnabled ? _toggleListening : null,
            tooltip: isListening
                ? (l10n?.stopRecording ?? 'Stop recording')
                : (l10n?.voiceInput ?? 'Voice Input'),
          ),
          if (_showReviewOverlay)
            IconButton(
              icon: Icon(
                Icons.close,
                color: Theme.of(context).colorScheme.error,
              ),
              onPressed: _cancelReview,
              tooltip: l10n?.cancel ?? 'Cancel',
            ),
        ],
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  final double value;
  final Color color;

  _WaveformPainter({required this.value, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;

    final barCount = 5;
    final barWidth = size.width / (barCount * 2);
    for (int i = 0; i < barCount; i++) {
      final normalizedPhase = ((value + i / barCount) % 1.0);
      final height = 4 + 16 * normalizedPhase;
      final x = i * barWidth * 2 + barWidth / 2;
      final y = (size.height - height) / 2;
      canvas.drawLine(
        Offset(x, y),
        Offset(x, y + height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter oldDelegate) => oldDelegate.value != value;
}
