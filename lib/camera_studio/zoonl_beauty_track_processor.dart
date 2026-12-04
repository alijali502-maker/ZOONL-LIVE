import 'package:livekit_client/livekit_client.dart' as livekit;
import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaStreamTrack;
import 'package:utd_media_client/utd_media_client.dart' as utd;
import 'package:utd_video_effects_kit/utd_video_effects_kit.dart';

/// Bridges the UTD native effects pipeline into LiveKit's TrackProcessor API.
///
/// If the two SDKs resolve incompatible WebRTC track types on a device,
/// the bridge safely returns a null processedTrack and LiveKit keeps using
/// the original camera track. Beauty processing must never prevent camera use.
class ZoonlBeautyTrackProcessor
    extends livekit.TrackProcessor<livekit.VideoProcessorOptions> {
  ZoonlBeautyTrackProcessor({
    required String look,
    required double intensity,
    required double smoothing,
    required double whitening,
    required double glow,
    required double warmth,
  })  : _look = look,
        _intensity = intensity,
        _smoothing = smoothing,
        _whitening = whitening,
        _glow = glow,
        _warmth = warmth;

  final VideoEffectsProcessor effects = VideoEffectsProcessor.create();

  String _look;
  double _intensity;
  double _smoothing;
  double _whitening;
  double _glow;
  double _warmth;

  bool _initialized = false;
  bool _compatibleTrackType = false;
  Type? _sourceTrackType;

  @override
  String get name => 'zoonl-live-beauty';

  @override
  MediaStreamTrack? get processedTrack {
    if (!_initialized || !_compatibleTrackType) return null;
    final output = effects.processedTrack;
    if (output == null || output.runtimeType != _sourceTrackType) return null;
    return output;
  }

  utd.VideoProcessorOptions _toUtdOptions(
    livekit.VideoProcessorOptions options,
  ) {
    // Both SDKs expose the underlying flutter_webrtc MediaStreamTrack.
    // Dynamic keeps compilation possible when their package versions differ;
    // the runtime compatibility check below makes mismatch a safe passthrough.
    return utd.VideoProcessorOptions(track: options.track as dynamic);
  }

  @override
  Future<void> init(livekit.VideoProcessorOptions options) async {
    _sourceTrackType = options.track.runtimeType;
    try {
      await effects.init(_toUtdOptions(options));
      _initialized = true;
      final output = effects.processedTrack;
      _compatibleTrackType =
          output == null || output.runtimeType == _sourceTrackType;
      await _applySettings();
    } catch (_) {
      _initialized = false;
      _compatibleTrackType = false;
      try {
        await effects.destroy();
      } catch (_) {}
    }
  }

  @override
  Future<void> restart(livekit.VideoProcessorOptions options) async {
    _initialized = false;
    _compatibleTrackType = false;
    _sourceTrackType = options.track.runtimeType;
    try {
      await effects.restart(_toUtdOptions(options));
      _initialized = true;
      final output = effects.processedTrack;
      _compatibleTrackType =
          output == null || output.runtimeType == _sourceTrackType;
      await _applySettings();
    } catch (_) {
      _initialized = false;
      _compatibleTrackType = false;
      try {
        await effects.destroy();
      } catch (_) {}
    }
  }

  @override
  Future<void> destroy() async {
    _initialized = false;
    _compatibleTrackType = false;
    try {
      await effects.destroy();
    } catch (_) {}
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
  }) async {
    _look = look;
    _intensity = intensity;
    _smoothing = smoothing;
    _whitening = whitening;
    _glow = glow;
    _warmth = warmth;
    await _applySettings();
  }

  Future<void> _applySettings() async {
    if (!_initialized || !_compatibleTrackType) return;
    try {
      await effects.setEnabled(true);

      final presetKey = _look == 'Soft Glow' ? 'clean_glow' : null;
      await effects.applyPreset(
        presetKey == null ? null : VideoEffectsPresets.byKey(presetKey),
      );

      final filterKey = _filterKey(_look);
      await effects.setFilter(filterKey, intensity: _intensity.clamp(0.0, 1.0));
      await effects.setSmoothing(_smoothing.clamp(0.0, 1.0));
      await effects.setWhitening(_whitening.clamp(0.0, 1.0));
      await effects.setGlow(_glow.clamp(0.0, 1.0));
      await effects.setSkinToneShift(_warmth.clamp(-1.0, 1.0));
    } catch (_) {
      // Do not let an optional beauty effect stop a working camera.
    }
  }

  String? _filterKey(String label) {
    const candidates = <String, String>{
      'Vivid': 'vivid',
      'Cinema': 'cinema',
      'Warm': 'warm',
      'Sunset': 'golden_hour',
      'Cool': 'cool',
      'Ice': 'ice',
      'Rose': 'rose',
      'Peach': 'peach',
      'Mint': 'mint',
      'Lavender': 'lavender',
      'Mono': 'noir_bw',
    };
    final candidate = candidates[label];
    if (candidate == null) return null;
    for (final filter in VideoEffectsFilters.all) {
      if (filter.key == candidate) return candidate;
    }
    return null;
  }

  Future<void> dispose() async {
    try {
      await destroy();
    } catch (_) {}
    try {
      effects.dispose();
    } catch (_) {}
  }
}
