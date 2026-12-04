import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiaozhi_companion/models/profile.dart';
import 'package:xiaozhi_companion/services/app_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'phone threshold migrates the legacy default and preserves later adjustment',
    () async {
      SharedPreferences.setMockInitialValues({
        'inputP90Threshold': 1600,
        'seedImported': true,
        'seedRevision': 'pink-elf-earring-0004',
      });
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('phone-threshold-');
      addTearDown(() => dir.delete(recursive: true));
      final store = AppStore(prefs, dir);
      await store.load();
      expect(prefs.getInt('inputP90Threshold'), 1000);
      await prefs.setInt('inputP90Threshold', 1200);
      await store.load();
      expect(prefs.getInt('inputP90Threshold'), 1200);
    },
  );
  test('custom URL and MAC validation, official binding is mandatory', () {
    final p = AgentProfile.fresh().copyWith(
      url: 'ws://192.168.1.2:8000/xiaozhi/v1/',
    );
    expect(p.validationError, isNull);
    expect(p.copyWith(url: 'https://example.org').validationError, isNotNull);
    expect(
      p.copyWith(url: 'wss://secret@example.org').validationError,
      isNotNull,
    );
    expect(p.copyWith(deviceId: 'bad').validationError, isNotNull);
    expect(p.copyWith(kind: ServerKind.official).validationError, isNotNull);
    expect(
      p
          .copyWith(kind: ServerKind.official, officialBound: true)
          .validationError,
      isNull,
    );
    expect(AgentProfile.fromJson(p.toJson()).clientId, p.clientId);
  });
  test(
    'saving and reloading remembers selected agent and avatar, never plaintext token',
    () async {
      SharedPreferences.setMockInitialValues({'seedImported': true});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('xiaozhi-store-test-');
      addTearDown(() => dir.delete(recursive: true));
      final stored = <String, String>{};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (call) async {
              final args = Map<String, dynamic>.from(call.arguments);
              if (call.method == 'write') stored[args['key']] = args['value'];
              if (call.method == 'read') return stored[args['key']];
              return null;
            },
          );
      final file = await File('${dir.path}/a.mavatar').writeAsBytes([1]);
      final s = AppStore(prefs, dir);
      s.avatars.add(AvatarEntry('a', '角色', file.path, '${dir.path}/a.png'));
      final p = AgentProfile.fresh().copyWith(
        url: 'wss://example.org/v1/',
        avatarId: 'a',
      );
      await s.saveProfile(p, 'private-test-value');
      expect(
        prefs.getString('state.v1'),
        isNot(contains('private-test-value')),
      );
      final restored = AppStore(prefs, dir);
      await restored.load();
      expect(restored.active?.id, p.id);
      expect(restored.active?.avatarId, 'a');
      expect(await restored.token(p.id), 'private-test-value');
      await expectLater(
        restored.deleteAvatar(restored.avatars.first),
        throwsFormatException,
      );
    },
  );
  Uint8List archive({String? illegal}) {
    final a = Archive();
    void add(String name, Object value) {
      final data = utf8.encode(jsonEncode(value));
      a.addFile(ArchiveFile(name, data.length, data));
    }

    add('avatar.json', {'format': 'mesh-avatar', 'version': 1, 'name': '测试'});
    add('rig.json', {
      'image': {'width': 100, 'height': 100},
    });
    add('built/layers.json', {'layers': {}});
    a.addFile(ArchiveFile('built/base.png', 3, [1, 2, 3]));
    if (illegal != null) add(illegal, {});
    return Uint8List.fromList(ZipEncoder().encode(a));
  }

  test('avatar archive validation rejects traversal and invalid package', () {
    expect(inspectAvatar(archive()).name, '测试');
    expect(
      () => inspectAvatar(archive(illegal: '../outside.json')),
      throwsFormatException,
    );
    expect(
      () => inspectAvatar(Uint8List.fromList([1, 2, 3])),
      throwsA(anything),
    );
  });
  test(
    'updating the exact bundled avatar preserves IDs and bindings and leaves custom files alone',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('seed-upgrade-');
      addTearDown(() => dir.delete(recursive: true));
      final old = archive(), revised = archive(illegal: 'note.json');
      final oldFile = await File('${dir.path}/old.mavatar').writeAsBytes(old);
      final custom = await File(
        '${dir.path}/custom.mavatar',
      ).writeAsBytes([9, 8]);
      final s = AppStore(prefs, dir);
      s.avatars.addAll([
        AvatarEntry('original', '粉发', oldFile.path, 'preview'),
        AvatarEntry('custom', '自定义', custom.path, 'preview'),
      ]);
      final p = AgentProfile.fresh().copyWith(
        url: 'wss://example.org',
        avatarId: 'original',
      );
      s.profiles.add(p);
      s.activeId = p.id;
      await s.upgradeBundledAvatar(
        revised,
        legacyHashes: {sha256.convert(old).toString()},
      );
      expect(await oldFile.readAsBytes(), revised);
      expect(await custom.readAsBytes(), [9, 8]);
      expect(s.active?.avatarId, 'original');
      expect(s.avatars.length, 2);
    },
  );
}
