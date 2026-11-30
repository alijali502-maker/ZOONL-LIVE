import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:utd_video_effects_kit/utd_video_effects_kit.dart'
    show EffectsState;

/// Bridges UTD's native effects channel to LiveKit's flutter_webrtc camera
/// track while retaining ZOONL's existing color-look processor.
class ZoonlBeautyTrackProcessor extends TrackProcessor<VideoProcessorOptions> {
  ZoonlBeautyTrackProcessor({
    required this.look,
    required this.intensity,
    required this.smoothing,
    required this.glow,
    required this.brightness,
    required this.warmth,
  });

  static const MethodChannel _utdChannel =
      MethodChannel('utd_video_effects_kit/control');
  static const MethodChannel _legacyChannel =
      MethodChannel('zoonl.live/beauty');

  String look;
  double intensity;
  double smoothing;
  double glow;
  double brightness;
  double warmth;

  String? _trackId;
  String? _utdSessionId;
  bool _legacyAttached = false;

  @override
  String get name => 'zoonl_live_natural_beauty';

  @override
  MediaStreamTrack? get processedTrack => null;

  EffectsState get _utdState => EffectsState(
        enabled: true,
        smoothing: smoothing.clamp(0.0, 1.0),
        whitening: (0.15 + brightness.clamp(-1.0, 1.0) * 0.15)
            .clamp(0.0, 1.0),
        glow: glow.clamp(0.0, 1.0),
        textureDetail: 0.62,
      );

  Map<String, Object> get _legacySettings => <String, Object>{
        'look': look,
        'intensity': intensity.clamp(0.0, 1.0),
        // UTD now owns skin smoothing/glow. Keep the legacy processor for
        // ZOONL's existing color looks without stacking beauty twice.
        'smoothing': 0.0,
        'glow': 0.0,
        'brightness': brightness.clamp(-1.0, 1.0),
        'warmth': warmth.clamp(-1.0, 1.0),
      };

  Future<void> _attach(String trackId) async {
    _trackId = trackId;

    // Keep the established ZOONL color pipeline active.
    await _legacyChannel.invokeMethod<void>(
      'addBeauty',
      <String, Object>{'trackId': trackId, ..._legacySettings},
    );
    _legacyAttached = true;

    // UTD attaches its own native skin-retouch processor to this same
    // flutter_webrtc LocalVideoTrack. If the device/plugin reports
    // unsupported, the legacy ZOONL color pipeline remains available.
    try {
      final response = await _utdChannel.invokeMapMethod<String, dynamic>(
        'attach',
        <String, dynamic>{
          'trackId': trackId,
          'state': _utdState.toMap(),
        },
      );
      if (response?['supported'] == true) {
        _utdSessionId = response?['sessionId']?.toString();
      }
    } on MissingPluginException {
      _utdSessionId = null;
    } on PlatformException {
      _utdSessionId = null;
    }
  }

  Future<void> update({
    required String look,
    required double intensity,
    required double smoothing,
    required double glow,
    required double brightness,
    required double warmth,
  }) async {
    this.look = look;
    this.intensity = intensity;
    this.smoothing = smoothing;
    this.glow = glow;
    this.brightness = brightness;
    this.warmth = warmth;

    final id = _trackId;
    if (id == null) return;

    if (_legacyAttached) {
      await _legacyChannel.invokeMethod<void>(
        'addBeauty',
        <String, Object>{'trackId': id, ..._legacySettings},
      );
    }

    final sessionId = _utdSessionId;
    if (sessionId != null) {
      await _utdChannel.invokeMethod<void>(
        'setEffects',
        <String, dynamic>{
          'sessionId': sessionId,
          'state': _utdState.toMap(),
        },
      );
    }
  }

  Future<void> _detachCurrent() async {
    final sessionId = _utdSessionId;
    _utdSessionId = null;
    if (sessionId != null) {
      try {
        await _utdChannel.invokeMethod<void>(
          'detach',
          <String, dynamic>{'sessionId': sessionId},
        );
      } on PlatformException {
        // Continue cleanup of the existing ZOONL processor.
      } on MissingPluginException {
        // The package's native plugin may be absent on unsupported targets.
      }
    }

    final id = _trackId;
    _trackId = null;
    if (id != null && _legacyAttached) {
      try {
        await _legacyChannel.invokeMethod<void>(
          'removeBeauty',
          <String, Object>{'trackId': id},
        );
      } finally {
        _legacyAttached = false;
      }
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
