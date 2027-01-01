import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class FocusTimerWidget extends StatefulWidget {
  final int plannedDurationMinutes;
  final int elapsedSeconds;
  final bool isPaused;
  final bool isActive;
  final bool reduceMotion;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onComplete;
  final VoidCallback? onCancel;

  const FocusTimerWidget({
    super.key,
    required this.plannedDurationMinutes,
    required this.elapsedSeconds,
    this.isPaused = false,
    this.isActive = false,
    this.reduceMotion = false,
    this.onPause,
    this.onResume,
    this.onComplete,
    this.onCancel,
  });

  @override
  State<FocusTimerWidget> createState() => _FocusTimerWidgetState();
}

class _FocusTimerWidgetState extends State<FocusTimerWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;

  int get totalSeconds => widget.plannedDurationMinutes * 60;
  int get remainingSeconds => (totalSeconds - widget.elapsedSeconds).clamp(0, totalSeconds);
  // elapsedSeconds can legitimately exceed the planned duration (background
  // reconciliation adds the whole background gap, #1601; a tick can jump past
  // the planned second after suspension). CircularProgressIndicator asserts
  // 0..1, so the ring must be clamped even though the raw ratio is > 1.
  double get progress => totalSeconds > 0
      ? (widget.elapsedSeconds / totalSeconds).clamp(0.0, 1.0)
      : 0.0;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: Timeouts.second,
    );
  }

  @override
  void didUpdateWidget(FocusTimerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPulseAnimation();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulseAnimation();
  }

  void _syncPulseAnimation() {
    final isRunning = widget.isActive && !widget.isPaused;
    final disableAll = widget.reduceMotion || MediaQuery.disableAnimationsOf(context);
    if (isRunning) {
      if (disableAll) {
        _pulseController.stop();
        _pulseController.reset();
      } else if (!_pulseController.isAnimating) {
        _pulseController.repeat(reverse: true);
      }
    } else {
      _pulseController.stop();
      _pulseController.reset();
    }
  }

  /// Label for the standalone live region. It changes only on pause/complete
  /// transitions (and is empty while running), so a per-second rebuild never
  /// re-announces the countdown (#1376).
  String _liveAnnouncement(AppLocalizations l10n, bool isComplete) {
    if (widget.isPaused) return l10n.timerPaused;
    if (isComplete) return l10n.timerDone;
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final l10n = AppLocalizations.of(context)!;
    final remaining = remainingSeconds;
    final isComplete = widget.isActive && remaining <= 0;
    final progressColor = AppTheme.progressColor(progress, context);
    final archive = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        RepaintBoundary(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxWidth = constraints.maxWidth * 0.8;
              final bp = ResponsiveUtils.breakpointOf(context);
              final maxRingSize = bp.isLg ? 320.0 : bp.isMd ? 280.0 : 260.0;
              final size = maxWidth.clamp(200.0, maxRingSize);
              return AnimatedBuilder(
                animation: _pulseController,
                builder: (context, child) {
                  final disableAnimations = MediaQuery.disableAnimationsOf(context) || widget.reduceMotion;
                  // The marks of the dial already move with the time.
                  if (widget.isPaused ||
                      disableAnimations ||
                      archive != null ||
                      city != null) {
                    return child!;
                  }
                  final ringOpacity = _pulseController.value * 0.15;
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      child!,
                      ExcludeSemantics(
                        child: IgnorePointer(
                          child: Container(
                            width: size,
                            height: size,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: progressColor.withValues(alpha: ringOpacity),
                                width: 4,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              child: SizedBox(
                width: size,
                height: size,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // The ring is visual only: its progressBar node would
                    // duplicate the time information (#1376).
                    ExcludeSemantics(
                      child: SizedBox(
                        width: size,
                        height: size,
                        child: archive != null
                            ? R99CountRing(
                                style: archive,
                                progress: progress,
                                color: archive.accentText,
                              )
                            : city != null
                            ? N77CountFrame(
                                style: city,
                                progress: progress,
                                color: city.signal,
                              )
                            : CircularProgressIndicator(
                          value: progress,
                          strokeWidth: 12,
                          backgroundColor: cs.surfaceContainerHighest,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            isComplete ? cs.primary : progressColor,
                          ),
                        ),
                      ),
                    ),
                    // The countdown is readable on demand but NOT a live
                    // region: it changes every tick and would be announced
                    // nonstop (#1376).
                    Semantics(
                      label: widget.isPaused
                          ? '${l10n.timerPaused}, ${formatTimer(Duration(seconds: remaining), l10n: l10n)}'
                          : isComplete
                              ? '${l10n.timerDone}, ${formatTimer(Duration(seconds: remaining), l10n: l10n)}'
                              : '${l10n.timerRemaining}, ${formatTimer(Duration(seconds: remaining), l10n: l10n)}',
                      child: ExcludeSemantics(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                formatTimer(Duration(seconds: remaining), l10n: l10n),
                                style: archive != null
                                    ? R99Figure.valueStyle(
                                        context,
                                        archive,
                                      ).apply(fontSizeFactor: 1.6)
                                    : city != null
                                    ? N77Type.style(size: 52, color: city.text)
                                    : theme.textTheme.displaySmall?.copyWith(
                                  fontWeight: AppWeight.emphasis,
                                  color: isComplete ? cs.primary : null,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              widget.isPaused
                                  ? l10n.timerPaused
                                  : isComplete
                                      ? l10n.timerDone
                                      : l10n.timerRemaining,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: widget.isPaused
                                    ? cs.tertiary
                                    : isComplete
                                        ? cs.primary
                                        : cs.onSurfaceVariant,
                                fontWeight: AppWeight.title,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // Announcements only on pause/complete transitions: the
                    // label stays put while the countdown ticks (#1376).
                    Semantics(
                      liveRegion: true,
                      label: _liveAnnouncement(l10n, isComplete),
                      child: const SizedBox.expand(),
                    ),
                  ],
                ),
              ),
            );
          },
          ),
        ),
        const SizedBox(height: 32),
        if (widget.isActive) ...[
          ResponsiveUtils.breakpointOf(context).isMobile
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.isPaused)
                      // Buttons rely on their own semantics (#1757): the
                      // visible Text already provides the button label.
                      FilledButton.icon(
                        onPressed: widget.onResume,
                        icon: const Icon(Icons.play_arrow),
                        label: Text(l10n.resume),
                      )
                    else
                      FilledButton.icon(
                        onPressed: widget.onPause,
                        icon: const Icon(Icons.pause),
                        label: Text(l10n.pause),
                      ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: widget.onCancel,
                      icon: const Icon(Icons.stop),
                      label: Text(l10n.end),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: cs.error,
                      ),
                    ),
                  ],
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (widget.isPaused)
                      // Buttons rely on their own semantics (#1757): the
                      // visible Text already provides the button label.
                      FilledButton.icon(
                        onPressed: widget.onResume,
                        icon: const Icon(Icons.play_arrow),
                        label: Text(l10n.resume),
                      )
                    else
                      FilledButton.icon(
                        onPressed: widget.onPause,
                        icon: const Icon(Icons.pause),
                        label: Text(l10n.pause),
                      ),
                    const SizedBox(width: 16),
                    OutlinedButton.icon(
                      onPressed: widget.onCancel,
                      icon: const Icon(Icons.stop),
                      label: Text(l10n.end),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: cs.error,
                      ),
                    ),
                  ],
                ),
          const SizedBox(height: 12),
          if (!widget.isPaused && remaining > 0)
            TextButton.icon(
              onPressed: widget.onComplete,
              icon: const Icon(Icons.check_circle_outline),
              label: Text(l10n.markComplete),
            )
          else if (archive != null)
            // Its place stays, so that what lies below does not jump.
            Visibility(
              visible: false,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: TextButton.icon(
                onPressed: null,
                icon: const Icon(Icons.check_circle_outline),
                label: Text(l10n.markComplete),
              ),
            ),
        ],
      ],
    );
  }
}
