import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zoonl_live/camera_studio/zoonl_beauty_engine.dart';

void main() {
  group('ZoonlBeautyEngine', () {
    test('provides a multi-look built-in catalogue', () {
      expect(ZoonlBeautyLooks.all.length, greaterThanOrEqualTo(20));
      expect(ZoonlBeautyLooks.byId('clean_glow').name, 'Clean Glow');
      expect(ZoonlBeautyLooks.byId('unknown').id, 'natural');
    });

    test('returns an unchanged frame at neutral settings', () {
      final source = Uint8List.fromList([32, 96, 160, 255]);
      final engine = ZoonlBeautyEngine();
      final result = engine.processRgba(
        ZoonlRgbaFrame(width: 1, height: 1, bytes: source),
      );

      expect(result.bytes, source);
      expect(result.bytes[3], 255);
    });

    test('applies colour settings while preserving alpha', () {
      final source = Uint8List.fromList([80, 90, 100, 173]);
      final engine = ZoonlBeautyEngine(
        initial: const ZoonlBeautySettings(
          filterId: 'golden_hour',
          filterIntensity: 1,
          warmth: .5,
          whitening: .2,
        ),
      );
      final result = engine.processRgba(
        ZoonlRgbaFrame(width: 1, height: 1, bytes: source),
      );

      expect(result.bytes, isNot(source));
      expect(result.bytes[3], 173);
      expect(result.bytes[0], greaterThan(source[0]));
    });

    test('smooths only pixels selected by the supplied skin mask', () {
      final source = Uint8List.fromList([
        0, 0, 0, 255, 255, 255, 255, 255, 0, 0, 0, 255,
      ]);
      final engine = ZoonlBeautyEngine(
        initial: const ZoonlBeautySettings(smoothing: 1),
      );
      final result = engine.processRgba(ZoonlRgbaFrame(
        width: 3,
        height: 1,
        bytes: source,
        skinMask: Uint8List.fromList([255, 0, 0]),
      ));
      expect(result.bytes[0], greaterThan(0));
      expect(result.bytes[4], 255);
      expect(result.bytes[8], 0);
      expect(result.bytes[3], 255);
    });

    test('builds a beauty frame from tracked face contours', () {
      const face = ZoonlFaceMaskGeometry(
        faceOval: [
          ZoonlFacePoint(.1, .1),
          ZoonlFacePoint(.9, .1),
          ZoonlFacePoint(.9, .9),
          ZoonlFacePoint(.1, .9),
        ],
        protectedRegions: [
          [
            ZoonlFacePoint(.4, .3),
            ZoonlFacePoint(.6, .3),
            ZoonlFacePoint(.6, .5),
            ZoonlFacePoint(.4, .5),
          ],
        ],
      );
      final frame = ZoonlRgbaFrame.fromTrackedFaces(
        width: 10,
        height: 10,
        bytes: Uint8List(10 * 10 * 4),
        faces: const [face],
      );
      expect(frame.skinMask, isNotNull);
      expect(frame.skinMask![4 * 10 + 5], 0);
      expect(frame.skinMask![7 * 10 + 5], greaterThan(0));
      expect(frame.isValid, isTrue);
    });

    test('does not apply skin smoothing without a segmentation mask', () {
      final source = Uint8List.fromList([
        0, 0, 0, 255, 255, 255, 255, 255, 0, 0, 0, 255,
      ]);
      final engine = ZoonlBeautyEngine(
        initial: const ZoonlBeautySettings(smoothing: 1),
      );
      final result = engine.processRgba(
        ZoonlRgbaFrame(width: 3, height: 1, bytes: source),
      );
      expect(result.bytes, source);
    });

    test('rejects malformed frame buffers', () {
      final engine = ZoonlBeautyEngine();
      expect(
        () => engine.processRgba(
          ZoonlRgbaFrame(width: 2, height: 2, bytes: Uint8List(4)),
        ),
        throwsArgumentError,
      );
    });
  });
}
