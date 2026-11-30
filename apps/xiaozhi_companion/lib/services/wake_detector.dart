import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

abstract interface class WakeDetector {
  Future<void> configure(void Function() detected);
  void feed(Uint8List pcm);
  void reset();
  Future<void> close();
}

/// Only the local worker receives standby PCM. It has no network access code.
class OfflineWakeDetector implements WakeDetector {
  Isolate? _worker;
  ReceivePort? _events;
  SendPort? _input;
  Completer<void>? _done;
  @override
  Future<void> configure(void Function() detected) async {
    await close();
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/wake-v1',
    );
    await dir.create(recursive: true);
    for (final name in [
      'encoder.onnx',
      'decoder.onnx',
      'joiner.onnx',
      'tokens.txt',
      'keywords.txt',
    ]) {
      final file = File('${dir.path}/$name');
      if (!await file.exists()) {
        final data = await rootBundle.load('assets/wake/$name');
        await file.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
      }
    }
    final ready = Completer<void>();
    _done = Completer<void>();
    final events = ReceivePort();
    _events = events;
    events.listen((message) {
      if (message == 'closed') {
        if (!(_done?.isCompleted ?? true)) _done!.complete();
        return;
      }
      if (message is SendPort) {
        _input = message;
        ready.complete();
      } else if (message == 'wake') {
        detected();
      } else if (message is String &&
          message.startsWith('error:') &&
          !ready.isCompleted) {
        ready.completeError(StateError(message));
      }
    });
    _worker = await Isolate.spawn(_wakeWorker, (events.sendPort, dir.path));
    try {
      await ready.future.timeout(const Duration(seconds: 20));
    } catch (_) {
      await close();
      rethrow;
    }
  }

  @override
  void feed(Uint8List pcm) {
    _input?.send(pcm);
  }

  @override
  void reset() {
    _input?.send('reset');
  }

  @override
  Future<void> close() async {
    if (_worker == null && _events == null) return;
    _input?.send('close');
    _input = null;
    await _done?.future.timeout(const Duration(seconds: 2), onTimeout: () {});
    _worker?.kill();
    _worker = null;
    _events?.close();
    _events = null;
    _done = null;
  }
}

void _wakeWorker((SendPort, String) args) async {
  final (output, dir) = args;
  sherpa.KeywordSpotter? spotter;
  sherpa.OnlineStream? stream;
  final input = ReceivePort();
  try {
    sherpa.initBindings();
    spotter = sherpa.KeywordSpotter(
      sherpa.KeywordSpotterConfig(
        model: sherpa.OnlineModelConfig(
          transducer: sherpa.OnlineTransducerModelConfig(
            encoder: '$dir/encoder.onnx',
            decoder: '$dir/decoder.onnx',
            joiner: '$dir/joiner.onnx',
          ),
          tokens: '$dir/tokens.txt',
          debug: false,
          numThreads: 1,
          provider: 'cpu',
        ),
        keywordsFile: '$dir/keywords.txt',
        keywordsThreshold: .3,
        numTrailingBlanks: 2,
      ),
    );
    stream = spotter.createStream();
    output.send(input.sendPort);
    await for (final message in input) {
      if (message == 'close') break;
      if (message == 'reset') {
        spotter.reset(stream);
        continue;
      }
      if (message is! Uint8List) continue;
      final data = ByteData.sublistView(message);
      final samples = Float32List(message.length ~/ 2);
      for (var i = 0; i < samples.length; i++) {
        samples[i] = data.getInt16(i * 2, Endian.little) / 32768;
      }
      stream.acceptWaveform(samples: samples, sampleRate: 16000);
      while (spotter.isReady(stream)) {
        spotter.decode(stream);
        if (spotter.getResult(stream).keyword.isNotEmpty) {
          spotter.reset(stream);
          output.send('wake');
        }
      }
    }
  } catch (_) {
    output.send('error:离线唤醒模型初始化失败');
  } finally {
    stream?.free();
    spotter?.free();
    input.close();
    output.send('closed');
  }
}
