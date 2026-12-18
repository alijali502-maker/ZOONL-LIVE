
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:file_picker/file_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:native_video_editor/native_video_editor.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import '../core/backend.dart';
import '../camera_studio/zoonl_beauty_engine.dart';
import '../public_user_profile_screen.dart';
import '../private_inbox_screen.dart';
import 'live_screen.dart';

class ShortVideoScreen extends StatefulWidget {
  const ShortVideoScreen({super.key, this.followingOnly = false, this.onExitFullScreen, this.startInStudio = false});
  final bool followingOnly;
  final VoidCallback? onExitFullScreen;
  final bool startInStudio;

  @override
  State<ShortVideoScreen> createState() => _ShortVideoScreenState();
}

class _ShortVideoScreenState extends State<ShortVideoScreen> {
  static const Color _ink = Color(0xFF160F25);
  static const Color _panel = Color(0xFF281B3C);
  static const Color _gold = Color(0xFFFFD58A);
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _caption = TextEditingController();
  final PageController _feedPager = PageController();
  final AudioPlayer _musicPlayer = AudioPlayer();

  bool _beautyEnabled = false;
  bool _cameraMounted = false;
  CameraController? _cameraController;
  bool _cameraPreviewReady = false;
  bool _switchingCamera = false;
  VideoPlayerController? _editorPlayer;
  Timer? _recordTimer;
  Timer? _countdownTimer;
  Stopwatch? _recordWatch;
  String? _recordingPath;
  String? _musicPath;
  String? _musicName;
  double _trimStart = 0;
  double _trimEnd = 60;
  double _speed = 1;
  double _exportProgress = 0;
  int _preparedDurationSeconds = 0;

  bool _cameraLoading = false;
  bool _recording = false;
  bool _countingDown = false;
  bool _stoppingRecording = false;
  bool _uploading = false;
  bool _feedLoading = true;
  String? _feedError;
  bool _frontCamera = true;
  bool _showEditor = false;
  bool _isPhoto = false;
  bool _recordedWithBeauty = false;
  bool _recordingUsedBeauty = false;
  String? _beautyError;
  String _selectedFilter = 'Original';
  ZoonlBeautySettings _shortBeautySettings = const ZoonlBeautySettings();
  String? _mediaPath;
  Uint8List? _photoBytes;
  int _recordSeconds = 0;
  int _countdownValue = 3;
  int _maxRecordingSeconds = 60;
  int _activeFeedIndex = 0;
  int _tab = 1;
  double _smoothing = .42;
  double _whitening = .20;
  double _glow = .16;
  double _teethWhitening = 0;
  double _faceSlim = 0;
  int _makeupPreset = 0;
  List<Map<String, dynamic>> _feed = <Map<String, dynamic>>[];
  final Set<String> _followingIds = <String>{};

  SupabaseClient get _db => Backend.client;
  String? get _userId => _db.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    if (widget.startInStudio) {
      _tab = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openCamera());
      });
    }
    unawaited(_loadFeed());
  }

  @override
  void dispose() {
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    _recordTimer?.cancel();
    _countdownTimer?.cancel();
    _caption.dispose();
    _feedPager.dispose();
    _editorPlayer?.dispose();
    unawaited(_musicPlayer.dispose());
    _cameraController?.dispose();
    super.dispose();
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(value),
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF39254F),
    ));
  }

  Future<void> _openCamera() async {
    if (_cameraLoading || _cameraMounted || !mounted || _showEditor || _tab != 0) return;
    setState(() { _cameraLoading = true; _cameraPreviewReady = false; _beautyError = null; });
    try {
      final permission = await Permission.camera.request();
      if (!permission.isGranted) throw StateError('Camera permission is required.');
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw StateError('No camera is available on this device.');
      final preferred = cameras.where((c) => c.lensDirection ==
          (_frontCamera ? CameraLensDirection.front : CameraLensDirection.back));
      final controller = CameraController(preferred.isNotEmpty ? preferred.first : cameras.first,
          ResolutionPreset.high, enableAudio: true);
      await controller.initialize();
      if (!mounted) { await controller.dispose(); return; }
      _cameraController = controller;
      setState(() { _cameraMounted = true; _cameraPreviewReady = true; _cameraLoading = false;
        _beautyError = 'ZOONL camera is active. Face beauty and AR processing are not active yet.'; });
    } catch (error) {
      _beautyError = error.toString(); _message('Camera could not start: $error');
      if (mounted) setState(() => _cameraLoading = false);
    }
  }

  Future<void> _disposeCamera() async {
    _countdownTimer?.cancel(); _countdownTimer = null; _countingDown = false;
    final controller = _cameraController; _cameraController = null;
    _cameraMounted = false; _cameraPreviewReady = false;
    if (controller != null) {
      try { if (controller.value.isRecordingVideo) await controller.stopVideoRecording(); } catch (_) {}
      try { await controller.dispose(); } catch (_) {}
    }
    if (mounted) setState(() { _cameraLoading = false; _recording = false; _stoppingRecording = false; });
  }

  Future<void> _flipCamera() async {
    if (!_cameraPreviewReady || _recording || _switchingCamera) return;
    setState(() => _switchingCamera = true);
    try {
      final cameras = await availableCameras();
      final direction = _frontCamera ? CameraLensDirection.back : CameraLensDirection.front;
      final matches = cameras.where((c) => c.lensDirection == direction);
      if (matches.isEmpty) throw StateError('The requested camera is unavailable.');
      final old = _cameraController; _cameraController = null; await old?.dispose();
      final next = CameraController(matches.first, ResolutionPreset.high, enableAudio: true);
      await next.initialize();
      if (!mounted) { await next.dispose(); return; }
      _cameraController = next; setState(() => _frontCamera = !_frontCamera);
    } catch (error) {
      _message('Camera switch failed: $error');
      if (_cameraController == null && mounted) setState(() { _cameraMounted = false; _cameraPreviewReady = false; });
    } finally { if (mounted) setState(() => _switchingCamera = false); }
  }

  Future<void> _applyBeauty({double? smoothing, double? whitening, double? glow,
      double? teethWhitening, double? faceSlim}) async {
    if (!mounted) return;
    setState(() {
      if (smoothing != null) _smoothing = smoothing.clamp(0.0, 1.0).toDouble();
      if (whitening != null) _whitening = whitening.clamp(0.0, 1.0).toDouble();
      if (glow != null) _glow = glow.clamp(0.0, 1.0).toDouble();
      if (teethWhitening != null) _teethWhitening = teethWhitening.clamp(0.0, 1.0).toDouble();
      if (faceSlim != null) _faceSlim = faceSlim.clamp(-1.0, 1.0).toDouble();
    });
    _message('Beauty values saved. Color grading is applied during Short export.');
  }

  Future<void> _applyMakeupLook(int look) async {
    if (look < 1 || look > 3) return;
    setState(() => _makeupPreset = look);
    _message('Makeup preset selected. Face-anchored rendering is not active yet.');
  }

  Future<void> _openRealEffects() async {
    if (!_cameraPreviewReady && !_showEditor) {
      _message('Open the camera or Short editor first.');
      return;
    }
    var draft = _shortBeautySettings;
    var selectedId = _beautyEnabled ? draft.filterId : 'natural';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF21172E),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, updateSheet) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18, 18, 18, MediaQuery.of(sheetContext).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('ZOONL SHORT COLOR ENGINE',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: .7)),
                  const SizedBox(height: 6),
                  const Text(
                    'Choose a look and tune its color recipe. These controls are baked into the exported Short. They do not alter the live camera preview.',
                    style: TextStyle(color: Colors.white70, fontSize: 11, height: 1.4),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      ChoiceChip(
                        label: const Text('Original'),
                        selected: !_beautyEnabled && selectedId == 'natural',
                        onSelected: (_) => updateSheet(() {
                          selectedId = 'natural';
                          draft = const ZoonlBeautySettings();
                        }),
                      ),
                      for (final look in ZoonlBeautyLooks.all)
                        ChoiceChip(
                          label: Text(look.name),
                          selected: selectedId == look.id,
                          onSelected: (_) => updateSheet(() {
                            selectedId = look.id;
                            draft = draft.copyWith(
                              filterId: look.id,
                              filterIntensity: 1,
                              saturation: 1,
                              contrast: 1,
                              warmth: 0,
                              brightness: 0,
                              tint: 0,
                            );
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _exportSlider('Filter strength', draft.filterIntensity, 0, 1,
                    (v) => updateSheet(() => draft = draft.copyWith(filterIntensity: v))),
                  _exportSlider('Saturation', draft.saturation, 0, 2,
                    (v) => updateSheet(() => draft = draft.copyWith(saturation: v))),
                  _exportSlider('Contrast', draft.contrast, 0, 2,
                    (v) => updateSheet(() => draft = draft.copyWith(contrast: v))),
                  _exportSlider('Warmth', draft.warmth, -1, 1,
                    (v) => updateSheet(() => draft = draft.copyWith(warmth: v))),
                  _exportSlider('Brightness', draft.brightness, -.5, .5,
                    (v) => updateSheet(() => draft = draft.copyWith(brightness: v))),
                  _exportSlider('Tint', draft.tint, -1, 1,
                    (v) => updateSheet(() => draft = draft.copyWith(tint: v))),
                  _exportSlider('Whitening', draft.whitening, 0, 1,
                    (v) => updateSheet(() => draft = draft.copyWith(whitening: v))),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: OutlinedButton(
                      onPressed: () {
                        setState(() {
                          _beautyEnabled = false;
                          _selectedFilter = 'Original';
                          _shortBeautySettings = const ZoonlBeautySettings();
                        });
                        Navigator.pop(sheetContext);
                      },
                      child: const Text('ORIGINAL'),
                    )),
                    const SizedBox(width: 10),
                    Expanded(child: FilledButton(
                      onPressed: () {
                        final look = ZoonlBeautyLooks.byId(selectedId);
                        setState(() {
                          _shortBeautySettings = draft.copyWith(filterId: selectedId);
                          _selectedFilter = look.name;
                          _beautyEnabled = true;
                        });
                        Navigator.pop(sheetContext);
                        _message('ZOONL color recipe saved for Short export.');
                      },
                      child: const Text('APPLY TO SHORT'),
                    )),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _exportSlider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) {
    final safe = value.clamp(min, max).toDouble();
    return Row(children: [
      SizedBox(width: 94, child: Text(label,
        style: const TextStyle(color: Colors.white70, fontSize: 10))),
      Expanded(child: Slider(
        value: safe, min: min, max: max, onChanged: _recording ? null : onChanged,
        activeColor: const Color(0xFFCE9BFF), inactiveColor: Colors.white12,
      )),
      SizedBox(width: 42, child: Text(safe.toStringAsFixed(2),
        textAlign: TextAlign.end,
        style: const TextStyle(color: _gold, fontSize: 9, fontWeight: FontWeight.w800))),
    ]);
  }


  Widget _beautySlider(String label, double value, ValueChanged<double> onChanged) {
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Row(children: [
        SizedBox(width: 112, child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10))),
        Expanded(child: Slider(value: value.clamp(0.0, 1.0).toDouble(), onChanged: _recording ? null : onChanged,
          activeColor: const Color(0xFFCE9BFF), inactiveColor: Colors.white12)),
        SizedBox(width: 34, child: Text('${(value * 100).round()}%', textAlign: TextAlign.end,
          style: const TextStyle(color: _gold, fontSize: 10, fontWeight: FontWeight.w800))),
      ]),
    );
  }

  Widget _buildStudio() {
    return LayoutBuilder(builder: (context, constraints) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xFF090812)),
          if (_cameraMounted && _cameraController != null && _cameraController!.value.isInitialized)
            RepaintBoundary(child: CameraPreview(_cameraController!))
          else
            const DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF50366F), Color(0xFF1A1429), Color(0xFF33244D)],
              )),
              child: Center(child: Icon(Icons.camera_alt_rounded, color: Colors.white54, size: 58)),
            ),
          if (_cameraLoading)
            const Center(child: CircularProgressIndicator(color: Color(0xFF8DE7E0))),
          if (!_cameraMounted && !_cameraLoading)
            Center(child: FilledButton.icon(
              onPressed: _openCamera,
              icon: const Icon(Icons.camera_alt_rounded),
              label: const Text('START CAMERA'),
            )),
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 12,
            right: 12,
            child: Row(children: [
              IconButton.filledTonal(
                onPressed: () async {
                  if (_recording) await _stopRecording();
                  await _disposeCamera();
                  if (mounted) setState(() => _tab = 1);
                  await _loadFeed();
                },
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: 'For You',
              ),
              const SizedBox(width: 8),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('RECORD SHORT', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: .8)),
                Text(_recording ? 'Recording  •  ${_time(_recordSeconds)} / ${_time(_maxRecordingSeconds)}' : (_countingDown ? 'Get ready…' : 'Full-screen camera studio'),
                  style: const TextStyle(color: Colors.white70, fontSize: 11)),
              ])),
              IconButton.filledTonal(
                onPressed: (_recording || _countingDown || _switchingCamera || !_cameraPreviewReady) ? null : _flipCamera,
                icon: _switchingCamera
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.flip_camera_android_rounded),
                tooltip: 'Flip camera',
              ),
            ]),
          ),
          if (_countingDown)
            Center(child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 22),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(24), border: Border.all(color: const Color(0xFF8DE7E0), width: 2)),
              child: Text('$_countdownValue', style: const TextStyle(color: Colors.white, fontSize: 64, fontWeight: FontWeight.w900)),
            )),
          if (_recording)
            const Positioned.fill(child: IgnorePointer(child: DecoratedBox(
              decoration: BoxDecoration(border: Border.fromBorderSide(BorderSide(color: Color(0xFFFF5C7A), width: 3))),
            ))),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: constraints.maxHeight * .66),
              child: SingleChildScrollView(
                child: Container(
              padding: EdgeInsets.fromLTRB(14, 18, 14, MediaQuery.of(context).padding.bottom + 16),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00100B19), Color(0xE6100B19), Color(0xF5100B19)],
                ),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Expanded(child: Text('CLIP LENGTH', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .8))),
                  for (final seconds in <int>[15, 30, 60])
                    Padding(padding: const EdgeInsets.only(left: 6), child: _pill('${seconds}s', active: _maxRecordingSeconds == seconds,
                      onTap: (_recording || _countingDown || _stoppingRecording) ? null : () => setState(() => _maxRecordingSeconds = seconds))),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    onPressed: (_recording || _countingDown) ? null : _openRealEffects,
                    icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: const Text('FILTER LIBRARY'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFFFFD58A))),
                  )),
                  const SizedBox(width: 7),
                  Expanded(child: OutlinedButton.icon(
                    onPressed: (_recording || _countingDown) ? null : _pickVideo,
                    icon: const Icon(Icons.video_library_rounded, size: 18),
                    label: const Text('VIDEO'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38)),
                  )),
                ]),
                const SizedBox(height: 7),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    onPressed: (_recording || _countingDown) ? null : _pickPhoto,
                    icon: const Icon(Icons.photo_library_rounded, size: 18),
                    label: const Text('GALLERY'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38)),
                  )),
                  const SizedBox(width: 7),
                  Expanded(child: OutlinedButton.icon(
                    onPressed: !_cameraPreviewReady || _recording || _countingDown
                        ? null : _capturePhotoWithEffects,
                    icon: const Icon(Icons.camera_alt_rounded, size: 18),
                    label: const Text('SNAP PHOTO'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38)),
                  )),
                ]),
                const SizedBox(height: 9),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: !_cameraPreviewReady || _recording || _countingDown ? null : _openRealEffects,
                    icon: const Icon(Icons.face_retouching_natural_rounded),
                    label: const Text('ZOONL BEAUTY • COLOR FILTERS'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF7658D6),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                    ),
                  ),
                ),
                if (_cameraMounted && _beautyError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      _beautyError ?? 'Native Beauty engine is not active. Face effects are unavailable.',
                      style: const TextStyle(color: Color(0xFFFFB8C5), fontSize: 10),
                    ),
                  ),
                const SizedBox(height: 10),
                Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    SizedBox.square(
                      dimension: 78,
                      child: FilledButton(
                        onPressed: !_cameraPreviewReady || _cameraLoading || _stoppingRecording || _countingDown
                            ? null : (_recording ? _stopRecording : _startRecording),
                        style: FilledButton.styleFrom(
                          padding: EdgeInsets.zero,
                          backgroundColor: _recording ? const Color(0xFFE44F73) : const Color(0xFF7658D6),
                          foregroundColor: Colors.white,
                          shape: const CircleBorder(
                            side: BorderSide(color: Color(0xFFFFD58A), width: 3),
                          ),
                        ),
                        child: _stoppingRecording
                            ? const SizedBox.square(dimension: 25,
                                child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                            : Icon(_recording ? Icons.stop_rounded : Icons.fiber_manual_record_rounded,
                                size: 38),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _stoppingRecording ? 'SAVING RECORDING…'
                          : (_recording ? 'STOP • ${_time(_recordSeconds)} / ${_time(_maxRecordingSeconds)}'
                              : (_countingDown ? 'GET READY…' : 'RECORD SHORT VIDEO')),
                      style: const TextStyle(color: Colors.white,
                        fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .4),
                    ),
                  ]),
                ),
              ]),
                ),
              ),
            ),
          ),
        ],
      );
    });
  }

  Widget _buildEditor() {
    final player = _editorPlayer;
    return ListView(padding: const EdgeInsets.all(14), children: [
      Row(children: [
        IconButton(onPressed: () async {
          await player?.pause();
          await _musicPlayer.stop();
          await player?.dispose();
          if (mounted) setState(() {
            _editorPlayer = null; _showEditor = false; _mediaPath = null; _photoBytes = null;
            _musicPath = null; _musicName = null;
          });
          if (_tab == 0) unawaited(_openCamera());
        }, icon: const Icon(Icons.arrow_back, color: Colors.white)),
        const Expanded(child: Text('EDIT YOUR SHORT', style: TextStyle(color: _gold, fontWeight: FontWeight.w900, letterSpacing: .8))),
        _pill(_isPhoto ? 'PHOTO' : 'VIDEO', active: true),
      ]),
      const SizedBox(height: 10),
      Container(height: 420, clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _gold.withOpacity(.55))),
        child: _isPhoto && _photoBytes != null
            ? Image.memory(_photoBytes!, fit: BoxFit.contain)
            : player != null && player.value.isInitialized
                ? AspectRatio(aspectRatio: player.value.aspectRatio, child: VideoPlayer(player))
                : const Center(child: CircularProgressIndicator(color: _gold))),
      if (!_isPhoto && player != null && player.value.isInitialized) ...[
        const SizedBox(height: 10),
        Row(children: [
          const Text('Speed', style: TextStyle(color: Colors.white70, fontSize: 11)),
          const Spacer(),
          for (final speed in <double>[.5, .75, 1, 1.5, 2])
            Padding(
              padding: const EdgeInsets.only(left: 5),
              child: _pill('${speed}×', active: _speed == speed, onTap: () async {
                final sourceDuration = player.value.duration.inMilliseconds / 1000.0;
                final maxSource = math.min(sourceDuration, 60 * speed).toDouble();
                setState(() {
                  _speed = speed;
                  if (_trimStart >= maxSource - 1) _trimStart = 0;
                  if (_trimEnd > maxSource) _trimEnd = maxSource;
                  if (_trimEnd - _trimStart < 1) _trimEnd = math.min(maxSource, _trimStart + 1).toDouble();
                });
                await player.setPlaybackSpeed(speed);
              }),
            ),
        ]),
        const SizedBox(height: 6),
        Text('Trim  ${_time(_trimStart.round())}  to  ${_time(_trimEnd.round())}',
          style: const TextStyle(color: Colors.white70, fontSize: 11)),
        RangeSlider(
          min: 0,
          max: math.min(
            player.value.duration.inMilliseconds / 1000.0,
            60 * _speed,
          ).toDouble(),
          values: RangeValues(
            _trimStart.clamp(0.0, math.min(
              player.value.duration.inMilliseconds / 1000.0,
              60 * _speed,
            ).toDouble() - 1).toDouble(),
            _trimEnd.clamp(1.0, math.min(
              player.value.duration.inMilliseconds / 1000.0,
              60 * _speed,
            ).toDouble()).toDouble(),
          ),
          onChanged: (range) {
            if (range.end - range.start < 1) return;
            setState(() { _trimStart = range.start; _trimEnd = range.end; });
            player.seekTo(Duration(milliseconds: (range.start * 1000).round()));
          },
        ),
        Text('Export duration: ${((_trimEnd - _trimStart) / _speed).round()} sec',
          style: const TextStyle(color: Colors.white38, fontSize: 10)),
      ],
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white12)),
        child: Row(children: [
          const Icon(Icons.music_note_rounded, color: _gold, size: 22),
          const SizedBox(width: 9),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_musicName ?? 'Add your own music',
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
            const Text('Choose audio you own or are licensed to use.',
              style: TextStyle(color: Colors.white54, fontSize: 9)),
          ])),
          if (_musicPath != null) ...[
            IconButton(onPressed: () async {
              if (_musicPlayer.playing) { await _musicPlayer.pause(); }
              else { await _musicPlayer.play(); }
              if (mounted) setState(() {});
            }, icon: Icon(_musicPlayer.playing ? Icons.pause_circle : Icons.play_circle,
              color: Colors.white, size: 27)),
            IconButton(onPressed: _removeMusic,
              icon: const Icon(Icons.close, color: Colors.white70)),
          ],
          TextButton(onPressed: _uploading ? null : _pickMusic,
            child: const Text('ADD MUSIC')),
        ]),
      ),
      const SizedBox(height: 12),
      TextField(controller: _caption, maxLength: 180,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(labelText: 'Caption',
          labelStyle: const TextStyle(color: Colors.white70),
          hintText: 'Write something about your Short…',
          hintStyle: const TextStyle(color: Colors.white38),
          filled: true, fillColor: _panel,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)))),
      const SizedBox(height: 8),
      if (_uploading) ...[
        const SizedBox(height: 10),
        LinearProgressIndicator(value: _exportProgress == 0 ? null : _exportProgress,
          color: const Color(0xFFCE9BFF), backgroundColor: Colors.white12),
        const SizedBox(height: 6),
        Text('Preparing media  ${(_exportProgress * 100).round()}%',
          style: const TextStyle(color: Colors.white54, fontSize: 10)),
      ],
      _actionButton(icon: Icons.cloud_upload_rounded,
        label: _uploading ? 'PREPARING / UPLOADING…' : 'PUBLISH SHORT',
        color: const Color(0xFF8E61D8), onTap: _uploading ? null : _publishMedia, height: 54),
      const SizedBox(height: 8),
      const Text('Publish only media you own or have permission to share. Use audio you created or are licensed to use.',
        style: TextStyle(color: Colors.white38, fontSize: 10, height: 1.4)),
    ]);
  }

  Future<void> _openCreateOptions() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _panel,
      isScrollControlled: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white30,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Create a Short',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.videocam_rounded, color: Color(0xFF8DE7E0)),
                title: const Text('Record a video', style: TextStyle(color: Colors.white)),
                subtitle: const Text('Open the camera from the Shorts feed', style: TextStyle(color: Colors.white60)),
                onTap: () {
                  Navigator.pop(sheetContext);
                  if (!mounted) return;
                  setState(() => _tab = 0);
                  unawaited(_openCamera());
                },
              ),
              ListTile(
                leading: const Icon(Icons.video_library_rounded, color: Color(0xFF8DE7E0)),
                title: const Text('Upload a video', style: TextStyle(color: Colors.white)),
                subtitle: const Text('Choose a video from your phone', style: TextStyle(color: Colors.white60)),
                onTap: () {
                  Navigator.pop(sheetContext);
                  if (mounted) unawaited(_pickVideo());
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_rounded, color: Color(0xFF8DE7E0)),
                title: const Text('Upload a photo', style: TextStyle(color: Colors.white)),
                subtitle: const Text('Choose a photo from your phone', style: TextStyle(color: Colors.white60)),
                onTap: () {
                  Navigator.pop(sheetContext);
                  if (mounted) unawaited(_pickPhoto());
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFeed() {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_feedLoading)
          const Center(child: CircularProgressIndicator(color: Color(0xFF8DE7E0)))
        else if (_feedError != null)
          Center(child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.cloud_off_rounded, color: Color(0xFFFFD58A), size: 48),
              const SizedBox(height: 12),
              const Text('Short Video could not load', textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              Text(_feedError!, textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 11)),
              const SizedBox(height: 14),
              FilledButton.icon(onPressed: () => unawaited(_loadFeed()),
                icon: const Icon(Icons.refresh_rounded), label: const Text('RETRY')),
            ]),
          ))
        else if (_feed.isEmpty)
          Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.video_library_outlined, color: Color(0xFF8DE7E0), size: 54),
            const SizedBox(height: 12),
            const Text('No Shorts yet', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            const Text('Create the first Short.', style: TextStyle(color: Colors.white70, fontSize: 11)),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _openCreateOptions,
              icon: const Icon(Icons.add),
              label: const Text('CREATE SHORT'),
            ),
          ]))
        else
          PageView.builder(
            controller: _feedPager,
            scrollDirection: Axis.vertical,
            itemCount: _feed.length,
            onPageChanged: (index) => setState(() => _activeFeedIndex = index),
            itemBuilder: (context, index) {
              final video = _feed[index];
              return _ShortFeedTile(
                key: ValueKey(video['id']),
                video: video,
                active: index == _activeFeedIndex,
                canDelete: video['user_id']?.toString() == _userId,
                onLike: () => _toggleLike(video),
                onComments: () => _openComments(video),
                onShare: () async {
                  await Clipboard.setData(
                    ClipboardData(text: video['video_url'].toString()),
                  );
                  _message('Short link copied.');
                },
                onDelete: () => _deleteVideo(video),
                onOpenProfile: () => _openCreatorProfile(video),
                onFollow: () => _toggleCreatorFollow(video),
                onMessage: () => _openCreatorMessage(video),
                onOpenLive: () => _openCreatorLive(video),
              );
            },
          ),
        if (widget.onExitFullScreen != null)
          Positioned(
            left: 12,
            top: 12,
            child: SafeArea(
              bottom: false,
              child: IconButton.filledTonal(
                tooltip: 'Back to Home',
                onPressed: widget.onExitFullScreen,
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xAA21152F),
                  foregroundColor: Colors.white,
                ),
              ),
            ),
          ),
        // Creation is launched from the app's primary create control.
        // Do not cover the full-screen video with a second floating button.
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _ink,
      body: _showEditor
          ? SafeArea(child: _buildEditor())
          : (_tab == 0 ? _buildStudio() : _buildFeed()),
    );
  }
}


class _EffectsCategoryPill extends StatelessWidget {
  const _EffectsCategoryPill({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
    decoration: BoxDecoration(
      color: const Color(0x442D2442),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: Colors.white24),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: const Color(0xFFFFD58A), size: 13),
      const SizedBox(width: 5),
      Text(label, style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w800)),
    ]),
  );
}

class _ShortFeedTile extends StatefulWidget {
  const _ShortFeedTile({
    super.key,
    required this.video,
    required this.active,
    required this.canDelete,
    required this.onLike,
    required this.onComments,
    required this.onShare,
    required this.onDelete,
    required this.onOpenProfile,
    required this.onFollow,
    required this.onMessage,
    required this.onOpenLive,
  });
  final Map<String, dynamic> video;
  final bool active;
  final bool canDelete;
  final VoidCallback onLike;
  final VoidCallback onComments;
  final VoidCallback onShare;
  final VoidCallback onDelete;
  final VoidCallback onOpenProfile;
  final VoidCallback onFollow;
  final VoidCallback onMessage;
  final VoidCallback onOpenLive;

  @override
  State<_ShortFeedTile> createState() => _ShortFeedTileState();
}

class _ShortFeedTileState extends State<_ShortFeedTile> {
  VideoPlayerController? _controller;
  bool _loading = true;
  bool _failed = false;
  bool _livePulse = true;
  Timer? _pulseTimer;

  bool get _isPhoto {
    final type = widget.video['media_type']?.toString();
    if (type != null) return type == 'photo';
    final path = widget.video['storage_path']?.toString().toLowerCase() ?? '';
    return path.endsWith('.png') || path.endsWith('.jpg') || path.endsWith('.jpeg') || path.endsWith('.webp');
  }

  @override
  void initState() {
    super.initState();
    _initPlayer();
    _pulseTimer = Timer.periodic(const Duration(milliseconds: 650), (_) {
      if (mounted && widget.video['author_is_live'] == true) {
        setState(() => _livePulse = !_livePulse);
      }
    });
  }

  bool _initializing = false;

  @override
  void didUpdateWidget(covariant _ShortFeedTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    if (widget.active) {
      unawaited(_initPlayer());
    } else {
      final previous = _controller;
      _controller = null;
      _initializing = false;
      if (mounted) setState(() { _loading = true; _failed = false; });
      if (previous != null) unawaited(previous.dispose());
    }
  }

  Future<void> _initPlayer() async {
    if (_isPhoto) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (!widget.active || _initializing || _controller != null) return;
    _initializing = true;
    VideoPlayerController? controller;
    try {
      final uri = Uri.tryParse(widget.video['video_url']?.toString() ?? '');
      if (uri == null || !uri.hasScheme) throw StateError('Short video URL is invalid.');
      controller = VideoPlayerController.networkUrl(uri);
      _controller = controller;
      await controller.initialize();
      if (!mounted || !widget.active || !identical(_controller, controller)) {
        await controller.dispose();
        return;
      }
      await controller.setLooping(true);
      await controller.setVolume(1.0);
      await controller.seekTo(Duration.zero);
      await controller.play();
      if (mounted) setState(() { _loading = false; _failed = false; });
    } catch (error) {
      if (identical(_controller, controller)) _controller = null;
      if (controller != null) await controller.dispose();
      if (mounted && widget.active) setState(() { _loading = false; _failed = true; });
    } finally {
      _initializing = false;
    }
  }

  @override
  void dispose() {
    _pulseTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.video['video_url']?.toString() ?? '';
    final liked = widget.video['liked_by_me'] == true;
    final count = (widget.video['likes_count'] as num?)?.toInt() ?? 0;
    final avatar = widget.video['author_avatar']?.toString() ?? '';
    final authorIsLive = widget.video['author_is_live'] == true;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(color: Color(0xFF090812)),
      child: Stack(fit: StackFit.expand, children: [
        if (_isPhoto)
          Image.network(url, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image, color: Colors.white54, size: 42)))
        else if (_failed)
          const Center(child: Icon(Icons.error_outline, color: Colors.white54, size: 42))
        else if (_loading)
          const Center(child: CircularProgressIndicator(color: Color(0xFFFFD58A)))
        else if (_controller != null)
          GestureDetector(
            onTap: () {
              if (_controller!.value.isPlaying) { _controller!.pause(); }
              else if (widget.active) { _controller!.play(); }
              setState(() {});
            },
            child: FittedBox(fit: BoxFit.cover, child: SizedBox(
              width: _controller!.value.size.width, height: _controller!.value.size.height,
              child: VideoPlayer(_controller!))),
          ),
        const Positioned.fill(child: IgnorePointer(child: DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [Color(0x44000000), Colors.transparent, Color(0xDD000000)],
            stops: [0, .48, 1]))))),
        Positioned(left: 14, right: 84, bottom: 22, child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            InkWell(
              onTap: widget.onOpenProfile,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: Text(widget.video['author_name']?.toString() ?? 'ZOONL Creator',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14))),
                if (widget.video['author_is_live'] == true) ...[
                  const SizedBox(width: 7),
                  GestureDetector(
                    onTap: widget.onOpenLive,
                    child: AnimatedOpacity(
                      opacity: _livePulse ? 1 : .55,
                      duration: const Duration(milliseconds: 450),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE9234F),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white, width: 1),
                        ),
                        child: const Text('LIVE', style: TextStyle(
                          color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900)),
                      ),
                    ),
                  ),
                ],
              ]),
            ),
            const SizedBox(height: 9),
            Text(widget.video['caption']?.toString() ?? '', maxLines: 3, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.35)),
            const SizedBox(height: 5),
            Text(widget.video['filter_name']?.toString() ?? 'Natural',
              style: const TextStyle(color: Color(0xFFFFD58A), fontSize: 9, fontWeight: FontWeight.w800)),
          ])),
        Positioned(right: 10, bottom: 22, child: Column(children: [
          Stack(clipBehavior: Clip.none, children: [
            InkWell(
              onTap: widget.onOpenProfile,
              borderRadius: BorderRadius.circular(28),
              child: CircleAvatar(radius: 23, backgroundColor: const Color(0xFF5D477B),
                backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                child: avatar.startsWith('http') ? null : const Icon(Icons.person, color: Colors.white, size: 23)),
            ),
            if (authorIsLive) Positioned(right: -3, top: -3, child: GestureDetector(
              onTap: widget.onOpenLive,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 450),
                width: 15, height: 15,
                decoration: BoxDecoration(color: const Color(0xFFE9234F), shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.6),
                  boxShadow: [BoxShadow(color: const Color(0xFFE9234F).withOpacity(_livePulse ? .8 : .25), blurRadius: _livePulse ? 10 : 3)],
                ),
              ),
            )),
            if (widget.video['author_is_me'] != true)
              Positioned(right: -3, bottom: -5, child: GestureDetector(
                onTap: widget.onFollow,
                child: Container(
                  width: 23, height: 23,
                  decoration: BoxDecoration(
                    color: widget.video['author_is_followed'] == true
                        ? const Color(0xFF4D9C8D) : const Color(0xFFFF2D68),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: Icon(widget.video['author_is_followed'] == true
                      ? Icons.check_rounded : Icons.add_rounded,
                    color: Colors.white, size: 17),
                ),
              )),
          ]),
          const SizedBox(height: 17),
          InkWell(onTap: widget.onLike, borderRadius: BorderRadius.circular(30),
            child: Container(padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(color: const Color(0xAA21152F), shape: BoxShape.circle,
                border: Border.all(color: Colors.white24)),
              child: Icon(liked ? Icons.favorite : Icons.favorite_border,
                color: const Color(0xFFFF304F), size: 25))),
          const SizedBox(height: 4),
          Text('$count', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
          const SizedBox(height: 16),
          InkWell(onTap: widget.onComments, borderRadius: BorderRadius.circular(30),
            child: const CircleAvatar(radius: 23, backgroundColor: Color(0xAA21152F),
              child: Icon(Icons.mode_comment_outlined, color: Colors.white, size: 22))),
          const SizedBox(height: 16),
          InkWell(onTap: widget.onShare, borderRadius: BorderRadius.circular(30),
            child: const CircleAvatar(radius: 23, backgroundColor: Color(0xAA21152F),
              child: Icon(Icons.share_rounded, color: Colors.white, size: 21))),
          const SizedBox(height: 15),
          InkWell(onTap: widget.onMessage, borderRadius: BorderRadius.circular(30),
            child: const CircleAvatar(radius: 23, backgroundColor: Color(0xAA21152F),
              child: Icon(Icons.send_rounded, color: Colors.white, size: 20))),
          if (widget.canDelete) ...[
            const SizedBox(height: 16),
            InkWell(onTap: widget.onDelete, borderRadius: BorderRadius.circular(30),
              child: const CircleAvatar(radius: 23, backgroundColor: Color(0xCC8D2948),
                child: Icon(Icons.delete_outline_rounded, color: Colors.white, size: 22))),
          ],
        ])),
        if (!_isPhoto && _controller?.value.isPlaying == false && !_loading && !_failed)
          const Center(child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 56)),
      ]),
    );
  }
}
