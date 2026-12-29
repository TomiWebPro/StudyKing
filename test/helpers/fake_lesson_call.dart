import 'package:flutter/foundation.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/live_voice.dart';

class FakeLessonCall extends ChangeNotifier implements LiveVoice {
  @override
  String get name => 'Study tutor';
  FakeLessonCall({this.caption = 'Try dividing'});
  @override
  final String caption;
  @override
  LivePhase phase = LivePhase.ready;
  @override
  bool muted = false;
  @override
  List<SpokenTurn> get transcript => [];
  int starts = 0;
  @override
  Future<Result<void>> start(LiveLesson lesson) async {
    starts++;
    phase = LivePhase.active;
    notifyListeners();
    return Result.success(null);
  }

  @override
  Future<Result<void>> stop() async {
    phase = LivePhase.ended;
    return Result.success(null);
  }

  @override
  Result<void> toggleMute() {
    muted = !muted;
    notifyListeners();
    return Result.success(null);
  }
}
