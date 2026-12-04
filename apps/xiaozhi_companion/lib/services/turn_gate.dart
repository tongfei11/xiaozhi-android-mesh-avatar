enum TurnAction { none, start, audio, stop }

/// P90 of each 60ms signed PCM16 frame, normalized by 32768.
/// WebRTC VAD is additional confirmation; every amplitude threshold uses P90.
class TurnGate {
  static const defaultP90 = 1000;
  double minimumLevel = defaultP90 / 32768;
  bool active = false;
  int _attack = 0, _silence = 0;
  double _noise = .002;
  double get startLevel =>
      _noise * 1.8 > minimumLevel ? _noise * 1.8 : minimumLevel;
  double get continuationLevel =>
      _noise * 1.4 > minimumLevel * .75 ? _noise * 1.4 : minimumLevel * .75;
  TurnAction push({
    required bool speech,
    required double level,
    required bool playback,
    required bool aec,
  }) {
    if (playback && !aec) {
      reset();
      return TurnAction.none;
    }
    if (!speech && !active && !playback) {
      _noise = (_noise * .98 + level * .02).clamp(.001, .3);
    }
    final qualified =
        speech && level >= (active ? continuationLevel : startLevel);
    if (!active) {
      _attack = qualified ? _attack + 60 : 0;
      if (_attack < 180) return TurnAction.none;
      active = true;
      _silence = 0;
      return TurnAction.start;
    }
    _silence = qualified ? 0 : _silence + 60;
    if (_silence >= 900) {
      reset();
      return TurnAction.stop;
    }
    return TurnAction.audio;
  }

  void reset() {
    active = false;
    _attack = 0;
    _silence = 0;
  }
}
