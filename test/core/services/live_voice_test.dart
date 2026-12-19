import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' hide MessageType;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:studyking/core/services/live_voice.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/utils/clock.dart';

class _FixedClock implements Clock {
  _FixedClock(this.fixed);

  DateTime fixed;

  @override
  DateTime now() => fixed;
}

class _Track extends Fake implements MediaStreamTrack {
  @override
  bool enabled = true;
  @override
  void Function()? onEnded;
  bool stopped = false;
  @override
  Future<void> stop() async {
    stopped = true;
  }
}

class _Mic extends Fake implements MediaStream {
  @override
  List<MediaStreamTrack> getVideoTracks() => [track];
  final track = _Track();
  @override
  List<MediaStreamTrack> getAudioTracks() => [track];
  @override
  List<MediaStreamTrack> getTracks() => [track];
  @override
  Future<void> dispose() async {}
}

class _Channel extends Fake implements RTCDataChannel {
  @override
  Function(RTCDataChannelMessage)? onMessage;
  @override
  Function(RTCDataChannelState)? onDataChannelState;
  @override
  RTCDataChannelState get state => RTCDataChannelState.RTCDataChannelOpen;
  int closes = 0;
  void emit(String type, [int start = 0, String delta = '']) => onMessage!(
    RTCDataChannelMessage(
      jsonEncode({'type': type, 'start_ms': start, 'delta': delta}),
    ),
  );
  @override
  Future<void> send(RTCDataChannelMessage message) async {
    if (jsonDecode(message.text)['type'] == 'session.close') {
      closes++;
      emit('session.closed');
    }
  }

  @override
  Future<void> close() async {}
}

class _Sender extends Fake implements RTCRtpSender {
  MediaStreamTrack? sent;
  @override
  Future<void> replaceTrack(MediaStreamTrack? track) async {
    sent = track;
  }
}

class _Video extends Fake implements RTCRtpTransceiver {
  @override
  final _Sender sender = _Sender();
}

class _Peer extends Fake implements RTCPeerConnection {
  final video = _Video();
  @override
  Future<RTCRtpTransceiver> addTransceiver({
    MediaStreamTrack? track,
    RTCRtpMediaType? kind,
    RTCRtpTransceiverInit? init,
  }) async {
    expect(kind, RTCRtpMediaType.RTCRtpMediaTypeVideo);
    expect(init?.direction, TransceiverDirection.SendOnly);
    return video;
  }

  final channel = _Channel();
  final answer = Completer<String>();
  bool disposed = false;
  @override
  Function(RTCPeerConnectionState)? onConnectionState;
  @override
  Future<RTCRtpSender> addTrack(
    MediaStreamTrack track, [
    MediaStream? stream,
  ]) async => _Sender();
  @override
  Future<RTCDataChannel> createDataChannel(
    String label,
    RTCDataChannelInit init,
  ) async => channel;
  @override
  Future<RTCSessionDescription> createOffer([
    Map<String, dynamic>? constraints,
  ]) async => RTCSessionDescription('offer', 'offer');
  @override
  Future<void> setLocalDescription(RTCSessionDescription description) async {}
  @override
  Future<void> setRemoteDescription(RTCSessionDescription description) async {
    answer.complete(description.sdp);
  }

  @override
  Future<void> close() async {}
  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

void main() {
  late _Mic mic;
  late _Peer peer;
  late Completer<MediaStream> camera;
  late Completer<MediaStream> screen;
  String? captured;
  late http.Request request;
  late OpenAiLiveVoice session;
  int status = 201;
  final clock = _FixedClock(DateTime.utc(2026, 1, 1, 12));
  final lesson = LiveLesson(
    clock: clock,
    locale: 'es',
    topic: 'Algebra',
    call: true,
    goals: ['Factor'],
    deadline: clock.now().add(const Duration(minutes: 10)),
    messages: [for (var i = 0; i < 8; i++) (student: true, text: 'turn $i')],
  );
  setUp(() {
    status = 201;
    mic = _Mic();
    peer = _Peer();
    camera = Completer<MediaStream>();
    screen = Completer<MediaStream>();
    captured = null;
    session = OpenAiLiveVoice(
      const ApiCredential('fake'),
      camera: () => camera.future,
      display: (id) {
        captured = id;
        return screen.future;
      },
      microphone: () async => mic,
      createPeer: (_) async => peer,
      client: MockClient((req) async {
        request = req;
        return http.Response('{"transport":{"sdp":"answer"}}', status);
      }),
    );
  });
  Future<void> connect() async {
    final starting = session.start(lesson);
    await peer.answer.future;
    peer.channel.emit('session.started');
    await starting;
  }

  test(
    'shares selected display on the video sender then switches to camera',
    () async {
      await connect();
      final display = _Mic();
      screen.complete(display);
      expect(
        (await session.toggleVideo(
          screen: true,
          sourceId: 'window-1',
        )).isSuccess,
        isTrue,
      );
      expect(captured, 'window-1');
      expect(session.sharingScreen, isTrue);
      expect(peer.video.sender.sent, same(display.track));
      session.toggleMute();
      expect(display.track.enabled, isTrue);
      await session.toggleVideo(screen: true);
      expect(display.track.stopped, isTrue);
      expect(peer.video.sender.sent, isNull);
      final webcam = _Mic();
      camera.complete(webcam);
      await session.toggleVideo();
      expect(session.sharingScreen, isFalse);
      expect(peer.video.sender.sent, same(webcam.track));
      await session.stop();
    },
  );
  test('cancelled screen picker leaves audio active', () async {
    await connect();
    final pending = session.toggleVideo(screen: true);
    screen.completeError(StateError('cancelled'));
    expect((await pending).isFailure, isTrue);
    expect(session.phase, LivePhase.active);
    expect(session.sharing, isFalse);
    await session.stop();
  });
  test('hangup during display selection releases late capture', () async {
    await connect();
    final pending = session.toggleVideo(screen: true);
    await session.stop();
    final display = _Mic();
    screen.complete(display);
    expect((await pending).isFailure, isTrue);
    expect(display.track.stopped, isTrue);
    expect(peer.video.sender.sent, isNull);
  });
  test('camera toggles independently on the same connection', () async {
    await connect();
    final video = _Mic();
    camera.complete(video);
    expect(peer.video.sender.sent, isNull);
    expect((await session.toggleVideo()).isSuccess, isTrue);
    session.toggleMute();
    expect(peer.video.sender.sent, same(video.track));
    await session.toggleVideo();
    expect(video.track.stopped, isTrue);
    expect(peer.video.sender.sent, isNull);
    expect(session.phase, LivePhase.active);
    await session.stop();
  });
  test('hangup stops shared camera', () async {
    await connect();
    final video = _Mic();
    camera.complete(video);
    await session.toggleVideo();
    await session.stop();
    expect(video.track.stopped, isTrue);
    expect(session.sharing, isFalse);
  });
  test('late permission cannot share after hangup', () async {
    await connect();
    final pending = session.toggleVideo();
    expect((await session.toggleVideo()).isFailure, isTrue);
    await session.stop();
    final video = _Mic();
    camera.complete(video);
    expect((await pending).isFailure, isTrue);
    expect(video.track.stopped, isTrue);
    expect(peer.video.sender.sent, isNull);
  });
  test('camera denial keeps audio active', () async {
    await connect();
    final pending = session.toggleVideo();
    camera.completeError(StateError('denied'));
    expect((await pending).isFailure, isTrue);
    expect(session.phase, LivePhase.active);
    expect(session.sharing, isFalse);
    await session.stop();
  });
  test(
    'negotiates bounded context, waits for started, mutes and drains once',
    () async {
      final starting = session.start(lesson);
      expect(await peer.answer.future, 'answer');
      expect(session.phase, LivePhase.connecting);
      expect(request.url.toString(), 'https://api.openai.com/v1/live/sessions');
      expect(request.headers['authorization'], 'Bearer fake');
      final body = jsonDecode(request.body);
      expect(body['transport'], {'type': 'webrtc', 'sdp': 'offer'});
      final config = body['session'];
      expect(config['model'], 'gpt-live-1.2');
      expect(config['store'], false);
      expect(config['instructions'], contains('Factor'));
      expect(
        config['instructions'],
        contains('Time remaining in seconds: 600'),
      );
      expect(config['input'], hasLength(6));
      expect(config['input'].first['content'].first['text'], 'turn 2');
      peer.channel.emit('session.started');
      expect((await starting).isSuccess, true);
      expect(session.phase, LivePhase.active);
      session.toggleMute();
      expect(mic.track.enabled, false);
      session.toggleMute();
      expect(mic.track.enabled, true);
      peer.channel.emit('session.output_transcript.delta', 120, 'Try');
      peer.channel.emit('session.input_transcript.delta', 100, 'Help');
      peer.channel.emit('session.output_transcript.delta', 180, ' this');
      expect(session.caption, 'Try this');
      expect(session.transcript, [
        (student: true, text: 'Help'),
        (student: false, text: 'Try this'),
      ]);
      await Future.wait([session.stop(), session.stop()]);
      expect(peer.channel.closes, 1);
      expect(peer.disposed, true);
      expect(mic.track.stopped, true);
    },
  );

  test('denied access tears down media and does not retry', () async {
    status = 403;
    expect((await session.start(lesson)).isFailure, true);
    await session.stop();
    expect(session.phase, LivePhase.denied);
    expect(mic.track.stopped, true);
    expect(peer.disposed, true);
    expect((await session.start(lesson)).isFailure, true);
  });

  test('system camera stop preserves audio', () async {
    await connect();
    final video = _Mic();
    camera.complete(video);
    await session.toggleVideo();
    video.track.onEnded!();
    await Future<void>.delayed(Duration.zero);
    expect(session.phase, LivePhase.active);
    expect(peer.video.sender.sent, isNull);
    await session.stop();
    expect(video.track.stopped, isTrue);
    expect(session.sharing, isFalse);
  });
  test('late permission after hang-up releases the microphone', () async {
    final pending = Completer<MediaStream>();
    final live = OpenAiLiveVoice(
      const ApiCredential('fake'),
      microphone: () => pending.future,
    );
    final start = live.start(lesson);
    await live.stop();
    pending.complete(mic);
    expect((await start).isFailure, true);
    expect(mic.track.stopped, true);
    expect(live.phase, LivePhase.ended);
  });

  test('mentor coaching has no lesson or grading instructions to perform', () {
    final prompt = LiveLesson(
      clock: _FixedClock(DateTime.utc(2026, 1, 1, 12)),
      locale: 'es',
      messages: [],
    ).instructions;
    expect(prompt, contains('Mentor'));
    expect(prompt, contains('Start in es'));
    expect(prompt, isNot(contains('Teach by audio only')));
  });
}
