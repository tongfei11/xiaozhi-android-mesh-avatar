import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/profile.dart';
import 'audio_codec.dart';
import 'caption_timeline.dart';
import 'wake_detector.dart';
import 'turn_gate.dart';
import 'xiaozhi_websocket_manager.dart';
import 'official_service.dart';

class ChatLine {
  const ChatLine(this.role, this.text);
  final String role, text;
}

class ConversationSession extends ChangeNotifier {
  ConversationSession({
    AudioCodec? codec,
    Future<bool> Function()? requestMicrophone,
    WakeDetector? wakeDetector,
    this.reconnectDelay = const Duration(seconds: 5),
  }) : _codec = codec ?? OpusAudioCodec(),
       _wake = wakeDetector ?? OfflineWakeDetector(),
       _requestMicrophone =
           requestMicrophone ??
           (() async => (await Permission.microphone.request()).isGranted);
  final AudioCodec _codec;
  final WakeDetector _wake;
  final Duration reconnectDelay;
  Timer? _retryTimer;
  bool _allowRetry = false;
  void _scheduleReconnect() {
    if (_closed ||
        !_allowRetry ||
        _profile == null ||
        connected ||
        _retryTimer != null) {
      return;
    }
    _retryTimer = Timer(reconnectDelay, () async {
      _retryTimer = null;
      if (_closed || !_allowRetry || connected) return;
      if (connecting) {
        _scheduleReconnect();
        return;
      }
      try {
        if (_audioReady && _socket != null) {
          await _ensureConnected();
        } else {
          await connect(_profile!, _token);
        }
      } catch (_) {
        if (!_closed && _allowRetry) error = null;
      }
      _scheduleReconnect();
    });
  }

  bool awake = false;
  AgentProfile? _profile;
  String _token = '';
  Future<void>? _reconnecting;
  bool _awaitingResponse = false;
  bool autoInterrupt = false;
  void setAutoInterrupt(bool value) {
    autoInterrupt = value;
    if (!_closed) notifyListeners();
  }

  int inputP90 = 0;
  int _captureFrames = 0, _speechFrames = 0, _peakP90 = 0, _sentPackets = 0;
  DateTime _captureSampleStart = DateTime.now();
  void _captureDiagnostics(bool speech) {
    _captureFrames++;
    if (speech) _speechFrames++;
    if (inputP90 > _peakP90) _peakP90 = inputP90;
    if (DateTime.now().difference(_captureSampleStart).inSeconds < 2) return;
    debugPrint(
      'Audio capture: connected=$connected awake=$awake frames=$_captureFrames speech=$_speechFrames peakP90=$_peakP90 startP90=$effectiveStartP90 active=${_gate.active} playback=$playing receiving=$_receiving sentPackets=$_sentPackets',
    );
    _captureFrames = 0;
    _speechFrames = 0;
    _peakP90 = 0;
    _sentPackets = 0;
    _captureSampleStart = DateTime.now();
  }

  static const defaultInputThreshold = TurnGate.defaultP90;
  int _inputThreshold = defaultInputThreshold;
  int get inputThreshold => _inputThreshold;
  int get effectiveStartP90 => (_gate.startLevel * 32768).ceil();
  int get effectiveContinueP90 => (_gate.continuationLevel * 32768).ceil();
  void setInputThreshold(int value) {
    _inputThreshold = value.clamp(800, 6000);
    _gate.minimumLevel = _inputThreshold / 32768;
    if (!_closed) notifyListeners();
  }

  DateTime _lastActivity = DateTime.now();
  DateTime _lastPlaybackNotification = DateTime.fromMillisecondsSinceEpoch(0);
  Duration idleTimeout = const Duration(seconds: 30);
  void wakeUp() {
    if (!micEnabled || _closed || awake || connecting) return;
    if (!connected) {
      unawaited(_wakeAfterReconnect());
      return;
    }
    awake = true;
    currentCaption = null;
    _lastActivity = DateTime.now();
    _gate.reset();
    _preRoll.clear();
    _pcm.clear();
    _wake.reset();
    _socket!.sendTextRequest('你好小智');
    _awaitingResponse = true;
    notifyListeners();
  }

  Future<void> _wakeAfterReconnect() async {
    final owner = _owner;
    try {
      await _ensureConnected();
      wakeUp();
    } catch (_) {
      if (!_closed && owner == _owner) {
        error = null;
        _scheduleReconnect();
      }
    }
  }

  Future<void> _ensureConnected() async {
    if (connected) return;
    if (_reconnecting != null) return _reconnecting!;
    if (connecting) throw StateError('正在连接，请稍候');
    final owner = _owner;
    final profile = _profile;
    if (profile == null || _closed) throw StateError('没有有效配置');
    final socket = _socket!;
    Future<void> restore() async {
      connecting = true;
      error = null;
      notifyListeners();
      try {
        final oldRate = socket.sampleRate;
        await socket.connect(profile.url, _token);
        if (owner != _owner || _closed) throw StateError('连接已取消');
        if (socket.sampleRate != oldRate && _audioReady) {
          await _codec.configure(socket.sampleRate);
          await _native.invokeMethod<void>('configure', {
            'sampleRate': socket.sampleRate,
          });
          await _flush();
        }
        if (owner != _owner || _closed) throw StateError('连接已取消');
        connected = true;
      } finally {
        if (owner == _owner && !_closed) {
          connecting = false;
          notifyListeners();
        }
      }
    }

    final future = restore();
    _reconnecting = future;
    try {
      await future;
    } finally {
      if (_reconnecting == future) _reconnecting = null;
    }
  }

  Future<void> sleep() async {
    awake = false;
    _gate.reset();
    _preRoll.clear();
    _pcm.clear();
    _wake.reset();
    await interrupt();
  }

  final Future<bool> Function() _requestMicrophone;
  bool _audioReady = false;
  static const _native = MethodChannel('xiaozhi/audio');
  static const _events = EventChannel('xiaozhi/audio-events');
  XiaozhiWebSocketManager? _socket;
  StreamSubscription<dynamic>? _audio;
  final _gate = TurnGate();
  final _preRoll = Queue<Uint8List>();
  final _pcm = <int>[];
  final messages = <ChatLine>[];
  ChatLine? currentCaption;
  final _captionTimeline = CaptionTimeline();
  double get captionProgress => _captionTimeline.progress;
  int get captionId => _captionTimeline.id;
  void _syncPlaybackCaption() {
    final text = _captionTimeline.text;
    if (text != null) currentCaption = ChatLine('assistant', text);
  }

  bool get captionBusy => _gate.active || playing || _receiving;
  bool connected = false, connecting = false, micEnabled = false, aec = false;
  bool playing = false,
      _receiving = false,
      _acceptAudio = false,
      _closed = false;
  double voiceLevel = 0;
  int _owner = 0, _generation = 0;
  String? error;
  String? warning;
  String emotion = 'neutral';
  void reportError(String message) {
    error = message;
    if (!_closed) notifyListeners();
  }

  String get status =>
      connecting
          ? '正在连接'
          : micEnabled && !awake
          ? '说「你好小智」唤醒'
          : !connected
          ? '连接已断开'
          : _gate.active
          ? '正在聆听'
          : playing || _receiving
          ? '正在说话'
          : _awaitingResponse
          ? '正在等待回复'
          : micEnabled
          ? awake
              ? '已唤醒，可以说话了'
              : '说「你好小智」唤醒'
          : '麦克风已关闭';
  Future<void> connect(AgentProfile profile, String token) async {
    _allowRetry = true;
    _retryTimer?.cancel();
    _retryTimer = null;
    final owner = ++_owner;
    await _release();
    if (owner != _owner || _closed) return;
    _profile = profile;
    _token = token;
    connecting = true;
    error = null;
    warning = null;
    messages.clear();
    notifyListeners();
    final socket = XiaozhiWebSocketManager(
      deviceId: profile.deviceId,
      clientId: profile.clientId,
    );
    _socket = socket;
    socket.addListener((e) {
      if (owner == _owner && !_closed) _handle(e);
    });
    try {
      var targetUrl = profile.url;
      var targetToken = token;
      if (profile.otaUrl.isNotEmpty) {
        final ota = OfficialService();
        try {
          final config = await ota.query(profile);
          if (!config.bound) throw StateError('设备尚未绑定，请返回配置页完成后台添加');
          targetUrl = config.url!;
          targetToken = config.token;
        } finally {
          ota.close();
        }
      }
      if (owner != _owner || _closed) return;
      await socket.connect(targetUrl, targetToken);
      if (owner != _owner || _closed) {
        await socket.disconnect();
        return;
      }
      connected = true;
      connecting = false;
      try {
        await _codec.configure(socket.sampleRate);
        await _wake.configure(wakeUp);
        if (owner != _owner || _closed) return;
        _audio = _events.receiveBroadcastStream().listen(
          _audioEvent,
          onError: (_) {
            error = '音频设备不可用，可继续文字对话';
            notifyListeners();
          },
        );
        await _native.invokeMethod<void>('configure', {
          'sampleRate': socket.sampleRate,
        });
        await _flush();
        if (owner != _owner || _closed) return;
        _audioReady = true;
        notifyListeners();
        await setMic(true);
      } catch (_) {
        if (owner == _owner && !_closed) {
          _audioReady = false;
          error = '音频设备初始化失败，可继续文字对话或点重试';
          notifyListeners();
        }
      }
    } catch (failure) {
      if (owner != _owner || _closed) return;
      await _release();
      connecting = false;
      error = null;
      _scheduleReconnect();
      notifyListeners();
    }
  }

  void _append(String role, String text) {
    if (text.trim().isEmpty) return;
    currentCaption = ChatLine(role, text);
    messages.add(currentCaption!);
    if (messages.length > 100) messages.removeAt(0);
    notifyListeners();
  }

  void _handle(XiaozhiEvent event) {
    if (event.type == XiaozhiEventType.binaryMessage) {
      if (!_acceptAudio || !_audioReady) return;
      try {
        final pcm = _codec.decode(event.data as Uint8List);
        _captionTimeline.addAudio(pcm.length * 1000 / _socket!.sampleRate);
        final bytes = ByteData(pcm.length * 2);
        for (var i = 0; i < pcm.length; i++) {
          bytes.setInt16(i * 2, pcm[i], Endian.little);
        }
        _native
            .invokeMethod<void>('play', {
              'pcm': bytes.buffer.asUint8List(),
              'generation': _generation,
            })
            .catchError((Object _) {
              error = '音频播放失败，请重试';
              unawaited(interrupt());
              notifyListeners();
            });
      } catch (_) {
        error = '收到无法解码的语音';
        notifyListeners();
      }
    } else if (event.type == XiaozhiEventType.message) {
      final j = event.data as Map<String, dynamic>;
      if (['tts', 'error'].contains(j['type'])) {
        debugPrint('Audio protocol: type=${j['type']} state=${j['state']}');
      }
      switch (j['type']) {
        case 'stt':
          debugPrint('Audio STT received');
          _append('user', j['text'] as String? ?? '');
        case 'tts':
          if (j['state'] == 'stop') {
            _captionTimeline.finish();
            _receiving = false;
            _awaitingResponse = false;
          }
          if (!awake) return;
          _lastActivity = DateTime.now();
          if (j['state'] == 'start') {
            _receiving = true;
            _acceptAudio = true;
          }
          if (j['state'] == 'sentence_start') {
            final text = j['text'] as String? ?? '';
            _captionTimeline.startSentence(text);
            messages.add(ChatLine('assistant', text));
            if (messages.length > 100) messages.removeAt(0);
          }
          if (j['state'] == 'stop') {
            _receiving = false;
            _awaitingResponse = false;
          }
          notifyListeners();
        case 'llm':
          emotion = j['emotion'] as String? ?? 'neutral';
          notifyListeners();
        case 'error':
          error = '服务端请求失败，请重试';
          notifyListeners();
      }
    } else if (event.type == XiaozhiEventType.disconnected ||
        event.type == XiaozhiEventType.error) {
      connected = false;
      awake = false;
      error = null;
      _gate.reset();
      _preRoll.clear();
      _pcm.clear();
      _wake.reset();
      unawaited(_flush());
      _scheduleReconnect();
      notifyListeners();
    }
  }

  void _audioEvent(dynamic raw) {
    if (_closed) return;
    final j = raw as Map;
    if (j['type'] == 'playback') {
      if (j['generation'] != null && j['generation'] != _generation) return;
      final previousCaption = currentCaption?.text;
      final previousProgress = captionProgress;
      if (j['positionMs'] is num) {
        _captionTimeline.updatePosition((j['positionMs'] as num).toDouble());
        _syncPlaybackCaption();
      }
      final previousPlaying = playing;
      final previousLevel = voiceLevel;
      playing = j['playing'] == true;
      voiceLevel =
          playing ? ((j['level'] as num).toDouble() * 5).clamp(0, 1) : 0;
      final now = DateTime.now();
      final semanticChange =
          currentCaption?.text != previousCaption || playing != previousPlaying;
      final animationChange =
          captionProgress != previousProgress ||
          (voiceLevel - previousLevel).abs() >= .015;
      if (semanticChange ||
          (animationChange &&
              now.difference(_lastPlaybackNotification).inMilliseconds >= 80)) {
        _lastPlaybackNotification = now;
        notifyListeners();
      }
    } else if (j['type'] == 'capture' && _audioReady && micEnabled) {
      if (j['generation'] != null && j['generation'] != _generation) return;
      final bytes = j['pcm'] as Uint8List;
      final level = (j['p90'] as num? ?? 0).toDouble();
      inputP90 = (level * 32768).round();
      _captureDiagnostics(j['speech'] == true);
      if (!awake) {
        // Keyword recognition needs complete syllables, including quiet onsets.
        // The conversation gate only controls uploads after wake-up.
        _wake.feed(bytes);
        return;
      }
      if (!_gate.active &&
          !playing &&
          !_receiving &&
          !_awaitingResponse &&
          DateTime.now().difference(_lastActivity) > idleTimeout) {
        unawaited(sleep());
        return;
      }
      if ((playing || _receiving) && !autoInterrupt) {
        _gate.reset();
        _preRoll.clear();
        _pcm.clear();
        return;
      }
      _preRoll.addLast(bytes);
      while (_preRoll.length > 15) {
        _preRoll.removeFirst();
      }
      final action = _gate.push(
        speech: j['speech'] == true,
        level: level,
        playback: playing || _receiving,
        aec: aec,
      );
      if (_gate.active) _lastActivity = DateTime.now();
      try {
        if (action == TurnAction.start) {
          if (playing || _receiving) unawaited(interrupt());
          _socket!.sendMessage({
            'type': 'listen',
            'state': 'start',
            'mode': 'manual',
          });
          for (final frame in _preRoll) {
            _sendPcm(frame);
          }
          _preRoll.clear();
          currentCaption = const ChatLine('user', '正在聆听…');
          notifyListeners();
        } else if (action == TurnAction.audio) {
          _sendPcm(bytes);
        } else if (action == TurnAction.stop) {
          _finishInput();
          notifyListeners();
        }
      } catch (_) {
        error = '语音发送失败，请重新连接';
        notifyListeners();
      }
    } else if (j['type'] == 'interruption' || j['type'] == 'error') {
      unawaited(setMic(false));
      unawaited(_flush());
      warning =
          j['type'] == 'interruption'
              ? '通话或其他应用占用了音频，请重新开启麦克风'
              : '麦克风不可用，请重新开启';
      notifyListeners();
    }
  }

  void _sendPcm(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      _pcm.add(data.getInt16(i, Endian.little));
    }
    while (_pcm.length >= 960 && connected) {
      final frame = Int16List.fromList(_pcm.sublist(0, 960));
      _pcm.removeRange(0, 960);
      _socket!.sendBinaryMessage(_codec.encode(frame));
      _sentPackets++;
    }
  }

  void _finishInput() {
    if (_pcm.isNotEmpty && connected) {
      _sendPcm(Uint8List((960 - _pcm.length) * 2));
    }
    _pcm.clear();
    _preRoll.clear();
    currentCaption = const ChatLine('user', '正在识别…');
    if (connected) {
      _awaitingResponse = true;
      _socket!.sendMessage({'type': 'listen', 'state': 'stop'});
    }
  }

  Future<void> setMic(bool enabled) async {
    final owner = _owner;
    if (enabled && (_closed || !_audioReady)) return;
    if (!enabled) {
      if (_gate.active && connected) _finishInput();
      micEnabled = false;
      _wake.reset();
      _gate.reset();
      _preRoll.clear();
      _pcm.clear();
      try {
        await _native.invokeMethod<void>('stop');
      } catch (_) {}
    } else {
      final granted = await _requestMicrophone();
      if (owner != _owner || _closed) return;
      if (!granted) {
        warning = '未获得麦克风权限，可使用键盘对话';
        micEnabled = false;
      } else {
        try {
          final capabilities = await _native.invokeMapMethod<String, dynamic>(
            'start',
          );
          if (owner != _owner || _closed) return;
          aec = capabilities?['aec'] == true;
          micEnabled = true;
          warning = aec ? null : '此设备未提供回声消除；播放时暂停自动打断，可点击手动打断';
        } catch (_) {
          micEnabled = false;
          warning = '麦克风启动失败，可使用键盘对话';
        }
      }
    }
    if (!_closed) notifyListeners();
  }

  Future<void> _flush() async {
    final generation = ++_generation;
    _captionTimeline.reset();
    if (currentCaption?.role == 'assistant') currentCaption = null;
    voiceLevel = 0;
    playing = false;
    _receiving = false;
    _acceptAudio = false;
    _awaitingResponse = false;
    try {
      await _native.invokeMethod<void>('flush', {'generation': generation});
    } catch (_) {}
  }

  Future<void> interrupt() async {
    if (connected) {
      _socket!.sendMessage({'type': 'abort', 'reason': 'wake_word_detected'});
    }
    await _flush();
    if (!_closed) notifyListeners();
  }

  Future<void> sendText(String text) async {
    await _ensureConnected();
    awake = true;
    _lastActivity = DateTime.now();
    if (playing || _receiving) await interrupt();
    _append('user', text);
    _socket!.sendTextRequest(text);
    _awaitingResponse = true;
  }

  Future<void> _release() async {
    awake = false;
    currentCaption = null;
    connected = false;
    _audioReady = false;
    micEnabled = false;
    _gate.reset();
    _preRoll.clear();
    _pcm.clear();
    await _audio?.cancel();
    _audio = null;
    await _socket?.disconnect();
    _socket = null;
    await _flush();
    try {
      await _native.invokeMethod<void>('release');
    } catch (_) {}
    _codec.close();
    await _wake.close();
  }

  Future<void> suspend() async {
    _allowRetry = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    ++_owner;
    connecting = false;
    error = null;
    warning = null;
    await _release();
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _allowRetry = false;
    _retryTimer?.cancel();
    _closed = true;
    ++_owner;
    unawaited(_release());
    super.dispose();
  }
}
