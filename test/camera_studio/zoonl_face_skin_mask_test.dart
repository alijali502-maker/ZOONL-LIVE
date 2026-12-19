import 'package:flutter_test/flutter_test.dart';
import 'package:zoonl_live/camera_studio/zoonl_face_skin_mask.dart';

void main() {

  group('MediaPipe 478 landmark adapter', () {
    test('maps face oval and protected facial features from real mesh points', () {
      final landmarks = List<ZoonlFacePoint>.generate(
        478,
        (index) => ZoonlFacePoint(index / 1000, index / 2000),
      );
      final face = ZoonlFaceMaskGeometry.fromMediaPipe478(
        landmarks: landmarks,
        confidence: .8,
      );
      expect(face.faceOval, hasLength(36));
      expect(face.protectedRegions, hasLength(8));
      expect(face.protectedRegions[0].first, landmarks[33]);
      expect(face.protectedRegions[4].first, landmarks[61]);
      expect(face.confidence, .8);
    });

    test('rejects incomplete face meshes instead of inventing geometry', () {
      expect(
        () => ZoonlFaceMaskGeometry.fromMediaPipe478(
          landmarks: List<ZoonlFacePoint>.filled(
            100, const ZoonlFacePoint(.5, .5),
          ),
        ),
        throwsArgumentError,
      );
    });
  });

  group('ZoonlFaceSkinMaskBuilder', () {
    const oval = <ZoonlFacePoint>[
      ZoonlFacePoint(.2, .2),
      ZoonlFacePoint(.8, .2),
      ZoonlFacePoint(.9, .5),
      ZoonlFacePoint(.7, .9),
      ZoonlFacePoint(.3, .9),
      ZoonlFacePoint(.1, .5),
    ];

    test('creates a mask only inside tracked face geometry', () {
      final mask = ZoonlFaceSkinMaskBuilder.build(
        width: 10, height: 10,
        faces: const [ZoonlFaceMaskGeometry(faceOval: oval)],
      );
      expect(mask.length, 100);
      expect(mask[5 * 10 + 5], greaterThan(0));
      expect(mask[0], 0);
    });

    test('protects eyes and mouth from skin retouch', () {
      const eye = <ZoonlFacePoint>[
        ZoonlFacePoint(.4, .35), ZoonlFacePoint(.6, .35),
        ZoonlFacePoint(.6, .45), ZoonlFacePoint(.4, .45),
      ];
      final mask = ZoonlFaceSkinMaskBuilder.build(
        width: 100, height: 100,
        faces: const [ZoonlFaceMaskGeometry(
          faceOval: oval, protectedRegions: [eye],
        )],
      );
      expect(mask[40 * 100 + 50], 0);
      expect(mask[65 * 100 + 50], greaterThan(0));
    });

    test('fades mask by tracker confidence and returns empty without faces', () {
      final full = ZoonlFaceSkinMaskBuilder.build(
        width: 10, height: 10,
        faces: const [ZoonlFaceMaskGeometry(faceOval: oval, confidence: 1)],
      );
      final half = ZoonlFaceSkinMaskBuilder.build(
        width: 10, height: 10,
        faces: const [ZoonlFaceMaskGeometry(faceOval: oval, confidence: .5)],
      );
      final index = 5 * 10 + 5;
      expect(half[index], closeTo(full[index] / 2, 1));
      expect(
        ZoonlFaceSkinMaskBuilder.build(width: 10, height: 10, faces: const []),
        everyElement(0),
      );
    });

    test('rejects invalid dimensions and supersampling', () {
      expect(
        () => ZoonlFaceSkinMaskBuilder.build(width: 0, height: 10, faces: const []),
        throwsArgumentError,
      );
      expect(
        () => ZoonlFaceSkinMaskBuilder.build(
          width: 10, height: 10, faces: const [], supersampling: 5,
        ),
        throwsArgumentError,
      );
    });
  });
}
