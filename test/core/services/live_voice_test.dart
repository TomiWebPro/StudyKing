import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' hide MessageType;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:studyking/core/services/live_voice.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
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
  bool stopped = false;
  @override
  Future<void> stop() async {
    stopped = true;
  }
}

class _Mic extends Fake implements MediaStream {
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

class _Sender extends Fake implements RTCRtpSender {}

class _Peer extends Fake implements RTCPeerConnection {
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
  late http.Request request;
  late OpenAiLiveVoice session;
  late LlmUsageMeter meter;
  late LlmTaskManager tasks;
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
    clock.fixed = DateTime.utc(2026, 1, 1, 12);
    meter = LlmUsageMeter();
    tasks = LlmTaskManager();
    session = OpenAiLiveVoice(
      const ApiCredential('fake'),
      usageMeter: meter,
      taskManager: tasks,
      microphone: () async => mic,
      createPeer: (_) async => peer,
      client: MockClient((req) async {
        request = req;
        return http.Response('{"transport":{"sdp":"answer"}}', status);
      }),
    );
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
      expect(config['model'], 'gpt-live-1.1');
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

  group('usage (#3884)', () {
    Future<void> connect() async {
      final starting = session.start(lesson);
      await peer.answer.future;
      peer.channel.emit('session.started');
      expect((await starting).isSuccess, true);
    }

    void report(String type, Object? seconds) => peer.channel.onMessage!(
      RTCDataChannelMessage(
        jsonEncode({
          'type': type,
          'usage': {'seconds': seconds},
        }),
      ),
    );

    test('the last cumulative report is entered once', () async {
      await connect();
      expect(tasks.tasks.single.status, LlmTaskStatus.running);
      report('session.usage.updated', 12);
      report('session.usage.updated', 60);
      report('session.usage.updated', 'broken');
      report('session.closed', 120);
      await Future.wait([session.stop(), session.stop()]);
      final record = meter.getRecords().single;
      expect(record.feature, 'live_voice');
      expect(record.modelId, 'gpt-live-1.1');
      expect(record.cost, closeTo(0.10, 1e-9));
      expect(record.success, true);
      final task = tasks.tasks.single;
      expect(task.id, record.id);
      expect(task.status, LlmTaskStatus.done);
      expect(task.estimatedCost, closeTo(0.10, 1e-9));
    });

    test('without a report the clock decides, with the minimum', () async {
      await connect();
      await session.stop();
      expect(meter.getRecords().single.cost, closeTo(0.0125, 1e-9));
    });

    test('without a report a long session costs its length', () async {
      await connect();
      clock.fixed = clock.fixed.add(const Duration(minutes: 3));
      await session.stop();
      expect(meter.getRecords().single.cost, closeTo(0.15, 1e-9));
    });

    test('a refused session costs nothing and fails its task', () async {
      status = 403;
      await session.start(lesson);
      await session.stop();
      expect(meter.getRecords(), isEmpty);
      expect(tasks.tasks.single.status, LlmTaskStatus.failed);
    });

    test('cancelling the task hangs up', () async {
      await connect();
      tasks.cancelTask(tasks.tasks.single.id);
      await pumpEventQueue();
      expect(session.phase, LivePhase.ended);
      await session.stop();
      expect(peer.disposed, true);
      expect(tasks.tasks.single.status, LlmTaskStatus.cancelled);
      expect(meter.getRecords(), hasLength(1));
    });
  });

  test('denied access tears down media and does not retry', () async {
    status = 403;
    expect((await session.start(lesson)).isFailure, true);
    await session.stop();
    expect(session.phase, LivePhase.denied);
    expect(mic.track.stopped, true);
    expect(peer.disposed, true);
    expect((await session.start(lesson)).isFailure, true);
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
