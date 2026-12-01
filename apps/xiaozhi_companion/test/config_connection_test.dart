import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:xiaozhi_companion/services/official_service.dart';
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
  testWidgets(
    'OTA connect shows code and MAC, checks either backend binding before saving',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final dir = Directory.systemTemp.createTempSync('ota-config-');
      addTearDown(() => dir.deleteSync(recursive: true));
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async => null,
      );
      final store = AppStore(await SharedPreferences.getInstance(), dir);
      store.avatars.add(const AvatarEntry('a', '角色', '', ''));
      final profile = AgentProfile.fresh().copyWith(
        avatarId: 'a',
        otaUrl: 'http://192.168.2.159:8002/xiaozhi/ota/',
      );
      var bound = false, queries = 0, saves = 0;
      var expectedMac = profile.deviceId;
      final service = OfficialService(
        client: MockClient((request) async {
          queries++;
          expect(request.url.toString(), profile.otaUrl);
          expect(request.headers['Device-Id'], expectedMac);
          expect(request.headers['Client-Id'], profile.clientId);
          return http.Response(
            jsonEncode({
              if (!bound)
                'activation': {'code': '123456', 'challenge': 'pending'},
              'websocket': {
                'url': 'ws://192.168.2.159:8000/xiaozhi/v1/',
                'token': 'fresh-token',
              },
            }),
            200,
          );
        }),
      );
      final probe = Probe();
      probe.ready.complete();
      await tester.pumpWidget(
        MaterialApp(
          home: ConfigScreen(
            store: store,
            profile: profile,
            otaService: service,
            connectionFactory: (_) => probe,
            onSaved: () {
              saves++;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(queries, 0);
      await tester.ensureVisible(find.text('连接'));
      await tester.tap(find.text('连接'));
      await tester.pumpAndSettle();
      expect(queries, 1);
      expect(find.text('验证码：123456'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('设备 MAC'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(profile.deviceId), findsOneWidget);
      expect(store.profiles, isEmpty);
      await tester.tap(find.text('保存并进入人物页'));
      await tester.pumpAndSettle();
      expect(saves, 0);
      expect(probe.attempts, 0);
      // The next OTA response is identical whether the backend used code or MAC.
      bound = true;
      await tester.ensureVisible(find.text('检查绑定'));
      await tester.tap(find.text('检查绑定'));
      await tester.pumpAndSettle();
      expect(find.text('✓ 设备已绑定'), findsOneWidget);
      expect(find.text('验证码：123456'), findsNothing);
      // Changing identity must clear all configuration issued for the old MAC.
      final macInput = find.widgetWithText(TextField, '设备 MAC');
      await tester.ensureVisible(macInput);
      expectedMac = '02:00:00:00:00:ab';
      await tester.enterText(macInput, expectedMac);
      await tester.pumpAndSettle();
      expect(find.text('✓ 设备已绑定'), findsNothing);
      expect(find.text('Token（自动获取）'), findsNothing);
      await tester.ensureVisible(find.text('连接'));
      await tester.tap(find.text('连接'));
      await tester.pumpAndSettle();
      expect(find.text('✓ 设备已绑定'), findsOneWidget);
      await tester.tap(find.text('保存并进入人物页'));
      await tester.pumpAndSettle();
      expect(saves, 1);
      expect(probe.token, 'fresh-token');
      expect(store.profiles.single.otaUrl, profile.otaUrl);
      expect(store.profiles.single.clientId, profile.clientId);
      expect(store.profiles.single.deviceId, expectedMac);
      expect(
        AgentProfile.fromJson(store.profiles.single.toJson()).otaUrl,
        profile.otaUrl,
      );
    },
  );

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
