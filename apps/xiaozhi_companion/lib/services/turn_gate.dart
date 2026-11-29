enum TurnAction { none, start, audio, stop }

/// Native WebRTC supplies the speech classification. This gate adds sustained
/// onset, a noise floor and a silence tail; a single loud frame cannot interrupt.
class TurnGate {
  bool active = false;
  int _attack = 0, _silence = 0, _duration = 0;
  double _noise = .002;
  TurnAction push({
    required bool speech,
    required double rms,
    required bool playback,
    required bool aec,
  }) {
    if (playback && !aec) {
      reset();
      return TurnAction.none;
    }
    if (!speech && !active && !playback) {
      _noise = (_noise * .98 + rms * .02).clamp(.001, .04);
    }
    final qualified =
        speech && rms > (_noise * (playback ? 3.5 : 2.4)).clamp(.006, .06);
    if (!active) {
      _attack = qualified ? _attack + 20 : 0;
      if (_attack < (playback ? 260 : 120)) return TurnAction.none;
      active = true;
      _silence = 0;
      _duration = 0;
      return TurnAction.start;
    }
    _duration += 20;
    _silence = qualified ? 0 : _silence + 20;
    if (_silence >= 700 || _duration >= 30000) {
      reset();
      return TurnAction.stop;
    }
    return TurnAction.audio;
  }

  void reset() {
    active = false;
    _attack = 0;
    _silence = 0;
    _duration = 0;
  }
}
