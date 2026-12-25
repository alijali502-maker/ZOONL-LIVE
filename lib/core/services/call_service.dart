import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';

import '../../camera_studio/zoonl_beauty_track_processor.dart';

class CallService {
  Room? _room;
  LocalVideoTrack? _cameraTrack;
  ZoonlBeautyTrackProcessor? _beautyProcessor;
  bool _isConnecting = false;

  Room? get room => _room;
  LocalVideoTrack? get cameraTrack => _cameraTrack;
  bool get isConnected => _room != null;
  bool get isConnecting => _isConnecting;

  Future<Room> joinCall({
    required String serverUrl,
    required String participantToken,
    bool video = true,
  }) async {
    if (_isConnecting) {
      throw StateError('A call connection is already in progress.');
    }
    if (serverUrl.trim().isEmpty || participantToken.trim().isEmpty) {
      throw ArgumentError('Server URL and participant token are required.');
    }
    if (_room != null) await leaveCall();

    _isConnecting = true;
    final newRoom = Room();
    LocalVideoTrack? nextCameraTrack;
    ZoonlBeautyTrackProcessor? nextProcessor;
    try {
      await newRoom.connect(
        serverUrl.trim(),
        participantToken.trim(),
        roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true),
      );
      final participant = newRoom.localParticipant;
      if (participant == null) {
        throw StateError('The local participant is not ready.');
      }
      await participant.setMicrophoneEnabled(true);

      if (video) {
        try {
          nextProcessor = ZoonlBeautyTrackProcessor(
            look: 'clean_glow',
            intensity: 0.65,
            smoothing: 0.42,
            whitening: 0.20,
            glow: 0.16,
            warmth: 0.02,
          );
          nextCameraTrack = await LocalVideoTrack.createCameraTrack(
            CameraCaptureOptions(
              cameraPosition: CameraPosition.front,
              maxFrameRate: 24,
              processor: nextProcessor,
            ),
          );
          if (!nextProcessor.hasActiveProcessedTrack) {
            throw StateError(nextProcessor.diagnostic ?? 'Beauty processor did not attach.');
          }
        } catch (beautyError) {
          debugPrint('ZOONL_CALL_BEAUTY_FALLBACK: $beautyError');
          try { await nextCameraTrack?.stop(); } catch (_) {}
          try { nextCameraTrack?.dispose(); } catch (_) {}
          nextCameraTrack = null;
          try { await nextProcessor?.dispose(); } catch (_) {}
          nextProcessor = null;
          // An optional effects failure must not cancel a working video call.
          nextCameraTrack = await LocalVideoTrack.createCameraTrack(
            const CameraCaptureOptions(
              cameraPosition: CameraPosition.front,
              maxFrameRate: 24,
            ),
          );
        }
        final cameraTrack = nextCameraTrack;
        if (cameraTrack == null) {
          throw StateError('Video camera track could not be created.');
        }
        await participant.publishVideoTrack(cameraTrack);
        _cameraTrack = cameraTrack;
        _beautyProcessor = nextProcessor;
      }

      _room = newRoom;
      return newRoom;
    } catch (_) {
      try {
        if (nextCameraTrack != null) {
          await nextCameraTrack.stop();
          nextCameraTrack.dispose();
        }
      } catch (_) {}
      try {
        await nextProcessor?.dispose();
      } catch (_) {}
      try {
        await newRoom.disconnect();
        await newRoom.dispose();
      } catch (_) {}
      rethrow;
    } finally {
      _isConnecting = false;
    }
  }

  Future<void> toggleMicrophone(bool enabled) async {
    final currentRoom = _room;
    if (currentRoom == null) {
      throw StateError('You are not connected to a call.');
    }
    await currentRoom.localParticipant?.setMicrophoneEnabled(enabled);
  }

  Future<void> toggleCamera(bool enabled) async {
    final currentRoom = _room;
    final track = _cameraTrack;
    if (currentRoom == null || track == null) {
      throw StateError('The processed call camera is not available.');
    }
    if (enabled) {
      await track.unmute();
    } else {
      await track.mute();
    }
  }

  Future<void> leaveCall() async {
    final currentRoom = _room;
    final track = _cameraTrack;
    final processor = _beautyProcessor;
    _room = null;
    _cameraTrack = null;
    _beautyProcessor = null;

    if (track != null) {
      try {
        await track.stop();
      } catch (_) {}
      try {
        track.dispose();
      } catch (_) {}
    }
    try {
      await processor?.dispose();
    } catch (_) {}
    if (currentRoom != null) {
      await currentRoom.disconnect();
      await currentRoom.dispose();
    }
  }

  Future<void> dispose() async {
    await leaveCall();
  }
}
