import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../services/conversation_session.dart';

class AudioControlsDialog extends StatefulWidget {
  const AudioControlsDialog({
    super.key,
    required this.session,
    this.onThresholdChanged,
    this.onAutoInterruptChanged,
  });
  final ConversationSession session;
  final ValueChanged<bool>? onAutoInterruptChanged;
  final ValueChanged<int>? onThresholdChanged;
  @override
  State<AudioControlsDialog> createState() => _AudioControlsDialogState();
}

class _AudioControlsDialogState extends State<AudioControlsDialog> {
  static const _native = MethodChannel('xiaozhi/audio');
  Timer? _poll;
  int _value = 0, _max = 1;
  bool _ready = false, _fixed = false, _dragging = false;
  String? _error;
  int _request = 0;
  @override
  void initState() {
    super.initState();
    unawaited(_read());
    _poll = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!_dragging) unawaited(_read());
    });
  }

  Future<void> _read() async {
    try {
      final map = await _native.invokeMapMethod<String, dynamic>('getVolume');
      if (mounted && !_dragging && map != null) _apply(map);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = '无法读取媒体音量，请使用设备音量键';
        });
      }
    }
  }

  void _apply(Map<String, dynamic> map) => setState(() {
    _max = ((map['max'] as num?)?.toInt() ?? 1).clamp(1, 1000);
    _value = ((map['value'] as num?)?.toInt() ?? 0).clamp(0, _max);
    _fixed = map['fixed'] == true;
    _ready = true;
    _error = null;
  });
  Future<void> _set(double value) async {
    final request = ++_request;
    setState(() {
      _value = value.round();
    });
    try {
      final map = await _native.invokeMapMethod<String, dynamic>('setVolume', {
        'value': _value,
      });
      if (mounted && request == _request && map != null) _apply(map);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = '音量设置失败，请使用设备音量键';
        });
      }
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('声音设置'),
    content: SizedBox(
      width: 360,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('媒体音量${_ready ? '  ${(_value / _max * 100).round()}%' : ''}'),
            Slider(
              key: const ValueKey('media-volume'),
              value: _value.toDouble(),
              min: 0,
              max: _max.toDouble(),
              divisions: _max,
              onChangeStart: (_) {
                _dragging = true;
              },
              onChangeEnd: (_) {
                _dragging = false;
                unawaited(_read());
              },
              onChanged: _ready && !_fixed ? _set : null,
            ),
            if (_fixed) const Text('此设备固定音量，请使用设备或外接音箱控制'),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 16),
            AnimatedBuilder(
              animation: widget.session,
              builder:
                  (context, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile(
                        title: const Text('语音自动打断'),
                        subtitle: const Text('开启后，说话可打断小智；误触发时可关闭'),
                        value: widget.session.autoInterrupt,
                        onChanged: (value) {
                          widget.session.setAutoInterrupt(value);
                          widget.onAutoInterruptChanged?.call(value);
                        },
                      ),
                      Text('收音门槛 P90：${widget.session.inputThreshold}'),
                      Text(
                        '最近 P90：${widget.session.inputP90} · 实际开句：${widget.session.effectiveStartP90} · 收尾门槛：${widget.session.effectiveContinueP90}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Slider(
                        key: const ValueKey('input-threshold'),
                        value: widget.session.inputThreshold.toDouble(),
                        min: 800,
                        max: 6000,
                        divisions: 52,
                        onChanged: (v) {
                          widget.session.setInputThreshold(v.round());
                          widget.onThresholdChanged?.call(v.round());
                        },
                      ),
                    ],
                  ),
            ),
            const Text(
              '人物页才检测收音，这里显示最近读数。门槛越高，越能忽略远处或较小的声音；过高会漏掉轻声。手机默认开句 1000，收尾 750；底噪升高时门槛自动上调。',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('完成'),
      ),
    ],
  );
}
