import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/profile.dart';
import 'turn_gate.dart';

class AvatarEntry {
  const AvatarEntry(this.id, this.name, this.path, this.previewPath);
  final String id, name, path, previewPath;
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'path': path,
    'previewPath': previewPath,
  };
  factory AvatarEntry.fromJson(Map<String, dynamic> j) =>
      AvatarEntry(j['id'], j['name'], j['path'], j['previewPath']);
}

/// Validate before persistence; archives are never extracted into arbitrary paths.
({String name, Uint8List preview}) inspectAvatar(Uint8List bytes) {
  if (bytes.length > 64 * 1024 * 1024) {
    throw const FormatException('形象包超过 64MB');
  }
  final zip = ZipDecoder().decodeBytes(bytes);
  if (zip.length > 400) throw const FormatException('形象包文件过多');
  var size = 0;
  final files = <String, ArchiveFile>{};
  for (final f in zip) {
    final parts = f.name.replaceAll('\\', '/').split('/');
    if (f.name.startsWith('/') ||
        parts.contains('..') ||
        parts.first.contains(':')) {
      throw const FormatException('形象包包含非法路径');
    }
    size += f.size;
    if (f.size > 32 * 1024 * 1024 || size > 128 * 1024 * 1024) {
      throw const FormatException('解压后形象过大');
    }
    if (files.containsKey(f.name)) throw const FormatException('形象包包含重复文件');
    files[f.name] = f;
  }
  for (final name in [
    'avatar.json',
    'rig.json',
    'built/layers.json',
    'built/base.png',
  ]) {
    if (!files.containsKey(name)) throw FormatException('缺少 $name');
  }
  final manifest =
      jsonDecode(utf8.decode(files['avatar.json']!.content)) as Map;
  if (manifest['format'] != 'mesh-avatar' || manifest['version'] != 1) {
    throw const FormatException('不支持的 .mavatar 版本');
  }
  final rig = jsonDecode(utf8.decode(files['rig.json']!.content)) as Map;
  final image = rig['image'] as Map?;
  if (image == null ||
      image['width'] is! num ||
      image['height'] is! num ||
      image['width'] <= 0 ||
      image['height'] <= 0 ||
      image['width'] > 8192 ||
      image['height'] > 8192) {
    throw const FormatException('形象画布尺寸无效');
  }
  final preview = files['source.png'] ?? files['built/base.png']!;
  return (
    name: (manifest['name'] as String? ?? '未命名形象').substring(
      0,
      (manifest['name'] as String? ?? '未命名形象').length.clamp(0, 80),
    ),
    preview: preview.content,
  );
}

class AppStore extends ChangeNotifier {
  AppStore(this.preferences, this.directory, {FlutterSecureStorage? secrets})
    : secrets =
          secrets ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
          );
  final SharedPreferences preferences;
  final Directory directory;
  final FlutterSecureStorage secrets;
  final List<AgentProfile> profiles = [];
  final List<AvatarEntry> avatars = [];
  String? activeId;
  String? startupError;
  AgentProfile? get active =>
      profiles
          .where(
            (p) =>
                p.id == activeId &&
                p.validationError == null &&
                avatar(p.avatarId) != null,
          )
          .firstOrNull;
  AvatarEntry? avatar(String? id) =>
      avatars.where((a) => a.id == id).firstOrNull;

  static Future<AppStore> open() async {
    final store = AppStore(
      await SharedPreferences.getInstance(),
      await getApplicationSupportDirectory(),
    );
    await store.load();
    return store;
  }

  Future<void> load() async {
    if (preferences.getInt('phoneThresholdDefaultsVersion') != 1) {
      final previous = preferences.getInt('inputP90Threshold');
      if (previous == null || previous == 1600) {
        await preferences.setInt('inputP90Threshold', TurnGate.defaultP90);
      }
      await preferences.setInt('phoneThresholdDefaultsVersion', 1);
    }
    try {
      final raw = preferences.getString('state.v1');
      if (raw != null) {
        final j = jsonDecode(raw) as Map;
        profiles.addAll(
          (j['profiles'] as List).map(
            (p) => AgentProfile.fromJson(Map<String, dynamic>.from(p)),
          ),
        );
        for (final a in j['avatars'] as List) {
          final entry = AvatarEntry.fromJson(Map<String, dynamic>.from(a));
          if (await File(entry.path).exists()) avatars.add(entry);
        }
        activeId = j['activeId'];
      }
    } catch (_) {
      startupError = '本地配置无法读取，请重新配置';
      profiles.clear();
      avatars.clear();
      activeId = null;
    }
    if (avatars.isEmpty && preferences.getBool('seedImported') != true) {
      try {
        final bytes = await rootBundle.load('assets/seed/default.mavatar');
        await importAvatar(bytes.buffer.asUint8List());
        await preferences.setBool('seedImported', true);
      } catch (_) {
        /* Private seed is optional; fresh checkouts use SAF import. */
      }
    }
    if (preferences.getString('seedRevision') != 'pink-elf-earring-0004') {
      try {
        final data = await rootBundle.load('assets/seed/default.mavatar');
        await upgradeBundledAvatar(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
        await preferences.setString('seedRevision', 'pink-elf-earring-0004');
      } catch (_) {
        /* Optional private seed may be absent in clean checkouts. */
      }
    }
  }

  /// Replace only exact legacy bundled bytes, retaining IDs and profile bindings.
  Future<void> upgradeBundledAvatar(
    Uint8List bytes, {
    Set<String> legacyHashes = const {
      '1275040bbfd8666e21c767a00a41fe5bd3f0eaee8b3cfb733633dc03a1d238aa',
    },
  }) async {
    inspectAvatar(bytes);
    for (final entry in avatars) {
      final file = File(entry.path);
      if (!legacyHashes.contains(
        sha256.convert(await file.readAsBytes()).toString(),
      )) {
        continue;
      }
      final temporary = File('${entry.path}.update');
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(entry.path);
    }
  }

  Future<void> persist() async {
    final ok = await preferences.setString(
      'state.v1',
      jsonEncode({
        'activeId': activeId,
        'profiles': profiles.map((p) => p.toJson()).toList(),
        'avatars': avatars.map((a) => a.toJson()).toList(),
      }),
    );
    if (!ok) throw const FileSystemException('无法保存配置');
    notifyListeners();
  }

  Future<String> token(String id) async =>
      await secrets.read(key: 'token.$id') ?? '';
  Future<void> saveProfile(AgentProfile profile, String token) async {
    final error = profile.validationError;
    if (error != null) throw FormatException(error);
    if (avatar(profile.avatarId) == null) {
      throw const FormatException('请选择有效形象');
    }
    await secrets.write(key: 'token.${profile.id}', value: token.trim());
    final i = profiles.indexWhere((p) => p.id == profile.id);
    if (i < 0) {
      profiles.add(profile);
    } else {
      profiles[i] = profile;
    }
    activeId = profile.id;
    await persist();
  }

  Future<void> select(String id) async {
    activeId = id;
    await persist();
  }

  Future<void> deleteProfile(String id) async {
    await secrets.delete(key: 'token.$id');
    profiles.removeWhere((p) => p.id == id);
    if (activeId == id) activeId = profiles.firstOrNull?.id;
    await persist();
  }

  Future<AvatarEntry> importAvatar(Uint8List bytes) async {
    final info = await compute(inspectAvatar, bytes);
    final id = const Uuid().v4();
    final dir = await Directory(
      '${directory.path}/avatars',
    ).create(recursive: true);
    final path = '${dir.path}/$id.mavatar';
    final preview = '${dir.path}/$id.png';
    await File(path).writeAsBytes(bytes, flush: true);
    await File(preview).writeAsBytes(info.preview, flush: true);
    final entry = AvatarEntry(id, info.name, path, preview);
    avatars.add(entry);
    await persist();
    return entry;
  }

  Future<void> deleteAvatar(AvatarEntry entry) async {
    if (profiles.any((p) => p.avatarId == entry.id)) {
      throw const FormatException('此形象正在使用，请先为智能体更换形象');
    }
    avatars.removeWhere((a) => a.id == entry.id);
    await persist();
    for (final path in [entry.path, entry.previewPath]) {
      final f = File(path);
      if (await f.exists()) await f.delete();
    }
  }
}
