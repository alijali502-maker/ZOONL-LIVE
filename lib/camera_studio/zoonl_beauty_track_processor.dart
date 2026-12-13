import 'package:flutter/foundation.dart' show debugPrint;
import 'package:livekit_client/livekit_client.dart' as livekit;
import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaStreamTrack;
import 'package:utd_media_client/utd_media_client.dart' as utd;
import 'package:utd_video_effects_kit/utd_video_effects_kit.dart';

/// Bridges the UTD native effects pipeline into LiveKit's TrackProcessor API.
///
/// Adapts the UTD native effects lifecycle to LiveKit's video processor API.
/// Both APIs use flutter_webrtc MediaStreamTrack; concrete runtime classes
/// are not required to match.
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
  String? _lastError;

  bool get hasActiveProcessedTrack =>
      _initialized && effects.isSupported && effects.processedTrack != null;

  String? get diagnostic => _lastError;

  @override
  String get name => 'zoonl-live-beauty';

  @override
  MediaStreamTrack? get processedTrack {
    if (!_initialized) return null;
    // Both processors expose flutter_webrtc MediaStreamTrack. Do not compare
    // runtimeType: the native effects pipeline may return a valid wrapper
    // implementation whose concrete class differs from the camera source.
    return effects.processedTrack;
  }

  utd.VideoProcessorOptions _toUtdOptions(
    livekit.VideoProcessorOptions options,
  ) {
    // Both SDKs expose the underlying flutter_webrtc MediaStreamTrack.
    // The processor APIs share the flutter_webrtc track type.
    return utd.VideoProcessorOptions(track: options.track as dynamic);
  }

  @override
  Future<void> init(livekit.VideoProcessorOptions options) async {
    _lastError = null;
    _initialized = false;
    try {
      if (!effects.isSupported) {
        _lastError = 'Native video effects are not supported on this device.';
        debugPrint('ZOONL_BEAUTY: $_lastError');
        return;
      }
      await effects.init(_toUtdOptions(options));
      _initialized = true;
      await _applySettings();
      if (effects.processedTrack == null) {
        _lastError = 'Native effects initialized but returned no processed camera track.';
        debugPrint('ZOONL_BEAUTY: $_lastError');
      }
    } catch (error, stackTrace) {
      _initialized = false;
      _lastError = 'Beauty processor initialization failed: $error';
      debugPrint('ZOONL_BEAUTY: $_lastError\\n$stackTrace');
      try {
        await effects.destroy();
      } catch (cleanupError) {
        debugPrint('ZOONL_BEAUTY cleanup failed: $cleanupError');
      }
    }
  }

  @override
  Future<void> restart(livekit.VideoProcessorOptions options) async {
    _initialized = false;
    _lastError = null;
    try {
      if (!effects.isSupported) {
        _lastError = 'Native video effects are not supported on this device.';
        debugPrint('ZOONL_BEAUTY: $_lastError');
        return;
      }
      await effects.restart(_toUtdOptions(options));
      _initialized = true;
      await _applySettings();
      if (effects.processedTrack == null) {
        _lastError = 'Native effects restart returned no processed camera track.';
        debugPrint('ZOONL_BEAUTY: $_lastError');
      }
    } catch (error, stackTrace) {
      _initialized = false;
      _lastError = 'Beauty processor restart failed: $error';
      debugPrint('ZOONL_BEAUTY: $_lastError\\n$stackTrace');
      try {
        await effects.destroy();
      } catch (cleanupError) {
        debugPrint('ZOONL_BEAUTY cleanup failed: $cleanupError');
      }
    }
  }

  @override
  Future<void> destroy() async {
    _initialized = false;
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
    if (!_initialized) return;
    try {
      await effects.setEnabled(true);

      final presetKey = _look == 'Soft Glow' ? 'clean_glow' : null;
      if (presetKey != null) {
        await effects.applyPreset(VideoEffectsPresets.byKey(presetKey));
      } else {
        await effects.applyPreset(null);
        final filterKey = _filterKey(_look);
        await effects.setFilter(
          filterKey,
          intensity: _intensity.clamp(0.0, 1.0),
        );
      }
      await effects.setSmoothing(_smoothing.clamp(0.0, 1.0));
      await effects.setWhitening(_whitening.clamp(0.0, 1.0));
      await effects.setGlow(_glow.clamp(0.0, 1.0));
      await effects.setSkinToneShift(_warmth.clamp(-1.0, 1.0));
    } catch (error, stackTrace) {
      _lastError = 'Beauty settings could not be applied: $error';
      debugPrint('ZOONL_BEAUTY: $_lastError\\n$stackTrace');
    }
  }

  String? _filterKey(String label) {
    final normalized = label.trim().toLowerCase();
    if (normalized.isEmpty || normalized == 'natural' || normalized == 'none') {
      return null;
    }

    // Resolve against the installed 0.16.2 catalog instead of assuming that
    // hand-written display labels are native LUT keys.
    for (final filter in VideoEffectsFilters.all) {
      if (filter.key.toLowerCase() == normalized ||
          filter.label.trim().toLowerCase() == normalized) {
        return filter.key;
      }
    }

    const legacyAliases = <String, String>{
      'sunset': 'golden_hour',
      'mono': 'noir_bw',
      'soft glow': 'clean_girl',
    };
    final alias = legacyAliases[normalized];
    if (alias == null) return null;
    for (final filter in VideoEffectsFilters.all) {
      if (filter.key == alias) return filter.key;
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
