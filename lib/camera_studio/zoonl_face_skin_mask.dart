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

  /// Converts the standard 478-point MediaPipe Face Landmarker mesh into
  /// normalized face geometry. Coordinates must already be normalized to
  /// the unrotated image orientation (0..1).
  ///
  /// Eye, brow, nostril and lip contours are protected from skin retouch.
  /// The caller must pass actual tracker output; no landmarks are fabricated.
  factory ZoonlFaceMaskGeometry.fromMediaPipe478({
    required List<ZoonlFacePoint> landmarks,
    double confidence = 1,
  }) {
    if (landmarks.length < 468) {
      throw ArgumentError.value(
        landmarks.length, 'landmarks',
        'MediaPipe face mesh must contain at least 468 landmarks.',
      );
    }
    return ZoonlFaceMaskGeometry(
      faceOval: _select(landmarks, _faceOval),
      protectedRegions: [
        _select(landmarks, _leftEye),
        _select(landmarks, _rightEye),
        _select(landmarks, _leftEyebrow),
        _select(landmarks, _rightEyebrow),
        _select(landmarks, _outerLips),
        _select(landmarks, _innerLips),
        _select(landmarks, _leftNostril),
        _select(landmarks, _rightNostril),
      ],
      confidence: confidence,
    );
  }

  static List<ZoonlFacePoint> _select(
    List<ZoonlFacePoint> landmarks,
    List<int> indices,
  ) => List<ZoonlFacePoint>.unmodifiable(
    indices.map((index) => landmarks[index]),
  );

  static const List<int> _faceOval = [
    10, 338, 297, 332, 284, 251, 389, 356, 454, 323, 361, 288,
    397, 365, 379, 378, 400, 377, 152, 148, 176, 149, 150, 136,
    172, 58, 132, 93, 234, 127, 162, 21, 54, 103, 67, 109,
  ];
  static const List<int> _leftEye = [33, 160, 158, 133, 153, 144];
  static const List<int> _rightEye = [362, 385, 387, 263, 373, 380];
  static const List<int> _leftEyebrow = [70, 63, 105, 66, 107];
  static const List<int> _rightEyebrow = [336, 296, 334, 293, 300];
  static const List<int> _outerLips = [
    61, 146, 91, 181, 84, 17, 314, 405, 321, 375, 291, 308,
    324, 318, 402, 317, 14, 87, 178, 88, 95,
  ];
  static const List<int> _innerLips = [78, 191, 80, 81, 82, 13, 312, 311, 310, 415, 308, 14];
  static const List<int> _leftNostril = [98, 97, 2, 326, 327];
  static const List<int> _rightNostril = [129, 98, 2, 358, 327];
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
          final value = (255 * confidence * coverage).round().clamp(0, 255).toInt();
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
