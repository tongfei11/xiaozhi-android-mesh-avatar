import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiaozhi_companion/models/profile.dart';
import 'package:xiaozhi_companion/screens/character_screen.dart';
import 'package:xiaozhi_companion/screens/config_screen.dart';
import 'package:xiaozhi_companion/services/app_store.dart';
import 'package:xiaozhi_companion/services/avatar_server.dart';
import 'package:xiaozhi_companion/services/conversation_session.dart';

class VisibilitySession extends ConversationSession {
  final changes = <bool>[];
  @override
  Future<void> setMic(bool enabled) async {
    changes.add(enabled);
    micEnabled = enabled;
    notifyListeners();
  }
}

void main() {
  Future<AppStore> store() async {
    SharedPreferences.setMockInitialValues({'seedImported': true});
    final dir = Directory.systemTemp.createTempSync('xiaozhi-layout-');
    addTearDown(() => dir.deleteSync(recursive: true));
    return AppStore(await SharedPreferences.getInstance(), dir);
  }

  for (final size in [
    const Size(320, 320),
    const Size(480, 480),
    const Size(390, 844),
    const Size(1024, 768),
  ]) {
    testWidgets('configuration fits $size and keeps save visible', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final s = await store();
      await tester.pumpWidget(
        MaterialApp(home: ConfigScreen(store: s, onSaved: () {})),
      );
      expect(find.text('保存并进入人物页'), findsOneWidget);
      expect(
        tester.getRect(find.text('保存并进入人物页')).bottom,
        lessThan(size.height),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('官方服务'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'square character controls reveal, auto-hide, and open fullscreen input',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(480, 480);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final s = await store();
      final session = ConversationSession();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('xiaozhi/audio'),
            (_) async => null,
          );
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: CharacterScreen(
            profile: AgentProfile.fresh().copyWith(
              url: 'wss://example.org',
              avatarId: 'a',
            ),
            server: AvatarServer(s),
            session: session,
            onSettings: () async {},
            onRetry: () async {},
            avatarBuilder:
                (tap) => GestureDetector(
                  onTap: tap,
                  behavior: HitTestBehavior.opaque,
                  child: const ColoredBox(color: Colors.grey),
                ),
          ),
        ),
      );
      await tester.tapAt(const Offset(240, 240));
      await tester.pumpAndSettle();
      final toolbar =
          [
            '设置',
            '开启麦克风',
            '键盘输入',
            '声音设置',
          ].map((label) => tester.getCenter(find.byTooltip(label))).toList();
      expect(toolbar.every((point) => point.dx > 400), true);
      for (var i = 1; i < toolbar.length; i++) {
        expect(toolbar[i].dx, toolbar.first.dx);
        expect(toolbar[i].dy, greaterThan(toolbar[i - 1].dy));
      }
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      final ignore = tester.widget<IgnorePointer>(
        find
            .ancestor(
              of: find.byTooltip('键盘输入'),
              matching: find.byType(IgnorePointer),
            )
            .first,
      );
      expect(ignore.ignoring, true);
      await tester.tapAt(const Offset(240, 240));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('键盘输入'));
      await tester.pumpAndSettle();
      expect(find.text('文字对话'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'sound settings pause detection and restore local standby even with a closed socket',
    (tester) async {
      final s = await store();
      final session = VisibilitySession()..micEnabled = true;
      addTearDown(session.dispose);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('xiaozhi/audio'),
            (call) async =>
                call.method == 'getVolume' ? {'value': 4, 'max': 10} : null,
          );
      await tester.pumpWidget(
        MaterialApp(
          home: CharacterScreen(
            profile: AgentProfile.fresh().copyWith(
              url: 'wss://example.org',
              avatarId: 'a',
            ),
            server: AvatarServer(s),
            session: session,
            onSettings: () async {},
            onRetry: () async {},
            avatarBuilder:
                (tap) => GestureDetector(
                  onTap: tap,
                  behavior: HitTestBehavior.opaque,
                  child: const ColoredBox(color: Colors.grey),
                ),
          ),
        ),
      );
      await tester.tapAt(const Offset(200, 200));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('声音设置'));
      await tester.pumpAndSettle();
      expect(session.changes.last, false);
      expect(session.micEnabled, false);
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
      expect(session.changes.last, true);
      expect(session.micEnabled, true);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
