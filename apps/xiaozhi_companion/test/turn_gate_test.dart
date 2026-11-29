import 'package:flutter_test/flutter_test.dart';
import 'package:xiaozhi_companion/services/turn_gate.dart';

void main() {
  TurnAction frame(
    TurnGate gate, {
    bool speech = true,
    double rms = .04,
    bool playback = false,
    bool aec = true,
  }) => gate.push(speech: speech, rms: rms, playback: playback, aec: aec);
  test('short impulse and low-energy false VAD frames do not start speech', () {
    final g = TurnGate();
    for (var i = 0; i < 3; i++) {
      expect(frame(g), TurnAction.none);
    }
    frame(g, speech: false, rms: .002);
    for (var i = 0; i < 30; i++) {
      expect(frame(g, rms: .002), TurnAction.none);
    }
    expect(g.active, false);
  });
  test(
    'sustained speech starts once, brief pause stays open and silence closes',
    () {
      final g = TurnGate();
      for (var i = 0; i < 5; i++) {
        expect(frame(g), TurnAction.none);
      }
      expect(frame(g), TurnAction.start);
      for (var i = 0; i < 10; i++) {
        expect(frame(g, speech: false, rms: .001), TurnAction.audio);
      }
      expect(frame(g), TurnAction.audio);
      for (var i = 0; i < 34; i++) {
        expect(frame(g, speech: false, rms: .001), TurnAction.audio);
      }
      expect(frame(g, speech: false, rms: .001), TurnAction.stop);
    },
  );
  test('barge-in uses longer confirmation and requires echo cancellation', () {
    final g = TurnGate();
    for (var i = 0; i < 50; i++) {
      expect(frame(g, playback: true, aec: false), TurnAction.none);
    }
    for (var i = 0; i < 12; i++) {
      expect(frame(g, playback: true), TurnAction.none);
    }
    expect(frame(g, playback: true), TurnAction.start);
  });
}
