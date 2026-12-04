import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:livekit_client/livekit_client.dart';

/// Controls ZOONL's native face-aware skin processor on the LiveKit camera
/// track. The Android frame processor is installed by the APK workflow.
class ZoonlBeautyTrackProcessor extends TrackProcessor<VideoProcessorOptions> {
  ZoonlBeautyTrackProcessor({
    required this.look,
    required this.intensity,
    required this.smoothing,
    required this.whitening,
    required this.glow,
    required this.brightness,
    required this.warmth,
  });

  static const MethodChannel _channel = MethodChannel('zoonl.live/beauty');

  String look;
  double intensity;
  double smoothing;
  double whitening;
  double glow;
  double brightness;
  double warmth;

  String? _trackId;
  bool _nativeAttached = false;

  @override
  String get name => 'zoonl_live_face_beauty';

  @override
  MediaStreamTrack? get processedTrack => null;

  Map<String, Object> get _settings => <String, Object>{
        'look': look,
        'intensity': intensity.clamp(0.0, 1.0),
        // Keep these enabled: setting them to zero made the old processor
        // behave like a colour-only LUT instead of actual skin retouching.
        'smoothing': smoothing.clamp(0.0, 1.0),
        'whitening': whitening.clamp(0.0, 1.0),
        'glow': glow.clamp(0.0, 1.0),
        'brightness': brightness.clamp(-1.0, 1.0),
        'warmth': warmth.clamp(-1.0, 1.0),
      };

  Future<void> _attach(String? trackId) async {
    if (trackId == null || trackId.isEmpty) return;
    _trackId = trackId;
    try {
      await _channel.invokeMethod<void>(
        'addBeauty',
        <String, Object>{'trackId': trackId, ..._settings},
      );
      _nativeAttached = true;
    } on PlatformException {
      // Native beauty initialization must never abort camera creation.
      _nativeAttached = false;
    } on MissingPluginException {
      _nativeAttached = false;
    }
  }

  Future<void> update({
    required String look,
    required double intensity,
    required double smoothing,
    required double whitening,
    required double glow,
    required double brightness,
    required double warmth,
  }) async {
    this.look = look;
    this.intensity = intensity;
    this.smoothing = smoothing;
    this.whitening = whitening;
    this.glow = glow;
    this.brightness = brightness;
    this.warmth = warmth;

    final id = _trackId;
    if (id == null) return;
    try {
      await _channel.invokeMethod<void>(
        'addBeauty',
        <String, Object>{'trackId': id, ..._settings},
      );
      _nativeAttached = true;
    } on PlatformException {
      _nativeAttached = false;
    } on MissingPluginException {
      _nativeAttached = false;
    }
  }

  Future<void> _detachCurrent() async {
    final id = _trackId;
    _trackId = null;
    if (id == null) return;
    try {
      await _channel.invokeMethod<void>(
        'removeBeauty',
        <String, Object>{'trackId': id},
      );
    } on PlatformException {
      // Native cleanup is best effort while the camera is being stopped.
    } on MissingPluginException {
      // The native processor is unavailable on this platform.
    } finally {
      _nativeAttached = false;
    }
  }

  @override
  Future<void> init(VideoProcessorOptions options) async {
    await _attach(options.track.id);
  }

  @override
  Future<void> restart(VideoProcessorOptions options) async {
    final nextTrackId = options.track.id;
    if (_trackId != nextTrackId) await _detachCurrent();
    await _attach(nextTrackId);
  }

  @override
  Future<void> onPublish(Room room) async {}

  @override
  Future<void> onUnpublish() async {}

  @override
  Future<void> destroy() async {
    await _detachCurrent();
  }
}
