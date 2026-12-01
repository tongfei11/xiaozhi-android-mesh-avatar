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
  });
  final AppStore store;
  final AgentProfile? profile;
  final VoidCallback? onSaved;
  final XiaozhiWebSocketManager Function(AgentProfile)? connectionFactory;
  @override
  State<ConfigScreen> createState() => _ConfigScreenState();
}

class _ConfigScreenState extends State<ConfigScreen> {
  late AgentProfile _draft;
  late final TextEditingController _name, _url, _mac, _token;
  final _official = OfficialService();
  XiaozhiWebSocketManager? _probe;
  BindingResult? _binding;
  String? _error;
  bool _busy = false, _showToken = false;
  @override
  void initState() {
    super.initState();
    _draft = widget.profile ?? AgentProfile.fresh();
    if (_draft.avatarId == null && widget.store.avatars.isNotEmpty) {
      _draft = _draft.copyWith(avatarId: widget.store.avatars.first.id);
    }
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
    _name.dispose();
    _url.dispose();
    _mac.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _pair() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_binding?.challenge != null) {
        final bound = await _official.activate(_draft);
        if (!bound) {
          if (mounted) {
            setState(() {
              _error = '仍在等待绑定，请在 xiaozhi.me 的目标智能体中添加设备';
            });
          }
          return;
        }
      }
      final result = await _official.query(_draft);
      if (!mounted) return;
      setState(() {
        _binding = result;
        if (result.bound) {
          _url.text = result.url!;
          _token.text = result.token;
          _draft = _draft.copyWith(url: result.url, officialBound: true);
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = '官方服务暂时不可用或不接受此设备，请稍后重试';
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
      final profile = _draft.copyWith(
        name: _name.text.trim(),
        url: _url.text.trim(),
        deviceId: _mac.text.trim(),
      );
      final token = _token.text.trim();
      final invalid = profile.validationError;
      if (invalid != null) throw FormatException(invalid);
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
                            );
                            _url.clear();
                            _token.clear();
                            _binding = null;
                            _error = null;
                          });
                        },
              ),
              const SizedBox(height: 16),
              if (_draft.kind == ServerKind.custom) ...[
                TextField(
                  controller: _url,
                  autocorrect: false,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'WebSocket 地址',
                    hintText: 'ws://192.168.1.2:8000/xiaozhi/v1/',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _mac,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: '设备 MAC'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _token,
                  autocorrect: false,
                  enableSuggestions: false,
                  obscureText: !_showToken,
                  decoration: InputDecoration(
                    labelText: 'Token（可选）',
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
              ] else ...[
                const Text('获取设备配对码后，在 xiaozhi.me 的目标智能体中添加设备。'),
                if (_binding?.code != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            _binding!.code!,
                            style: const TextStyle(
                              fontSize: 28,
                              letterSpacing: 6,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '复制配对码',
                          onPressed:
                              () => Clipboard.setData(
                                ClipboardData(text: _binding!.code!),
                              ),
                          icon: const Icon(Icons.copy),
                        ),
                      ],
                    ),
                  ),
                if (_draft.officialBound)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('✓ 官方设备已绑定'),
                  ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _busy ? null : _pair,
                  child: Text(
                    _binding?.code == null ? '获取配对码 / 检查绑定' : '我已在官网填写，检查绑定',
                  ),
                ),
                if (_binding != null && !_draft.officialBound)
                  TextButton(
                    onPressed:
                        _busy
                            ? null
                            : () {
                              setState(() {
                                _binding = null;
                              });
                              _pair();
                            },
                    child: const Text('配对码过期？重新获取'),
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
