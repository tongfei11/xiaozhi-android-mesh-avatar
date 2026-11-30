import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../services/conversation_session.dart';

/// Two-line live caption; audio meter updates do not restart the idle timer.
class ConversationCaption extends StatefulWidget {
  const ConversationCaption({super.key, required this.session});
  final ConversationSession session;
  @override
  State<ConversationCaption> createState() => ConversationCaptionState();
}

class ConversationCaptionState extends State<ConversationCaption> {
  Timer? _hide;
  bool _visible = true, _busy = false;
  String _text = '', _role = 'hint';

  void reveal() {
    if (!mounted) return;
    setState(() => _visible = true);
    _scheduleHide();
  }

  void _scheduleHide() {
    _hide?.cancel();
    if (!_busy) {
      _hide = Timer(const Duration(seconds: 5), () {
        if (mounted) setState(() => _visible = false);
      });
    }
  }

  void _sync() {
    final s = widget.session;
    final line = s.awake ? s.currentCaption : null;
    final role = line?.role ?? 'hint';
    final text =
        line?.text ??
        (s.micEnabled && !s.awake ? '说「你好小智」唤醒 · 或点击开始' : s.status);
    final busy = s.captionBusy;
    if (text == _text && role == _role && busy == _busy) return;
    setState(() {
      _text = text;
      _role = role;
      _busy = busy;
      _visible = true;
    });
    _scheduleHide();
  }

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_sync);
    _sync();
  }

  @override
  void didUpdateWidget(ConversationCaption oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      oldWidget.session.removeListener(_sync);
      widget.session.addListener(_sync);
      _sync();
    }
  }

  @override
  void dispose() {
    _hide?.cancel();
    widget.session.removeListener(_sync);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = switch (_role) {
      'user' => const Color(0xff225b96),
      'assistant' => const Color(0xff28634b),
      _ => const Color(0xff626970),
    };
    final prefix = switch (_role) {
      'user' => '我：',
      'assistant' => '小智：',
      _ => '',
    };
    return IgnorePointer(
      ignoring: !_visible,
      child: AnimatedOpacity(
        opacity: _visible ? 1 : 0,
        duration: const Duration(milliseconds: 240),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Material(
            color: Colors.white.withValues(alpha: .72),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                reveal();
                if (!widget.session.awake && widget.session.micEnabled) {
                  widget.session.wakeUp();
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: 44 * MediaQuery.textScalerOf(context).scale(1),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '$prefix$_text',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.45,
                        color: color,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
