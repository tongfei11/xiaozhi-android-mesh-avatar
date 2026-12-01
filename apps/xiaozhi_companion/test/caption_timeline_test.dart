import 'package:flutter_test/flutter_test.dart';
import 'package:xiaozhi_companion/services/caption_timeline.dart';

void main() {
  test('queued sentences follow playback, not network arrivals', () {
    final t = CaptionTimeline();
    t.startSentence('第一句');
    t.addAudio(4000);
    t.startSentence('第二句');
    t.addAudio(2000);
    t.finish();
    t.updatePosition(1000);
    expect(t.text, '第一句');
    expect(t.progress, .25);
    t.updatePosition(4000);
    expect(t.text, '第二句');
    expect(t.progress, 0);
    t.updatePosition(5000);
    expect(t.progress, .5);
    t.updatePosition(6000);
    expect(t.progress, 1);
  });
  test(
    'stream stalls do not advance and reset clears interrupted captions',
    () {
      final t = CaptionTimeline();
      t.startSentence('这是一段较长的句子，包含停顿。');
      t.addAudio(1000);
      t.updatePosition(500);
      final before = t.progress;
      t.updatePosition(500);
      expect(t.progress, before);
      t.reset();
      expect(t.text, isNull);
      expect(t.progress, 0);
      t.startSentence('新的回复');
      t.addAudio(2000);
      t.finish();
      t.updatePosition(1000);
      expect(t.text, '新的回复');
      expect(t.progress, .5);
    },
  );
}
