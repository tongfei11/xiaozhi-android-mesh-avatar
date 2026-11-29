import 'package:material_ui/material_ui.dart';
import '../services/conversation_session.dart';

class ChatOverlay extends StatefulWidget {
  const ChatOverlay({super.key, required this.session});
  final ConversationSession session;
  @override
  State<ChatOverlay> createState() => _ChatOverlayState();
}

class _ChatOverlayState extends State<ChatOverlay> {
  final _input = TextEditingController();
  String? _error;
  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    try {
      await widget.session.sendText(text);
      _input.clear();
      if (mounted) {
        setState(() {
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = '尚未连接，请先关闭输入层并重试连接';
        });
      }
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xfff7f4ee).withValues(alpha: .86),
    appBar: AppBar(
      backgroundColor: Colors.transparent,
      title: const Text('文字对话'),
      leading: IconButton(
        tooltip: '关闭键盘',
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.close),
      ),
    ),
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          Expanded(
            child: AnimatedBuilder(
              animation: widget.session,
              builder: (context, _) {
                final messages = widget.session.messages;
                if (messages.isEmpty) {
                  return const Center(child: Text('想说什么，打字也可以'));
                }
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(16),
                  itemCount: messages.length,
                  itemBuilder: (context, i) {
                    final line = messages[messages.length - 1 - i];
                    final user = line.role == 'user';
                    return Align(
                      alignment:
                          user ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(context).width * .85,
                        ),
                        decoration: BoxDecoration(
                          color:
                              user
                                  ? const Color(0xffd9e8df)
                                  : Colors.white.withValues(alpha: .75),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: SelectableText(line.text),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    autofocus: true,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(hintText: '输入消息…'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: '发送',
                  onPressed: _send,
                  icon: const Icon(Icons.arrow_upward),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
