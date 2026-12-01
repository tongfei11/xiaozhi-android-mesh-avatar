import 'dart:collection';

final _whitespace = RegExp(r'\s');
final _punctuation = RegExp(r'[，。！？；：,.!?;:]');
final _latin = RegExp(r'[a-zA-Z0-9]');

/// Relative speaking time: punctuation has pauses, Latin words share a beat.
double captionWeight(String text) {
  var weight = 0.0;
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    if (_whitespace.hasMatch(char)) continue;
    weight +=
        _punctuation.hasMatch(char)
            ? 1.5
            : _latin.hasMatch(char)
            ? .25
            : 1;
  }
  return weight;
}

class _Sentence {
  _Sentence(this.text, this.start, this.id) : weight = captionWeight(text);
  final double weight;
  final String text;
  final double start;
  final int id;
  double? end;
}

/// Audio is queued in WebSocket order; positions come from AudioTrack, never a timer.
class CaptionTimeline {
  final _sentences = Queue<_Sentence>();
  double _received = 0, _position = 0, _msPerWeight = 250;
  int _serial = 0;
  String? get text => _sentences.firstOrNull?.text;
  int get id => _sentences.firstOrNull?.id ?? _serial;
  double get progress {
    if (_sentences.isEmpty) return 0;
    final s = _sentences.first;
    final duration =
        s.end != null
            ? s.end! - s.start
            : (_received - s.start).clamp(
              s.weight * _msPerWeight,
              double.infinity,
            );
    if (duration <= 0) return 0;
    return ((_position - s.start) / duration).clamp(0, 1);
  }

  void startSentence(String text) {
    _seal();
    _sentences.add(_Sentence(text, _received, ++_serial));
  }

  void addAudio(double milliseconds) {
    _received += milliseconds;
  }

  void finish() {
    _seal();
  }

  void _seal() {
    if (_sentences.isEmpty || _sentences.last.end != null) return;
    final s = _sentences.last;
    s.end = _received;
    final weight = s.weight;
    if (weight > 0 && _received > s.start) {
      _msPerWeight = ((_received - s.start) / weight).clamp(80, 800);
    }
  }

  void updatePosition(double milliseconds) {
    _position = milliseconds;
    while (_sentences.length > 1 &&
        _sentences.elementAt(1).start <= _position) {
      _sentences.removeFirst();
    }
  }

  void reset() {
    _sentences.clear();
    _received = _position = 0;
    _msPerWeight = 250;
    _serial++;
  }
}
