import 'dart:math' as math;
import 'dart:typed_data';

export 'zoonl_face_skin_mask.dart' show ZoonlFacePoint, ZoonlFaceMaskGeometry, ZoonlFaceSkinMaskBuilder;

import 'zoonl_face_skin_mask.dart';

/// ZOONL's independent beauty-engine core.
///
/// This layer owns the effect catalogue, user settings and deterministic RGBA
/// processing. Camera capture, face landmarks, segmentation and GPU/native
/// frame transport are separate adapters built on this stable contract.
enum ZoonlEffectFamily {
  natural,
  cinematic,
  warm,
  cool,
  monochrome,
  vivid,
}

class ZoonlBeautySettings {
  const ZoonlBeautySettings({
    this.filterId = 'natural',
    this.filterIntensity = 0,
    this.smoothing = 0,
    this.whitening = 0,
    this.warmth = 0,
    this.saturation = 1,
    this.contrast = 1,
    this.brightness = 0,
    this.glow = 0,
    this.sharpen = 0,
    this.tint = 0,
    this.fade = 0,
    this.vignette = 0,
    this.grain = 0,
    this.highlights = 0,
    this.shadows = 0,
    this.lipstick = 0,
    this.blush = 0,
    this.eyeshadow = 0,
    this.eyeliner = 0,
    this.eyeBrightness = 0,
  });

  final String filterId;
  final double filterIntensity;
  final double smoothing;
  final double whitening;
  final double warmth;
  final double saturation;
  final double contrast;
  final double brightness;
  final double glow;
  final double sharpen;
  final double tint;
  final double fade;
  final double vignette;
  final double grain;
  final double highlights;
  final double shadows;
  final double lipstick;
  final double blush;
  final double eyeshadow;
  final double eyeliner;
  final double eyeBrightness;

  /// Color controls supported by the native Short export shader.
  /// Face-aware retouch, makeup and AR are intentionally not represented here.
  Map<String, double> toVideoExportParameters() {
    final look = ZoonlBeautyLooks.byId(filterId);
    final amount = filterIntensity.clamp(0.0, 1.0).toDouble();
    double mix(double a, double b) => a + (b - a) * amount;
    return <String, double>{
      'saturation': (saturation * mix(1.0, look.saturation)).clamp(0.0, 2.0).toDouble(),
      'contrast': (contrast * mix(1.0, look.contrast)).clamp(0.0, 2.0).toDouble(),
      'warmth': (warmth + look.warmth * amount).clamp(-1.0, 1.0).toDouble(),
      'brightness': (brightness + look.brightness * amount).clamp(-0.5, 0.5).toDouble(),
      'tint': (tint + look.tint * amount).clamp(-1.0, 1.0).toDouble(),
      'whitening': whitening.clamp(0.0, 1.0).toDouble(),
      'fade': (fade + look.fade * amount).clamp(0.0, 1.0).toDouble(),
      'vignette': (vignette + look.vignette * amount).clamp(0.0, 1.0).toDouble(),
      'grain': (grain + look.grain * amount).clamp(0.0, 1.0).toDouble(),
      'highlights': (highlights + look.highlights * amount).clamp(-1.0, 1.0).toDouble(),
      'shadows': (shadows + look.shadows * amount).clamp(-1.0, 1.0).toDouble(),
    };
  }

  ZoonlBeautySettings copyWith({
    String? filterId,
    double? filterIntensity,
    double? smoothing,
    double? whitening,
    double? warmth,
    double? saturation,
    double? contrast,
    double? brightness,
    double? glow,
    double? sharpen,
    double? tint,
    double? fade,
    double? vignette,
    double? grain,
    double? highlights,
    double? shadows,
    double? lipstick,
    double? blush,
    double? eyeshadow,
    double? eyeliner,
    double? eyeBrightness,
  }) => ZoonlBeautySettings(
    filterId: filterId ?? this.filterId,
    filterIntensity: filterIntensity ?? this.filterIntensity,
    smoothing: smoothing ?? this.smoothing,
    whitening: whitening ?? this.whitening,
    warmth: warmth ?? this.warmth,
    saturation: saturation ?? this.saturation,
    contrast: contrast ?? this.contrast,
    brightness: brightness ?? this.brightness,
    glow: glow ?? this.glow,
    sharpen: sharpen ?? this.sharpen,
    tint: tint ?? this.tint,
    fade: fade ?? this.fade,
    vignette: vignette ?? this.vignette,
    grain: grain ?? this.grain,
    highlights: highlights ?? this.highlights,
    shadows: shadows ?? this.shadows,
    lipstick: lipstick ?? this.lipstick,
    blush: blush ?? this.blush,
    eyeshadow: eyeshadow ?? this.eyeshadow,
    eyeliner: eyeliner ?? this.eyeliner,
    eyeBrightness: eyeBrightness ?? this.eyeBrightness,
  );
}

class ZoonlBeautyLook {
  const ZoonlBeautyLook({
    required this.id,
    required this.name,
    required this.family,
    this.saturation = 1,
    this.contrast = 1,
    this.warmth = 0,
    this.brightness = 0,
    this.tint = 0,
    this.fade = 0,
    this.vignette = 0,
    this.grain = 0,
    this.highlights = 0,
    this.shadows = 0,
    this.smoothing = 0,
    this.whitening = 0,
    this.glow = 0,
  });

  final String id;
  final String name;
  final ZoonlEffectFamily family;
  final double saturation;
  final double contrast;
  final double warmth;
  final double brightness;
  final double tint;
  final double fade;
  final double vignette;
  final double grain;
  final double highlights;
  final double shadows;
  /// Face-aware beauty controls applied by the live Android frame processor.
  final double smoothing;
  final double whitening;
  final double glow;
}

/// Built-in looks are authored by ZOONL; no external SDK catalogue is used.
abstract final class ZoonlBeautyLooks {
  static const List<ZoonlBeautyLook> all = [
    ZoonlBeautyLook(id: 'natural', name: 'Natural', family: ZoonlEffectFamily.natural),
    ZoonlBeautyLook(id: 'soft_day', name: 'Soft Day', family: ZoonlEffectFamily.natural, brightness: .035, saturation: .96, fade: .025, highlights: -.08, smoothing: .28, whitening: .08, glow: .12),
    ZoonlBeautyLook(id: 'clean_glow', name: 'Clean Glow', family: ZoonlEffectFamily.natural, brightness: .045, contrast: .96, warmth: .025, highlights: .12, shadows: .08, smoothing: .42, whitening: .12, glow: .2),
    ZoonlBeautyLook(id: 'pearl', name: 'Pearl', family: ZoonlEffectFamily.natural, brightness: .055, saturation: .88, tint: .035, fade: .08, highlights: .16, smoothing: .5, whitening: .22, glow: .24),
    ZoonlBeautyLook(id: 'rose', name: 'Rose', family: ZoonlEffectFamily.warm, warmth: .09, saturation: 1.08, tint: .12, shadows: .035, smoothing: .3, whitening: .08, glow: .14),
    ZoonlBeautyLook(id: 'peach', name: 'Peach', family: ZoonlEffectFamily.warm, warmth: .12, brightness: .025, saturation: 1.05, tint: .075, highlights: .08, smoothing: .38, whitening: .1, glow: .16),
    ZoonlBeautyLook(id: 'golden_hour', name: 'Golden Hour', family: ZoonlEffectFamily.warm, warmth: .2, contrast: 1.06, highlights: .18, shadows: -.06),
    ZoonlBeautyLook(id: 'cocoa', name: 'Cocoa', family: ZoonlEffectFamily.warm, warmth: .1, saturation: .82, contrast: 1.08, tint: -.08, fade: .035),
    ZoonlBeautyLook(id: 'fresh', name: 'Fresh', family: ZoonlEffectFamily.natural, saturation: 1.12, contrast: .98, shadows: .09, highlights: .035, smoothing: .35, whitening: .1, glow: .18),
    ZoonlBeautyLook(id: 'vivid', name: 'Vivid', family: ZoonlEffectFamily.vivid, saturation: 1.32, contrast: 1.08, highlights: .06, shadows: -.12),
    ZoonlBeautyLook(id: 'summer', name: 'Summer', family: ZoonlEffectFamily.warm, warmth: .14, saturation: 1.2, brightness: .025, tint: .045, highlights: .12),
    ZoonlBeautyLook(id: 'amber', name: 'Amber', family: ZoonlEffectFamily.warm, warmth: .24, saturation: .94, contrast: 1.05, vignette: .12, highlights: .10),
    ZoonlBeautyLook(id: 'ice', name: 'Ice', family: ZoonlEffectFamily.cool, warmth: -.18, saturation: .92, contrast: 1.04, tint: -.10, fade: .02),
    ZoonlBeautyLook(id: 'blue_mist', name: 'Blue Mist', family: ZoonlEffectFamily.cool, warmth: -.12, brightness: .035, contrast: .94, tint: -.16, fade: .11),
    ZoonlBeautyLook(id: 'lavender', name: 'Lavender', family: ZoonlEffectFamily.cool, warmth: -.06, saturation: .9, brightness: .025, tint: -.12, highlights: .07),
    ZoonlBeautyLook(id: 'cinema', name: 'Cinema', family: ZoonlEffectFamily.cinematic, saturation: .86, contrast: 1.18, vignette: .20, highlights: -.16, shadows: -.08),
    ZoonlBeautyLook(id: 'moody', name: 'Moody', family: ZoonlEffectFamily.cinematic, saturation: .72, contrast: 1.22, brightness: -.025, vignette: .28, shadows: -.18),
    ZoonlBeautyLook(id: 'matte', name: 'Matte', family: ZoonlEffectFamily.cinematic, saturation: .84, contrast: .88, brightness: .025, fade: .18, highlights: -.12, shadows: .14),
    ZoonlBeautyLook(id: 'noir', name: 'Noir', family: ZoonlEffectFamily.monochrome, saturation: 0, contrast: 1.2, vignette: .24, grain: .12, highlights: -.10),
    ZoonlBeautyLook(id: 'silver', name: 'Silver', family: ZoonlEffectFamily.monochrome, saturation: .12, contrast: 1.08, brightness: .035, tint: -.025, fade: .04),
    ZoonlBeautyLook(id: 'film', name: 'Film', family: ZoonlEffectFamily.cinematic, saturation: .9, contrast: 1.04, warmth: .045, fade: .12, grain: .08, vignette: .10),
    ZoonlBeautyLook(id: 'dream', name: 'Dream', family: ZoonlEffectFamily.natural, saturation: .92, contrast: .9, brightness: .07, fade: .14, highlights: .18, vignette: .06, smoothing: .48, whitening: .16, glow: .28),
    ZoonlBeautyLook(id: 'night', name: 'Night', family: ZoonlEffectFamily.cinematic, saturation: .9, contrast: 1.16, brightness: -.04, vignette: .16, shadows: -.18, tint: -.04),
    ZoonlBeautyLook(id: 'mint', name: 'Mint', family: ZoonlEffectFamily.cool, warmth: -.1, saturation: 1.08, brightness: .02, tint: .10, shadows: .07),
  ];

  static ZoonlBeautyLook byId(String id) =>
      all.firstWhere((look) => look.id == id, orElse: () => all.first);
}

/// A tightly packed RGBA frame. The caller retains ownership of [bytes].
class ZoonlRgbaFrame {
  const ZoonlRgbaFrame({
    required this.width,
    required this.height,
    required this.bytes,
    this.rowStride,
    this.skinMask,
    this.skinMaskRowStride,
  });

  final int width;
  final int height;
  final Uint8List bytes;
  final int? rowStride;
  /// Optional per-pixel skin confidence mask (0 = untouched, 255 = full effect).
  /// A face-landmark/segmentation adapter must supply this mask; the engine
  /// never guesses which pixels are skin.
  final Uint8List? skinMask;
  final int? skinMaskRowStride;

  /// Builds a frame with a skin mask rasterized from real face-tracker output.
  /// Protected eye/lip contours are excluded before the beauty pipeline runs.
  factory ZoonlRgbaFrame.fromTrackedFaces({
    required int width,
    required int height,
    required Uint8List bytes,
    int? rowStride,
    required List<ZoonlFaceMaskGeometry> faces,
    int supersampling = 2,
  }) {
    final mask = ZoonlFaceSkinMaskBuilder.build(
      width: width,
      height: height,
      faces: faces,
      supersampling: supersampling,
    );
    return ZoonlRgbaFrame(
      width: width,
      height: height,
      bytes: bytes,
      rowStride: rowStride,
      skinMask: mask,
      skinMaskRowStride: width,
    );
  }

  int get effectiveRowStride => rowStride ?? width * 4;
  int get effectiveSkinMaskRowStride => skinMaskRowStride ?? width;

  bool get isValid =>
      width > 0 &&
      height > 0 &&
      effectiveRowStride >= width * 4 &&
      bytes.length >= effectiveRowStride * height &&
      (skinMask == null ||
          (effectiveSkinMaskRowStride >= width &&
              skinMask!.length >= effectiveSkinMaskRowStride * height));
}

/// Shared contract for preview, recording and publisher-specific adapters.
abstract interface class ZoonlFrameEffectEngine {
  ZoonlBeautySettings get settings;
  void updateSettings(ZoonlBeautySettings value);
  ZoonlRgbaFrame processRgba(ZoonlRgbaFrame input);
}

/// First native-independent implementation of ZOONL's colour pipeline.
/// Face-aware smoothing, makeup and AR are deliberately separate stages:
/// they must consume tracked face masks/landmarks rather than blur the whole
/// image or draw unanchored decorations.
class ZoonlBeautyEngine implements ZoonlFrameEffectEngine {
  ZoonlBeautyEngine({ZoonlBeautySettings initial = const ZoonlBeautySettings()})
      : _settings = initial;

  ZoonlBeautySettings _settings;

  @override
  ZoonlBeautySettings get settings => _settings;

  @override
  void updateSettings(ZoonlBeautySettings value) {
    _settings = value;
  }

  @override
  ZoonlRgbaFrame processRgba(ZoonlRgbaFrame input) {
    if (!input.isValid) {
      throw ArgumentError.value(input, 'input', 'Expected a valid packed RGBA frame.');
    }

    final look = ZoonlBeautyLooks.byId(_settings.filterId);
    final amount = _unit(_settings.filterIntensity);
    final output = Uint8List.fromList(input.bytes);
    final stride = input.effectiveRowStride;
    // Skin retouch is deliberately mask-gated. Without a real upstream face
    // segmentation mask, smoothing/sharpening leave every pixel untouched.
    final smoothed = _maskedSkinRetouch(input, _unit(_settings.smoothing));
    final sharpen = _unit(_settings.sharpen);

    final saturation = _mix(_settings.saturation, look.saturation, amount);
    final contrast = _mix(_settings.contrast, look.contrast, amount);
    final warmth = _settings.warmth + look.warmth * amount;
    final brightness = _settings.brightness + look.brightness * amount;
    final whitening = _unit(_settings.whitening) * .16;
    final tint = _settings.tint + look.tint * amount;
    final fade = _unit(_settings.fade + look.fade * amount) * 0.22;
    final vignette = _unit(_settings.vignette + look.vignette * amount) * 0.48;
    final grain = _unit(_settings.grain + look.grain * amount) * 18;
    final highlights = (_settings.highlights + look.highlights * amount).clamp(-1.0, 1.0);
    final shadows = (_settings.shadows + look.shadows * amount).clamp(-1.0, 1.0);

    for (var y = 0; y < input.height; y++) {
      final row = y * stride;
      for (var x = 0; x < input.width; x++) {
        final i = row + x * 4;
        final r = smoothed[i].toDouble();
        final g = smoothed[i + 1].toDouble();
        final b = smoothed[i + 2].toDouble();

        final luma = .2126 * r + .7152 * g + .0722 * b;
        final grey = luma;
        var nr = grey + (r - grey) * saturation;
        var ng = grey + (g - grey) * saturation;
        var nb = grey + (b - grey) * saturation;

        nr = (nr - 127.5) * contrast + 127.5;
        ng = (ng - 127.5) * contrast + 127.5;
        nb = (nb - 127.5) * contrast + 127.5;

        final shadowWeight = math.max(0.0, (128 - luma) / 128);
        final highlightWeight = math.max(0.0, (luma - 127) / 128);
        final toneLift = shadows * shadowWeight * 42 + highlights * highlightWeight * 38;
        nr += warmth * 42 + brightness * 255 + whitening * 255 + toneLift + tint * 22;
        ng += warmth * 8 + brightness * 255 + whitening * 255 + toneLift - tint * 5;
        nb -= warmth * 38;
        nb += toneLift - tint * 22;

        // Matte/faded film response raises the black point and gently rolls
        // highlights without crushing the mid-tones.
        nr = nr * (1 - fade) + 255 * fade * .42;
        ng = ng * (1 - fade) + 255 * fade * .42;
        nb = nb * (1 - fade) + 255 * fade * .42;

        // Vignette is spatial and deterministic, so still images and video
        // frames receive the same result without temporal flicker.
        if (vignette > 0) {
          final nx = (x + .5) / input.width * 2 - 1;
          final ny = (y + .5) / input.height * 2 - 1;
          final radius = math.sqrt(nx * nx + ny * ny) / math.sqrt(2);
          final edge = (radius * radius).clamp(0.0, 1.0);
          final factor = 1 - vignette * edge;
          nr *= factor;
          ng *= factor;
          nb *= factor;
        }

        // Fine monochrome grain uses a stable pixel hash, not random state.
        if (grain > 0) {
          final hash = ((x * 73856093) ^ (y * 19349663) ^ (input.width * 83492791)) & 0xFF;
          final noise = (hash / 255 - .5) * grain;
          nr += noise;
          ng += noise;
          nb += noise;
        }

        // Unsharp detail recovery is also restricted to the supplied skin
        // mask, so hair, eyes, background and clothing are not altered.
        if (sharpen > 0 && input.skinMask != null) {
          final maskIndex = y * input.effectiveSkinMaskRowStride + x;
          final skin = input.skinMask![maskIndex] / 255.0;
          final detail = 0.22 * sharpen * skin;
          nr += (input.bytes[i] - smoothed[i]) * detail;
          ng += (input.bytes[i + 1] - smoothed[i + 1]) * detail;
          nb += (input.bytes[i + 2] - smoothed[i + 2]) * detail;
        }

        // Subtle highlight lift for a glow-like colour response. This is
        // colour grading only, not a claim of face-aware skin retouching.
        final glow = _unit(_settings.glow) * .12;
        final highlight = math.max(0.0, (luma - 150) / 105);
        nr += highlight * glow * 255;
        ng += highlight * glow * 255;
        nb += highlight * glow * 255;

        output[i] = _byte(nr);
        output[i + 1] = _byte(ng);
        output[i + 2] = _byte(nb);
        // Preserve alpha and any row padding unchanged.
      }
    }

    return ZoonlRgbaFrame(
      width: input.width,
      height: input.height,
      bytes: output,
      rowStride: input.rowStride,
      skinMask: input.skinMask,
      skinMaskRowStride: input.skinMaskRowStride,
    );
  }

  Uint8List _maskedSkinRetouch(ZoonlRgbaFrame input, double amount) {
    final result = Uint8List.fromList(input.bytes);
    final mask = input.skinMask;
    if (amount <= 0 || mask == null) return result;
    final stride = input.effectiveRowStride;
    final maskStride = input.effectiveSkinMaskRowStride;
    // 3x3 edge-preserving blend: local colour differences reduce smoothing
    // across strong edges, while the segmentation mask confines it to skin.
    for (var y = 0; y < input.height; y++) {
      for (var x = 0; x < input.width; x++) {
        final maskValue = mask[y * maskStride + x] / 255.0;
        final blend = amount * maskValue * .62;
        if (blend <= 0) continue;
        final index = y * stride + x * 4;
        for (var channel = 0; channel < 3; channel++) {
          final center = input.bytes[index + channel].toDouble();
          var weighted = 0.0;
          var totalWeight = 0.0;
          for (var dy = -1; dy <= 1; dy++) {
            final py = (y + dy).clamp(0, input.height - 1);
            for (var dx = -1; dx <= 1; dx++) {
              final px = (x + dx).clamp(0, input.width - 1);
              final neighbour = input.bytes[py * stride + px * 4 + channel].toDouble();
              final distance = (neighbour - center).abs();
              final weight = (dx == 0 && dy == 0 ? 2.0 : 1.0) /
                  (1.0 + distance / 32.0);
              weighted += neighbour * weight;
              totalWeight += weight;
            }
          }
          final average = weighted / totalWeight;
          result[index + channel] = _byte(center + (average - center) * blend);
        }
      }
    }
    return result;
  }

  static double _unit(double value) => value.clamp(0.0, 1.0).toDouble();
  static double _mix(double a, double b, double t) => a + (b - a) * t;
  static int _byte(double value) => value.round().clamp(0, 255).toInt();
}
