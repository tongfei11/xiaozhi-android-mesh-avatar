import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/profile.dart';

class BindingResult {
  const BindingResult({this.code, this.challenge, this.url, this.token = ''});
  final String? code, challenge, url;
  final String token;
  bool get bound => code == null && url != null;
}

class OfficialService {
  OfficialService({http.Client? client, Uri? endpoint})
    : client = client ?? http.Client(),
      endpoint = endpoint ?? Uri.parse('https://api.tenclass.net/xiaozhi/ota/');
  final http.Client client;
  final Uri endpoint;
  Map<String, String> headers(AgentProfile profile) => {
    'Device-Id': profile.deviceId,
    'Client-Id': profile.clientId,
    'Activation-Version': '1',
    'Accept-Language': 'zh-CN',
    'User-Agent': 'xiaozhi-android-client/0.1.0',
    'Content-Type': 'application/json',
  };
  Future<BindingResult> query(AgentProfile p) async {
    final target = p.otaUrl.isEmpty ? endpoint : Uri.tryParse(p.otaUrl);
    if (target == null ||
        !['http', 'https'].contains(target.scheme) ||
        target.host.isEmpty ||
        target.userInfo.isNotEmpty) {
      throw const FormatException('请填写有效的 http:// 或 https:// OTA 地址');
    }
    final response = await client
        .post(
          target,
          headers: headers(p),
          body: jsonEncode({
            'version': 2,
            'language': 'zh-CN',
            'mac_address': p.deviceId,
            'uuid': p.clientId,
            'application': {
              'name': 'xiaozhi-android-client',
              'version': '0.1.0',
            },
            'board': {
              'type': 'xiaozhi-android-client',
              'name': 'android-companion',
            },
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw StateError('OTA 配置请求失败（${response.statusCode}）');
    }
    final data = jsonDecode(response.body) as Map;
    final activation = data['activation'] as Map?;
    if (activation != null &&
        (activation['code'] != null || activation['challenge'] != null)) {
      return BindingResult(
        code: activation['code']?.toString(),
        challenge: activation['challenge']?.toString(),
      );
    }
    final ws = data['websocket'] as Map?;
    final url = ws?['url'] as String?;
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null ||
        !['ws', 'wss'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      throw StateError('OTA 服务未返回 WebSocket 配置，请检查设备是否已绑定');
    }
    return BindingResult(url: url, token: ws?['token'] as String? ?? '');
  }

  Future<bool> activate(AgentProfile profile) async {
    final response = await client
        .post(
          endpoint.resolve('activate'),
          headers: headers(profile),
          body: '{}',
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 202) return false;
    if (response.statusCode != 200) {
      throw StateError('绑定检查失败（${response.statusCode}）');
    }
    return true;
  }

  void close() => client.close();
}
