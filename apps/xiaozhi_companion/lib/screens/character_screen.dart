import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../models/profile.dart';
import '../services/avatar_server.dart';
import '../services/conversation_session.dart';
import '../widgets/avatar_view.dart';
import '../widgets/conversation_caption.dart';
import 'chat_overlay.dart';
import '../widgets/audio_controls_dialog.dart';

class CharacterScreen extends StatefulWidget {
  const CharacterScreen({
    super.key,
    required this.profile,
    required this.server,
    required this.session,
    required this.onSettings,
    required this.onRetry,
    this.avatarBuilder,
    this.onThresholdChanged,
    this.onAutoInterruptChanged,
  });
  final ValueChanged<bool>? onAutoInterruptChanged;
  final ValueChanged<int>? onThresholdChanged;
  final AgentProfile profile;
  final AvatarServer server;
  final ConversationSession session;
  final Future<void> Function() onSettings, onRetry;
  final Widget Function(VoidCallback onTap)? avatarBuilder;
  @override
  State<CharacterScreen> createState() => _CharacterScreenState();
}

class _CharacterScreenState extends State<CharacterScreen> {
  final _caption = GlobalKey<ConversationCaptionState>();
  bool _controls = false;
  Timer? _hide;
  void _reveal() {
    _caption.currentState?.reveal();
    setState(() {
      _controls = true;
    });
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        setState(() {
          _controls = false;
        });
      }
    });
  }

  Future<void> _keyboard() async {
    _hide?.cancel();
    final restoreMic = widget.session.micEnabled;
    await widget.session.setMic(false);
    if (!mounted) return;
    await showGeneralDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (context, _, _) => ChatOverlay(session: widget.session),
    );
    if (mounted) {
      if (restoreMic) {
        await widget.session.setMic(true);
      }
      _reveal();
    }
  }

  Future<void> _audioControls() async {
    _hide?.cancel();
    final restoreMic = widget.session.micEnabled;
    await widget.session.setMic(false);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder:
          (_) => AudioControlsDialog(
            session: widget.session,
            onThresholdChanged: widget.onThresholdChanged,
            onAutoInterruptChanged: widget.onAutoInterruptChanged,
          ),
    );
    if (mounted) {
      if (restoreMic) await widget.session.setMic(true);
      _reveal();
    }
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffedf1e7), Color(0xffefe5dc), Color(0xffe1e8df)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.avatarBuilder?.call(_reveal) ??
              AvatarView(
                server: widget.server,
                avatarId: widget.profile.avatarId!,
                session: widget.session,
                onTap: _reveal,
              ),
          AnimatedBuilder(
            animation: widget.session,
            builder: (context, _) {
              final session = widget.session;
              return SafeArea(
                child: Stack(
                  children: [
                    Positioned(
                      bottom: 20,
                      left: 16,
                      right: _controls ? 80 : 16,
                      child: Center(
                        child: ConversationCaption(
                          key: _caption,
                          session: widget.session,
                        ),
                      ),
                    ),
                    if (_controls)
                      Positioned(
                        left: 20,
                        right: 20,
                        top: 12,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.profile.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 18,
                              ),
                            ),
                            Text(
                              session.status,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xff5e6861),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (session.error != null || session.warning != null)
                      Positioned(
                        top: _controls ? 70 : 12,
                        left: 12,
                        right: 12,
                        child: Material(
                          color: const Color(0xfffffaf1).withValues(alpha: .94),
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    session.error ?? session.warning!,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                                if (session.error != null)
                                  TextButton(
                                    onPressed:
                                        session.connecting
                                            ? null
                                            : widget.onRetry,
                                    child: const Text('重试'),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      top: 0,
                      bottom: 0,
                      right: 12,
                      child: Center(
                        child: AnimatedOpacity(
                          opacity: _controls ? 1 : 0,
                          duration: const Duration(milliseconds: 150),
                          child: IgnorePointer(
                            ignoring: !_controls,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 8,
                              children: [
                                _control('设置', Icons.tune, () async {
                                  _hide?.cancel();
                                  await widget.onSettings();
                                  if (mounted) _reveal();
                                }),

                                _control(
                                  session.micEnabled ? '关闭麦克风' : '开启麦克风',
                                  session.micEnabled
                                      ? Icons.mic
                                      : Icons.mic_off,
                                  () {
                                    unawaited(
                                      session.setMic(!session.micEnabled),
                                    );
                                    _reveal();
                                  },
                                ),

                                _control(
                                  '键盘输入',
                                  Icons.keyboard_outlined,
                                  _keyboard,
                                ),
                                _control(
                                  '声音设置',
                                  Icons.volume_up_outlined,
                                  _audioControls,
                                ),
                                if (session.playing ||
                                    session.status == '正在说话') ...[
                                  _control('打断', Icons.stop_rounded, () {
                                    unawaited(session.interrupt());
                                    _reveal();
                                  }),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    ),
  );
  Widget _control(String tooltip, IconData icon, VoidCallback onPressed) =>
      IconButton.filledTonal(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon),
        style: IconButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: .78),
          foregroundColor: const Color(0xff324c42),
          minimumSize: const Size(48, 48),
        ),
      );
}
