import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/services/live_voice.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

Future<List<SpokenTurn>> showLiveVoice(
  BuildContext context,
  WidgetRef ref,
  Iterable<LiveContextTurn> messages, {
  required Clock clock,
  String? topic,
  bool call = false,
  List<String> goals = const [],
  DateTime? deadline,
}) async {
  final l = AppLocalizations.of(context)!;
  final factory = ref.read(liveVoiceFactoryProvider);
  final voice = ref.read(voiceServiceProvider);
  final title = call ? l.lessonByCall : l.liveVoice;
  if (factory == null || voice.isListening) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(factory == null ? l.liveUnavailable : l.liveBusy)),
    );
    return [];
  }
  final session = factory();
  final lesson = LiveLesson(
    clock: clock,
    locale: l.localeName,
    messages: messages.toList(),
    topic: topic,
    call: call,
    goals: goals,
    deadline: deadline,
  );
  try {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(
          '${session.name}\n\n${call ? l.callConsent : l.liveConsent}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.cancel),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.call),
            label: Text(l.start),
          ),
        ],
      ),
    );
    if (!context.mounted || accepted != true || voice.isListening) return [];
    await voice.stopSpeaking();
    if (!context.mounted ||
        ModalRoute.of(context)?.isCurrent == false ||
        deadline?.isBefore(clock.now()) == true) {
      return [];
    }
    await Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        fullscreenDialog: true,
        pageBuilder: (_, _, _) =>
            LiveVoiceDialog(session: session, lesson: lesson, clock: clock),
      ),
    );
  } finally {
    await session.stop();
  }
  return session.transcript;
}

class LiveVoiceDialog extends StatefulWidget {
  const LiveVoiceDialog({
    super.key,
    required this.session,
    required this.lesson,
    required this.clock,
  });
  final LiveVoice session;
  final LiveLesson lesson;
  final Clock clock;

  @override
  State<LiveVoiceDialog> createState() => _LiveVoiceDialogState();
}

class _LiveVoiceDialogState extends State<LiveVoiceDialog>
    with WidgetsBindingObserver {
  static final _log = const Logger('LiveVoiceDialog');
  Timer? _timer;
  final _elapsed = Stopwatch();
  bool _confirmCamera = false;
  bool _confirmScreen = false;
  bool _loadingSources = false;
  List<ScreenChoice>? _sources;

  Future<void> _chooseScreen(LiveVideo video) async {
    setState(() => _loadingSources = true);
    try {
      final choices = await video.screenChoices();
      if (!mounted || _leaving || !_confirmScreen) return;
      if (choices == null) {
        await _shareScreen(video);
      } else if (choices.isEmpty) {
        _screenError();
      } else {
        setState(() => _sources = choices);
      }
    } catch (_) {
      if (mounted && !_leaving) _screenError();
    } finally {
      if (mounted) setState(() => _loadingSources = false);
    }
  }

  void _screenError() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.liveScreenError)),
    );
  }

  Future<void> _shareScreen(LiveVideo video, [String? id]) async {
    setState(() {
      _confirmScreen = false;
      _sources = null;
    });
    final result = await video.toggleVideo(screen: true, sourceId: id);
    if (mounted && result.isFailure && session.phase == LivePhase.active) {
      _screenError();
    }
  }

  bool _leaving = false;
  bool _ownsWakeLock = false;
  LiveVoice get session => widget.session;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    session.addListener(_changed);
    unawaited(session.start(widget.lesson));
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (widget.lesson.deadline?.isBefore(widget.clock.now()) == true) {
        unawaited(_hangUp());
      } else if (_elapsed.isRunning) {
        setState(() {});
      }
    });
  }

  Future<void> _keepAwake() async {
    try {
      if (await WakelockPlus.enabled || !mounted || !_elapsed.isRunning) return;
      await WakelockPlus.enable();
      _ownsWakeLock = true;
      if (!mounted || !_elapsed.isRunning) await _release();
    } catch (e) {
      _log.w('Could not keep screen awake', e);
    }
  }

  Future<void> _release() async {
    if (!_ownsWakeLock) return;
    _ownsWakeLock = false;
    try {
      await WakelockPlus.disable();
    } catch (e) {
      _log.w('Could not release screen lock', e);
    }
  }

  void _changed() {
    if (session.phase == LivePhase.active && !_elapsed.isRunning) {
      _elapsed.start();
      if (widget.lesson.call) unawaited(_keepAwake());
    } else if (session.phase != LivePhase.active) {
      _elapsed.stop();
      unawaited(_release());
    }
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_hangUp());
    }
  }

  Future<void> _hangUp() async {
    if (_leaving) return;
    _leaving = true;
    await session.stop();
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    session.removeListener(_changed);
    _timer?.cancel();
    _elapsed.stop();
    unawaited(_release());
    unawaited(session.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = session.phase == LivePhase.active;
    final video = widget.session;
    final presenting = active && video is LiveVideo && video.sharingScreen;
    final status = switch (session.phase) {
      LivePhase.ready || LivePhase.connecting => l.liveConnecting,
      LivePhase.active => session.muted ? l.liveMuted : l.liveActive,
      LivePhase.failed => l.liveFailed,
      LivePhase.denied => l.liveDenied,
      LivePhase.ended => l.liveEnded,
    };
    return Scaffold(
      backgroundColor: presenting ? Colors.transparent : colors.surface,
      appBar: presenting
          ? null
          : AppBar(
              automaticallyImplyLeading: false,
              title: Text(widget.lesson.call ? l.lessonByCall : l.liveVoice),
            ),
      body: presenting
          ? null
          : active && video is LiveVideo && _sources != null
          ? SafeArea(
              child: ListView(
                children: [
                  ListTile(title: Text(l.liveScreenPick)),
                  for (final source in _sources!)
                    ListTile(
                      leading: Icon(source.window ? Icons.web : Icons.monitor),
                      title: Text(source.label),
                      onTap: () => _shareScreen(video, source.id),
                    ),
                ],
              ),
            )
          : SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(24),
                    children: [
                      CircleAvatar(
                        radius: 48,
                        backgroundColor: colors.primaryContainer,
                        child: Icon(
                          session.muted ? Icons.mic_off : Icons.graphic_eq,
                          size: 48,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        widget.lesson.topic ?? l.mentorGreeting,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall,
                      ),
                      Text(session.name, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      Text(
                        formatTimer(_elapsed.elapsed, l10n: l),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleLarge,
                      ),
                      Semantics(
                        liveRegion: true,
                        child: Text(status, textAlign: TextAlign.center),
                      ),
                      if (active && video is LiveVideo && video.sharing)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            l.liveCameraOn,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: colors.error),
                          ),
                        ),
                      if (session.caption.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 24),
                          child: Text(
                            session.caption,
                            textAlign: TextAlign.center,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
      bottomNavigationBar: Material(
        color: colors.surface,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 16,
              runSpacing: 12,
              children: [
                if (active && video is LiveVideo && presenting) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      l.liveScreenOn,
                      style: TextStyle(color: colors.error),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: video.videoBusy
                        ? null
                        : () => _shareScreen(video),
                    icon: const Icon(Icons.stop_screen_share),
                    label: Text(l.liveScreenStop),
                  ),
                ] else if (active && video is LiveVideo && _confirmScreen) ...[
                  Text(l.liveScreenNotice),
                  TextButton(
                    onPressed: () => setState(() {
                      _confirmScreen = false;
                      _sources = null;
                    }),
                    child: Text(l.cancel),
                  ),
                  if (_sources == null)
                    FilledButton(
                      onPressed: _loadingSources
                          ? null
                          : () => _chooseScreen(video),
                      child: Text(l.liveScreenConfirm),
                    ),
                ] else if (active && video is LiveVideo) ...[
                  if (!video.sharing && !_confirmCamera)
                    OutlinedButton.icon(
                      onPressed: video.videoBusy
                          ? null
                          : () => setState(() => _confirmScreen = true),
                      icon: const Icon(Icons.screen_share),
                      label: Text(l.liveScreenStart),
                    ),
                  if (_confirmCamera) ...[
                    Text(l.liveCameraNotice),
                    TextButton(
                      onPressed: () => setState(() => _confirmCamera = false),
                      child: Text(
                        MaterialLocalizations.of(context).cancelButtonLabel,
                      ),
                    ),
                  ],
                  OutlinedButton.icon(
                    icon: Icon(
                      video.sharing ? Icons.videocam_off : Icons.videocam,
                    ),
                    label: Text(
                      video.sharing ? l.liveCameraStop : l.liveCameraStart,
                    ),
                    onPressed: video.videoBusy
                        ? null
                        : () async {
                            if (!video.sharing && !_confirmCamera) {
                              setState(() => _confirmCamera = true);
                              return;
                            }
                            setState(() => _confirmCamera = false);
                            final result = await video.toggleVideo();
                            if (context.mounted &&
                                result.isFailure &&
                                session.phase == LivePhase.active) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(l.liveCameraError)),
                              );
                            }
                          },
                  ),
                ],
                if (active)
                  OutlinedButton.icon(
                    onPressed: session.toggleMute,
                    icon: Icon(session.muted ? Icons.mic : Icons.mic_off),
                    label: Text(session.muted ? l.liveUnmute : l.liveMute),
                  ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.error,
                    foregroundColor: colors.onError,
                  ),
                  onPressed: _hangUp,
                  icon: const Icon(Icons.call_end),
                  label: Text(active ? l.liveEnd : l.close),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
