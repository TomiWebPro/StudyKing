import 'dart:async';

import 'package:flutter/material.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/reader_place_service.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/sun.dart';
import 'package:studyking/core/widgets/r99/r99_backdrop.dart';
import 'package:studyking/core/widgets/r99/r99_depth.dart';
import 'package:studyking/core/widgets/r99/r99_rewind.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/core/widgets/r99/r99_surroundings.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Holds the whole app and puts the 1999 ground behind it when the active
/// theme carries [R99Style].
///
/// The app keeps its place in the tree either way, so changing the interface
/// style never loses the open page or its state.
class R99Stage extends StatefulWidget {
  const R99Stage({
    super.key,
    required this.child,
    this.clock = DateTime.now,
    this.findPlace,
  });

  final Widget child;
  final DateTime Function() clock;

  /// Tells roughly where the reader is, for the sun outside of the window. By
  /// default the time zone of the device does.
  final Future<Result<GeoPlace?>> Function()? findPlace;

  static R99StageState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<R99StageState>();

  @override
  State<R99Stage> createState() => R99StageState();
}

class R99StageState extends State<R99Stage> with WidgetsBindingObserver {
  static const _appKey = ValueKey('r99-stage-app');
  static final Logger _logger = const Logger('R99Stage');

  VoidCallback? _onCovered;
  DateTime? _rewindFrom;
  String? _firstPlate;

  /// True while the way into the interface lies over it.
  final ValueNotifier<bool> _hidden = ValueNotifier(false);
  GeoPlace? _place;
  bool _sought = false;

  bool get isRewinding => _rewindFrom != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The reader may have travelled.
    if (state == AppLifecycleState.resumed && _sought) unawaited(_seek());
  }

  Future<void> _seek() async {
    _sought = true;
    final found = await (widget.findPlace ?? ReaderPlaceService().find)();
    if (!mounted || found.isFailure || found.data == _place) return;
    setState(() => _place = found.data);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hidden.dispose();
    super.dispose();
  }

  /// Plays the rewind and calls [onCovered] while the screen is hidden, so
  /// the interface can change unseen. Without animations, or while a rewind
  /// is already running, the change just happens.
  void rewind({VoidCallback? onCovered}) {
    if (isRewinding || MediaQuery.disableAnimationsOf(context)) {
      onCovered?.call();
      return;
    }
    if (!_sought) unawaited(_seek());
    _hidden.value = true;
    setState(() {
      _onCovered = onCovered;
      _rewindFrom = widget.clock();
    });
  }

  /// Sends for the first picture while the app is still starting, so that
  /// the room is there when the words are.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final style = R99Style.maybeOf(context);
    if (style == null) return;
    if (!_sought) unawaited(_seek());
    final plate = R99Plate.home.asset(style.brightness);
    if (plate == _firstPlate) return;
    _firstPlate = plate;
    unawaited(
      precacheImage(
        AssetImage(plate),
        context,
        onError: (error, stack) =>
            _logger.w('Could not load $plate', error, stack),
      ),
    );
  }

  /// Finds the room of the new interface, so that the rewind can end in it.
  /// Null if there is none, or if a page lies over the whole of it.
  R99Landing? _landing() {
    Element? found;
    void look(Element element) {
      if (found != null) return;
      if (element.widget is R99Room) {
        found = element;
      } else {
        element.visitChildElements(look);
      }
    }

    context.visitChildElements(look);
    final stage = context.findRenderObject();
    final box = found?.renderObject;
    if (found?.widget case final R99Room room
        when stage is RenderBox &&
            box is RenderBox &&
            box.hasSize &&
            !(found!.findAncestorStateOfType<NavigatorState>()?.canPop() ??
                false)) {
      final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
      final inset = MediaQuery.paddingOf(context).top;
      final sheet = room.page == R99Page.sheet;
      final aside = R99Room.asideIn(box.size, room.railWidth);
      final band = R99Room.bandIn(box.size, room.railWidth, typing: typing);
      final place = box.localToGlobal(Offset.zero, ancestor: stage);
      final frame = R99Room.frameIn(
        box.size,
        page: room.page,
        railWidth: room.railWidth,
        inset: inset,
        typing: typing,
      );
      return (
        // The rewind ends in the picture that an eye in the middle sees.
        frame: R99Depth.held(frame.shift(place)),
        beside: sheet && aside > 0 ? place.dx + room.railWidth + aside : null,
        below: sheet && band > 0 ? place.dy + inset + band : null,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final style = R99Style.maybeOf(context);
    final from = _rewindFrom;
    final l10n = AppLocalizations.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (style != null) R99Ground(style: style),
        R99Surroundings(
          key: _appKey,
          place: _place,
          hidden: _hidden,
          child: widget.child,
        ),
        if (from != null)
          R99Rewind(
            now: from,
            caption: l10n?.archiveRewindCaption ?? 'The rain is going back up',
            skipLabel: l10n?.skip ?? 'Skip',
            onCovered: () => _onCovered?.call(),
            landing: _landing,
            place: _place,
            onDone: () {
              _hidden.value = false;
              setState(() {
                _rewindFrom = null;
                _onCovered = null;
              });
            },
          ),
      ],
    );
  }
}
