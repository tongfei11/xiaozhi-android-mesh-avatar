// Adapted from TOM88812/xiaozhi-android-client (Apache-2.0),
// lib/services/xiaozhi_websocket_manager.dart, commit 30a0c804.
// Keeps upstream events and wire format; awaits actual hello, removes credential
// logging and delegates reconnection to the active-profile session owner.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:web_socket_channel/io.dart';

enum XiaozhiEventType { connected, disconnected, message, error, binaryMessage }

class XiaozhiEvent {
  const XiaozhiEvent(this.type, [this.data]);
  final XiaozhiEventType type;
  final dynamic data;
}

typedef XiaozhiWebSocketListener = void Function(XiaozhiEvent event);

class XiaozhiWebSocketManager {
  XiaozhiWebSocketManager({required this.deviceId, required this.clientId});
  final String deviceId, clientId;
  final _listeners = <XiaozhiWebSocketListener>[];
  IOWebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Completer<void>? _hello;
  String? sessionId;
  bool isConnected = false;
  int sampleRate = 16000;
  void addListener(XiaozhiWebSocketListener listener) =>
      _listeners.add(listener);
  void removeListener(XiaozhiWebSocketListener listener) =>
      _listeners.remove(listener);
  void _emit(XiaozhiEventType type, [dynamic data]) {
    for (final fn in List<XiaozhiWebSocketListener>.of(_listeners)) {
      fn(XiaozhiEvent(type, data));
    }
  }

  Future<void> connect(String url, String token) async {
    await disconnect();
    final headers = <String, String>{
      'Device-Id': deviceId,
      'Client-Id': clientId,
      'Protocol-Version': '1',
    };
    if (token.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${token.trim()}';
    }
    final channel = IOWebSocketChannel.connect(
      Uri.parse(url),
      headers: headers,
      connectTimeout: const Duration(seconds: 12),
      pingInterval: const Duration(seconds: 25),
    );
    _channel = channel;
    final hello = Completer<void>();
    _hello = hello;
    // Install the timeout handler before stream errors can complete the hello.
    final ready = hello.future.timeout(const Duration(seconds: 12));
    _subscription = channel.stream.listen(
      (value) {
        if (_channel == channel) _onMessage(value);
      },
      onDone: () {
        if (_channel != channel) return;
        isConnected = false;
        if (!hello.isCompleted) {
          hello.completeError(
            StateError('服务端关闭连接，未收到 hello，请核对 Token 和设备 MAC'),
          );
        }
        _emit(XiaozhiEventType.disconnected, {'code': channel.closeCode});
      },
      onError: (_) {
        if (_channel != channel) return;
        isConnected = false;
        if (!hello.isCompleted) {
          hello.completeError(StateError('无法连接小智服务，请检查地址和认证'));
        }
        _emit(XiaozhiEventType.error, '无法连接小智服务，请检查地址和认证');
      },
    );
    try {
      await channel.ready;
      if (_channel != channel) throw StateError('连接已取消');
      channel.sink.add(
        jsonEncode({
          'type': 'hello',
          'version': 1,
          'transport': 'websocket',
          'audio_params': {
            'format': 'opus',
            'sample_rate': 16000,
            'channels': 1,
            'frame_duration': 60,
          },
        }),
      );
      await ready;
    } catch (_) {
      // Observe both futures even when the TCP handshake fails first.
      if (!hello.isCompleted) hello.complete();
      await ready.catchError((_) {});
      if (_channel == channel) await disconnect();
      rethrow;
    }
  }

  void _onMessage(dynamic value) {
    if (value is List<int>) {
      if (isConnected) {
        _emit(XiaozhiEventType.binaryMessage, Uint8List.fromList(value));
      }
      return;
    }
    if (value is! String) return;
    // Self-hosted servers can reject authentication as plain text, before hello.
    // Use a fixed message so credentials in a server response are never exposed.
    if (!isConnected &&
        (value.contains('认证失败') || value.contains('Authentication failed'))) {
      if (!(_hello?.isCompleted ?? true)) {
        _hello!.completeError(StateError('服务端拒绝认证，请核对 Token 和设备 MAC'));
      }
      return;
    }
    try {
      final j = jsonDecode(value) as Map<String, dynamic>;
      if (j['type'] == 'hello') {
        final params = j['audio_params'] as Map?;
        final rate = (params?['sample_rate'] as num?)?.toInt() ?? 16000;
        if (![8000, 12000, 16000, 24000, 48000].contains(rate) ||
            (params?['channels'] ?? 1) != 1 ||
            (params?['format'] ?? 'opus') != 'opus') {
          if (!(_hello?.isCompleted ?? true)) {
            _hello!.completeError(StateError('服务音频格式不支持'));
          }
          return;
        }
        sampleRate = rate;
        sessionId = j['session_id'] as String?;
        isConnected = true;
        if (!(_hello?.isCompleted ?? true)) _hello!.complete();
        _emit(XiaozhiEventType.connected, j);
      } else {
        _emit(XiaozhiEventType.message, j);
      }
    } catch (_) {
      _emit(XiaozhiEventType.error, '服务端消息格式错误');
    }
  }

  void sendMessage(Map<String, dynamic> message) {
    if (!isConnected) throw StateError('尚未连接小智');
    _channel!.sink.add(
      jsonEncode({if (sessionId != null) 'session_id': sessionId, ...message}),
    );
  }

  void sendTextRequest(String text) => sendMessage({
    'type': 'listen',
    'state': 'detect',
    'text': text,
    'source': 'text',
  });
  void sendBinaryMessage(Uint8List data) {
    if (!isConnected) throw StateError('尚未连接小智');
    _channel!.sink.add(data);
  }

  Future<void> disconnect() async {
    final channel = _channel;
    final subscription = _subscription;
    // Invalidate before any await: late close/error callbacks are intentional.
    _channel = null;
    _subscription = null;
    isConnected = false;
    if (!(_hello?.isCompleted ?? true)) {
      _hello!.completeError(StateError('连接已取消'));
    }
    _hello = null;
    await subscription?.cancel();
    await channel?.sink.close(1000);
    sessionId = null;
  }
}
