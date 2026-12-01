import 'package:uuid/uuid.dart';

enum ServerKind { official, custom }

class AgentProfile {
  const AgentProfile({
    required this.id,
    required this.name,
    required this.kind,
    required this.deviceId,
    required this.clientId,
    this.url = '',
    this.otaUrl = '',
    this.avatarId,
    this.officialBound = false,
  });

  factory AgentProfile.fresh() {
    final id = const Uuid().v4();
    final hex = id.replaceAll('-', '');
    return AgentProfile(
      id: id,
      name: '小智',
      kind: ServerKind.custom,
      deviceId:
          '02:${List.generate(5, (i) => hex.substring(i * 2, i * 2 + 2)).join(':')}',
      clientId: const Uuid().v4(),
    );
  }
  final String id, name, deviceId, clientId, url, otaUrl;
  final ServerKind kind;
  final String? avatarId;
  final bool officialBound;

  String? get validationError {
    if (name.trim().isEmpty) return '请填写智能体名称';
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !['ws', 'wss'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return '请填写有效的 ws:// 或 wss:// 地址';
    }
    if (!RegExp(r'^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$').hasMatch(deviceId)) {
      return '设备 MAC 格式不正确';
    }
    if (kind == ServerKind.official && !officialBound) return '请先完成官方设备绑定';
    return null;
  }

  AgentProfile copyWith({
    String? name,
    ServerKind? kind,
    String? deviceId,
    String? url,
    String? otaUrl,
    String? avatarId,
    bool? officialBound,
  }) => AgentProfile(
    id: id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    deviceId: deviceId ?? this.deviceId,
    clientId: clientId,
    url: url ?? this.url,
    otaUrl: otaUrl ?? this.otaUrl,
    avatarId: avatarId ?? this.avatarId,
    officialBound: officialBound ?? this.officialBound,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    'deviceId': deviceId,
    'clientId': clientId,
    'url': url,
    'otaUrl': otaUrl,
    'avatarId': avatarId,
    'officialBound': officialBound,
  };
  factory AgentProfile.fromJson(Map<String, dynamic> j) => AgentProfile(
    id: j['id'] as String,
    name: j['name'] as String,
    kind: ServerKind.values.byName(j['kind'] as String),
    deviceId: j['deviceId'] as String,
    clientId: j['clientId'] as String,
    url: j['url'] as String,
    otaUrl: j['otaUrl'] as String? ?? '',
    avatarId: j['avatarId'] as String?,
    officialBound: j['officialBound'] == true,
  );
}
