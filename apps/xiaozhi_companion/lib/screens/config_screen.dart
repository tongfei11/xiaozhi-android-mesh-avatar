import 'dart:io';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../models/profile.dart';
import '../services/app_store.dart';
import '../services/official_service.dart';
import '../services/xiaozhi_websocket_manager.dart';
import 'avatar_library.dart';

class ConfigScreen extends StatefulWidget {
  const ConfigScreen({
    super.key,
    required this.store,
    this.profile,
    this.onSaved,
    this.connectionFactory,
    this.otaService,
  });
  final OfficialService? otaService;
  final AppStore store;
  final AgentProfile? profile;
  final VoidCallback? onSaved;
  final XiaozhiWebSocketManager Function(AgentProfile)? connectionFactory;
  @override
  State<ConfigScreen> createState() => _ConfigScreenState();
}

class _ConfigScreenState extends State<ConfigScreen> {
  late AgentProfile _draft;
  late final TextEditingController _name, _url, _mac, _token, _ota;
  late final OfficialService _official;
  bool _direct = false;
  XiaozhiWebSocketManager? _probe;
  BindingResult? _binding;
  String? _error;
  bool _busy = false, _showToken = false;
  @override
  void initState() {
    super.initState();
    _official = widget.otaService ?? OfficialService();
    _draft = widget.profile ?? AgentProfile.fresh();
    if (_draft.avatarId == null && widget.store.avatars.isNotEmpty) {
      _draft = _draft.copyWith(avatarId: widget.store.avatars.first.id);
    }
    _direct =
        widget.profile != null &&
        _draft.kind == ServerKind.custom &&
        _draft.otaUrl.isEmpty;
    _ota = TextEditingController(text: _draft.otaUrl);
    _name = TextEditingController(text: _draft.name);
    _url = TextEditingController(text: _draft.url);
    _mac = TextEditingController(text: _draft.deviceId);
    _token = TextEditingController();
    if (widget.profile != null) {
      _busy = true;
      widget.store
          .token(_draft.id)
          .then((value) {
            if (mounted) {
              setState(() {
                _token.text = value;
                _busy = false;
              });
            }
          })
          .catchError((Object _) {
            if (mounted) {
              setState(() {
                _error = '无法读取认证信息，请重新填写';
                _busy = false;
              });
            }
          });
    }
  }

  @override
  void dispose() {
    _probe?.disconnect();
    _official.close();
    _ota.dispose();
    _name.dispose();
    _url.dispose();
    _mac.dispose();
    _token.dispose();
    super.dispose();
  }

  bool get _usesOta => _draft.kind == ServerKind.official || !_direct;

  void _invalidateBinding(String _) {
    setState(() {
      _binding = null;
      _url.clear();
      _token.clear();
      _draft = _draft.copyWith(officialBound: false, url: '');
      _error = null;
    });
  }

  Future<BindingResult> _queryBinding() async {
    final profile = _draft.copyWith(
      deviceId: _mac.text.trim(),
      otaUrl: _draft.kind == ServerKind.custom ? _ota.text.trim() : '',
    );
    if (!RegExp(
      r'^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$',
    ).hasMatch(profile.deviceId)) {
      throw const FormatException('设备 MAC 格式不正确');
    }
    if (profile.kind == ServerKind.custom && profile.otaUrl.isEmpty) {
      throw const FormatException('请填写 OTA 地址');
    }
    final result = await _official.query(profile);
    if (!mounted) throw StateError('配置页已关闭');
    setState(() {
      _binding = result;
      _url.text = result.bound ? result.url! : '';
      _token.text = result.bound ? result.token : '';
      _draft = profile.copyWith(url: _url.text, officialBound: result.bound);
    });
    return result;
  }

  String _failure(Object e) =>
      e is FormatException
          ? e.message
          : e is StateError
          ? e.message.toString()
          : '服务连接失败，请检查网络和地址后重试';

  Future<void> _pair() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Self-hosted servers support both binding paths through a fresh OTA query.
      // Official activation keeps its existing challenge acknowledgement.
      if (_draft.kind == ServerKind.official && _binding?.challenge != null) {
        await _official.activate(_draft);
      }
      await _queryBinding();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = _failure(e);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_usesOta) {
        final result = await _queryBinding();
        if (!result.bound) throw StateError('设备尚未绑定，请在后台使用验证码或 MAC 添加后检查绑定');
      }
      final profile = _draft.copyWith(
        name: _name.text.trim(),
        url: _url.text.trim(),
        deviceId: _mac.text.trim(),
        otaUrl:
            _usesOta && _draft.kind == ServerKind.custom
                ? _ota.text.trim()
                : '',
      );
      final token = _token.text.trim();
      final invalid = profile.validationError;
      if (invalid != null) {
        throw FormatException(invalid);
      }
      if (widget.store.avatar(profile.avatarId) == null) {
        throw const FormatException('请选择有效形象');
      }
      final probe =
          widget.connectionFactory?.call(profile) ??
          XiaozhiWebSocketManager(
            deviceId: profile.deviceId,
            clientId: profile.clientId,
          );
      _probe = probe;
      try {
        await probe.connect(profile.url, token);
      } finally {
        await probe.disconnect();
        if (_probe == probe) _probe = null;
      }
      if (!mounted) return;
      await widget.store.saveProfile(profile, token);
      if (!mounted) return;
      if (widget.onSaved != null) {
        widget.onSaved!();
      } else {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error =
              e is FormatException
                  ? e.message
                  : e is StateError
                  ? e.message.toString()
                  : '连接验证或保存失败，请检查网络、地址和认证后重试';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final avatar = widget.store.avatar(_draft.avatarId);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.profile == null ? '添加小智智能体' : '智能体配置'),
        automaticallyImplyLeading: widget.onSaved == null,
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? '请稍候…' : '保存并进入人物页'),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _name,
                      decoration: const InputDecoration(labelText: '智能体名称'),
                      maxLength: 30,
                    ),
                  ),
                  const SizedBox(width: 16),
                  SizedBox(
                    width: 96,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap:
                          _busy
                              ? null
                              : () async {
                                final selected = await Navigator.push<String>(
                                  context,
                                  MaterialPageRoute(
                                    builder:
                                        (_) => AvatarLibrary(
                                          store: widget.store,
                                          select: true,
                                          selected: _draft.avatarId,
                                        ),
                                  ),
                                );
                                if (selected != null && mounted) {
                                  setState(() {
                                    _draft = _draft.copyWith(
                                      avatarId: selected,
                                    );
                                  });
                                }
                              },
                      child: Column(
                        children: [
                          Container(
                            height: 76,
                            width: 76,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              color: const Color(0xffeee9df),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child:
                                avatar == null
                                    ? const Icon(
                                      Icons.add_photo_alternate_outlined,
                                    )
                                    : Image.file(
                                      File(avatar.previewPath),
                                      fit: BoxFit.contain,
                                      cacheWidth: 200,
                                    ),
                          ),
                          Text(
                            avatar?.name ?? '选择形象',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<ServerKind>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: ServerKind.official,
                    label: Text('官方服务'),
                  ),
                  ButtonSegment(value: ServerKind.custom, label: Text('自定义服务')),
                ],
                selected: {_draft.kind},
                onSelectionChanged:
                    _busy
                        ? null
                        : (values) {
                          setState(() {
                            _draft = _draft.copyWith(
                              kind: values.single,
                              officialBound: false,
                              url: '',
                              otaUrl: '',
                            );
                            _direct = false;
                            _ota.clear();
                            _url.clear();
                            _token.clear();
                            _binding = null;
                            _error = null;
                          });
                        },
              ),
              const SizedBox(height: 16),
              if (_draft.kind == ServerKind.custom) ...[
                SwitchListTile(
                  title: const Text('直接填写 WebSocket（高级）'),
                  value: _direct,
                  onChanged:
                      _busy
                          ? null
                          : (value) {
                            _direct = value;
                            _invalidateBinding('');
                          },
                ),
                if (!_direct)
                  TextField(
                    controller: _ota,
                    enabled: !_busy,
                    onChanged: _invalidateBinding,
                    autocorrect: false,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'OTA 地址',
                      hintText: 'http://192.168.2.159:8002/xiaozhi/ota/',
                    ),
                  ),
              ],
              if (_usesOta) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _busy ? null : _pair,
                  child: Text(_binding == null ? '连接' : '检查绑定'),
                ),
                if (_binding != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _binding!.bound
                        ? '✓ 设备已绑定'
                        : '在后台选择任一种方式：填写六位验证码，或使用下方 MAC 手动添加。完成后点击「检查绑定」。',
                  ),
                  if (_binding!.code != null)
                    Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            '验证码：${_binding!.code}',
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '复制验证码',
                          icon: const Icon(Icons.copy),
                          onPressed:
                              () => Clipboard.setData(
                                ClipboardData(text: _binding!.code!),
                              ),
                        ),
                      ],
                    ),
                  const Text('设备类型：xiaozhi-android-client；应用版本：0.1.0'),
                ],
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _mac,
                enabled: !_busy,
                onChanged: _usesOta ? _invalidateBinding : null,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: '设备 MAC',
                  helperText: '可修改；每个智能体使用独立 MAC',
                  suffixIcon: IconButton(
                    tooltip: '复制 MAC',
                    icon: const Icon(Icons.copy),
                    onPressed:
                        () => Clipboard.setData(
                          ClipboardData(text: _mac.text.trim()),
                        ),
                  ),
                ),
              ),
              if (!_usesOta ||
                  _binding?.bound == true ||
                  _url.text.isNotEmpty) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _url,
                  readOnly: _usesOta,
                  enabled: !_busy,
                  autocorrect: false,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(labelText: 'WebSocket 地址'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _token,
                  readOnly: _usesOta,
                  enabled: !_busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  obscureText: !_showToken,
                  decoration: InputDecoration(
                    labelText: _usesOta ? 'Token（自动获取）' : 'Token（可选）',
                    suffixIcon: IconButton(
                      tooltip: '显示或隐藏 Token',
                      onPressed:
                          () => setState(() {
                            _showToken = !_showToken;
                          }),
                      icon: Icon(
                        _showToken ? Icons.visibility_off : Icons.visibility,
                      ),
                    ),
                  ),
                ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Text(
                '声音和性格由小智后台的智能体决定。这里设置连接和对应形象。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
