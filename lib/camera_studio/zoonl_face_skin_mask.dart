import 'dart:math' as math;
import 'dart:typed_data';

/// Normalized landmark point in camera-frame coordinates (0..1).
class ZoonlFacePoint {
  const ZoonlFacePoint(this.x, this.y);
  final double x;
  final double y;
}

/// A tracked face contour plus regions that must never be skin-retouched.
class ZoonlFaceMaskGeometry {
  const ZoonlFaceMaskGeometry({
    required this.faceOval,
    this.protectedRegions = const <List<ZoonlFacePoint>>[],
    this.confidence = 1,
  });

  /// Ordered contour around the visible facial skin boundary.
  final List<ZoonlFacePoint> faceOval;

  /// Ordered contours for eyes, eyebrows, nostrils, lips, teeth and other
  /// features that should be excluded from skin smoothing.
  final List<List<ZoonlFacePoint>> protectedRegions;

  /// Tracker confidence, used to fade uncertain detections safely.
  final double confidence;
}

/// Converts face-tracker geometry into the confidence mask consumed by
/// [ZoonlBeautyEngine]. The tracker remains pluggable; this class deliberately
/// does not invent a face location when no face was detected.
abstract final class ZoonlFaceSkinMaskBuilder {
  static Uint8List build({
    required int width,
    required int height,
    required List<ZoonlFaceMaskGeometry> faces,
    int supersampling = 2,
    double edgeFeather = 0.012,
  }) {
    if (width <= 0 || height <= 0) {
      throw ArgumentError('Mask dimensions must be positive.');
    }
    if (supersampling < 1 || supersampling > 4) {
      throw ArgumentError.value(supersampling, 'supersampling');
    }
    final output = Uint8List(width * height);
    if (faces.isEmpty) return output;

    final samples = supersampling * supersampling;
    for (final face in faces) {
      if (face.faceOval.length < 3) continue;
      final confidence = face.confidence.clamp(0.0, 1.0).toDouble();
      if (confidence <= 0) continue;
      final protected = face.protectedRegions.where((p) => p.length >= 3).toList();
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          var covered = 0.0;
          for (var sy = 0; sy < supersampling; sy++) {
            for (var sx = 0; sx < supersampling; sx++) {
              final px = (x + (sx + .5) / supersampling) / width;
              final py = (y + (sy + .5) / supersampling) / height;
              if (!_inside(face.faceOval, px, py)) continue;
              var excluded = false;
              for (final region in protected) {
                if (_inside(region, px, py)) {
                  excluded = true;
                  break;
                }
              }
              if (!excluded) covered += 1;
            }
          }
          if (covered == 0) continue;
          final coverage = covered / samples;
          final index = y * width + x;
          final value = (255 * confidence * coverage).round().clamp(0, 255);
          if (value > output[index]) output[index] = value;
        }
      }
    }
    return output;
  }

  static bool _inside(List<ZoonlFacePoint> polygon, double x, double y) {
    var inside = false;
    var j = polygon.length - 1;
    for (var i = 0; i < polygon.length; j = i++) {
      final a = polygon[i];
      final b = polygon[j];
      final crosses = ((a.y > y) != (b.y > y)) &&
          (x < (b.x - a.x) * (y - a.y) / ((b.y - a.y).abs() < 1e-12
              ? (b.y >= a.y ? 1e-12 : -1e-12)
              : (b.y - a.y)) + a.x);
      if (crosses) inside = !inside;
    }
    return inside;
  }
}
