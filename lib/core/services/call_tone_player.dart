import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

class CallTonePlayer {
  CallTonePlayer._();

  static final CallTonePlayer instance = CallTonePlayer._();

  final AudioPlayer _player = AudioPlayer();
  Future<void>? _incomingPrepareFuture;
  Future<void>? _ringbackPrepareFuture;

  Future<void> playIncoming() => _play(480, 620, incoming: true);
  Future<void> playRingback() => _play(440, 480, incoming: false);

  Future<void> _play(double firstHz, double secondHz, {required bool incoming}) async {
    try {
      final prepare = incoming
          ? (_incomingPrepareFuture ??= _prepare(firstHz, secondHz, 'incoming'))
          : (_ringbackPrepareFuture ??= _prepare(firstHz, secondHz, 'ringback'));
      await prepare;
      await _player.setLoopMode(LoopMode.one);
      await _player.seek(Duration.zero);
      unawaited(_player.play());
    } catch (_) {
      // Call signaling must continue even if the device audio route is unavailable.
    }
  }

  Future<void> _prepare(double firstHz, double secondHz, String toneName) async {
    final directory = await getTemporaryDirectory();
    final file = File('${directory.path}/zoonl_call_tone_$toneName.wav');
    final sampleRate = 22050;
    const seconds = 2;
    final sampleCount = sampleRate * seconds;
    final dataBytes = sampleCount * 2;
    final bytes = Uint8List(44 + dataBytes);
    final header = ByteData.sublistView(bytes);
    bytes.setRange(0, 4, ascii.encode('RIFF'));
    header.setUint32(4, 36 + dataBytes, Endian.little);
    bytes.setRange(8, 12, ascii.encode('WAVE'));
    bytes.setRange(12, 16, ascii.encode('fmt '));
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, 1, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate * 2, Endian.little);
    header.setUint16(32, 2, Endian.little);
    header.setUint16(34, 16, Endian.little);
    bytes.setRange(36, 40, ascii.encode('data'));
    header.setUint32(40, dataBytes, Endian.little);

    for (var i = 0; i < sampleCount; i++) {
      final secondsFromStart = i / sampleRate;
      final inTone = secondsFromStart < 0.85;
      final envelope = inTone ? 1.0 : 0.0;
      final sample = envelope *
          (math.sin(2 * math.pi * firstHz * secondsFromStart) +
                  math.sin(2 * math.pi * secondHz * secondsFromStart)) *
          0.18;
      header.setInt16(44 + i * 2, (sample * 32767).round(), Endian.little);
    }

    await file.writeAsBytes(bytes, flush: true);
    await _player.setFilePath(file.path);
  }

  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await stop();
    await _player.dispose();
  }
}
