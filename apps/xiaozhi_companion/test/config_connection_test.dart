import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiaozhi_companion/models/profile.dart';
import 'package:xiaozhi_companion/screens/config_screen.dart';
import 'package:xiaozhi_companion/services/app_store.dart';
import 'package:xiaozhi_companion/services/xiaozhi_websocket_manager.dart';

class Probe extends XiaozhiWebSocketManager {
  Probe() : super(deviceId: 'device', clientId: 'client');
  final ready = Completer<void>();
  int attempts = 0, closes = 0;
  String? url, token;
  @override
  Future<void> connect(String url, String token) {
    attempts++;
    this.url = url;
    this.token = token;
    return ready.future;
  }

  @override
  Future<void> disconnect() async {
    closes++;
  }
}

void main() {
  for (final accept in [false, true]) {
    testWidgets('configuration persists only after successful hello: $accept', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final dir = Directory.systemTemp.createTempSync('config-connection-');
      addTearDown(() => dir.deleteSync(recursive: true));
      var writes = 0, saved = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async {
          if (call.method == 'write') writes++;
          return null;
        },
      );
      final store = AppStore(await SharedPreferences.getInstance(), dir);
      store.avatars.add(const AvatarEntry('a', '角色', '', ''));
      final profile = AgentProfile.fresh().copyWith(
        url: 'ws://192.168.2.159:8000/xiaozhi/v1/',
        avatarId: 'a',
      );
      final probe = Probe();
      await tester.pumpWidget(
        MaterialApp(
          home: ConfigScreen(
            store: store,
            profile: profile,
            onSaved: () {
              saved++;
            },
            connectionFactory: (p) {
              expect(p.deviceId, profile.deviceId);
              expect(p.clientId, profile.clientId);
              return probe;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存并进入人物页'));
      await tester.pump();
      expect(probe.attempts, 1);
      expect(probe.url, profile.url);
      expect(store.profiles, isEmpty);
      expect(writes, 0);
      expect(saved, 0);
      if (accept) {
        probe.ready.complete();
      } else {
        probe.ready.completeError(StateError('服务端拒绝认证，请核对 Token 和设备 MAC'));
      }
      await tester.pumpAndSettle();
      expect(probe.closes, 1);
      expect(store.profiles.length, accept ? 1 : 0);
      expect(writes, accept ? 1 : 0);
      expect(saved, accept ? 1 : 0);
      if (!accept) {
        expect(find.text('服务端拒绝认证，请核对 Token 和设备 MAC'), findsOneWidget);
        expect(store.preferences.getString('state.v1'), isNull);
      }
    });
  }
}
