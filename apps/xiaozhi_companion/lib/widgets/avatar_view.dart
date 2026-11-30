import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../services/avatar_server.dart';
import '../services/conversation_session.dart';

class AvatarView extends StatefulWidget {
  const AvatarView({
    super.key,
    required this.server,
    required this.avatarId,
    required this.session,
    required this.onTap,
  });
  final AvatarServer server;
  final String avatarId;
  final ConversationSession session;
  final VoidCallback onTap;
  @override
  State<AvatarView> createState() => _AvatarViewState();
}

class _AvatarViewState extends State<AvatarView> {
  late final WebViewController _controller;
  bool _ready = false, _loaded = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _controller =
        WebViewController()
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setBackgroundColor(Colors.transparent)
          ..setNavigationDelegate(
            NavigationDelegate(
              onNavigationRequest:
                  (r) =>
                      Uri.tryParse(r.url)?.origin == widget.server.origin.origin
                          ? NavigationDecision.navigate
                          : NavigationDecision.prevent,
            ),
          )
          ..addJavaScriptChannel(
            'AvatarHost',
            onMessageReceived: (m) {
              if (!mounted) return;
              final j = jsonDecode(m.message) as Map;
              if (j['type'] == 'tap') widget.onTap();
              if (j['type'] == 'ready') {
                _ready = true;
                _load();
              }
              if (j['type'] == 'loaded') {
                setState(() {
                  _loaded = true;
                  _error = null;
                });
                _voice();
              }
              if (j['type'] == 'error') {
                setState(() {
                  final detail = (j['message'] as String? ?? '未知错误');
                  _error =
                      '形象加载失败：${detail.length > 180 ? detail.substring(0, 180) : detail}';
                });
              }
            },
          )
          ..loadRequest(widget.server.origin);
    widget.session.addListener(_voice);
  }

  void _load() {
    if (!_ready) return;
    unawaited(
      _controller.runJavaScript(
        'window.companion.load(${jsonEncode(widget.avatarId)})',
      ),
    );
  }

  void _voice() {
    if (!_loaded || !mounted) return;
    final s = widget.session;
    unawaited(
      _controller
          .runJavaScript(
            'window.companion.voice(${s.voiceLevel},${s.playing},${jsonEncode(s.emotion)})',
          )
          .catchError((Object _) {}),
    );
  }

  @override
  void didUpdateWidget(AvatarView old) {
    super.didUpdateWidget(old);
    if (old.avatarId != widget.avatarId) {
      _loaded = false;
      _error = null;
      _load();
    }
  }

  @override
  void dispose() {
    widget.session.removeListener(_voice);
    unawaited(
      _controller
          .runJavaScript('window.companion.destroy()')
          .catchError((Object _) {}),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      WebViewWidget(controller: _controller),
      if (!_loaded && _error == null)
        const Center(child: CircularProgressIndicator()),
      if (_error != null)
        Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: () {
                    setState(() {
                      _error = null;
                    });
                    _load();
                  },
                  child: const Text('重新加载'),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}
