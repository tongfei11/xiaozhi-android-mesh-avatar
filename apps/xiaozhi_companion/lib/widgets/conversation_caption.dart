import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../services/conversation_session.dart';
import '../services/caption_timeline.dart';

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
    if (text == _text && role == _role && busy == _busy) {
      if (role == 'assistant') setState(() {});
      return;
    }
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
                    child: PagedCaptionText(
                      text: '$prefix$_text',
                      progress:
                          _role == 'assistant'
                              ? widget.session.captionProgress
                              : null,
                      sentenceId: widget.session.captionId,
                      prefixLength: prefix.length,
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

/// Measure pages with the same width and text scaling used to paint them.
class PagedCaptionText extends StatefulWidget {
  const PagedCaptionText({
    super.key,
    required this.text,
    required this.style,
    this.progress,
    this.sentenceId = 0,
    this.prefixLength = 0,
  });
  final double? progress;
  final int sentenceId, prefixLength;
  final String text;
  final TextStyle style;
  @override
  State<PagedCaptionText> createState() => _PagedCaptionTextState();
}

class _PagedCaptionTextState extends State<PagedCaptionText> {
  Timer? _timer;
  String? _layoutKey;
  List<String> _pages = [];
  List<double> _weights = [];
  double _totalWeight = 0;
  int _page = 0;
  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      final direction = Directionality.of(context);
      final key =
          '${widget.sentenceId}|${widget.text}|${constraints.maxWidth}|${scaler.scale(15)}|${widget.style}|$direction';
      if (_layoutKey != key) {
        _layoutKey = key;
        _timer?.cancel();
        _page = 0;
        _pages = [];
        var page = '';
        final painter = TextPainter(
          maxLines: 2,
          textDirection: direction,
          textScaler: scaler,
        );
        for (final char in widget.text.characters) {
          painter.text = TextSpan(text: page + char, style: widget.style);
          painter.layout(maxWidth: constraints.maxWidth);
          if (painter.didExceedMaxLines && page.isNotEmpty) {
            _pages.add(page);
            page = char;
          } else {
            page += char;
          }
        }
        _pages.add(page);
        painter.dispose();
        _weights =
            _pages
                .asMap()
                .entries
                .map(
                  (entry) => captionWeight(
                    entry.key == 0
                        ? entry.value.substring(
                          widget.prefixLength.clamp(0, entry.value.length),
                        )
                        : entry.value,
                  ),
                )
                .toList();

        _totalWeight = _weights.fold<double>(0, (a, b) => a + b);
        if (_pages.length > 1 && widget.progress == null) {
          _timer = Timer.periodic(const Duration(seconds: 3), (timer) {
            if (!mounted || _page >= _pages.length - 1) {
              timer.cancel();
              return;
            }
            setState(() => _page++);
          });
        }
      }
      if (widget.progress != null) {
        final target = _totalWeight * widget.progress!;
        var boundary = 0.0;
        var next = 0;
        while (next < _weights.length - 1 &&
            boundary + _weights[next] <= target) {
          boundary += _weights[next++];
        }
        // Duration estimates may change while streaming; never turn a page backwards.
        if (next > _page) _page = next;
      }
      return Text(_pages[_page], maxLines: 2, style: widget.style);
    },
  );
}
