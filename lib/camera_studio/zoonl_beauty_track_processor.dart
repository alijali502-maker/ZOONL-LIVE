import 'dart:math' as math;
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaStreamTrack;
import 'package:livekit_client/livekit_client.dart' as livekit;

import 'zoonl_beauty_engine.dart';

/// Connects LiveKit camera tracks to Tencent Xmagic S1-07 on Android.
///
/// This is a method-channel adapter only. Video frames are processed by the
/// native Tencent Xmagic processor, not by the legacy Dart ZOONL pixel engine.
class ZoonlBeautyTrackProcessor
    extends livekit.TrackProcessor<livekit.VideoProcessorOptions> {
  ZoonlBeautyTrackProcessor({
    required String look,
    required double intensity,
    required double smoothing,
    required double whitening,
    required double glow,
    required double warmth,
    double saturation = 1,
    double contrast = 1,
    double brightness = 0,
    double tint = 0,
    double lipstick = 0,
    double blush = 0,
    double eyeshadow = 0,
    double eyeliner = 0,
    double eyeBrightness = 0,
    double teethWhitening = 0,
    double faceSlim = 0,
  })  : _look = look,
        _intensity = intensity,
        _smoothing = smoothing,
        _whitening = whitening,
        _glow = glow,
        _warmth = warmth,
        _saturation = saturation,
        _contrast = contrast,
        _brightness = brightness,
        _tint = tint,
        _lipstick = lipstick,
        _blush = blush,
        _eyeshadow = eyeshadow,
        _eyeliner = eyeliner,
        _eyeBrightness = eyeBrightness,
        _teethWhitening = teethWhitening,
        _faceSlim = faceSlim;

  static const MethodChannel _channel = MethodChannel('zoonl_beauty_native');

  String _look;
  double _intensity;
  double _smoothing;
  double _whitening;
  double _glow;
  double _warmth;
  double _saturation;
  double _contrast;
  double _brightness;
  double _tint;
  double _lipstick;
  double _blush;
  double _eyeshadow;
  double _eyeliner;
  double _eyeBrightness;
  double _teethWhitening;
  double _faceSlim;

  MediaStreamTrack? _sourceTrack;
  bool _attached = false;
  String? _lastError;

  bool get hasActiveProcessedTrack => _attached && _sourceTrack != null;
  String? get diagnostic => _lastError;

  @override
  String get name => 'tencent-xmagic-s1-07';

  @override
  // The native processor works in-place on this camera track. If its
  // optional native initialization fails, return the untouched source track
  // so LiveKit camera capture remains alive instead of receiving null.
  MediaStreamTrack? get processedTrack => _sourceTrack;

  String _filterId() {
    final value = _look.trim();
    if (value.isEmpty || value.toLowerCase() == 'natural' || value.toLowerCase() == 'original') return '';
    return value;
  }

  static Future<List<Map<String, String>>> loadTencentFilters(String trackId) async {
    if (kIsWeb || !Platform.isAndroid) return const <Map<String, String>>[];
    final raw = await _channel.invokeMethod<List<dynamic>>('filters', <String, Object?>{'trackId': trackId});
    return (raw ?? const <dynamic>[]).whereType<Map>().map((item) => <String, String>{
      'id': (item['id'] ?? '').toString(),
      'name': (item['name'] ?? item['id'] ?? '').toString(),
    }).where((item) => item['id']!.isNotEmpty).toList(growable: false);
  }

  Future<List<Map<String, String>>> loadAvailableFilters() async {
    final track = _sourceTrack;
    if (!_attached || track == null) return const <Map<String, String>>[];
    final trackId = track.id;
    if (trackId == null || trackId.isEmpty) {
      return const <Map<String, String>>[];
    }
    return loadTencentFilters(trackId);
  }

  Map<String, double> _settingsMap() {
    // Use ZOONL's authored look catalogue for the live camera. Previously this
    // was hard-coded to "natural", so selecting a ZOONL look changed the UI
    // state but sent neutral colour parameters to the native Xmagic worker.
    final look = ZoonlBeautyLooks.byId(_look);
    final amount = _intensity.clamp(0.0, 1.0).toDouble();
    final settings = ZoonlBeautySettings(
      filterId: _look,
      filterIntensity: amount,
      smoothing: math.max(_smoothing, look.smoothing * amount).clamp(0.0, 1.0).toDouble(),
      whitening: math.max(_whitening, look.whitening * amount).clamp(0.0, 1.0).toDouble(),
      glow: math.max(_glow, look.glow * amount).clamp(0.0, 1.0).toDouble(),
      warmth: _warmth.clamp(-1.0, 1.0).toDouble(),
      saturation: _saturation.clamp(0.0, 2.0).toDouble(),
      contrast: _contrast.clamp(0.0, 2.0).toDouble(),
      brightness: _brightness.clamp(-0.5, 0.5).toDouble(),
      tint: _tint.clamp(-1.0, 1.0).toDouble(),
    );
    return <String, double>{
      ...settings.toVideoExportParameters(),
      // Xmagic reads this value to activate the selected LUT filter.
      // It was previously omitted, so native received zero for every filter.
      'filterIntensity': amount,
      'smoothing': settings.smoothing,
      'glow': settings.glow,
      'lipstick': _lipstick.clamp(0.0, 1.0).toDouble(),
      'blush': _blush.clamp(0.0, 1.0).toDouble(),
      'eyeshadow': _eyeshadow.clamp(0.0, 1.0).toDouble(),
      'eyeliner': _eyeliner.clamp(0.0, 1.0).toDouble(),
      'eyeBrightness': _eyeBrightness.clamp(0.0, 1.0).toDouble(),
      'teethWhitening': _teethWhitening.clamp(0.0, 1.0).toDouble(),
      'faceSlim': _faceSlim.clamp(0.0, 1.0).toDouble(),
      'fade': settings.toVideoExportParameters()['fade']!,
      'vignette': settings.toVideoExportParameters()['vignette']!,
      'grain': settings.toVideoExportParameters()['grain']!,
      'highlights': settings.toVideoExportParameters()['highlights']!,
      'shadows': settings.toVideoExportParameters()['shadows']!,
    };
  }

  Future<void> _attach(MediaStreamTrack track) async {
    if (kIsWeb || !Platform.isAndroid) {
      _lastError = 'The ZOONL native frame processor is currently available on Android only.';
      return;
    }
    final attached = await _channel.invokeMethod<bool>('attach', <String, Object?>{
      'trackId': track.id,
      'filterId': _filterId(),
      'settings': _settingsMap(),
    });
    if (attached != true) {
      throw StateError('The native ZOONL frame processor did not attach to the camera track.');
    }
    _sourceTrack = track;
    _attached = true;
    _lastError = null;
  }

  Future<void> _detach() async {
    final track = _sourceTrack;
    _sourceTrack = null;
    final wasAttached = _attached;
    _attached = false;
    if (!wasAttached || track == null || kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('detach', <String, Object?>{
        'trackId': track.id,
      });
    } catch (error) {
      _lastError = 'ZOONL native processor cleanup failed: $error';
    }
  }

  @override
  Future<void> init(livekit.VideoProcessorOptions options) async {
    await _detach();
    final track = options.track;
    try {
      await _attach(track);
    } catch (error, stackTrace) {
      _attached = false;
      _sourceTrack = null;
      _lastError = 'ZOONL beauty initialization failed: $error';
      debugPrint('ZOONL_BEAUTY: $_lastError\n$stackTrace');
      // Keep camera capture available if the optional native beauty
      // processor fails to initialize. LiveKit receives the original track
      // while the diagnostic remains available for the UI/logs; a beauty
      // failure must never prevent the camera preview from opening.
      _sourceTrack = track;
      debugPrint('ZOONL_BEAUTY: camera continuing without beauty processing. $_lastError');
    }
  }

  @override
  Future<void> restart(livekit.VideoProcessorOptions options) async {
    await _detach();
    await init(options);
  }

  @override
  Future<void> destroy() async {
    await _detach();
  }

  @override
  Future<void> onPublish(livekit.Room room) async {}

  @override
  Future<void> onUnpublish() async {}

  Future<void> update({
    required String look,
    required double intensity,
    required double smoothing,
    required double whitening,
    required double glow,
    required double warmth,
    double? saturation,
    double? contrast,
    double? brightness,
    double? tint,
    double? lipstick,
    double? blush,
    double? eyeshadow,
    double? eyeliner,
    double? eyeBrightness,
    double? teethWhitening,
    double? faceSlim,
  }) async {
    _look = look;
    _intensity = intensity;
    _smoothing = smoothing;
    _whitening = whitening;
    _glow = glow;
    _warmth = warmth;
    if (saturation != null) _saturation = saturation;
    if (contrast != null) _contrast = contrast;
    if (brightness != null) _brightness = brightness;
    if (tint != null) _tint = tint;
    if (lipstick != null) _lipstick = lipstick;
    if (blush != null) _blush = blush;
    if (eyeshadow != null) _eyeshadow = eyeshadow;
    if (eyeliner != null) _eyeliner = eyeliner;
    if (eyeBrightness != null) _eyeBrightness = eyeBrightness;
    if (teethWhitening != null) _teethWhitening = teethWhitening;
    if (faceSlim != null) _faceSlim = faceSlim;
    final track = _sourceTrack;
    if (!_attached || track == null) {
      const message = 'ZOONL beauty processor is not attached to the active camera track.';
      _lastError = message;
      throw StateError(message);
    }
    try {
      await _channel.invokeMethod<void>('update', <String, Object?>{
        'trackId': track.id,
        'filterId': _filterId(),
        'settings': _settingsMap(),
      });
      _lastError = null;
    } catch (error, stackTrace) {
      final message = 'ZOONL beauty settings could not be applied: $error';
      _lastError = message;
      debugPrint('ZOONL_BEAUTY: $message\n$stackTrace');
      throw StateError(message);
    }
  }

  Future<void> applyTencentEffect({
    required String effectName,
    required int effectValue,
    String? materialHint,
    String? resourcePath,
    Map<String, String>? extraInfo,
  }) async {
    final track = _sourceTrack;
    if (!_attached || track == null || kIsWeb || !Platform.isAndroid) {
      throw StateError('Tencent Xmagic is not attached to the active camera.');
    }
    await _channel.invokeMethod<void>('effect', <String, Object?>{
      'trackId': track.id,
      'effectName': effectName,
      'effectValue': effectValue,
      'materialHint': materialHint,
      'resourcePath': resourcePath,
      'extraInfo': extraInfo,
    });
  }

  Future<void> dispose() async => destroy();
}
