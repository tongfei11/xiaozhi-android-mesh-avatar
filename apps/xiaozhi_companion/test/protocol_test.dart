import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:xiaozhi_companion/models/profile.dart';
import 'package:xiaozhi_companion/services/official_service.dart';
import 'package:xiaozhi_companion/services/xiaozhi_websocket_manager.dart';

void main() {
  test(
    'plain text authentication rejection fails immediately without credentials',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final manager = XiaozhiWebSocketManager(
        deviceId: '02:01:02:03:04:05',
        clientId: 'client',
      );
      WebSocket? peer;
      addTearDown(() async {
        await manager.disconnect();
        await peer?.close();
        await server.close(force: true);
      });
      server.listen((request) async {
        expect(request.headers.value('authorization'), isNull);
        peer = await WebSocketTransformer.upgrade(request);
        peer!.listen((_) => peer!.add('认证失败'));
      });
      await expectLater(
        manager.connect('ws://127.0.0.1:${server.port}/xiaozhi/v1/', ''),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'reason',
            contains('服务端拒绝认证'),
          ),
        ),
      );
      expect(manager.isConnected, false);
    },
  );
  test(
    'await peer hello, preserve upstream listen/text/Opus protocol and authentication',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final peer = Completer<WebSocket>();
      final received = <dynamic>[];
      final events = <XiaozhiEvent>[];
      final manager = XiaozhiWebSocketManager(
        deviceId: '02:01:02:03:04:05',
        clientId: 'client',
      );
      manager.addListener(events.add);
      addTearDown(() async {
        await manager.disconnect();
        if (peer.isCompleted) await (await peer.future).close();
        await server.close(force: true);
      });
      server.listen((request) async {
        expect(request.headers.value('authorization'), 'Bearer test-token');
        expect(request.headers.value('device-id'), '02:01:02:03:04:05');
        final socket = await WebSocketTransformer.upgrade(request);
        peer.complete(socket);
        socket.listen((v) => received.add(v is String ? jsonDecode(v) : v));
      });
      final connecting = manager.connect(
        'ws://127.0.0.1:${server.port}/xiaozhi/v1/',
        'test-token',
      );
      final socket = await peer.future;
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(manager.isConnected, false);
      expect(
        events.where((e) => e.type == XiaozhiEventType.connected),
        isEmpty,
      );
      socket.add(
        jsonEncode({
          'type': 'hello',
          'session_id': 'session',
          'audio_params': {
            'sample_rate': 24000,
            'format': 'opus',
            'channels': 1,
          },
        }),
      );
      await connecting;
      expect(manager.sampleRate, 24000);
      manager.sendTextRequest('你好');
      manager.sendMessage({'type': 'abort', 'reason': 'wake_word_detected'});
      manager.sendBinaryMessage(Uint8List.fromList([3, 4]));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(received[0]['audio_params']['frame_duration'], 60);
      expect(received[1], containsPair('state', 'detect'));
      expect(received[1], containsPair('session_id', 'session'));
      expect(received[2]['type'], 'abort');
      expect(received[3], [3, 4]);
      await manager.disconnect();
      expect(manager.isConnected, false);
      expect(
        events.where(
          (e) =>
              e.type == XiaozhiEventType.disconnected ||
              e.type == XiaozhiEventType.error,
        ),
        isEmpty,
      );
    },
  );
  test(
    'official activation pending is not bound; persistent identity used on each request',
    () async {
      final p = AgentProfile.fresh();
      var bound = false;
      final service = OfficialService(
        client: MockClient((r) async {
          expect(r.headers['Client-Id'], p.clientId);
          expect(r.headers['Device-Id'], p.deviceId);
          if (r.url.path.endsWith('activate')) {
            return http.Response('{}', bound ? 200 : 202);
          }
          return http.Response(
            jsonEncode(
              bound
                  ? {
                    'websocket': {
                      'url': 'wss://example.org/v1/',
                      'token': 'secure',
                    },
                  }
                  : {
                    'activation': {'code': '123456', 'challenge': 'challenge'},
                    'websocket': {'url': 'wss://example.org/v1/'},
                  },
            ),
            200,
          );
        }),
      );
      final result = await service.query(p);
      expect(result.code, '123456');
      expect(result.bound, false);
      expect(await service.activate(p), false);
      bound = true;
      expect(await service.activate(p), true);
      expect((await service.query(p)).bound, true);
      service.close();
    },
  );
}
