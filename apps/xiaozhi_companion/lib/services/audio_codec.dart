// Uses the same opus_flutter / opus_dart pipeline as the reference client.
import 'dart:typed_data';
import 'package:opus_dart/opus_dart.dart';
import 'package:opus_flutter/opus_flutter.dart' as opus_flutter;

abstract interface class AudioCodec {
  Future<void> configure(int playbackRate);
  Uint8List encode(Int16List samples);
  Int16List decode(Uint8List packet);
  void close();
}

class OpusAudioCodec implements AudioCodec {
  static bool _loaded = false;
  SimpleOpusEncoder? _encoder;
  SimpleOpusDecoder? _decoder;
  @override
  Future<void> configure(int playbackRate) async {
    close();
    if (!_loaded) {
      initOpus(await opus_flutter.load());
      _loaded = true;
    }
    _encoder = SimpleOpusEncoder(
      sampleRate: 16000,
      channels: 1,
      application: Application.voip,
    );
    _decoder = SimpleOpusDecoder(sampleRate: playbackRate, channels: 1);
  }

  @override
  Uint8List encode(Int16List samples) =>
      Uint8List.fromList(_encoder!.encode(input: samples));
  @override
  Int16List decode(Uint8List packet) => _decoder!.decode(input: packet);
  @override
  void close() {
    _encoder?.destroy();
    _encoder = null;
    _decoder?.destroy();
    _decoder = null;
  }
}
