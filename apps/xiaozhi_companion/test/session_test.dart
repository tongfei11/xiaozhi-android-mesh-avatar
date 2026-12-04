import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiaozhi_companion/models/profile.dart';
import 'package:xiaozhi_companion/services/audio_codec.dart';
import 'package:xiaozhi_companion/services/wake_detector.dart';
import 'package:xiaozhi_companion/services/conversation_session.dart';

class FakeWake implements WakeDetector {
  void Function()? detected;
  int feeds = 0;
  Uint8List? lastPcm;
  @override
  Future<void> configure(void Function() fn) async {
    detected = fn;
  }

  @override
  void feed(Uint8List pcm) {
    feeds++;
    lastPcm = pcm;
  }

  @override
  void reset() {}
  @override
  Future<void> close() async {}
}

class FakeCodec implements AudioCodec {
  final frames = <Int16List>[];
  @override
  Future<void> configure(int rate) async {}
  @override
  Uint8List encode(Int16List pcm) {
    frames.add(pcm);
    return Uint8List.fromList([1, 2]);
  }

  @override
  Int16List decode(Uint8List packet) =>
      Int16List.fromList(List.filled(960, 1000));
  @override
  void close() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final nativeCalls = <MethodCall>[];
  late HttpServer server;
  WebSocket? peer;
  final messages = <Map<String, dynamic>>[];
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 30));
  Future<void> audio(Map<String, dynamic> value) async {
    await messenger.handlePlatformMessage(
      'xiaozhi/audio-events',
      const StandardMethodCodec().encodeSuccessEnvelope(value),
      (_) {},
    );
    await Future<void>.delayed(Duration.zero);
  }

  setUp(() async {
    nativeCalls.clear();
    messages.clear();
    peer = null;
    messenger.setMockMethodCallHandler(const MethodChannel('xiaozhi/audio'), (
      call,
    ) async {
      nativeCalls.add(call);
      return call.method == 'start'
          ? {'aec': true, 'noiseSuppression': true}
          : null;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('xiaozhi/audio-events'),
      (_) async => null,
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      final socket = await WebSocketTransformer.upgrade(r);
      peer = socket;
      socket.listen((v) {
        if (v is! String) return;
        final j = jsonDecode(v) as Map<String, dynamic>;
        messages.add(j);
        if (j['type'] == 'hello') {
          socket.add(
            jsonEncode({
              'type': 'hello',
              'audio_params': {
                'format': 'opus',
                'sample_rate': 16000,
                'channels': 1,
              },
            }),
          );
        }
      });
    });
  });
  tearDown(() async {
    await peer?.close();
    await server.close(force: true);
  });
  AgentProfile profile() => AgentProfile.fresh().copyWith(
    url: 'ws://127.0.0.1:${server.port}/xiaozhi/v1/',
  );

  test(
    'received-ahead subtitles wait for playback and abort clears the timeline',
    () async {
      final session = ConversationSession(
        codec: FakeCodec(),
        wakeDetector: FakeWake(),
        requestMicrophone: () async => true,
      );
      addTearDown(session.dispose);
      await session.connect(profile(), '');
      session.wakeUp();
      peer!.add(jsonEncode({'type': 'tts', 'state': 'start'}));
      peer!.add(
        jsonEncode({'type': 'tts', 'state': 'sentence_start', 'text': '第一句'}),
      );
      peer!.add([1, 2]);
      peer!.add(
        jsonEncode({'type': 'tts', 'state': 'sentence_start', 'text': '第二句'}),
      );
      peer!.add([1, 2]);
      peer!.add(jsonEncode({'type': 'tts', 'state': 'stop'}));
      await settle();
      final generation =
          nativeCalls
              .lastWhere((c) => c.method == 'play')
              .arguments['generation'];
      await audio({
        'type': 'playback',
        'playing': true,
        'level': .1,
        'positionMs': 30.0,
        'generation': generation,
      });
      expect(session.currentCaption?.text, '第一句');
      expect(session.captionProgress, .5);
      await audio({
        'type': 'playback',
        'playing': true,
        'level': .1,
        'positionMs': 60.0,
        'generation': generation,
      });
      expect(session.currentCaption?.text, '第二句');
      expect(session.captionProgress, 0);
      await session.interrupt();
      expect(session.currentCaption, isNull);
      await audio({
        'type': 'playback',
        'playing': true,
        'level': .1,
        'positionMs': 90.0,
        'generation': generation,
      });
      expect(session.currentCaption, isNull);
    },
  );
  test('server STT and TTS sentences drive the current caption', () async {
    final session = ConversationSession(
      codec: FakeCodec(),
      wakeDetector: FakeWake(),
      requestMicrophone: () async => true,
    );
    addTearDown(session.dispose);
    await session.connect(profile(), '');
    session.wakeUp();
    peer!.add(jsonEncode({'type': 'stt', 'text': '你叫什么名字'}));
    await settle();
    expect(session.currentCaption?.role, 'user');
    expect(session.currentCaption?.text, '你叫什么名字');
    peer!.add(
      jsonEncode({'type': 'tts', 'state': 'sentence_start', 'text': '我是小智'}),
    );
    await settle();
    expect(session.currentCaption?.role, 'user');
    await audio({
      'type': 'playback',
      'playing': true,
      'level': .1,
      'positionMs': 0.0,
    });
    expect(session.currentCaption?.role, 'assistant');
    expect(session.currentCaption?.text, '我是小智');
    await session.sleep();
    expect(session.awake, false);
  });

  test(
    'barge-in flushes actual audio, sends abort and listen/start, drops late audio and stale mouth levels',
    () async {
      final codec = FakeCodec();
      final wake = FakeWake();
      final session = ConversationSession(
        codec: codec,
        wakeDetector: wake,
        requestMicrophone: () async => true,
      );
      addTearDown(session.dispose);
      await session.connect(profile(), '');
      expect(session.connected && session.micEnabled, true);
      expect(session.awake, false);
      for (var i = 0; i < 30; i++) {
        await audio({
          'type': 'capture',
          'pcm': Uint8List(640),
          'speech': true,
          'p90': .1,
        });
      }
      await settle();
      expect(messages.where((m) => m['type'] == 'listen'), isEmpty);
      wake.detected!();
      await settle();
      expect(
        messages.any((m) => m['state'] == 'detect' && m['text'] == '你好小智'),
        true,
      );
      peer!.add(jsonEncode({'type': 'tts', 'state': 'start'}));
      peer!.add([1, 2]);
      await settle();
      final play = nativeCalls.lastWhere((c) => c.method == 'play');
      final oldGeneration = play.arguments['generation'] as int;
      await audio({
        'type': 'playback',
        'playing': true,
        'level': .1,
        'generation': oldGeneration,
      });
      expect(session.voiceLevel, .5);
      expect(session.autoInterrupt, false);
      for (var i = 0; i < 6; i++) {
        await audio({
          'type': 'capture',
          'pcm': Uint8List(1920),
          'speech': true,
          'p90': .15,
        });
      }
      await settle();
      expect(messages.where((m) => m['type'] == 'abort'), isEmpty);
      session.setAutoInterrupt(true);
      for (var i = 0; i < 13; i++) {
        await audio({
          'type': 'capture',
          'pcm': Uint8List(640),
          'speech': true,
          'rms': .04,
          'p90': .15,
        });
      }
      await settle();
      final abort = messages.indexWhere((m) => m['type'] == 'abort');
      final listen = messages.indexWhere(
        (m) => m['type'] == 'listen' && m['state'] == 'start',
      );
      expect(abort, greaterThan(0));
      expect(listen, greaterThan(abort));
      expect(codec.frames, isNotEmpty);
      expect(codec.frames.every((f) => f.length == 960), true);
      final plays = nativeCalls.where((c) => c.method == 'play').length;
      peer!.add([3, 4]);
      await settle();
      expect(nativeCalls.where((c) => c.method == 'play').length, plays);
      await audio({
        'type': 'playback',
        'playing': true,
        'level': .9,
        'generation': oldGeneration,
      });
      expect(session.voiceLevel, 0);
      expect(session.playing, false);
      await session.suspend();
      expect(session.connected, false);
      expect(session.micEnabled, false);
    },
  );
  test(
    'a permission result arriving after suspension cannot restart capture',
    () async {
      final permission = Completer<bool>();
      final session = ConversationSession(
        codec: FakeCodec(),
        wakeDetector: FakeWake(),
        requestMicrophone: () => permission.future,
      );
      addTearDown(session.dispose);
      final connecting = session.connect(profile(), '');
      while (!session.connected) {
        await settle();
      }
      await session.suspend();
      permission.complete(true);
      await connecting;
      expect(session.connected, false);
      expect(session.micEnabled, false);
      expect(nativeCalls.where((c) => c.method == 'start'), isEmpty);
    },
  );
  test(
    'failed audio initialization preserves the connected text conversation',
    () async {
      messenger.setMockMethodCallHandler(const MethodChannel('xiaozhi/audio'), (
        call,
      ) async {
        if (call.method == 'configure') throw PlatformException(code: 'busy');
        return null;
      });
      final session = ConversationSession(
        codec: FakeCodec(),
        wakeDetector: FakeWake(),
        requestMicrophone: () async => true,
      );
      addTearDown(session.dispose);
      await session.connect(profile(), '');
      expect(session.connected, true);
      expect(session.micEnabled, false);
      await session.sendText('你好');
      await settle();
      expect(messages.last['text'], '你好');
      await session.suspend();
    },
  );
  test(
    'playback values stay current while UI notifications are bounded',
    () async {
      final session = ConversationSession(
        codec: FakeCodec(),
        wakeDetector: FakeWake(),
        requestMicrophone: () async => true,
      );
      addTearDown(session.dispose);
      await session.connect(profile(), '');
      var notices = 0;
      session.addListener(() => notices++);
      for (final level in [.02, .03, .04]) {
        await audio({
          'type': 'playback',
          'level': level,
          'playing': true,
          'positionMs': 0,
        });
      }
      expect(notices, 1);
      expect(session.voiceLevel, .2);
      await audio({
        'type': 'playback',
        'level': 0,
        'playing': false,
        'positionMs': 0,
      });
      expect(notices, 2);
      await session.suspend();
    },
  );
  test('waiting for a reply is not mistaken for idle timeout', () async {
    final session = ConversationSession(
      codec: FakeCodec(),
      wakeDetector: FakeWake(),
      requestMicrophone: () async => true,
    );
    addTearDown(session.dispose);
    await session.connect(profile(), '');
    session.idleTimeout = Duration.zero;
    await session.sendText('等待回复');
    await audio({
      'type': 'capture',
      'pcm': Uint8List(1920),
      'p90': .001,
      'speech': false,
    });
    expect(session.awake, true);
    await session.suspend();
  });
  test(
    'idle conversation returns to local wake standby without uploading speech',
    () async {
      final wake = FakeWake();
      final session = ConversationSession(
        codec: FakeCodec(),
        wakeDetector: wake,
        requestMicrophone: () async => true,
      );
      addTearDown(session.dispose);
      await session.connect(profile(), '');
      wake.detected!();
      expect(session.awake, true);
      peer!.add(jsonEncode({'type': 'tts', 'state': 'stop'}));
      await settle();
      session.idleTimeout = Duration.zero;
      await audio({
        'type': 'capture',
        'pcm': Uint8List(640),
        'speech': false,
        'p90': .001,
      });
      await settle();
      expect(session.awake, false);
      expect(
        messages.where((m) => m['type'] == 'listen' && m['state'] == 'start'),
        isEmpty,
      );
      await session.suspend();
    },
  );
  test(
    'idle socket close stays silent and keeps wake capture; wake reconnects once on demand',
    () async {
      final wake = FakeWake();
      final session = ConversationSession(
        codec: FakeCodec(),
        wakeDetector: wake,
        requestMicrophone: () async => true,
      );
      addTearDown(session.dispose);
      await session.connect(profile(), '');
      await peer!.close(1000, 'idle timeout');
      await settle();
      expect(session.connected, false);
      expect(session.error, isNull);
      expect(session.micEnabled, true);
      await settle();
      expect(messages.where((m) => m['type'] == 'hello').length, 1);
      wake.detected!();
      await settle();
      await settle();
      expect(session.connected, true);
      expect(session.awake, true);
      expect(messages.where((m) => m['type'] == 'hello').length, 2);
      expect(nativeCalls.where((c) => c.method == 'start').length, 1);
      await session.suspend();
    },
  );
  test(
    'text reconnects after idle close without repeated automatic retries',
    () async {
      final session = ConversationSession(
        codec: FakeCodec(),
        wakeDetector: FakeWake(),
        requestMicrophone: () async => true,
      );
      addTearDown(session.dispose);
      await session.connect(profile(), '');
      await peer!.close(1000, 'idle');
      await settle();
      await session.sendText('恢复文字对话');
      await settle();
      expect(messages.last['text'], '恢复文字对话');
      expect(session.error, isNull);
      await session.suspend();
    },
  );
  test(
    'normal remote close during pending reply is silent, explicit suspend clears stale errors',
    () async {
      final session = ConversationSession(
        codec: FakeCodec(),
        wakeDetector: FakeWake(),
        requestMicrophone: () async => true,
      );
      addTearDown(session.dispose);
      await session.connect(profile(), '');
      await session.sendText('主动结束');
      await peer!.close(1000, 'normal');
      await settle();
      expect(session.error, isNull);
      expect(session.awake, false);
      session.reportError('连接中断，请点重试');
      await session.suspend();
      expect(session.error, isNull);
    },
  );
  test('abnormal close is silent and reconnects automatically', () async {
    final session = ConversationSession(
      reconnectDelay: const Duration(milliseconds: 40),
      codec: FakeCodec(),
      wakeDetector: FakeWake(),
      requestMicrophone: () async => true,
    );
    addTearDown(session.dispose);
    await session.connect(profile(), '');
    await session.sendText('意外断线');
    await peer!.close(1011, 'unexpected');
    await settle();
    expect(session.error, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 140));
    expect(session.connected, true);
    expect(messages.where((m) => m['type'] == 'hello').length, 2);
    await peer!.close(1011, 'disconnect before suspension');
    await settle();
    await session.suspend();
    await Future<void>.delayed(const Duration(milliseconds: 140));
    expect(messages.where((m) => m['type'] == 'hello').length, 2);
  });
  test(
    'quiet wake syllables bypass the conversation threshold without network upload',
    () async {
      final wake = FakeWake();
      final session = ConversationSession(
        codec: FakeCodec(),
        wakeDetector: wake,
        requestMicrophone: () async => true,
      );
      addTearDown(session.dispose);
      await session.connect(profile(), '');
      var notices = 0;
      session.addListener(() {
        notices++;
      });
      for (var i = 0; i < 100; i++) {
        await audio({
          'type': 'capture',
          'pcm': Uint8List(1920),
          'p90': .001,
          'speech': false,
        });
      }
      expect(wake.feeds, 100);
      expect(notices, 0);
      await audio({
        'type': 'capture',
        'pcm': Uint8List.fromList([1, 0, 2, 0]),
        'p90': .001,
        'speech': true,
      });
      expect(wake.feeds, 101);
      expect(wake.lastPcm, [1, 0, 2, 0]);
      expect(messages.where((m) => m['type'] == 'listen'), isEmpty);
      await session.suspend();
    },
  );
}
