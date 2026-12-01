import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xiaozhi_companion/services/conversation_session.dart';
import 'package:xiaozhi_companion/widgets/conversation_caption.dart';

class CaptionSession extends ConversationSession {
  void update({String? role, String? text, bool busy = false}) {
    awake = role != null;
    playing = busy;
    currentCaption = role == null ? null : ChatLine(role, text!);
    notifyListeners();
  }
}

void main() {
  testWidgets(
    'speech pages wait for playback, freeze during stalls and never move backwards',
    (tester) async {
      const text = '第一段很长的字幕内容，需要自动翻页才能完整阅读。这是后续更多的文字，最后一句也必须能够显示。';
      Future<void> show(double progress, {int id = 1}) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 150,
              child: PagedCaptionText(
                text: text,
                style: const TextStyle(fontSize: 15),
                progress: progress,
                sentenceId: id,
              ),
            ),
          ),
        ),
      );
      String visible() => tester.widget<Text>(find.byType(Text)).data!;
      await show(0);
      final first = visible();
      await tester.pump(const Duration(seconds: 20));
      expect(visible(), first);
      await show(.6);
      final middle = visible();
      expect(middle, isNot(first));
      await show(.3);
      expect(visible(), middle);
      await show(1);
      expect(visible(), endsWith('显示。'));
      await show(0, id: 2);
      expect(visible(), first);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('long caption advances pages and resets for a new sentence', (
    tester,
  ) async {
    const text = '第一段很长的字幕内容，需要自动翻页才能完整阅读。这是后续更多的文字，最后一句也必须能够显示。';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 150,
            child: PagedCaptionText(text: text, style: TextStyle(fontSize: 15)),
          ),
        ),
      ),
    );
    String visible() => tester.widget<Text>(find.byType(Text)).data!;
    var collected = visible();
    for (var i = 0; i < 12 && collected.length < text.length; i++) {
      await tester.pump(const Duration(seconds: 3));
      collected += visible();
    }
    expect(collected, text);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 150,
            child: PagedCaptionText(
              text: '新的一句',
              style: TextStyle(fontSize: 15),
            ),
          ),
        ),
      ),
    );
    expect(visible(), '新的一句');
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'caption colors, two lines, five-second idle hide and new activity',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 320);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final session = CaptionSession()..micEnabled = true;
      final key = GlobalKey<ConversationCaptionState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: ConversationCaption(key: key, session: session),
            ),
          ),
        ),
      );
      final prompt = tester.widget<Text>(find.text('说「你好小智」唤醒 · 或点击开始'));
      expect(prompt.maxLines, 2);
      final hintColor = prompt.style!.color;
      await tester.pump(const Duration(seconds: 4));
      session
          .update(); // unchanged meter/status notifications must not extend visibility
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        0,
      );
      key.currentState!.reveal();
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        1,
      );
      session.update(role: 'user', text: '今天的天气怎么样？');
      await tester.pump();
      final userColor =
          tester.widget<Text>(find.text('我：今天的天气怎么样？')).style!.color;
      session.update(
        role: 'assistant',
        text: '今天可以一起出门走走。这是一段很长的回复，用来检查方屏最多两行显示，不会把底部撑开。',
        busy: true,
      );
      await tester.pump();
      final reply = tester.widget<Text>(find.textContaining('小智：今天可以'));
      expect({hintColor, userColor, reply.style!.color}.length, 3);
      expect(reply.maxLines, 2);
      await tester.pump(const Duration(seconds: 8));
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        1,
      );
      session.update(role: 'assistant', text: '回复结束');
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        0,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );
}
