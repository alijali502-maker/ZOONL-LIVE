import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaRecorder, RecorderAudioChannel;
import 'package:livekit_client/livekit_client.dart'
    show CameraCaptureOptions, CameraPosition, LocalVideoTrack, LocalVideoTrackExt, VideoTrackRenderer, VideoViewFit;
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import 'camera_studio/zoonl_beauty_track_processor.dart';

class ShortVideoStudioScreen extends StatefulWidget {
  const ShortVideoStudioScreen({super.key});

  @override
  State<ShortVideoStudioScreen> createState() => _ShortVideoStudioScreenState();
}

class _ShortVideoStudioScreenState extends State<ShortVideoStudioScreen> {
  final SupabaseClient _db = Supabase.instance.client;
  final TextEditingController _caption = TextEditingController();

  LocalVideoTrack? _camera;
  ZoonlBeautyTrackProcessor? _beauty;
  MediaRecorder? _mediaRecorder;
  VideoPlayerController? _preview;
  String? _recordingPath;
  String? _recordedPath;
  Timer? _recordingTimer;
  int _recordingSeconds = 0;
  bool _cameraLoading = true;
  bool _recording = false;
  bool _uploading = false;
  bool _frontCamera = true;
  String _filter = 'Natural';
  double _filterStrength = 0.65;
  double _beautySmoothing = 0.60;
  double _beautyWhitening = 0.20;
  double _beautyGlow = 0.18;
  String? _error;

  static const List<String> _filters = <String>[
    'Natural', 'Warm', 'Cool', 'Rose', 'Mono',
  ];

  @override
  void initState() {
    super.initState();
    _initializeCamera();
  }

  ZoonlBeautyTrackProcessor _createBeautyProcessor() {
    return ZoonlBeautyTrackProcessor(
      look: _filter,
      intensity: _filterStrength,
      smoothing: _beautySmoothing,
      whitening: _beautyWhitening,
      glow: _beautyGlow,
      brightness: 0,
      warmth: 0,
    );
  }

  Future<void> _applyBeautySettings() async {
    final processor = _beauty;
    if (processor == null) return;
    await processor.update(
      look: _filter,
      intensity: _filterStrength,
      smoothing: _beautySmoothing,
      whitening: _beautyWhitening,
      glow: _beautyGlow,
      brightness: 0,
      warmth: 0,
    );
  }

  Future<void> _initializeCamera() async {
    if (mounted) {
      setState(() {
        _cameraLoading = true;
        _error = null;
      });
    }
    ZoonlBeautyTrackProcessor? nextBeauty;
    LocalVideoTrack? nextTrack;
    try {
      final cameraPermission = await Permission.camera.request();
      final microphonePermission = await Permission.microphone.request();
      if (!cameraPermission.isGranted || !microphonePermission.isGranted) {
        throw StateError('Camera and microphone permissions are required.');
      }

      nextBeauty = _createBeautyProcessor();
      nextTrack = await LocalVideoTrack.createCameraTrack(
        CameraCaptureOptions(
          cameraPosition: _frontCamera ? CameraPosition.front : CameraPosition.back,
          maxFrameRate: 24,
          processor: nextBeauty,
        ),
      );
      if (!mounted) {
        await nextTrack.stop();
        await nextTrack.dispose();
        await nextBeauty.destroy();
        return;
      }
      _camera = nextTrack;
      _beauty = nextBeauty;
      nextTrack = null;
      nextBeauty = null;
    } catch (error) {
      await nextTrack?.stop();
      await nextTrack?.dispose();
      if (nextBeauty != null) await nextBeauty.destroy();
      if (mounted) _error = error.toString();
    } finally {
      if (mounted) setState(() => _cameraLoading = false);
    }
  }

  Future<void> _flipCamera() async {
    final camera = _camera;
    if (camera == null || _recording || _uploading || _cameraLoading) return;
    final nextFront = !_frontCamera;
    try {
      await camera.setCameraPosition(
        nextFront ? CameraPosition.front : CameraPosition.back,
      );
      if (mounted) setState(() => _frontCamera = nextFront);
    } catch (error) {
      _notice('Camera switch failed: $error');
    }
  }

  Future<void> _startRecording() async {
    final camera = _camera;
    if (camera == null || _recording || _uploading) return;
    if (!Platform.isAndroid) {
      _notice('Processed short-video recording is currently enabled on Android.');
      return;
    }
    try {
      await _preview?.pause();
      await _preview?.dispose();
      _preview = null;
      _recordedPath = null;
      _recordingSeconds = 0;

      final path = '${Directory.systemTemp.path}/zoonl_short_${DateTime.now().microsecondsSinceEpoch}.mp4';
      final recorder = MediaRecorder();
      await recorder.start(
        path,
        videoTrack: camera.mediaStreamTrack,
        audioChannel: RecorderAudioChannel.INPUT,
      );
      _mediaRecorder = recorder;
      _recordingPath = path;
      if (mounted) setState(() => _recording = true);

      _recordingTimer?.cancel();
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        setState(() => _recordingSeconds++);
        if (_recordingSeconds >= 60) unawaited(_stopRecording());
      });
    } catch (error) {
      try { await _mediaRecorder?.stop(); } catch (_) {}
      _mediaRecorder = null;
      _recordingPath = null;
      _notice('Recording could not start: $error');
    }
  }

  Future<void> _stopRecording() async {
    if (!_recording) return;
    _recordingTimer?.cancel();
    final recorder = _mediaRecorder;
    final path = _recordingPath;
    _mediaRecorder = null;
    try {
      await recorder?.stop();
      if (path == null) throw StateError('The recording file path is missing.');
      final file = File(path);
      if (!await file.exists() || await file.length() == 0) {
        throw StateError('The recorder did not create a valid MP4.');
      }
      if (!mounted) return;
      _recordedPath = path;
      setState(() => _recording = false);
      final player = VideoPlayerController.file(file);
      await player.initialize();
      await player.setLooping(true);
      if (!mounted) {
        await player.dispose();
        return;
      }
      setState(() => _preview = player);
      await player.play();
    } catch (error) {
      if (mounted) setState(() => _recording = false);
      _notice('Recording could not be saved: $error');
    }
  }

  Future<void> _retake() async {
    await _preview?.pause();
    await _preview?.dispose();
    _preview = null;
    final path = _recordedPath;
    _recordedPath = null;
    if (path != null) {
      try { await File(path).delete(); } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _recordingSeconds = 0;
      });
    }
  }

  Future<void> _uploadVideo() async {
    final path = _recordedPath;
    final userId = _db.auth.currentUser?.id;
    if (path == null || userId == null || _uploading) return;
    if (_recordingSeconds < 1 || _recordingSeconds > 60) {
      _notice('Video must be between 1 and 60 seconds.');
      return;
    }

    setState(() => _uploading = true);
    String? uploadedPath;
    try {
      final localFile = File(path);
      final size = await localFile.length();
      if (size == 0 || size > 100 * 1024 * 1024) {
        throw StateError('Video must be valid and no larger than 100 MB.');
      }

      uploadedPath = '$userId/${DateTime.now().microsecondsSinceEpoch}.mp4';
      await _db.storage.from('zoonl-shorts').upload(
        uploadedPath,
        localFile,
        fileOptions: FileOptions(contentType: 'video/mp4', upsert: false),
      );
      final publicUrl = _db.storage.from('zoonl-shorts').getPublicUrl(uploadedPath);
      final beautyApplied = _beautySmoothing > 0 || _beautyWhitening > 0 || _beautyGlow > 0;
      await _db.from('short_videos').insert({
        'user_id': userId,
        'storage_path': uploadedPath,
        'video_url': publicUrl,
        'caption': _caption.text.trim(),
        'filter_name': _filter,
        'is_filter_baked': _filter != 'Natural' || beautyApplied,
        'duration_seconds': _recordingSeconds,
        'is_public': true,
      });

      if (!mounted) return;
      _notice('Short video uploaded to the public feed.');
      Navigator.of(context).pop(true);
    } catch (error) {
      if (uploadedPath != null) {
        try { await _db.storage.from('zoonl-shorts').remove([uploadedPath]); } catch (_) {}
      }
      _notice('Upload failed: $error');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Widget _cameraSurface(LocalVideoTrack camera) {
    return ClipRect(
      child: SizedBox.expand(
        child: VideoTrackRenderer(
          camera,
          fit: VideoViewFit.cover,
        ),
      ),
    );
  }

  Widget _videoSurface(VideoPlayerController preview) {
    final videoSize = preview.value.size;
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: videoSize.width,
            height: videoSize.height,
            child: VideoPlayer(preview),
          ),
        ),
      ),
    );
  }

  void _notice(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  void dispose() {
    _recordingTimer?.cancel();
    _caption.dispose();
    final recorder = _mediaRecorder;
    if (recorder != null) unawaited(recorder.stop().then<void>((_) {}));
    final camera = _camera;
    final beauty = _beauty;
    if (camera != null || beauty != null) {
      unawaited(() async {
        try { await camera?.stop(); } catch (_) {}
        try { await camera?.dispose(); } catch (_) {}
        try { await beauty?.destroy(); } catch (_) {}
      }());
    }
    final preview = _preview;
    if (preview != null) unawaited(preview.dispose());
    final path = _recordedPath;
    if (path != null) unawaited(File(path).delete().then<void>((_) {}).catchError((_) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final preview = _preview;
    final mediaReady = (preview != null && preview.value.isInitialized) || camera != null;
    final size = MediaQuery.of(context).size;

    return Scaffold(
      backgroundColor: const Color(0xFF06141F),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'SHORT VIDEO STUDIO',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: .8),
        ),
        actions: [
          IconButton.filledTonal(
            tooltip: 'Switch camera',
            onPressed: _recording || _uploading || _cameraLoading || camera == null ? null : _flipCamera,
            icon: const Icon(Icons.flip_camera_android),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_cameraLoading)
            const Center(child: CircularProgressIndicator())
          else if (preview != null && preview.value.isInitialized)
            _videoSurface(preview)
          else if (camera != null)
            _cameraSurface(camera)
          else
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.no_photography, color: Color(0xFF18D6C3), size: 48),
                  Text(_error ?? 'Camera unavailable', style: const TextStyle(color: Colors.white70)),
                  TextButton(onPressed: _initializeCamera, child: const Text('Retry camera')),
                ],
              ),
            ),
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x88000000), Colors.transparent, Color(0xF0000000)],
                    stops: [0, .42, 1],
                  ),
                ),
              ),
            ),
          ),
          if (_recording)
            Positioned(
              top: MediaQuery.of(context).padding.top + 62,
              left: 16,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(color: Colors.redAccent, borderRadius: BorderRadius.circular(20)),
                child: Text('● REC  $_recordingSeconds s', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
              ),
            ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 10,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: size.height * .50),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Container(
                  color: const Color(0xE6101420),
                  padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text('BEAUTY & LOOKS', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11, letterSpacing: .8)),
                            const Spacer(),
                            Text(_filter, style: const TextStyle(color: Color(0xFF18D6C3), fontSize: 10, fontWeight: FontWeight.w800)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 54,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _filters.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 9),
                            itemBuilder: (context, index) {
                              final filter = _filters[index];
                              final selected = _filter == filter;
                              final swatch = switch (filter) {
                                'Warm' => const Color(0xFFFFA45C),
                                'Cool' => const Color(0xFF70BFFF),
                                'Rose' => const Color(0xFFFF78B7),
                                'Mono' => const Color(0xFFB9C0CC),
                                _ => const Color(0xFF18D6C3),
                              };
                              return InkWell(
                                borderRadius: BorderRadius.circular(15),
                                onTap: _recording || _uploading ? null : () async {
                                  setState(() => _filter = filter);
                                  try { await _applyBeautySettings(); } catch (error) { _notice('Look update failed: $error'); }
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  width: 68,
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  decoration: BoxDecoration(
                                    color: selected ? const Color(0xFF3A2B43) : const Color(0xFF202638),
                                    borderRadius: BorderRadius.circular(15),
                                    border: Border.all(color: selected ? const Color(0xFF18D6C3) : Colors.white12, width: selected ? 1.6 : 1),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Container(
                                        width: 23,
                                        height: 23,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          gradient: RadialGradient(colors: [swatch, swatch.withOpacity(.28)]),
                                        ),
                                        child: selected ? const Icon(Icons.check, size: 14, color: Colors.black) : null,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(filter, maxLines: 1, overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: selected ? const Color(0xFF18D6C3) : Colors.white70, fontSize: 9, fontWeight: FontWeight.w800)),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        _beautySlider('Look intensity', _filterStrength, (v) async {
                          setState(() => _filterStrength = v);
                          await _applyBeautySettings();
                        }),
                        _beautySlider('Skin smoothing', _beautySmoothing, (v) async {
                          setState(() => _beautySmoothing = v);
                          await _applyBeautySettings();
                        }),
                        _beautySlider('Skin brightening', _beautyWhitening, (v) async {
                          setState(() => _beautyWhitening = v);
                          await _applyBeautySettings();
                        }),
                        _beautySlider('Soft glow', _beautyGlow, (v) async {
                          setState(() => _beautyGlow = v);
                          await _applyBeautySettings();
                        }),
                        TextField(
                          controller: _caption,
                          maxLength: 180,
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            labelText: 'Caption',
                            labelStyle: const TextStyle(color: Colors.white70, fontSize: 11),
                            counterText: '',
                            isDense: true,
                            filled: true,
                            fillColor: const Color(0xFF202638),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          ),
                        ),
                        Text('Duration: $_recordingSeconds / 60 sec', style: const TextStyle(color: Color(0xFF18D6C3), fontSize: 10)),
                        const SizedBox(height: 7),
                        if (_recording)
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _stopRecording,
                              icon: const Icon(Icons.stop_circle),
                              label: const Text('STOP RECORDING'),
                              style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                            ),
                          )
                        else if (preview == null)
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _cameraLoading || _uploading || !mediaReady ? null : _startRecording,
                              icon: const Icon(Icons.fiber_manual_record),
                              label: const Text('RECORD SHORT'),
                            ),
                          )
                        else ...[
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _uploading ? null : _uploadVideo,
                              icon: const Icon(Icons.cloud_upload),
                              label: Text(_uploading ? 'PUBLISHING…' : 'PUBLISH SHORT'),
                            ),
                          ),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: _uploading ? null : _retake,
                              icon: const Icon(Icons.refresh),
                              label: const Text('RETAKE'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _beautySlider(String label, double value, ValueChanged<double> onChanged) {
    return Row(
      children: [
        SizedBox(width: 112, child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10))),
        Expanded(
          child: Slider(
            value: value,
            min: 0,
            max: 1,
            onChanged: _recording || _uploading ? null : onChanged,
          ),
        ),
        SizedBox(
          width: 34,
          child: Text('${(value * 100).round()}%', textAlign: TextAlign.end,
            style: const TextStyle(color: Colors.white, fontSize: 10)),
        ),
      ],
    );
  }
}
