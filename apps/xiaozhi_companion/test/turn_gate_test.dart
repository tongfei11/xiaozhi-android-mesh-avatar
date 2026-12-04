import 'package:flutter_test/flutter_test.dart';
import 'package:xiaozhi_companion/services/turn_gate.dart';

void main() {
  TurnAction frame(
    TurnGate g,
    int p90, {
    bool speech = true,
    bool playback = false,
    bool aec = true,
  }) =>
      g.push(speech: speech, level: p90 / 32768, playback: playback, aec: aec);
  test('phone default accepts P90 1000 and continues at 750', () {
    final g = TurnGate();
    expect(g.startLevel * 32768, 1000);
    expect(frame(g, 1000), TurnAction.none);
    expect(frame(g, 1000), TurnAction.none);
    expect(frame(g, 1000), TurnAction.start);
    expect(frame(g, 750), TurnAction.audio);
  });
  test(
    '1600 requires three consecutive 60ms frames, lower frame resets onset',
    () {
      final g = TurnGate()..minimumLevel = 1600 / 32768;
      expect(frame(g, 1600), TurnAction.none);
      expect(frame(g, 1600), TurnAction.none);
      expect(frame(g, 1599), TurnAction.none);
      expect(frame(g, 1600), TurnAction.none);
      expect(frame(g, 1600), TurnAction.none);
      expect(frame(g, 1600), TurnAction.start);
    },
  );
  test('1200 continues speech, 900ms below threshold submits one sentence', () {
    final g = TurnGate()..minimumLevel = 1600 / 32768;
    for (var i = 0; i < 3; i++) {
      frame(g, 1600);
    }
    expect(frame(g, 1200), TurnAction.audio);
    for (var i = 0; i < 14; i++) {
      expect(frame(g, 1199), TurnAction.audio);
    }
    expect(frame(g, 1199), TurnAction.stop);
  });
  test('brief gap does not submit and continuation resets silence tail', () {
    final g = TurnGate()..minimumLevel = 1600 / 32768;
    for (var i = 0; i < 3; i++) {
      frame(g, 2000);
    }
    for (var i = 0; i < 10; i++) {
      expect(frame(g, 800), TurnAction.audio);
    }
    expect(frame(g, 1300), TurnAction.audio);
    for (var i = 0; i < 14; i++) {
      expect(frame(g, 800), TurnAction.audio);
    }
    expect(frame(g, 800), TurnAction.stop);
  });
  test('measured quiet background 826 stays below gate, voice 4859 starts', () {
    final g = TurnGate()..minimumLevel = 1600 / 32768;
    for (var i = 0; i < 100; i++) {
      expect(frame(g, 826, speech: false), TurnAction.none);
    }
    expect(frame(g, 4859), TurnAction.none);
    expect(frame(g, 4859), TurnAction.none);
    expect(frame(g, 4859), TurnAction.start);
  });
  test('higher background adapts both thresholds upwards', () {
    final g = TurnGate()..minimumLevel = 1600 / 32768;
    for (var i = 0; i < 200; i++) {
      frame(g, 1800, speech: false);
    }
    expect(g.startLevel * 32768, greaterThan(3000));
    expect(g.continuationLevel * 32768, greaterThan(2400));
    for (var i = 0; i < 8; i++) {
      expect(frame(g, 2000), TurnAction.none);
    }
  });
  test('AEC required for voice barge-in, same three-frame confirmation', () {
    final g = TurnGate()..minimumLevel = 1600 / 32768;
    for (var i = 0; i < 20; i++) {
      expect(frame(g, 4859, playback: true, aec: false), TurnAction.none);
    }
    expect(frame(g, 4859, playback: true), TurnAction.none);
    expect(frame(g, 4859, playback: true), TurnAction.none);
    expect(frame(g, 4859, playback: true), TurnAction.start);
  });
  test(
    'continued speech is not submitted by an unrelated thirty second timer',
    () {
      final g = TurnGate()..minimumLevel = 1600 / 32768;
      for (var i = 0; i < 3; i++) {
        frame(g, 1600);
      }
      for (var i = 0; i < 1000; i++) {
        expect(frame(g, 1400), TurnAction.audio);
      }
    },
  );
}
