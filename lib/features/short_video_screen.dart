import '../core/zoonl_brand_loader.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as livekit;
import 'package:file_picker/file_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:native_video_editor/native_video_editor.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';

import '../core/backend.dart';
import '../camera_studio/zoonl_beauty_engine.dart';
import '../camera_studio/zoonl_beauty_track_processor.dart';
import '../camera_studio/zoonl_tencent_beauty_panel.dart';
import '../public_user_profile_screen.dart';
import '../private_inbox_screen.dart';
import 'live_screen.dart';

class ShortVideoProfileGrid extends StatefulWidget {
  const ShortVideoProfileGrid({
    super.key,
    required this.creatorUserId,
    this.publicOnly = false,
  });

  final String creatorUserId;
  final bool publicOnly;

  @override
  State<ShortVideoProfileGrid> createState() => _ShortVideoProfileGridState();
}

class _ShortVideoProfileGridState extends State<ShortVideoProfileGrid> {
  List<Map<String, dynamic>> _videos = <Map<String, dynamic>>[];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final db = Backend.client;
      var query = db.from('short_videos').select(
        'id,user_id,storage_path,storage_bucket,video_url,caption,views_count,created_at,visibility,media_type'
      ).eq('user_id', widget.creatorUserId);
      if (widget.publicOnly || widget.creatorUserId != db.auth.currentUser?.id) {
        query = query.eq('visibility', 'public');
      }
      final rows = await query.order('created_at', ascending: false).limit(80);
      final videos = List<Map<String, dynamic>>.from(rows);
      for (final video in videos) {
        final bucket = (video['storage_bucket'] ?? 'zoonl-shorts').toString();
        final path = (video['storage_path'] ?? '').toString();
        if (bucket == 'zoonl-shorts-private' && path.isNotEmpty) {
          try {
            video['video_url'] = await db.storage.from(bucket).createSignedUrl(path, 3600);
          } catch (_) {
            video['video_url'] = '';
          }
        }
      }
      if (mounted) setState(() { _videos = videos; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _error = error.toString(); _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(14),
        child: Column(children: [
          Text('Videos could not load: $_error', style: const TextStyle(fontSize: 11)),
          TextButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Retry')),
        ]),
      );
    }
    if (_videos.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: Text('No videos yet', style: TextStyle(color: Color(0xFF81758D)))),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 10, bottom: 8),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2, crossAxisSpacing: 9, mainAxisSpacing: 10, childAspectRatio: .72,
      ),
      itemCount: _videos.length,
      itemBuilder: (context, index) => _ShortCollectionGridCard(
        key: ValueKey(_videos[index]['id']),
        video: _videos[index],
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => ShortVideoScreen(
            creatorUserId: widget.creatorUserId,
            creatorPublicOnly: widget.publicOnly,
            collectionGrid: false,
            initialVideoIndex: index,
          ),
        )),
      ),
    );
  }
}

class ShortVideoScreen extends StatefulWidget {
  // Shared across feed routes so the underlying For You player is muted while
  // a separate Create/Record route is open.
  static final ValueNotifier<bool> studioAudioSuppressed = ValueNotifier<bool>(false);

  const ShortVideoScreen({super.key, this.followingOnly = false, this.liveOnly = false, this.onExitFullScreen, this.startInStudio = false, this.profileCollection, this.creatorUserId, this.creatorPublicOnly = false, this.collectionGrid = true, this.initialVideoIndex = 0});
  final bool followingOnly;
  final bool liveOnly;
  final VoidCallback? onExitFullScreen;
  final bool startInStudio;
  final String? profileCollection;
  final String? creatorUserId;
  final bool creatorPublicOnly;
  final bool collectionGrid;
  final int initialVideoIndex;

  @override
  State<ShortVideoScreen> createState() => _ShortVideoScreenState();
}

class _ShortVideoScreenState extends State<ShortVideoScreen> {
  static const Color _ink = Color(0xFF160F25);
  static const Color _panel = Color(0xFF281B3C);
  static const Color _gold = Color(0xFFFFD58A);
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _caption = TextEditingController();
  late final PageController _feedPager;
  final AudioPlayer _musicPlayer = AudioPlayer();

  bool _beautyEnabled = false;
  bool _cameraMounted = false;
  livekit.LocalVideoTrack? _cameraTrack;
  ZoonlBeautyTrackProcessor? _beautyProcessor;
  rtc.MediaRecorder? _videoRecorder;
  String? _recordingPath;
  bool _cameraPreviewReady = false;
  bool _switchingCamera = false;
  VideoPlayerController? _editorPlayer;
  Timer? _recordTimer;
  Timer? _countdownTimer;
  Stopwatch? _recordWatch;
  String? _musicPath;
  String? _musicName;
  String? _soundSourceVideoId;
  String? _soundSourceUserId;
  final TextEditingController _overlayText = TextEditingController();
  String? _editorStickerPath;
  int _sourceDurationMs = 0;
  String? _editorPreviewError;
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
  bool _showPublishComposer = false;
  String _publishVisibility = 'public';
  final TextEditingController _publishLocation = TextEditingController();
  Timer? _publishSearchDebounce;
  List<Map<String, dynamic>> _publishPlaces = [];
  List<Map<String, dynamic>> _publishPeople = [];
  List<String> _publishTags = [];
  final Set<String> _mentionedUserIds = {};
  double? _publishLatitude;
  double? _publishLongitude;
  String _publishCountry = '';
  String _publishCountryCode = '';
  bool _commentsEnabled = true;
  bool _downloadsEnabled = true;
  bool _duetEnabled = true;
  bool _stitchEnabled = true;
  bool _isPhoto = false;
  bool _recordedWithBeauty = false;
  bool _recordingUsedBeauty = false;
  String? _beautyError;
  String _selectedFilter = 'Original';
  ZoonlBeautySettings _shortBeautySettings = const ZoonlBeautySettings();
  List<Map<String, String>> _tencentFilters = <Map<String, String>>[];

  String _tencentFilterName(String id) {
    if (id.isEmpty || id == 'natural') return 'Original';
    for (final filter in _tencentFilters) {
      if (filter['id'] == id) return filter['name'] ?? id;
    }
    return id;
  }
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
  double _lipstick = 0;
  double _blush = 0;
  double _eyeshadow = 0;
  double _eyeliner = 0;
  double _eyeBrightness = 0;
  double _teethWhitening = 0;
  double _faceSlim = 0;
  int _makeupPreset = 0;
  List<Map<String, dynamic>> _feed = <Map<String, dynamic>>[];
  final Set<String> _followingIds = <String>{};
  List<Map<String, dynamic>> _followingLive = <Map<String, dynamic>>[];

  SupabaseClient get _db => Backend.client;
  String? get _userId => _db.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _feedPager = PageController(initialPage: widget.initialVideoIndex);
    _activeFeedIndex = widget.initialVideoIndex;
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    if (widget.startInStudio) {
      unawaited(const MethodChannel('zoonl_beauty_native').invokeMethod<void>(
        'keepScreenOn', <String, Object?>{'enabled': true},
      ).catchError((_) {}));
      _tab = 0;
      ShortVideoScreen.studioAudioSuppressed.value = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openCamera());
      });
    }
    unawaited(_loadFeed());
    unawaited(_loadPublishCountry());
  }

  Future<void> _loadPublishCountry() async {
    final uid = _userId;
    if (uid == null) return;
    try {
      final row = await _db.from('profiles').select('country,country_code').eq('id', uid).maybeSingle();
      if (!mounted || row == null) return;
      setState(() {
        _publishCountry = (row['country'] ?? '').toString().trim();
        _publishCountryCode = (row['country_code'] ?? '').toString().trim();
      });
    } catch (error) { debugPrint('ZOONL publish country could not load: $error'); }
  }


  Future<void> _onPublishCaptionChanged(String value) async {
    final match = RegExp(r'(^|\s)([@#])([A-Za-z0-9_.]{1,30})
    unawaited(const MethodChannel('zoonl_beauty_native').invokeMethod<void>(
      'keepScreenOn', <String, Object?>{'enabled': false},
    ).catchError((_) {}));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    _recordTimer?.cancel();
    _countdownTimer?.cancel();
    if (widget.startInStudio) {
      ShortVideoScreen.studioAudioSuppressed.value = false;
    }
    _musicSearchController.dispose();
    _caption.dispose();
    _publishSearchDebounce?.cancel();
    _publishLocation.dispose();
    _overlayText.dispose();
    _feedPager.dispose();
    _editorPlayer?.dispose();
    unawaited(_musicPlayer.dispose());
    final recorder = _videoRecorder;
    if (recorder != null) unawaited(recorder.stop());
    final cameraTrack = _cameraTrack;
    if (cameraTrack != null) {
      unawaited(cameraTrack.stop().then((_) => cameraTrack.dispose()));
    }
    unawaited(_beautyProcessor?.dispose() ?? Future<void>.value());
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
    unawaited(const MethodChannel('zoonl_beauty_native').invokeMethod<void>(
      'keepScreenOn', <String, Object?>{'enabled': true},
    ).catchError((_) {}));
    setState(() {
      _cameraLoading = true;
      _cameraPreviewReady = false;
      _beautyError = null;
    });
    ZoonlBeautyTrackProcessor? processor;
    livekit.LocalVideoTrack? track;
    try {
      final cameraPermission = await Permission.camera.request();
      if (!cameraPermission.isGranted) {
        throw StateError('Camera permission is required.');
      }
      final microphonePermission = await Permission.microphone.request();
      if (!microphonePermission.isGranted) {
        throw StateError('Microphone permission is required for Short recording.');
      }
      processor = ZoonlBeautyTrackProcessor(
        look: _beautyEnabled ? _shortBeautySettings.filterId : 'natural',
        intensity: _beautyEnabled ? _shortBeautySettings.filterIntensity : 0,
        smoothing: _smoothing,
        whitening: _beautyEnabled ? _shortBeautySettings.whitening : _whitening,
        glow: _glow,
        warmth: _beautyEnabled ? _shortBeautySettings.warmth : 0,
        saturation: _beautyEnabled ? _shortBeautySettings.saturation : 1,
        contrast: _beautyEnabled ? _shortBeautySettings.contrast : 1,
        brightness: _beautyEnabled ? _shortBeautySettings.brightness : 0,
        tint: _beautyEnabled ? _shortBeautySettings.tint : 0,
        lipstick: _lipstick,
        blush: _blush,
        eyeshadow: _eyeshadow,
        eyeliner: _eyeliner,
        eyeBrightness: _eyeBrightness,
        teethWhitening: _teethWhitening,
        faceSlim: _faceSlim,
      );
      track = await livekit.LocalVideoTrack.createCameraTrack(
        livekit.CameraCaptureOptions(
          cameraPosition: _frontCamera
              ? livekit.CameraPosition.front
              : livekit.CameraPosition.back,
          maxFrameRate: 24,
          processor: processor,
        ),
      );
      if (!processor.hasActiveProcessedTrack) {
        throw StateError(processor.diagnostic ?? 'Tencent Xmagic did not attach to the Short Video camera.');
      }
      final sdkFilters = await processor.loadAvailableFilters();
      if (sdkFilters.isEmpty) {
        throw StateError('Tencent Xmagic initialized, but no S1-07 LUT filter assets were found in the installed SDK.');
      }
      _tencentFilters = sdkFilters;
      if (processor != null && !processor.hasActiveProcessedTrack) {
        _beautyError = processor.diagnostic;
        debugPrint('ZOONL_BEAUTY: camera started without live effects: ${processor.diagnostic ?? "processor unavailable"}');
      }
      if (!mounted) {
        await track.stop();
        track.dispose();
        await processor?.dispose();
        return;
      }
      _cameraTrack = track;
      _beautyProcessor = processor;
      _selectedFilter = _beautyEnabled
          ? _tencentFilterName(_shortBeautySettings.filterId)
          : 'Original';
      _recordingUsedBeauty = processor?.hasActiveProcessedTrack == true;
      setState(() {
        _cameraMounted = true;
        _cameraPreviewReady = true;
        _cameraLoading = false;
      });
      if (_beautyError != null) {
        _message('Camera is ready. Beauty filters are temporarily unavailable: $_beautyError');
      }
    } catch (error) {
      try { await track?.stop(); } catch (_) {}
      try { track?.dispose(); } catch (_) {}
      try { await processor?.dispose(); } catch (_) {}
      _cameraTrack = null;
      _beautyProcessor = null;
      _beautyError = error.toString();
      _message('ZOONL camera could not start: $error');
      if (mounted) setState(() {
        _cameraMounted = false;
        _cameraPreviewReady = false;
        _cameraLoading = false;
      });
    }
  }

  Future<void> _disposeCamera() async {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _countingDown = false;
    final recorder = _videoRecorder;
    _videoRecorder = null;
    if (recorder != null) {
      try { await recorder.stop(); } catch (_) {}
    }
    final track = _cameraTrack;
    final processor = _beautyProcessor;
    _cameraTrack = null;
    _beautyProcessor = null;
    _cameraMounted = false;
    _cameraPreviewReady = false;
    if (track != null) {
      try { await track.stop(); } catch (_) {}
      try { track.dispose(); } catch (_) {}
    }
    try { await processor?.dispose(); } catch (_) {}
    if (mounted) setState(() {
      _cameraLoading = false;
      _recording = false;
      _stoppingRecording = false;
    });
  }

  Future<void> _flipCamera() async {
    final track = _cameraTrack;
    if (!_cameraPreviewReady || track == null || _recording || _switchingCamera) return;
    setState(() => _switchingCamera = true);
    try {
      final nextPosition = _frontCamera
          ? livekit.CameraPosition.back
          : livekit.CameraPosition.front;
      await track.setCameraPosition(nextPosition);
      // Camera switching is independent from optional beauty processing.
      if (mounted) setState(() => _frontCamera = !_frontCamera);
    } catch (error) {
      _message('Camera switch failed: $error');
      // Keep the existing preview alive if only the optional effects pipeline
      // failed during a camera switch.
    } finally {
      if (mounted) setState(() => _switchingCamera = false);
    }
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
    await _beautyProcessor?.update(
      look: _beautyEnabled ? _shortBeautySettings.filterId : 'natural',
      intensity: _beautyEnabled ? _shortBeautySettings.filterIntensity : 0,
      smoothing: _smoothing,
      whitening: _whitening,
      glow: _glow,
      warmth: _beautyEnabled ? _shortBeautySettings.warmth : 0,
      saturation: _beautyEnabled ? _shortBeautySettings.saturation : 1,
      contrast: _beautyEnabled ? _shortBeautySettings.contrast : 1,
      brightness: _beautyEnabled ? _shortBeautySettings.brightness : 0,
      tint: _beautyEnabled ? _shortBeautySettings.tint : 0,
      lipstick: _lipstick,
      blush: _blush,
      eyeshadow: _eyeshadow,
      eyeliner: _eyeliner,
      eyeBrightness: _eyeBrightness,
      teethWhitening: _teethWhitening,
      faceSlim: _faceSlim,
    );
    _message(_beautyProcessor?.hasActiveProcessedTrack == true
        ? 'ZOONL camera effects updated live.'
        : 'Camera is running. Live effects are unavailable until the beauty processor attaches.');
  }

  Future<void> _previewShortBeautySettings(ZoonlBeautySettings settings) async {
    final processor = _beautyProcessor;
    if (!_cameraPreviewReady || processor == null ||
        !processor.hasActiveProcessedTrack) {
      _message(processor?.diagnostic ??
          'ZOONL camera effects are not attached. Camera startup must complete with the effects engine active.');
      return;
    }
    try {
      await processor.update(
        look: settings.filterId,
        intensity: settings.filterIntensity,
        smoothing: settings.smoothing,
        whitening: settings.whitening,
        glow: settings.glow,
        warmth: settings.warmth,
        saturation: settings.saturation,
        contrast: settings.contrast,
        brightness: settings.brightness,
        tint: settings.tint,
        lipstick: _lipstick,
        blush: _blush,
        eyeshadow: _eyeshadow,
        eyeliner: _eyeliner,
        eyeBrightness: _eyeBrightness,
        teethWhitening: _teethWhitening,
        faceSlim: _faceSlim,
      );
      if (!mounted) return;
      setState(() {
        _shortBeautySettings = settings;
        _smoothing = settings.smoothing;
        _whitening = settings.whitening;
        _glow = settings.glow;
        _beautyEnabled = settings.filterId != 'natural' ||
            settings.filterIntensity > 0 ||
            settings.whitening > 0 ||
            settings.smoothing > 0;
        _selectedFilter = _tencentFilterName(settings.filterId);
      });
    } catch (error) {
      _message('ZOONL filter could not be applied to the live camera: $error');
    }
  }

  Future<void> _applyMakeupLook(int look) async {
    if (look < 1 || look > 3) return;
    setState(() => _makeupPreset = look);
    _message('Use the Makeup tab to apply Tencent Xmagic makeup materials to the live camera.');
  }

  Future<void> _showZoonlFilterInfo() async {
    await showModalBottomSheet<void>(context: context, backgroundColor: const Color(0xFF17111F),
      builder: (context) => const SafeArea(child: Padding(padding: EdgeInsets.all(22),
        child: Text('Tencent Xmagic S1-07 is processing the live camera track. Beauty controls are sent directly to the active native engine.',
          style: TextStyle(color: Colors.white, height: 1.5)))));
  }

  Future<void> _openRealEffects() async {
    final processor = _beautyProcessor;
    if (!_cameraPreviewReady || processor == null || !processor.hasActiveProcessedTrack) {
      _message(processor?.diagnostic ?? 'Start the camera with Tencent Xmagic active first.');
      return;
    }
    if (_recording) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF21172E),
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .88),
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * .84,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ZoonlTencentBeautyPanel(processor: processor),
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

  Future<void> _capturePhotoWithEffects() async {
    final track = _cameraTrack;
    if (!_cameraPreviewReady || track == null || _recording) return;
    final directory = await getTemporaryDirectory();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final temporaryVideo = '${directory.path}/zoonl_photo_frame_$stamp.mp4';
    final photoPath = '${directory.path}/zoonl_photo_$stamp.png';
    final recorder = rtc.MediaRecorder();
    var started = false;
    try {
      await recorder.start(temporaryVideo, videoTrack: track.mediaStreamTrack);
      started = true;
      await Future<void>.delayed(const Duration(milliseconds: 650));
      await recorder.stop();
      started = false;
      final extracted = await NativeVideoEditor.extractThumbnail(
        VideoThumbnailRequest(
          inputPath: temporaryVideo,
          outputPath: photoPath,
          position: const Duration(milliseconds: 250),
          quality: 100,
        ),
      );
      final bytes = await File(extracted).readAsBytes();
      if (bytes.isEmpty) throw StateError('Processed camera photo is empty.');
      _mediaPath = extracted;
      _photoBytes = bytes;
      _isPhoto = true;
      _recordedWithBeauty = _beautyProcessor?.hasActiveProcessedTrack == true;
      await _disposeCamera();
      await _openEditor();
    } catch (error) {
      _message('Photo capture failed: $error');
    } finally {
      if (started) {
        try { await recorder.stop(); } catch (_) {}
      }
      try {
        final file = File(temporaryVideo);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }
  Future<void> _startRecording() async {
    if (!_cameraPreviewReady || _cameraTrack == null || _recording || _stoppingRecording || _countingDown) {
      _message('Camera preview is not ready yet.'); return;
    }
    final permission = await Permission.microphone.request();
    if (!permission.isGranted) { _message('Microphone permission is required.'); return; }
    if (!mounted || !_cameraPreviewReady) return;
    setState(() { _countingDown = true; _countdownValue = 3; });
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (!mounted || !_cameraPreviewReady) { timer.cancel(); if (mounted) setState(() => _countingDown = false); return; }
      if (_countdownValue > 1) { setState(() => _countdownValue--); return; }
      timer.cancel(); _countdownTimer = null; setState(() => _countingDown = false);
      await _beginNativeRecording();
    });
  }

  Future<void> _beginNativeRecording() async {
    final track = _cameraTrack;
    final processor = _beautyProcessor;
    if (!_cameraPreviewReady || track == null || _recording || _stoppingRecording) return;
    try {
      final directory = await getTemporaryDirectory();
      final path = '${directory.path}/zoonl_short_record_${DateTime.now().microsecondsSinceEpoch}.mp4';
      final recorder = rtc.MediaRecorder();
      await recorder.start(
        path,
        videoTrack: track.mediaStreamTrack,
        audioChannel: rtc.RecorderAudioChannel.INPUT,
      );
      _videoRecorder = recorder;
      _recordingPath = path;
      _recordingUsedBeauty = processor?.hasActiveProcessedTrack == true;
      _recordWatch = Stopwatch()..start();
      if (mounted) setState(() {
        _recording = true;
        _recordSeconds = 0;
      });
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _recording) {
          final elapsed = _recordWatch?.elapsed.inSeconds ?? 0;
          setState(() => _recordSeconds = elapsed.clamp(0, _maxRecordingSeconds));
          if (elapsed >= _maxRecordingSeconds) unawaited(_stopRecording());
        }
      });
    } catch (error) {
      _message('ZOONL processed recording could not start: $error');
    }
  }

  Future<void> _stopRecording() async {
    if (!_recording || _stoppingRecording) return;
    _stoppingRecording = true;
    if (mounted) setState(() {});
    _recordTimer?.cancel();
    _recordTimer = null;
    try {
      final recorder = _videoRecorder;
      final path = _recordingPath;
      if (recorder == null || path == null) {
        throw StateError('The processed recording session is no longer active.');
      }
      await recorder.stop();
      _videoRecorder = null;
      _recordingPath = null;
      _recordWatch?.stop();
      final file = File(path);
      if (!await file.exists() || await file.length() < 1024) {
        throw StateError('ZOONL returned an incomplete processed recording.');
      }
      if ((_recordWatch?.elapsed.inSeconds ?? 0) < 1) {
        await file.delete();
        throw StateError('Record for at least one second before editing.');
      }
      _mediaPath = path;
      _isPhoto = false;
      _recordedWithBeauty = _recordingUsedBeauty;
      _recording = false;
      await _disposeCamera();
      await _openEditor();
      if (mounted && _showEditor) {
        _message('Processed recording saved. Review it, then publish your Short.');
      }
    } catch (error) {
      _message('Processed recording could not be saved: $error');
    } finally {
      _recording = false;
      _stoppingRecording = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _pickVideo() async {
    await _disposeCamera();
    try {
      final file = await _picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(seconds: 60));
      if (file == null) { if (mounted && _tab == 0) unawaited(_openCamera()); return; }
      _mediaPath = file.path;
      _photoBytes = null;
      _sourceDurationMs = 0;
      _editorStickerPath = null;
      _overlayText.clear();
      _isPhoto = false;
      _recordedWithBeauty = false;
      await _openEditor();
    } catch (error) {
      _message('Video could not be selected: $error');
      if (mounted && _tab == 0) unawaited(_openCamera());
    }
  }

  Future<void> _pickPhoto({ImageSource source = ImageSource.gallery}) async {
    await _disposeCamera();
    try {
      final file = await _picker.pickImage(source: source, imageQuality: 100);
      if (file == null) { if (mounted && _tab == 0) unawaited(_openCamera()); return; }
      _mediaPath = file.path;
      _sourceDurationMs = 0;
      _editorStickerPath = null;
      _overlayText.clear();
      _photoBytes = await file.readAsBytes();
      _isPhoto = true;
      _recordedWithBeauty = false;
      _selectedFilter = 'Original';
      await _openEditor();
    } catch (error) {
      _message('Photo could not be selected: $error');
      if (mounted && _tab == 0) unawaited(_openCamera());
    }
  }

  Future<void> _pickEditorSticker() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 95,
      );
      if (file == null || !mounted) return;
      setState(() => _editorStickerPath = file.path);
    } catch (error) {
      _message('Sticker image could not be selected: $error');
    }
  }

  Future<void> _openEditor() async {
    await _editorPlayer?.dispose();
    _editorPlayer = null;
    _editorPreviewError = null;
    _sourceDurationMs = 0;
    if (!_isPhoto && _mediaPath != null) {
      final path = _mediaPath!;
      final player = VideoPlayerController.file(File(path));
      try {
        await player.initialize();
        final durationMs = player.value.duration.inMilliseconds;
        if (durationMs < 1000) {
          throw StateError('A Short must be at least one second long.');
        }
        await player.setLooping(true);
        _sourceDurationMs = durationMs;
        _trimStart = 0;
        _trimEnd = durationMs / 1000.0;
        _speed = 1;
        await player.setPlaybackSpeed(1);
        _editorPlayer = player;
        await player.play();
      } catch (error) {
        await player.dispose();
        // Some Android codecs can be read by Media3 but not by the preview
        // widget. Keep the editor open when the native metadata reader works.
        try {
          final info = await NativeVideoEditor.getMediaInfo(path);
          if (info.duration.inMilliseconds < 1000) {
            throw StateError('A Short must be at least one second long.');
          }
          _sourceDurationMs = info.duration.inMilliseconds;
          _trimStart = 0;
          _trimEnd = info.duration.inMilliseconds / 1000.0;
          _speed = 1;
          _preparedDurationSeconds = info.duration.inSeconds.clamp(1, 60).toInt();
          _editorPreviewError =
              'Video preview is unavailable on this device. The video file is readable and can still be published.';
        } catch (metadataError) {
          _editorPreviewError =
              'Video could not be opened: $metadataError';
        }
      }
    }
    if (mounted) setState(() => _showEditor = true);
    if (_editorPreviewError != null) _message(_editorPreviewError!);
  }

  Future<void> _pickMusic() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.audio,
        allowMultiple: false,
        withData: false,
      );
      if (result == null || result.files.isEmpty) return;
      final selected = result.files.single;
      final path = selected.path;
      if (path == null || !File(path).existsSync()) {
        _message('This audio file is not available locally. Choose a downloaded audio file.');
        return;
      }
      await _musicPlayer.stop();
      await _musicPlayer.setFilePath(path);
      await _musicPlayer.setLoopMode(LoopMode.one);
      if (!mounted) return;
      setState(() {
        _musicPath = path;
        _musicName = selected.name;
        _soundSourceVideoId = null;
        _soundSourceUserId = null;
      });
      await _musicPlayer.play();
    } catch (error) {
      _message('Music could not be selected: $error');
    }
  }


  final TextEditingController _musicSearchController = TextEditingController();
  bool _musicCatalogueLoading = false;
  bool _musicDownloading = false;
  String? _musicCatalogueError;
  List<Map<String, dynamic>> _musicCatalogueTracks = <Map<String, dynamic>>[];

  Future<Map<String, dynamic>> _epidemicMusicRequest(String action, {Map<String, String> query = const <String, String>{}}) async {
    final response = await _db.functions.invoke('zoonl-epidemic-music', method: HttpMethod.get, queryParameters: <String, String>{'action': action, ...query});
    final data = response.data;
    if (response.status < 200 || response.status >= 300) {
      throw StateError(data is Map ? (data['error']?.toString() ?? 'Music request failed') : 'Music request failed');
    }
    if (data is Map) return Map<String, dynamic>.from(data);
    throw StateError('Unexpected music response');
  }

  Future<void> _searchEpidemicMusic(String term) async {
    if (!mounted) return;
    setState(() { _musicCatalogueLoading = true; _musicCatalogueError = null; });
    try {
      final result = await _epidemicMusicRequest('search', query: <String, String>{if (term.trim().isNotEmpty) 'term': term.trim(), 'limit': '30', 'sort': 'Popularity'});
      final raw = result['tracks'];
      final tracks = raw is List ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
      if (mounted) setState(() => _musicCatalogueTracks = tracks);
    } catch (error) {
      if (mounted) setState(() => _musicCatalogueError = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _musicCatalogueLoading = false);
    }
  }

  String _musicArtist(Map<String, dynamic> track) {
    final artists = track['mainArtists'];
    if (artists is List && artists.isNotEmpty) return artists.join(', ');
    return (track['artist'] ?? 'Epidemic Sound').toString();
  }

  Future<void> _previewEpidemicTrack(Map<String, dynamic> track) async {
    final id = track['id']?.toString() ?? '';
    if (id.isEmpty) return;
    try {
      final data = await _epidemicMusicRequest('preview', query: <String, String>{'id': id});
      final streamUrl = (data['url'] ?? data['streamUrl'])?.toString();
      if (streamUrl == null || !streamUrl.startsWith('http')) throw StateError('Preview URL was not returned');
      await _musicPlayer.stop();
      await _musicPlayer.setUrl(streamUrl);
      await _musicPlayer.play();
    } catch (error) { _message('Music preview unavailable: $error'); }
  }

  Future<void> _useEpidemicTrack(Map<String, dynamic> track) async {
    final id = track['id']?.toString() ?? '';
    if (id.isEmpty || _musicDownloading) return;
    setState(() => _musicDownloading = true);
    try {
      final data = await _epidemicMusicRequest('download', query: <String, String>{'id': id});
      final downloadUrl = (data['url'] ?? data['downloadUrl'])?.toString();
      if (downloadUrl == null || !downloadUrl.startsWith('http')) throw StateError('Download URL was not returned');
      final client = HttpClient();
      try {
        final request = await client.getUrl(Uri.parse(downloadUrl));
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) throw StateError('Download failed: ' + response.statusCode.toString());
        final directory = await getTemporaryDirectory();
        final file = File(directory.path + '/zoonl_music_' + id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '') + '.mp3');
        await response.pipe(file.openWrite());
        await _musicPlayer.stop();
        await _musicPlayer.setFilePath(file.path);
        await _musicPlayer.setLoopMode(LoopMode.one);
        if (!mounted) return;
        setState(() { _musicPath = file.path; _musicName = (track['title'] ?? 'Epidemic Sound').toString(); _soundSourceVideoId = null; _soundSourceUserId = null; });
        _message('Music added to your Short Video.');
      } finally { client.close(force: true); }
    } catch (error) { _message('Could not add music: $error'); }
    finally { if (mounted) setState(() => _musicDownloading = false); }
  }

  Future<void> _openMusicStudio() async {
    _musicSearchController.clear();
    await _searchEpidemicMusic('');
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, backgroundColor: const Color(0xFFFFFBFF),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) => StatefulBuilder(builder: (sheetContext, refresh) {
        Future<void> search(String value) async { await _searchEpidemicMusic(value); if (sheetContext.mounted) refresh(() {}); }
        return SafeArea(child: Padding(
          padding: EdgeInsets.fromLTRB(18, 14, 18, MediaQuery.of(sheetContext).viewInsets.bottom + 18),
          child: SizedBox(height: MediaQuery.of(sheetContext).size.height * .78,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: const Color(0xFFD8CFE3), borderRadius: BorderRadius.circular(8)))),
              const SizedBox(height: 15),
              Row(children: [const Expanded(child: Text('Music Studio', style: TextStyle(color: Color(0xFF241638), fontSize: 23, fontWeight: FontWeight.w900))), IconButton(onPressed: () => Navigator.pop(sheetContext), icon: const Icon(Icons.close))]),
              const Text('Search, preview and add creator music', style: TextStyle(color: Color(0xFF766A83), fontSize: 12)),
              const SizedBox(height: 12),
              TextField(controller: _musicSearchController, textInputAction: TextInputAction.search, onSubmitted: search,
                decoration: InputDecoration(hintText: 'Song, artist, mood or genre', prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: IconButton(onPressed: () => search(_musicSearchController.text), icon: const Icon(Icons.arrow_forward_rounded)),
                  filled: true, fillColor: const Color(0xFFF2ECF8), border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none))),
              const SizedBox(height: 10),
              if (_musicCatalogueLoading) const LinearProgressIndicator(minHeight: 2),
              if (_musicCatalogueError != null) Padding(padding: const EdgeInsets.all(8), child: Text(_musicCatalogueError!, style: const TextStyle(color: Colors.red))),
              Expanded(child: ListView.separated(
                itemCount: _musicCatalogueTracks.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, index) {
                  final track = _musicCatalogueTracks[index];
                  final title = (track['title'] ?? 'Untitled').toString();
                  final artist = _musicArtist(track);
                  final id = track['id']?.toString() ?? '';
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(backgroundColor: Color(0xFFEDE4F5), child: Icon(Icons.music_note_rounded, color: Color(0xFF8050C4))),
                    title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF241638), fontWeight: FontWeight.w800)),
                    subtitle: Text(artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF766A83))),
                    trailing: Wrap(children: [
                      IconButton(onPressed: () => _previewEpidemicTrack(track), icon: const Icon(Icons.play_circle_fill_rounded, color: Color(0xFF8050C4), size: 29)),
                      IconButton(onPressed: _musicDownloading ? null : () async { await _useEpidemicTrack(track); if (sheetContext.mounted && _musicPath != null) Navigator.pop(sheetContext); }, icon: const Icon(Icons.add_circle_rounded, color: Color(0xFFEC4F9A), size: 29)),
                    ]),
                  );
                },
              )),
              if (_musicDownloading) const LinearProgressIndicator(),
              const Text('Publishing rights depend on your Epidemic Sound plan.', style: TextStyle(color: Color(0xFF766A83), fontSize: 10)),
            ]),
          ),
        ));
      }),
    );
  }

  String _audioContentType(String extension) {
    switch (extension.toLowerCase()) {
      case 'mp3': return 'audio/mpeg';
      case 'm4a': return 'audio/mp4';
      case 'aac': return 'audio/aac';
      case 'wav': return 'audio/wav';
      case 'ogg': return 'audio/ogg';
      case 'flac': return 'audio/flac';
      default: return 'application/octet-stream';
    }
  }

  Future<void> _removeMusic() async {
    await _musicPlayer.stop();
    if (mounted) setState(() {
      _musicPath = null;
      _musicName = null;
      _soundSourceVideoId = null;
      _soundSourceUserId = null;
    });
  }

  Future<String> _createZoonlShortOutro(Directory directory) async {
    const width = 720;
    const height = 1280;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 720, 1280));
    final background = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF100D20), Color(0xFF211337), Color(0xFF0C1226)],
      ).createShader(const Rect.fromLTWH(0, 0, 720, 1280));
    canvas.drawRect(const Rect.fromLTWH(0, 0, 720, 1280), background);

    final center = const Offset(width / 2, height * .43);
    final ringRect = Rect.fromCircle(center: center, radius: 94);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        colors: [Color(0xFF43E8FF), Color(0xFF4778FF), Color(0xFFB45CFF),
          Color(0xFFFF4E9B), Color(0xFFFFB44C), Color(0xFF43E8FF)],
      ).createShader(ringRect);
    canvas.drawArc(ringRect, -.35, math.pi * 1.82, false, ring);

    final logo = TextPainter(
      text: const TextSpan(text: 'Z', style: TextStyle(
        color: Colors.white, fontSize: 104, fontWeight: FontWeight.w900,
        fontStyle: FontStyle.italic, letterSpacing: -5,
      )),
      textDirection: TextDirection.ltr,
    )..layout();
    logo.paint(canvas, Offset(center.dx - logo.width / 2, center.dy - logo.height / 2 - 4));

    final brand = TextPainter(
      text: const TextSpan(text: 'ZOONL', style: TextStyle(
        color: Colors.white, fontSize: 58, fontWeight: FontWeight.w900,
        letterSpacing: 5,
      )),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 640);
    brand.paint(canvas, Offset((width - brand.width) / 2, height * .61));

    final subtitle = TextPainter(
      text: const TextSpan(text: 'SHORT VIDEO', style: TextStyle(
        color: Color(0xFF8FEAFF), fontSize: 25, fontWeight: FontWeight.w800,
        letterSpacing: 7,
      )),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 640);
    subtitle.paint(canvas, Offset((width - subtitle.width) / 2, height * .61 + 88));

    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(width, height);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes == null) throw StateError('ZOONL outro image could not be encoded.');
        final path = '${directory.path}/zoonl_short_outro_${DateTime.now().microsecondsSinceEpoch}.png';
        await File(path).writeAsBytes(bytes.buffer.asUint8List(), flush: true);
        return path;
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  Future<String> _exportVideoForPublish(String inputPath) async {
    final sourceDuration = _editorPlayer?.value.duration.inMilliseconds ?? _sourceDurationMs;
    final effectiveEnd = sourceDuration > 0
        ? math.min(_trimEnd, sourceDuration / 1000.0)
        : _trimEnd;
    final duration = effectiveEnd - _trimStart;
    if (duration < 1) throw StateError('Select at least one second of video.');
    final outputSeconds = duration / _speed;
    if (outputSeconds > 60.0) {
      throw StateError('The selected clip must be 60 seconds or shorter. Shorten the clip or adjust its speed.');
    }
    final source = File(inputPath);
    if (!await source.exists() || await source.length() < 1024) {
      throw StateError('The recorded video file is missing or incomplete.');
    }
    _preparedDurationSeconds = outputSeconds.round().clamp(1, 60).toInt();
    const nativeExportControls = <String>{
      'saturation', 'contrast', 'warmth', 'brightness', 'tint', 'whitening',
    };
    final beautyParameters = _beautyEnabled && !_recordedWithBeauty
        ? Map<String, double>.fromEntries(
            _shortBeautySettings.toVideoExportParameters().entries.where(
              (entry) => nativeExportControls.contains(entry.key),
            ),
          )
        : const <String, double>{};
    final hasVideoOverlays = !_isPhoto &&
        (_editorStickerPath != null || _overlayText.text.trim().isNotEmpty);

    final isFullLength = sourceDuration > 0 &&
        _trimStart <= 0.01 &&
        effectiveEnd >= sourceDuration / 1000.0 - 0.08;
    final inputExtension = inputPath.split('.').last.toLowerCase();
    const storageVideoExtensions = <String>{'mp4', 'm4v', 'mov', 'webm'};
    // Publishing keeps the actual Short clean. ZOONL branding is added only
    // when the viewer explicitly chooses Export / Save Video.
    if (isFullLength && _speed == 1 && _musicPath == null &&
        beautyParameters.isEmpty && !hasVideoOverlays &&
        storageVideoExtensions.contains(inputExtension)) {
      return inputPath;
    }

    final directory = await getTemporaryDirectory();
    var editedPath = inputPath;
    final needsVideoTransform = !isFullLength || _speed != 1 || beautyParameters.isNotEmpty;
    if (needsVideoTransform) {
      final outputPath = '${directory.path}/zoonl_short_edit_${DateTime.now().microsecondsSinceEpoch}.mp4';
      if (mounted) setState(() { _exportProgress = 0; _uploading = true; });
      editedPath = await NativeVideoEditor.processVideo(
        VideoEditRequest(
          inputPath: inputPath,
          outputPath: outputPath,
          trimStart: Duration(milliseconds: (_trimStart * 1000).round()),
          trimEnd: Duration(milliseconds: (effectiveEnd * 1000).round()),
          speedMultiplier: _speed,
          zoonlBeauty: beautyParameters,
        ),
        onProgress: (progress) {
          if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
        },
      );
      final editedFile = File(editedPath);
      if (!await editedFile.exists() || await editedFile.length() < 1024) {
        throw StateError('Video editor returned an empty export file.');
      }
      _recordedWithBeauty = _recordedWithBeauty || beautyParameters.isNotEmpty;
    }

    if (hasVideoOverlays) {
      final overlays = <VideoOverlay>[];
      final stickerPath = _editorStickerPath;
      if (stickerPath != null && await File(stickerPath).exists()) {
        overlays.add(VideoOverlay.image(
          stickerPath,
          rect: const VideoCropRect(left: 0.70, top: 0.07, width: 0.23, height: 0.19),
          opacity: 1,
          fit: VideoFit.contain,
        ));
      }
      final overlayCaption = _overlayText.text.trim();
      if (overlayCaption.isNotEmpty) {
        overlays.add(VideoOverlay.text(
          overlayCaption,
          rect: const VideoCropRect(left: 0.07, top: 0.76, width: 0.86, height: 0.16),
          fontSize: 38,
          color: 0xFFFFFFFF,
          backgroundColor: 0x99000000,
        ));
      }
      if (overlays.isNotEmpty) {
        final overlayOutput = '${directory.path}/zoonl_short_overlay_${DateTime.now().microsecondsSinceEpoch}.mp4';
        if (mounted) setState(() => _exportProgress = 0);
        editedPath = await NativeVideoEditor.composeVideo(
          VideoCompositionRequest(
            clips: <VideoClip>[VideoClip.video(editedPath, fit: VideoFit.contain)],
            outputPath: overlayOutput,
            settings: const VideoExportSettings(width: 720, height: 1280, frameRate: 30),
            overlays: overlays,
          ),
          onProgress: (progress) {
            if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
          },
        );
      }
    }

    if (_musicPath == null) return editedPath;
    final mixedPath = '${directory.path}/zoonl_short_mix_${DateTime.now().microsecondsSinceEpoch}.mp4';
    if (mounted) setState(() => _exportProgress = 0);
    return NativeVideoEditor.mergeAudioIntoVideo(
      AudioMergeRequest(
        inputVideoPath: editedPath,
        audioPath: _musicPath!,
        outputPath: mixedPath,
        replaceExistingAudio: false,
      ),
      onProgress: (progress) {
        if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
      },
    );
  }

  Future<Uint8List> _normalizePhotoToPng(Uint8List bytes) async {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromList(bytes, completer.complete);
    final image = await completer.future;
    try {
      if (!_beautyEnabled || _recordedWithBeauty) {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw StateError('Photo export failed.');
        return data.buffer.asUint8List();
      }
      final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (raw == null) throw StateError('Photo pixels could not be decoded.');
      final processed = ZoonlBeautyEngine(initial: _shortBeautySettings).processRgba(
        ZoonlRgbaFrame(
          width: image.width,
          height: image.height,
          bytes: raw.buffer.asUint8List(),
          rowStride: image.width * 4,
        ),
      );
      final processedCompleter = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        processed.bytes,
        image.width,
        image.height,
        ui.PixelFormat.rgba8888,
        processedCompleter.complete,
        rowBytes: image.width * 4,
      );
      final processedImage = await processedCompleter.future;
      try {
        final output = await processedImage.toByteData(format: ui.ImageByteFormat.png);
        if (output == null) throw StateError('ZOONL photo effect could not be encoded.');
        _recordedWithBeauty = true;
        return output.buffer.asUint8List();
      } finally {
        processedImage.dispose();
      }
    } finally {
      image.dispose();
    }
  }

  Future<String> _exportPhotoWithMusic(Uint8List photoBytes) async {
    final audioPath = _musicPath;
    if (audioPath == null) throw StateError('Choose a music track first.');
    final directory = await getTemporaryDirectory();
    final photoPath = '${directory.path}/zoonl_short_photo_${DateTime.now().microsecondsSinceEpoch}.png';
    final outputPath = '${directory.path}/zoonl_short_photo_music_${DateTime.now().microsecondsSinceEpoch}.mp4';
    await File(photoPath).writeAsBytes(photoBytes, flush: true);
    if (mounted) setState(() { _exportProgress = 0; _uploading = true; });
    final result = await NativeVideoEditor.composeImageWithAudio(
      ImageVideoComposeRequest(
        imagePath: photoPath,
        audioPath: audioPath,
        outputPath: outputPath,
        targetWidth: 720,
        targetHeight: 1280,
        audioDurationMs: 15000,
        frameRate: 30,
      ),
      onProgress: (progress) {
        if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
      },
    );
    _preparedDurationSeconds = 15;
    return result;
  }

  String _mediaFileExtension(String filePath) {
    final name = filePath.split(Platform.pathSeparator).last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  String? _videoContentType(String extension) {
    switch (extension.toLowerCase()) {
      case 'mp4':
      case 'm4v':
        return 'video/mp4';
      case 'mov':
      case 'qt':
        return 'video/quicktime';
      case 'webm':
        return 'video/webm';
      default:
        return null;
    }
  }

  Future<void> _publishMedia() async {
    final userId = _userId;
    final path = _mediaPath;
    if (userId == null || path == null || !File(path).existsSync()) {
      _message('Sign in and select a valid video or photo first.');
      return;
    }
    if (!_isPhoto && _sourceDurationMs <= 0 &&
        _editorPlayer?.value.isInitialized != true) {
      _message('This video could not be read by the editor. Record it again or choose another video.');
      return;
    }
    if (_uploading) return;
    setState(() { _uploading = true; _exportProgress = 0; });
    String? storagePath;
    String? storageBucket;
    String? soundStoragePath;
    var uploadStage = 'preparing media';
    try {
      final sourceBytes = _isPhoto ? (_photoBytes ?? await File(path).readAsBytes()) : null;
      final normalizedPhoto = _isPhoto ? await _normalizePhotoToPng(sourceBytes!) : null;
      final uploadIsPhoto = _isPhoto && _musicPath == null;
      uploadStage = 'exporting video';
      final uploadPath = _isPhoto
          ? (_musicPath == null ? path : await _exportPhotoWithMusic(normalizedPhoto!))
          : await _exportVideoForPublish(path);
      final objectId = DateTime.now().microsecondsSinceEpoch.toString();
      final ext = uploadIsPhoto ? 'png' : _mediaFileExtension(uploadPath);
      final contentType = uploadIsPhoto ? 'image/png' : _videoContentType(ext);
      if (contentType == null) {
        throw StateError('Unsupported video format .$ext. Choose MP4, MOV, or WebM; other formats are exported to MP4 before upload.');
      }
      storagePath = '$userId/$objectId.$ext';
      final bucketId = _publishVisibility == 'public' ? 'zoonl-shorts' : 'zoonl-shorts-private';
      storageBucket = bucketId;
      final storage = _db.storage.from(bucketId);
      uploadStage = 'uploading media to storage';
      if (uploadIsPhoto) {
        final normalized = normalizedPhoto!;
        if (normalized.length > 100 * 1024 * 1024) {
          throw StateError('Photo is larger than the 100 MB upload limit.');
        }
        await storage.uploadBinary(storagePath, normalized,
          fileOptions: FileOptions(contentType: contentType, cacheControl: '3600', upsert: false));
      } else {
        final file = File(uploadPath);
        if (!await file.exists() || await file.length() < 1024) {
          throw StateError('The exported video file is missing or incomplete.');
        }
        if (await file.length() > 100 * 1024 * 1024) {
          throw StateError('Video is larger than the 100 MB upload limit.');
        }
        await storage.upload(storagePath, file,
          fileOptions: FileOptions(contentType: contentType, cacheControl: '3600', upsert: false));
      }
      final url = storage.getPublicUrl(storagePath);
      String? soundTrackUrl;
      if (_musicPath != null) {
        final soundFile = File(_musicPath!);
        if (!await soundFile.exists() || await soundFile.length() < 256) {
          throw StateError('Selected music file is missing or incomplete.');
        }
        final soundExt = _mediaFileExtension(_musicPath!);
        if (!<String>{'mp3', 'm4a', 'aac', 'wav', 'ogg', 'flac'}.contains(soundExt)) {
          throw StateError('Unsupported music format .$soundExt. Choose MP3, M4A, AAC, WAV, OGG, or FLAC.');
        }
        final soundPath = '$userId/sounds/$objectId.$soundExt';
        soundStoragePath = soundPath;
        uploadStage = 'uploading music track';
        await storage.upload(soundPath, soundFile,
          fileOptions: FileOptions(
            contentType: _audioContentType(soundExt),
            cacheControl: '3600',
            upsert: false,
          ));
        soundTrackUrl = storage.getPublicUrl(soundPath);
      }
      uploadStage = 'saving Short details';
      final duration = uploadIsPhoto ? 1 : _preparedDurationSeconds.clamp(1, 60).toInt();
      final savedShort = await _db.from('short_videos').insert(<String, dynamic>{
        'user_id': userId,
        'storage_path': storagePath,
        'storage_bucket': bucketId,
        'video_url': bucketId == 'zoonl-shorts' ? url : '',
        'caption': _caption.text.trim(),
        'filter_name': _isPhoto
            ? 'Photo • $_selectedFilter'
            : (_recordedWithBeauty ? _selectedFilter : (_musicPath != null ? 'Original + Music' : 'Original')),
        'duration_seconds': duration,
        'media_type': uploadIsPhoto ? 'photo' : 'video',
        'is_public': _publishVisibility == 'public',
        'visibility': _publishVisibility,
        'location_name': _publishLocation.text.trim().isEmpty ? null : _publishLocation.text.trim(),
        'country_name': _publishCountry.isEmpty ? null : _publishCountry,
        'country_code': _publishCountryCode.isEmpty ? null : _publishCountryCode,
        'location_latitude': _publishLatitude,
        'location_longitude': _publishLongitude,
        'hashtags': RegExp(r'(?<![A-Za-z0-9_])#([A-Za-z0-9_]{1,30})')
            .allMatches(_caption.text).map((m) => m.group(1)!.toLowerCase()).toSet().toList(),
        'mentioned_user_ids': _mentionedUserIds.toList(),
        'comments_enabled': _commentsEnabled,
        'downloads_enabled': _downloadsEnabled,
        'duet_enabled': _duetEnabled,
        'stitch_enabled': _stitchEnabled,
        'likes_count': 0,
        'is_filter_baked': _isPhoto || _recordedWithBeauty,
        'sound_track_url': soundTrackUrl,
        'sound_track_title': _musicName,
        'sound_source_video_id': _soundSourceVideoId,
        'sound_source_user_id': _soundSourceUserId,
      }).select('id').single();
      if (savedShort['id'] == null) {
        throw StateError('Storage upload finished, but the Short record was not confirmed.');
      }
      _caption.clear();
      await _musicPlayer.stop();
      await _editorPlayer?.pause();
      await _editorPlayer?.dispose();
      _editorPlayer = null;
      await _disposeCamera();
      if (mounted) setState(() {
        _showEditor = false;
        _showPublishComposer = false;
        _publishLocation.clear();
        _publishLatitude = null;
        _publishLongitude = null;
        _mentionedUserIds.clear();
        _publishPlaces = [];
        _publishPeople = [];
        _publishTags = [];
        _publishVisibility = 'public';
        _mediaPath = null;
        _photoBytes = null;
        _recordWatch = null;
        _recordedWithBeauty = false;
        _musicPath = null;
        _musicName = null;
        _editorStickerPath = null;
        _overlayText.clear();
        _sourceDurationMs = 0;
        _editorPreviewError = null;
        _preparedDurationSeconds = 0;
        _recordSeconds = 0;
        _tab = 1;
      });
      await _loadFeed();
      _message('Your Short is published.');
    } catch (error) {
      final cleanupPaths = <String>[
        if (storagePath != null) storagePath,
        if (soundStoragePath != null) soundStoragePath,
      ];
      if (storagePath != null) {
        try { await _db.storage.from(storageBucket ?? 'zoonl-shorts').remove(<String>[storagePath]); } catch (_) {}
      }
      if (soundStoragePath != null) {
        try { await _db.storage.from('zoonl-shorts').remove(<String>[soundStoragePath]); } catch (_) {}
      }
      _message('Upload failed while $uploadStage: $error');
    } finally {
      if (mounted) setState(() { _uploading = false; _exportProgress = 0; });
    }
  }

  Future<void> _loadFeed() async {
    if (!mounted) return;
    setState(() { _feedLoading = true; _feedError = null; });
    try {
      final current = _userId;
      List<String> followedIds = <String>[];
      if (current != null) {
        final follows = await _db.from('user_follows')
            .select('following_id').eq('follower_id', current);
        followedIds = List<Map<String, dynamic>>.from(follows)
            .map((row) => row['following_id'].toString()).toList();
      }
      List<Map<String, dynamic>> videos = <Map<String, dynamic>>[];
      if (!widget.liveOnly && (!widget.followingOnly || followedIds.isNotEmpty || widget.profileCollection != null || widget.creatorUserId != null)) {
        var query = _db.from('short_videos')
            .select('id,user_id,storage_path,storage_bucket,video_url,caption,filter_name,duration_seconds,media_type,likes_count,views_count,saves_count,shares_count,comments_count,created_at,is_filter_baked,sound_track_url,sound_track_title,sound_source_video_id,sound_source_user_id,visibility,location_name,location_latitude,location_longitude,country_name,country_code,hashtags,mentioned_user_ids,comments_enabled,downloads_enabled,duet_enabled,stitch_enabled');
        if (widget.creatorUserId != null) {
          query = query.eq('user_id', widget.creatorUserId!);
          if (widget.creatorPublicOnly) {
            query = query.eq('visibility', 'public');
          } else if (widget.creatorUserId != current) {
            query = query.eq('visibility', 'public');
          }
        } else if (widget.profileCollection == 'my' && current != null) {
          query = query.eq('user_id', current);
        } else if (widget.profileCollection == 'saved' && current != null) {
          final savedRows = await _db.from('short_video_saves').select('video_id').eq('user_id', current);
          final savedVideoIds = (savedRows as List).map((row) => row['video_id'].toString()).toList();
          if (savedVideoIds.isEmpty) {
            query = query.inFilter('id', <String>['00000000-0000-0000-0000-000000000000']);
          } else {
            query = query.inFilter('id', savedVideoIds);
          }
        } else if (widget.followingOnly) {
          query = query.eq('visibility', 'public').inFilter('user_id', followedIds);
        } else {
          final mutualIds = <String>[];
          if (current != null && followedIds.isNotEmpty) {
            final mutualRows = await _db.from('user_follows')
                .select('follower_id')
                .eq('following_id', current)
                .inFilter('follower_id', followedIds);
            mutualIds.addAll((mutualRows as List)
                .map((row) => (row as Map)['follower_id'].toString()));
          }
          if (mutualIds.isEmpty) {
            query = query.eq('visibility', 'public');
          } else {
            query = query.or('visibility.eq.public,and(visibility.eq.friends,user_id.in.(${mutualIds.join(",")}))');
          }
        }
        final rows = await query.order('created_at', ascending: false).limit(80);
        videos = List<Map<String, dynamic>>.from(rows);
        for (final video in videos) {
          final bucket = (video['storage_bucket'] ?? 'zoonl-shorts').toString();
          final path = (video['storage_path'] ?? '').toString();
          if (bucket == 'zoonl-shorts-private' && path.isNotEmpty) {
            try {
              video['video_url'] = await _db.storage.from(bucket).createSignedUrl(path, 3600);
            } catch (error) {
              debugPrint('Private Short URL could not be signed: $error');
              video['video_url'] = '';
            }
          }
        }
      }
      // Enforce Following membership again on the client. This prevents any
      // unrelated public Short from leaking into the Following tab if a
      // backend query/policy ever returns a broader result set.
      if (widget.followingOnly && widget.profileCollection == null) {
        final allowedCreators = followedIds.toSet();
        videos.removeWhere((video) =>
            !allowedCreators.contains(video['user_id']?.toString() ?? ''));
      }
      final ids = <String>{...videos.map((row) => row['user_id'].toString()), if (widget.followingOnly) ...followedIds}.toList();
      // Public feed identity must come only from the public profile view.
      // The private profiles table intentionally limits reads to the owner.
      final publicProfiles = ids.isEmpty ? <Map<String, dynamic>>[] :
        List<Map<String, dynamic>>.from(await _db.from('user_public_profiles')
          .select('user_id,zoonl_id,display_name,username,avatar_url').inFilter('user_id', ids));
      final publicById = <String, Map<String, dynamic>>{
        for (final profile in publicProfiles) profile['user_id'].toString(): profile,
      };
      final likedIds = <String>{};
      final savedIds = <String>{};
      final followingSet = <String>{};
      if (current != null) {
        if (videos.isNotEmpty) {
          final likes = await _db.from('short_video_likes').select('video_id').eq('user_id', current);
          for (final like in likes) { likedIds.add(like['video_id'].toString()); }
          final saves = await _db.from('short_video_saves').select('video_id').eq('user_id', current);
          for (final save in saves) { savedIds.add(save['video_id'].toString()); }
        }
        if (ids.isNotEmpty) {
          final follows = await _db.from('user_follows').select('following_id')
              .eq('follower_id', current).inFilter('following_id', ids);
          for (final follow in follows) { followingSet.add(follow['following_id'].toString()); }
        }
      }
      final heartbeatCutoff = DateTime.now().toUtc()
          .subtract(const Duration(seconds: 90)).toIso8601String();
      final sessionRows = widget.profileCollection == null
          ? await _db.from('room_live_sessions')
              .select('room_id').eq('session_status', 'live')
              .gte('last_heartbeat_at', heartbeatCutoff)
          : <Map<String, dynamic>>[];
      final activeRoomIds = (sessionRows as List)
          .map((row) => (row as Map)['room_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty).toSet().toList();
      List<Map<String, dynamic>> liveRows = <Map<String, dynamic>>[];
      if (activeRoomIds.isNotEmpty) {
        var liveQuery = _db.from('live_rooms')
            .select('id,owner_id,room_name,room_type,viewer_count,created_at')
            .eq('is_live', true).eq('is_private', false).eq('is_locked', false)
            .eq('room_type', 'video').inFilter('id', activeRoomIds);
        if (widget.followingOnly) {
          if (followedIds.isNotEmpty) {
            liveQuery = liveQuery.inFilter('owner_id', followedIds);
            liveRows = List<Map<String, dynamic>>.from(
                await liveQuery.order('created_at', ascending: false).limit(30));
          }
        } else {
          liveRows = List<Map<String, dynamic>>.from(
              await liveQuery.order('created_at', ascending: false).limit(30));
        }
      }
      final liveByOwner = <String, Map<String, dynamic>>{};
      for (final room in liveRows) {
        liveByOwner.putIfAbsent(room['owner_id'].toString(), () => room);
      }
      _followingIds
        ..clear()
        ..addAll(followingSet);
      final profileIds = <String>{...ids, ...liveRows.map((room) => room['owner_id'].toString())}.toList();
      final missingLiveProfiles = profileIds.where((id) => !publicById.containsKey(id)).toList();
      if (missingLiveProfiles.isNotEmpty) {
        final extraProfiles = await _db.from('user_public_profiles')
            .select('user_id,zoonl_id,display_name,username,avatar_url')
            .inFilter('user_id', missingLiveProfiles);
        for (final profile in extraProfiles as List) {
          final item = Map<String, dynamic>.from(profile as Map);
          publicById[item['user_id'].toString()] = item;
        }
      }
      for (final video in videos) {
        final userId = video['user_id'].toString();
        final publicProfile = publicById[userId] ?? <String, dynamic>{};
        final displayName = (publicProfile['display_name'] ?? '').toString().trim();
        final username = (publicProfile['username'] ?? '').toString().trim();
        video['author_name'] = displayName.isNotEmpty
            ? displayName
            : (username.isNotEmpty ? username : 'ZOONL Creator');
        video['author_username'] = publicProfile['username'];
        video['author_avatar'] = publicProfile['avatar_url'];
        video['author_zoonl_id'] = publicProfile['zoonl_id'] ?? '';
        video['author_is_me'] = userId == current;
        video['author_is_followed'] = followingSet.contains(userId);
        video['liked_by_me'] = likedIds.contains(video['id'].toString());
        video['saved_by_me'] = savedIds.contains(video['id'].toString());
        final liveRoom = liveByOwner[userId];
        video['author_is_live'] = liveRoom != null;
        video['author_live_room_id'] = liveRoom?['id'];
        video['author_live_room_type'] = liveRoom?['room_type'] ?? 'video';
      }
      final liveItems = <Map<String, dynamic>>[];
      for (final room in liveRows) {
        final ownerId = room['owner_id']?.toString() ?? '';
        if (ownerId.isEmpty) continue;
        final profile = publicById[ownerId] ?? <String, dynamic>{};
        final displayName = (profile['display_name'] ?? '').toString().trim();
        final username = (profile['username'] ?? '').toString().trim();
        liveItems.add(<String, dynamic>{
          'id': 'live_${room['id']}', 'feed_type': 'live', 'user_id': ownerId,
          'storage_path': '', 'video_url': '',
          'caption': (room['room_name'] ?? 'LIVE broadcast').toString(),
          'filter_name': 'LIVE NOW', 'duration_seconds': 0, 'media_type': 'live',
          'likes_count': 0,
          'author_name': displayName.isNotEmpty ? displayName : (username.isNotEmpty ? username : 'ZOONL Host'),
          'author_username': profile['username'], 'author_avatar': profile['avatar_url'],
          'author_zoonl_id': profile['zoonl_id'] ?? '',
          'author_is_me': ownerId == current, 'author_is_followed': followedIds.contains(ownerId),
          'author_is_live': true, 'author_live_room_id': room['id'],
          'author_live_room_type': room['room_type'] ?? 'video',
          'viewer_count': (room['viewer_count'] as num?)?.toInt() ?? 0,
        });
      }
      final followingLive = widget.followingOnly
          ? liveItems.where((item) => followedIds.contains(item['user_id'])).toList()
          : <Map<String, dynamic>>[];
      final mergedFeed = <Map<String, dynamic>>[];
      var nextLive = 0;
      for (var i = 0; i < videos.length; i++) {
        mergedFeed.add(videos[i]);
        final insertLive = widget.followingOnly ? i == 0 : (i + 1) % 5 == 0;
        if (insertLive && nextLive < liveItems.length) mergedFeed.add(liveItems[nextLive++]);
      }
      while (nextLive < liveItems.length && mergedFeed.length < videos.length + 4 &&
          nextLive < (widget.followingOnly ? liveItems.length : 4)) {
        mergedFeed.add(liveItems[nextLive++]);
      }
      if (videos.isEmpty) mergedFeed.addAll(liveItems.skip(nextLive).take(8));
      final startIndex = widget.collectionGrid || mergedFeed.isEmpty
          ? 0
          : widget.initialVideoIndex.clamp(0, mergedFeed.length - 1).toInt();
      if (mounted) setState(() {
        _feed = mergedFeed;
        _followingLive = followingLive;
        _activeFeedIndex = startIndex;
      });
      if (_feedPager.hasClients) _feedPager.jumpToPage(startIndex);
    } catch (error) {
      // Never leave an old creator/video visible when a refresh fails.
      if (mounted) setState(() {
        _feed = <Map<String, dynamic>>[];
        _activeFeedIndex = 0;
        _feedError = 'Short feed could not load: $error';
      });
      _message('Short feed could not load. Tap Retry to load it again.');
    } finally {
      if (mounted) setState(() => _feedLoading = false);
    }
  }

  Future<void> _useVideoSound(Map<String, dynamic> video) async {
    final audioUrl = video['sound_track_url']?.toString() ?? '';
    if (audioUrl.isEmpty) return;
    try {
      final uri = Uri.tryParse(audioUrl);
      if (uri == null || !uri.hasScheme || !<String>{'https','http'}.contains(uri.scheme)) {
        throw StateError('Invalid sound link.');
      }
      final client = HttpClient();
      try {
        final request = await client.getUrl(uri);
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw StateError('Sound download failed (${response.statusCode}).');
        }
        final builder = BytesBuilder(copy: false);
        await for (final chunk in response) {
          builder.add(chunk);
          if (builder.length > 40 * 1024 * 1024) throw StateError('Sound track exceeds 40 MB.');
        }
        final bytes = builder.takeBytes();
        if (bytes.length < 256) throw StateError('Sound track is empty.');
        final directory = await getTemporaryDirectory();
        final extension = _mediaFileExtension(uri.path).isEmpty ? 'm4a' : _mediaFileExtension(uri.path);
        final localPath = '${directory.path}/zoonl_sound_${DateTime.now().microsecondsSinceEpoch}.$extension';
        await File(localPath).writeAsBytes(bytes, flush: true);
        await _musicPlayer.stop();
        await _musicPlayer.setFilePath(localPath);
        await _musicPlayer.setLoopMode(LoopMode.one);
        if (!mounted) return;
        setState(() {
          _musicPath = localPath;
          _musicName = video['sound_track_title']?.toString() ?? video['author_name']?.toString() ?? 'ZOONL Sound';
          _soundSourceVideoId = video['id']?.toString();
          _soundSourceUserId = video['user_id']?.toString();
          _tab = 0;
          _showEditor = false;
        });
        ShortVideoScreen.studioAudioSuppressed.value = true;
        await _musicPlayer.play();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _tab == 0) unawaited(_openCamera());
        });
        _message('Sound added to Studio. Record your own Short.');
      } finally {
        client.close(force: true);
      }
    } catch (error) {
      _message('Could not use this sound: $error');
    }
  }

  Future<void> _onFeedPageChanged(int index) async {
    if (!mounted || index < 0 || index >= _feed.length) return;
    setState(() => _activeFeedIndex = index);
    final video = _feed[index];
    if (video['feed_type'] == 'live' || video['id'] == null) return;
    try {
      final result = await _db.rpc('record_short_video_view',
        params: <String, dynamic>{'p_video_id': video['id']});
      final data = Map<String, dynamic>.from(result as Map);
      if (!mounted) return;
      setState(() {
        video['views_count'] = (data['views_count'] as num?)?.toInt() ??
            (video['views_count'] as num?)?.toInt() ?? 0;
      });
      // Viewer identities are private to the creator. Public viewers only
      // receive the aggregate count from short_videos.views_count.
      if (video['user_id']?.toString() == _userId) {
        final rows = await _db.from('short_video_views')
            .select('viewer_id,viewed_at')
            .eq('video_id', video['id'])
            .order('viewed_at', ascending: false)
            .limit(5);
        final viewerIds = (rows as List)
            .map((row) => (row as Map)['viewer_id'].toString()).toList();
        if (viewerIds.isNotEmpty) {
          final profiles = await _db.from('user_public_profiles')
              .select('user_id,display_name,username,avatar_url')
              .inFilter('user_id', viewerIds);
          final byId = <String, Map<String, dynamic>>{
            for (final item in profiles as List)
              (item as Map)['user_id'].toString(): Map<String, dynamic>.from(item),
          };
          final preview = viewerIds.map((id) => byId[id]).whereType<Map<String, dynamic>>().toList();
          if (mounted) setState(() => video['viewer_preview'] = preview);
        }
      }
    } catch (error) {
      debugPrint('ZOONL Short view tracking failed: $error');
    }
  }

  Future<void> _toggleLike(Map<String, dynamic> video) async {
    try {
      final result = await _db.rpc('toggle_short_video_like',
        params: <String, dynamic>{'p_video_id': video['id']});
      final data = Map<String, dynamic>.from(result as Map);
      if (!mounted) return;
      setState(() {
        video['liked_by_me'] = data['liked'] == true;
        video['likes_count'] = (data['likes_count'] as num?)?.toInt() ?? 0;
      });
    } catch (error) {
      _message('Like could not be saved: $error');
    }
  }

  Future<void> _toggleShortSave(Map<String, dynamic> video) async {
    if (_userId == null) {
      _message('Sign in to save this Short.');
      return;
    }
    try {
      final result = await _db.rpc('toggle_short_video_save',
        params: <String, dynamic>{'p_video_id': video['id']});
      final data = Map<String, dynamic>.from(result as Map);
      if (!mounted) return;
      setState(() {
        video['saved_by_me'] = data['saved'] == true;
        video['saves_count'] = (data['saves_count'] as num?)?.toInt() ?? 0;
      });
    } catch (error) {
      _message('Bookmark could not be saved: $error');
    }
  }

  Future<void> _recordShortShare(Map<String, dynamic> video) async {
    try {
      final result = await _db.rpc('record_short_video_share',
        params: <String, dynamic>{'p_video_id': video['id']});
      final data = Map<String, dynamic>.from(result as Map);
      if (!mounted) return;
      setState(() => video['shares_count'] =
          (data['shares_count'] as num?)?.toInt() ?? 0);
    } catch (error) {
      debugPrint('ZOONL Short share tracking failed: $error');
    }
  }

  Future<void> _exportShortVideo(Map<String, dynamic> video) async {
    if (video['downloads_enabled'] == false) {
      _message('The creator has disabled downloads for this Short.');
      return;
    }
    final url = video['video_url']?.toString() ?? '';
    if (url.isEmpty || video['feed_type'] == 'live' || video['media_type'] == 'photo') {
      _message('Only uploaded Short videos can be exported.');
      return;
    }
    if (!mounted) return;
    try {
      setState(() { _uploading = true; _exportProgress = 0; });
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasScheme ||
          !<String>{'https', 'http'}.contains(uri.scheme)) {
        throw StateError('This Short has an invalid video URL.');
      }
      final client = HttpClient();
      late Uint8List bytes;
      try {
        final request = await client.getUrl(uri);
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw StateError('Video download failed (HTTP ${response.statusCode}).');
        }
        final builder = BytesBuilder(copy: false);
        await for (final chunk in response) {
          builder.add(chunk);
          if (builder.length > 300 * 1024 * 1024) {
            throw StateError('This video is too large to export.');
          }
        }
        bytes = builder.takeBytes();
      } finally {
        client.close(force: true);
      }
      if (bytes.length < 1024) throw StateError('Downloaded Short is empty or incomplete.');
      final directory = await getTemporaryDirectory();
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final sourcePath = '${directory.path}/zoonl_short_export_source_$stamp.mp4';
      final sourceFile = File(sourcePath);
      await sourceFile.writeAsBytes(bytes, flush: true);
      final outroPath = await _createZoonlShortOutro(directory);
      final outputPath = '${directory.path}/zoonl_short_export_branded_$stamp.mp4';
      final exportedPath = await NativeVideoEditor.composeVideo(
        VideoCompositionRequest(
          clips: <VideoClip>[
            VideoClip.video(sourcePath, fit: VideoFit.contain),
            VideoClip.image(outroPath,
              duration: const Duration(seconds: 2), fit: VideoFit.cover),
          ],
          outputPath: outputPath,
          settings: const VideoExportSettings(width: 720, height: 1280, frameRate: 30),
        ),
        onProgress: (progress) {
          if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
        },
      );
      final exportedFile = File(exportedPath);
      if (!await exportedFile.exists() || await exportedFile.length() < 1024) {
        throw StateError('The exported ZOONL video could not be verified.');
      }
      final hasGalleryAccess = await Gal.hasAccess();
      final galleryAccessGranted = hasGalleryAccess || await Gal.requestAccess();
      if (!galleryAccessGranted) {
        throw StateError('Gallery permission was not granted. Allow ZOONL LIVE to add videos to your gallery.');
      }
      await Gal.putVideo(exportedPath, album: 'ZOONL LIVE');
      if (mounted) _message('Export complete. The branded video was saved to your gallery.');
    } catch (error) {
      if (mounted) _message('Video export failed: $error');
    } finally {
      if (mounted) setState(() { _uploading = false; _exportProgress = 0; });
    }
  }

  Future<void> _shareShortVideo(Map<String, dynamic> video) async {
    if ((video['visibility'] ?? 'public') != 'public') {
      _message('Only public Shorts can be shared outside ZOONL.');
      return;
    }
    final url = video['video_url']?.toString() ?? '';
    if (url.isEmpty) return;
    final caption = (video['caption'] ?? 'Watch this Short on ZOONL LIVE').toString();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          decoration: const BoxDecoration(
            color: Color(0xFFFCFBFF),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 38, height: 4, decoration: BoxDecoration(
                color: const Color(0xFFD8D4E2), borderRadius: BorderRadius.circular(8))),
              const SizedBox(height: 16),
              const Align(alignment: Alignment.centerLeft, child: Text(
                'Share this Short',
                style: TextStyle(color: Color(0xFF241B35), fontSize: 19, fontWeight: FontWeight.w900))),
              const SizedBox(height: 5),
              const Align(alignment: Alignment.centerLeft, child: Text(
                'Send it to friends or share it outside ZOONL.',
                style: TextStyle(color: Color(0xFF827A90), fontSize: 12))),
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.spaceAround,
                runSpacing: 18,
                spacing: 8,
                children: [
                  _shareChoice('WhatsApp', Icons.chat_rounded, const Color(0xFF20B96B), () async {
                    Navigator.pop(sheetContext);
                    final target = Uri.parse('https://wa.me/?text=${Uri.encodeComponent('$caption\\n$url')}');
                    try {
                      if (await launchUrl(target, mode: LaunchMode.externalApplication)) {
                        await _recordShortShare(video);
                      } else {
                        _message('WhatsApp could not be opened.');
                      }
                    } catch (error) { _message('WhatsApp share failed: $error'); }
                  }),
                  _shareChoice('ZOONL Inbox', Icons.send_rounded, const Color(0xFF7654D6), () async {
                    Navigator.pop(sheetContext);
                    await Clipboard.setData(ClipboardData(text: url));
                    await _recordShortShare(video);
                    _message('Short link copied. Paste it into a ZOONL chat.');
                  }),
                  _shareChoice('More', Icons.ios_share_rounded, const Color(0xFF4388E8), () async {
                    Navigator.pop(sheetContext);
                    try {
                      final result = await Share.share(
                        '$caption\\n$url',
                        subject: 'ZOONL LIVE Short',
                      );
                      if (result.status == ShareResultStatus.success) {
                        await _recordShortShare(video);
                      }
                    } catch (error) { _message('Sharing failed: $error'); }
                  }),
                  _shareChoice('Copy link', Icons.link_rounded, const Color(0xFF566273), () async {
                    Navigator.pop(sheetContext);
                    await Clipboard.setData(ClipboardData(text: url));
                    await _recordShortShare(video);
                    _message('Short link copied.');
                  }),
                  if (video['media_type'] != 'photo' && video['feed_type'] != 'live')
                    _shareChoice('Save video', Icons.download_rounded, const Color(0xFF18A6B6), () {
                      Navigator.pop(sheetContext);
                      unawaited(_exportShortVideo(video));
                    }),
                  if (video['user_id']?.toString() == _userId)
                    _shareChoice('Delete', Icons.delete_outline_rounded, const Color(0xFFE34F70), () {
                      Navigator.pop(sheetContext);
                      unawaited(_deleteVideo(video));
                    }),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Widget _shareChoice(String label, IconData icon, Color color, VoidCallback onTap) {
    return SizedBox(
      width: 76,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54, height: 54,
              decoration: BoxDecoration(
                color: color.withOpacity(.11),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: color.withOpacity(.20)),
              ),
              child: Icon(icon, color: color, size: 25),
            ),
            const SizedBox(height: 7),
            Text(label, textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF41384F), fontSize: 10, fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleCreatorFollow(Map<String, dynamic> video) async {
    final current = _userId;
    final target = video['user_id']?.toString() ?? '';
    if (current == null || target.isEmpty || target == current) return;
    final wasFollowing = _followingIds.contains(target);
    setState(() {
      if (wasFollowing) { _followingIds.remove(target); }
      else { _followingIds.add(target); }
      video['author_is_followed'] = !wasFollowing;
    });
    try {
      if (wasFollowing) {
        await _db.from('user_follows').delete()
            .eq('follower_id', current).eq('following_id', target);
      } else {
        await _db.from('user_follows').insert({
          'follower_id': current,
          'following_id': target,
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (wasFollowing) { _followingIds.add(target); }
        else { _followingIds.remove(target); }
        video['author_is_followed'] = wasFollowing;
      });
      _message('Follow update failed: $error');
    }
  }

  void _openCreatorProfile(Map<String, dynamic> video) {
    final userId = video['user_id']?.toString() ?? '';
    if (userId.isEmpty) return;
    final person = <String, dynamic>{
      'user_id': userId,
      'zoonl_id': video['author_zoonl_id'] ?? '',
      'display_name': video['author_name'] ?? 'ZOONL Creator',
      'username': video['author_username'] ?? '',
      'avatar_url': video['author_avatar'] ?? '',
    };
    Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => PublicUserProfileScreen(person: person, membership: 'NONE'),
    ));
  }

  void _openCreatorMessage(Map<String, dynamic> video) {
    final userId = video['user_id']?.toString() ?? '';
    if (userId.isEmpty || userId == _userId) return;
    Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => PrivateChatScreen(
        peerId: userId,
        peerName: (video['author_name'] ?? 'ZOONL Creator').toString(),
        peerAvatar: video['author_avatar']?.toString(),
        peerZoonlId: (video['author_zoonl_id'] ?? 'ID').toString(),
      ),
    ));
  }

  Future<void> _openCreatorLive(Map<String, dynamic> video) async {
    final userId = video['user_id']?.toString() ?? '';
    if (userId.isEmpty) return;
    try {
      var roomId = video['author_live_room_id']?.toString() ?? '';
      var roomType = video['author_live_room_type']?.toString() ?? 'video';
      if (roomId.isEmpty) {
        final rows = await _db.from('live_rooms').select('id,room_type')
            .eq('owner_id', userId).eq('is_live', true)
            .eq('is_private', false).eq('is_locked', false)
            .order('created_at', ascending: false).limit(1);
        if (rows is! List || rows.isEmpty) {
          _message('This creator is not live right now.');
          return;
        }
        final room = Map<String, dynamic>.from(rows.first as Map);
        roomId = room['id'].toString();
        roomType = (room['room_type'] ?? 'video').toString();
      }
      if (!mounted) return;
      await Navigator.of(context).push<void>(MaterialPageRoute<void>(
        builder: (_) => LiveScreen(
          userName: (video['author_name'] ?? 'ZOONL Host').toString(),
          userId: (video['author_zoonl_id'] ?? '').toString(),
          joinRoomId: roomId,
          roomType: roomType,
        ),
      ));
    } catch (error) {
      _message('Could not open creator LIVE: $error');
    }
  }

  Future<void> _deleteVideo(Map<String, dynamic> video) async {
    final userId = _userId;
    if (userId == null || video['user_id']?.toString() != userId) {
      _message('You can only delete your own Short.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this Short?'),
        content: const Text('This will remove the video from the feed and delete its uploaded file.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('CANCEL')),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE05272)),
            child: const Text('DELETE'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final storagePath = video['storage_path']?.toString() ?? '';
      if (storagePath.isNotEmpty) {
        final bucket = (video['storage_bucket'] ?? 'zoonl-shorts').toString();
        await _db.storage.from(bucket).remove(<String>[storagePath]);
      }
      await _db.from('short_videos')
          .delete()
          .eq('id', video['id'])
          .eq('user_id', userId);
      if (!mounted) return;
      setState(() {
        _feed.removeWhere((row) => row['id'].toString() == video['id'].toString());
        _activeFeedIndex = _feed.isEmpty ? 0 : _activeFeedIndex.clamp(0, _feed.length - 1);
      });
      _message('Short deleted.');
    } catch (error) {
      _message('Could not delete this Short: $error');
    }
  }

  Future<void> _openComments(Map<String, dynamic> video) async {
    if (video['comments_enabled'] == false) {
      _message('Comments are disabled for this Short.');
      return;
    }
    final controller = TextEditingController();
    final videoId = video['id'].toString();

    Future<List<Map<String, dynamic>>> loadComments() async {
      final rows = await _db.from('short_video_comments')
          .select('id,user_id,comment,created_at')
          .eq('video_id', videoId)
          .order('created_at', ascending: true)
          .limit(100);
      final items = List<Map<String, dynamic>>.from(rows);
      final ids = items.map((row) => row['user_id'].toString()).toSet().toList();
      final publicProfiles = ids.isEmpty ? <Map<String, dynamic>>[] :
        List<Map<String, dynamic>>.from(await _db.from('user_public_profiles')
          .select('user_id,display_name,username,avatar_url').inFilter('user_id', ids));
      final publicById = <String, Map<String, dynamic>>{
        for (final profile in publicProfiles) profile['user_id'].toString(): profile,
      };
      for (final item in items) {
        final profile = publicById[item['user_id'].toString()] ?? <String, dynamic>{};
        item['author_name'] = profile['display_name'] ?? profile['username'] ?? 'ZOONL User';
        item['author_avatar'] = profile['avatar_url'];
      }
      return items;
    }

    try {
      var comments = await loadComments();
      if (!mounted) { controller.dispose(); return; }
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: _panel,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (sheetContext) => StatefulBuilder(
          builder: (context, setSheetState) => SafeArea(
            child: SizedBox(
              height: MediaQuery.of(context).size.height * .72,
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 12 + MediaQuery.of(context).viewInsets.bottom),
                child: Column(children: [
                  Row(children: [
                    const Expanded(child: Text('COMMENTS', style: TextStyle(
                      color: _gold, fontWeight: FontWeight.w900, letterSpacing: .8))),
                    IconButton(onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: const Icon(Icons.close, color: Color(0xFF766A83))),
                  ]),
                  Expanded(
                    child: comments.isEmpty
                        ? const Center(child: Text('No comments yet. Start the conversation.',
                            style: TextStyle(color: Colors.white54, fontSize: 12)))
                        : ListView.separated(
                            itemCount: comments.length,
                            separatorBuilder: (_, __) => const Divider(color: Colors.white12),
                            itemBuilder: (context, index) {
                              final item = comments[index];
                              final avatar = item['author_avatar']?.toString() ?? '';
                              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                CircleAvatar(radius: 16,
                                  backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                                  child: avatar.startsWith('http') ? null :
                                    const Icon(Icons.person, color: Colors.white70, size: 17)),
                                const SizedBox(width: 9),
                                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(item['author_name']?.toString() ?? 'ZOONL User',
                                    style: const TextStyle(color: _gold, fontSize: 11, fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 3),
                                  Text(item['comment']?.toString() ?? '',
                                    style: const TextStyle(color: Colors.white, fontSize: 12)),
                                ])),
                              ]);
                            },
                          ),
                  ),
                  Row(children: [
                    Expanded(child: TextField(
                      controller: controller,
                      maxLength: 300,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: 'Write a comment…',
                        hintStyle: const TextStyle(color: Colors.white38),
                        filled: true,
                        fillColor: const Color(0xFF1B1428),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      ),
                    )),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: () async {
                        final message = controller.text.trim();
                        if (message.isEmpty) return;
                        try {
                          await _db.from('short_video_comments').insert({
                            'video_id': videoId,
                            'user_id': _userId,
                            'comment': message,
                          });
                          controller.clear();
                          final refreshed = await loadComments();
                          if (mounted) setState(() => video['comments_count'] = refreshed.length);
                          if (sheetContext.mounted) setSheetState(() => comments = refreshed);
                        } catch (error) {
                          _message('Comment could not be sent: $error');
                        }
                      },
                      style: IconButton.styleFrom(backgroundColor: const Color(0xFF8E61D8)),
                      icon: const Icon(Icons.send_rounded, color: Colors.white),
                    ),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      _message('Comments could not load: $error');
    } finally {
      controller.dispose();
    }
  }

  String _time(int seconds) =>
      '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';

  Widget _pill(String text, {bool active = false, VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: active ? const LinearGradient(colors: [Color(0xFFB779F5), Color(0xFF7752C8)]) : null,
          color: active ? null : Colors.white.withOpacity(.08),
          border: Border.all(color: active ? _gold : Colors.white24),
        ),
        child: Text(text, style: TextStyle(color: Colors.white, fontSize: 11,
          fontWeight: active ? FontWeight.w900 : FontWeight.w600)),
      ),
    );
  }

  Widget _actionButton({
    required IconData icon, required String label, required Color color,
    required VoidCallback? onTap, double height = 46,
  }) => SizedBox(height: height, child: FilledButton.icon(
    onPressed: onTap,
    style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    icon: Icon(icon, size: 19),
    label: FittedBox(child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900))),
  ));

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

  Future<void> _selectStudioFilter(String filterId) async {
    final settings = _shortBeautySettings.copyWith(
      filterId: filterId,
      filterIntensity: filterId.isEmpty ? 0 : 1,
    );
    await _previewShortBeautySettings(settings);
  }

  Widget _buildQuickFilterRail() {
    final processor = _beautyProcessor;
    if (!_cameraPreviewReady || processor == null || !processor.hasActiveProcessedTrack) {
      return const SizedBox(
        height: 64,
        child: Center(
          child: Text(
            'Start camera to load Tencent Beauty controls',
            style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
      );
    }
    // Render Tencent's complete S1-07 panel directly in Short Video instead
    // of showing the old four-item LUT-only quick-filter strip.
    return SizedBox(
      height: 238,
      child: ZoonlTencentBeautyPanel(
        key: const ValueKey<String>('zoonl-short-tencent-s1-07-panel'),
        processor: processor,
      ),
    );
  }

  Widget _buildStudio() {
    return LayoutBuilder(builder: (context, constraints) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xFFFFF8FD)),
          if (_cameraMounted && _cameraTrack != null)
            livekit.VideoTrackRenderer(
              _cameraTrack!,
              fit: livekit.VideoViewFit.cover,
            )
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
            const Center(child: ZoonlBrandLoader(color: Color(0xFF8DE7E0))),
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
                const Text('RECORD SHORT', style: TextStyle(color: Color(0xFF291B3B), fontWeight: FontWeight.w900, letterSpacing: .8)),
                Text(_recording ? 'Recording  •  ${_time(_recordSeconds)} / ${_time(_maxRecordingSeconds)}' : (_countingDown ? 'Get ready…' : 'Full-screen camera studio'),
                  style: const TextStyle(color: Color(0xFF675A75), fontSize: 11)),
              ])),
              IconButton.filledTonal(
                onPressed: (_recording || _countingDown || _switchingCamera || !_cameraPreviewReady) ? null : _flipCamera,
                icon: _switchingCamera
                    ? const SizedBox(width: 18, height: 18, child: ZoonlBrandLoader(strokeWidth: 2))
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
                  colors: [Color(0x00FFFFFF), Color(0xEFFFFFFF), Color(0xFFFFFFFF)],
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
                _buildQuickFilterRail(),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    onPressed: (_recording || _countingDown) ? null : _pickVideo,
                    icon: const Icon(Icons.video_library_rounded, size: 18),
                    label: const Text('VIDEO'),
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF4C356B),
                      side: const BorderSide(color: Color(0xFFD8C8E8))),
                  )),
                  const SizedBox(width: 7),
                  Expanded(child: OutlinedButton.icon(
                    onPressed: (_recording || _countingDown) ? null : _pickPhoto,
                    icon: const Icon(Icons.photo_library_rounded, size: 18),
                    label: const Text('GALLERY'),
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF4C356B),
                      side: const BorderSide(color: Color(0xFFD8C8E8))),
                  )),
                ]),
                const SizedBox(height: 7),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    onPressed: !_cameraPreviewReady || _recording || _countingDown
                        ? null : _capturePhotoWithEffects,
                    icon: const Icon(Icons.camera_alt_rounded, size: 18),
                    label: const Text('SNAP PHOTO'),
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF4C356B),
                      side: const BorderSide(color: Color(0xFFD8C8E8))),
                  )),
                ]),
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
                                child: ZoonlBrandLoader(strokeWidth: 2.5, color: Colors.white))
                            : Icon(_recording ? Icons.stop_rounded : Icons.fiber_manual_record_rounded,
                                size: 38),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _stoppingRecording ? 'SAVING RECORDING…'
                          : (_recording ? 'STOP • ${_time(_recordSeconds)} / ${_time(_maxRecordingSeconds)}'
                              : (_countingDown ? 'GET READY…' : 'RECORD SHORT VIDEO')),
                      style: const TextStyle(color: Color(0xFF342345),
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


  Future<void> _choosePublishVisibility() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Who can view this post',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 14),
            for (final item in const [
              ('public', 'Everyone', Icons.public_rounded, 'Anyone can discover and watch this Short'),
              ('friends', 'Friends', Icons.people_alt_outlined, 'Followers you follow back'),
              ('private', 'Only you', Icons.lock_outline_rounded, 'Private to your account'),
            ])
              ListTile(
                leading: Icon(item.$3, color: const Color(0xFF21172E)),
                title: Text(item.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(item.$4),
                trailing: Radio<String>(
                  value: item.$1,
                  groupValue: _publishVisibility,
                  activeColor: const Color(0xFFFF2458),
                  onChanged: (value) => Navigator.pop(sheetContext, value),
                ),
                onTap: () => Navigator.pop(sheetContext, item.$1),
              ),
          ]),
        ),
      ),
    );
    if (choice != null && mounted) setState(() => _publishVisibility = choice);
  }

  Widget _buildPublishComposer() {
    final player = _editorPlayer;
    final visibilityLabel = _publishVisibility == 'public'
        ? 'Everyone can view this post'
        : (_publishVisibility == 'friends' ? 'Friends can view this post' : 'Only you can view this post');
    return ColoredBox(
      color: Colors.white,
      child: SafeArea(
        child: Column(children: [
          Expanded(child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
            children: [
              Row(children: [
                IconButton(
                  onPressed: _uploading ? null : () => setState(() => _showPublishComposer = false),
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.black),
                ),
                const Spacer(),
                const Text('POST', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, letterSpacing: 1)),
                const Spacer(),
                const SizedBox(width: 44),
              ]),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: TextField(
                  controller: _caption,
                  onChanged: _onPublishCaptionChanged,
                  maxLength: 180,
                  maxLines: 5,
                  minLines: 3,
                  style: const TextStyle(color: Colors.black, fontSize: 16),
                  decoration: const InputDecoration(
                    hintText: 'Write a caption… Add #hashtags or @mentions',
                    border: InputBorder.none,
                    counterStyle: TextStyle(color: Colors.black45),
                  ),
                )),
                const SizedBox(width: 12),
                Container(
                  width: 104,
                  height: 142,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: const Color(0xFFECECF0),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: _isPhoto && _photoBytes != null
                      ? Image.memory(_photoBytes!, fit: BoxFit.cover)
                      : (player != null && player.value.isInitialized
                          ? VideoPlayer(player)
                          : const Icon(Icons.video_library_outlined, size: 36, color: Colors.black45)),
                ),
              ]),
              if (_publishPeople.isNotEmpty)
                Container(
                  decoration: BoxDecoration(color: const Color(0xFFF5F0FA), borderRadius: BorderRadius.circular(12)),
                  child: Column(children: _publishPeople.map((person) => ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      backgroundImage: (person['avatar_url']?.toString().startsWith('http') ?? false)
                          ? NetworkImage(person['avatar_url'].toString()) : null,
                      child: (person['avatar_url']?.toString().startsWith('http') ?? false) ? null : const Icon(Icons.person),
                    ),
                    title: Text((person['display_name'] ?? person['username'] ?? '').toString()),
                    subtitle: Text('@' + (person['username'] ?? '').toString()),
                    onTap: () => _insertPublishToken(person['username'].toString(), '@', person['user_id']?.toString()),
                  )).toList()),
                ),
              if (_publishTags.isNotEmpty)
                Wrap(spacing: 6, children: _publishTags.map((tag) => ActionChip(
                  label: Text('#' + tag), onPressed: () => _insertPublishToken(tag, '#'),
                )).toList()),
              const Divider(height: 22),
              if (_publishCountry.isNotEmpty)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.flag_outlined, color: Colors.black),
                  title: const Text('Country', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w700)),
                  subtitle: Text(_publishCountryCode.isEmpty ? _publishCountry : '$_publishCountry • $_publishCountryCode'),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.location_on_outlined, color: Colors.black),
                title: const Text('Location', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w700)),
                subtitle: TextField(
                  controller: _publishLocation,
                  style: const TextStyle(color: Colors.black, fontSize: 13),
                  onChanged: _searchPublishPlace,
                  decoration: const InputDecoration(
                    hintText: 'Search any city, landmark or place worldwide',
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
              if (_publishPlaces.isNotEmpty)
                Container(
                  decoration: BoxDecoration(color: const Color(0xFFF5F0FA), borderRadius: BorderRadius.circular(12)),
                  child: Column(children: _publishPlaces.map((place) => ListTile(
                    dense: true,
                    leading: const Icon(Icons.place_outlined),
                    title: Text(place['label'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
                    onTap: () => _selectPublishPlace(place),
                  )).toList()),
                ),
              const Divider(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.public_rounded, color: Colors.black),
                title: Text(visibilityLabel, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w700)),
                trailing: const Icon(Icons.chevron_right_rounded, color: Colors.black54),
                onTap: _choosePublishVisibility,
              ),
              const Divider(height: 12),
              const Padding(
                padding: EdgeInsets.only(top: 8, bottom: 4),
                child: Text('More options', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow comments', style: TextStyle(color: Colors.black)),
                value: _commentsEnabled,
                activeColor: const Color(0xFFFF2458),
                onChanged: (v) => setState(() => _commentsEnabled = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow downloads', style: TextStyle(color: Colors.black)),
                value: _downloadsEnabled,
                activeColor: const Color(0xFFFF2458),
                onChanged: (v) => setState(() => _downloadsEnabled = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow Duet', style: TextStyle(color: Colors.black)),
                value: _duetEnabled,
                activeColor: const Color(0xFFFF2458),
                onChanged: (v) => setState(() => _duetEnabled = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow Stitch', style: TextStyle(color: Colors.black)),
                value: _stitchEnabled,
                activeColor: const Color(0xFFFF2458),
                onChanged: (v) => setState(() => _stitchEnabled = v),
              ),
            ],
          )),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
            child: SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton.icon(
                onPressed: _uploading ? null : _publishMedia,
                icon: _uploading
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.publish_rounded),
                label: Text(_uploading ? 'PUBLISHING…' : 'POST SHORT'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFF2458),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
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
            _musicPath = null; _musicName = null; _editorStickerPath = null;
            _overlayText.clear(); _sourceDurationMs = 0; _editorPreviewError = null;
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
        child: Stack(fit: StackFit.expand, children: [
          if (_isPhoto && _photoBytes != null)
            Image.memory(_photoBytes!, fit: BoxFit.contain)
          else if (player != null && player.value.isInitialized)
            Center(child: AspectRatio(
              aspectRatio: player.value.aspectRatio,
              child: VideoPlayer(player),
            ))
          else
            Center(child: Text(
              _editorPreviewError ?? 'Loading video preview…',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            )),
          if (!_isPhoto && _editorStickerPath != null)
            Positioned(
              top: 22, right: 18, width: 88, height: 88,
              child: Image.file(File(_editorStickerPath!), fit: BoxFit.contain),
            ),
          if (!_isPhoto && _overlayText.text.trim().isNotEmpty)
            Positioned(
              left: 14, right: 14, bottom: 26,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0x99000000),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Text(_overlayText.text.trim(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ),
            ),
        ])),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: _uploading ? null : _openRealEffects,
        icon: const Icon(Icons.auto_awesome_rounded),
        label: Text(_beautyEnabled ? 'COLOR LOOK: $_selectedFilter' : 'ADD COLOR LOOK'),
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF52366E),
          side: const BorderSide(color: Color(0xFFD7B7F0)),
        ),
      ),
      if (!_isPhoto) ...[
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton.icon(
            onPressed: _uploading ? null : _pickEditorSticker,
            icon: const Icon(Icons.emoji_emotions_outlined, size: 18),
            label: Text(_editorStickerPath == null ? 'ADD STICKER' : 'CHANGE STICKER'),
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white38)),
          )),
          if (_editorStickerPath != null) ...[
            const SizedBox(width: 7),
            IconButton(
              onPressed: _uploading ? null : () => setState(() => _editorStickerPath = null),
              icon: const Icon(Icons.close, color: Colors.white70),
              tooltip: 'Remove sticker',
            ),
          ],
        ]),
        const SizedBox(height: 7),
        TextField(
          controller: _overlayText,
          maxLength: 60,
          onChanged: (_) => setState(() {}),
          style: const TextStyle(color: Color(0xFF2E2140)),
          decoration: InputDecoration(
            labelText: 'Text on video',
            labelStyle: const TextStyle(color: Color(0xFF766A83)),
            hintText: 'Add a short title or caption',
            hintStyle: const TextStyle(color: Color(0xFF988BA5)),
            filled: true, fillColor: const Color(0xFFF4EEF9),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ],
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
          style: const TextStyle(color: Color(0xFF6D607B), fontSize: 11)),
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
        decoration: BoxDecoration(color: const Color(0xFFF6F0FB), borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE5D8EF))),
        child: Row(children: [
          const Icon(Icons.music_note_rounded, color: _gold, size: 22),
          const SizedBox(width: 9),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_musicName ?? 'Add music from Music Studio',
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF2E2140), fontSize: 11, fontWeight: FontWeight.w800)),
            const Text('Choose audio you own or are licensed to use.',
              style: TextStyle(color: Colors.white54, fontSize: 9)),
          ])),
          if (_musicPath != null) ...[
            IconButton(onPressed: () async {
              if (_musicPlayer.playing) { await _musicPlayer.pause(); }
              else { await _musicPlayer.play(); }
              if (mounted) setState(() {});
            }, icon: Icon(_musicPlayer.playing ? Icons.pause_circle : Icons.play_circle,
              color: const Color(0xFF8050C4), size: 27)),
            IconButton(onPressed: _removeMusic,
              icon: const Icon(Icons.close, color: Colors.white70)),
          ],
          TextButton(onPressed: _uploading ? null : _openMusicStudio,
            child: const Text('MUSIC STUDIO')),
          TextButton(onPressed: _uploading ? null : _pickMusic,
            child: const Text('MY FILES')),
        ]),
      ),
      const SizedBox(height: 12),
      TextField(controller: _caption, maxLength: 180,
        style: const TextStyle(color: Color(0xFF2E2140)),
        decoration: InputDecoration(labelText: 'Caption',
          labelStyle: const TextStyle(color: Color(0xFF766A83)),
          hintText: 'Write something about your Short…',
          hintStyle: const TextStyle(color: Color(0xFF988BA5)),
          filled: true, fillColor: const Color(0xFFF4EEF9),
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
      _actionButton(icon: Icons.arrow_forward_rounded,
        label: 'NEXT • POST SETTINGS',
        color: const Color(0xFFFF2458), onTap: _uploading ? null : () async {
          await player?.pause();
          if (mounted) setState(() => _showPublishComposer = true);
        }, height: 54),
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
          const Center(child: ZoonlBrandLoader(color: Color(0xFF8DE7E0)))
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
            Text(widget.profileCollection == 'my' ? 'No videos uploaded yet' : widget.profileCollection == 'saved' ? 'No saved videos yet' : (widget.liveOnly ? 'No LIVE broadcasts right now' : (widget.followingOnly ? 'No Following videos yet' : 'No Shorts yet')),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(widget.profileCollection == 'my' ? 'Your uploaded Shorts will appear here.' : widget.profileCollection == 'saved' ? 'Videos you bookmark will appear in this private collection.' : (widget.liveOnly ? 'Public video broadcasts will appear here while they are live.' : 'Create or discover short videos.'),
              style: const TextStyle(color: Colors.white70, fontSize: 11), textAlign: TextAlign.center),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => unawaited(_loadFeed()),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('REFRESH FEED'),
            ),
          ]))
        else if ((widget.profileCollection != null || widget.creatorUserId != null) && widget.collectionGrid)
          GridView.builder(
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 24),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 9,
              mainAxisSpacing: 10,
              childAspectRatio: .72,
            ),
            itemCount: _feed.length,
            itemBuilder: (context, index) {
              final video = _feed[index];
              return _ShortCollectionGridCard(
                key: ValueKey(video['id']),
                video: video,
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => ShortVideoScreen(
                    profileCollection: widget.profileCollection,
                    creatorUserId: widget.creatorUserId,
                    creatorPublicOnly: widget.creatorPublicOnly,
                    collectionGrid: false,
                    initialVideoIndex: index,
                  ),
                )),
              );
            },
          )
        else
          PageView.builder(
            controller: _feedPager,
            scrollDirection: Axis.vertical,
            allowImplicitScrolling: true,
            itemCount: _feed.length,
            onPageChanged: _onFeedPageChanged,
            itemBuilder: (context, index) {
              final video = _feed[index];
              return _ShortFeedTile(
                key: ValueKey(video['id']),
                video: video,
                active: index == _activeFeedIndex,
                preload: index == _activeFeedIndex || index == _activeFeedIndex + 1,
                canDelete: video['user_id']?.toString() == _userId,
                onLike: () => _toggleLike(video),
                onComments: () => _openComments(video),
                onShare: () => _shareShortVideo(video),
                onSave: () => _toggleShortSave(video),
                onDelete: () => _deleteVideo(video),
                onOpenProfile: () => _openCreatorProfile(video),
                onFollow: () => _toggleCreatorFollow(video),
                onMessage: () => _openCreatorMessage(video),
                onOpenLive: () => _openCreatorLive(video),
                onUseSound: () => _useVideoSound(video),
              );
            },
          ),
        if (widget.followingOnly && _followingLive.isNotEmpty)
          Positioned(
            left: 10, right: 10, top: 7,
            child: SafeArea(bottom: false, child: SizedBox(
              height: 76,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _followingLive.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final item = _followingLive[index];
                  final avatar = item['author_avatar']?.toString() ?? '';
                  return GestureDetector(
                    onTap: () => _openCreatorLive(item),
                    child: SizedBox(width: 62, child: Column(children: [
                      Container(padding: const EdgeInsets.all(2.5),
                        decoration: const BoxDecoration(shape: BoxShape.circle,
                          gradient: LinearGradient(colors: [Color(0xFFFF3D68), Color(0xFFFFA24C), Color(0xFFB65CFF)]),
                          boxShadow: [BoxShadow(color: Color(0x66FF3D68), blurRadius: 8)]),
                        child: CircleAvatar(radius: 22, backgroundColor: const Color(0xFF39264D),
                          backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                          child: avatar.startsWith('http') ? null : const Icon(Icons.person, color: Colors.white70))),
                      const SizedBox(height: 3),
                      Text((item['author_name'] ?? 'LIVE').toString(), maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w800)),
                    ])),
                  );
                },
              ),
            )),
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
      body: _showPublishComposer
          ? _buildPublishComposer()
          : (_showEditor
          ? SafeArea(child: _buildEditor())
          : (_tab == 0 ? _buildStudio() : _buildFeed())),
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
    required this.preload,
    required this.canDelete,
    required this.onLike,
    required this.onComments,
    required this.onShare,
    required this.onSave,
    required this.onDelete,
    required this.onOpenProfile,
    required this.onFollow,
    required this.onMessage,
    required this.onOpenLive,
    required this.onUseSound,
  });
  final Map<String, dynamic> video;
  final bool active;
  final bool preload;
  final bool canDelete;
  final VoidCallback onLike;
  final VoidCallback onComments;
  final VoidCallback onShare;
  final VoidCallback onSave;
  final VoidCallback onDelete;
  final VoidCallback onOpenProfile;
  final VoidCallback onFollow;
  final VoidCallback onMessage;
  final Future<void> Function() onOpenLive;
  final Future<void> Function() onUseSound;

  @override
  State<_ShortFeedTile> createState() => _ShortFeedTileState();
}

class _ShortFeedTileState extends State<_ShortFeedTile> {
  VideoPlayerController? _controller;
  livekit.Room? _livePreviewRoom;
  livekit.RemoteVideoTrack? _livePreviewTrack;
  livekit.RemoteVideoTrack? _livePreviewSecondTrack;
  bool _livePreviewConnecting = false;
  bool _livePreviewFailed = false;
  bool _loading = true;
  bool _failed = false;
  bool _livePulse = true;
  Timer? _pulseTimer;

  bool get _isLiveFeed => widget.video['feed_type'] == 'live';

  bool get _isPhoto {
    if (_isLiveFeed) return false;
    final type = widget.video['media_type']?.toString();
    if (type != null) return type == 'photo';
    final path = widget.video['storage_path']?.toString().toLowerCase() ?? '';
    return path.endsWith('.png') || path.endsWith('.jpg') || path.endsWith('.jpeg') || path.endsWith('.webp');
  }

  @override
  void initState() {
    super.initState();
    ShortVideoScreen.studioAudioSuppressed.addListener(_handleStudioAudioSuppression);
    if (_isLiveFeed) {
      if (widget.active) unawaited(_connectLivePreview());
    } else {
      _initPlayer();
    }
    _pulseTimer = Timer.periodic(const Duration(milliseconds: 650), (_) {
      if (mounted && widget.video['author_is_live'] == true) {
        setState(() => _livePulse = !_livePulse);
      }
    });
  }

  bool _initializing = false;

  void _handleStudioAudioSuppression() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (ShortVideoScreen.studioAudioSuppressed.value || !widget.active) {
      unawaited(controller.setVolume(0));
      unawaited(controller.pause());
    } else {
      unawaited(controller.setVolume(1));
      unawaited(controller.play());
    }
  }

  @override
  void didUpdateWidget(covariant _ShortFeedTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isLiveFeed) {
      if (widget.active && !oldWidget.active) unawaited(_connectLivePreview());
      if (!widget.active && oldWidget.active) unawaited(_disconnectLivePreview());
      return;
    }
    if (!widget.preload) {
      final previous = _controller;
      _controller = null;
      if (previous != null) unawaited(previous.dispose());
      if (mounted) setState(() { _loading = true; _failed = false; });
      return;
    }
    if (widget.preload && !oldWidget.preload) {
      unawaited(_initPlayer());
      return;
    }
    if (widget.active != oldWidget.active) unawaited(_syncPlayback());
  }

  Future<void> _syncPlayback() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      if (widget.active && !ShortVideoScreen.studioAudioSuppressed.value) {
        await controller.setVolume(1);
        await controller.play();
      } else {
        await controller.setVolume(0);
        await controller.pause();
      }
    } catch (_) {}
  }

  Future<void> _enterLive() async {
    final controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      try { await controller.setVolume(0); await controller.pause(); } catch (_) {}
    }
    if (_isLiveFeed) await _disconnectLivePreview();
    try { await widget.onOpenLive(); } finally {
      if (!mounted) return;
      if (_isLiveFeed && widget.active) unawaited(_connectLivePreview());
      else if (widget.active) unawaited(_syncPlayback());
    }
  }

  void _onLivePreviewChanged() {
    final room = _livePreviewRoom;
    if (room == null) return;
    for (final participant in room.remoteParticipants.values) {
      for (final publication in participant.videoTrackPublications) {
        if (!publication.subscribed) unawaited(publication.subscribe());
      }
      for (final publication in participant.audioTrackPublications) {
        if (!publication.subscribed) unawaited(publication.subscribe());
      }
    }
    final nextTracks = <livekit.RemoteVideoTrack>[];
    for (final participant in room.remoteParticipants.values) {
      for (final publication in participant.videoTrackPublications) {
        final track = publication.track;
        if (publication.subscribed && track != null) {
          nextTracks.add(track);
          if (nextTracks.length == 2) break;
        }
      }
      if (nextTracks.length == 2) break;
    }
    final first = nextTracks.isNotEmpty ? nextTracks.first : null;
    final second = nextTracks.length > 1 ? nextTracks[1] : null;
    if (mounted && (!identical(first, _livePreviewTrack) ||
        !identical(second, _livePreviewSecondTrack))) {
      setState(() {
        _livePreviewTrack = first;
        _livePreviewSecondTrack = second;
      });
    }
  }

  Future<void> _connectLivePreview() async {
    if (!widget.active || _livePreviewRoom != null || _livePreviewConnecting || !mounted) return;
    final roomId = widget.video['author_live_room_id']?.toString() ?? '';
    if (roomId.isEmpty) {
      if (mounted) setState(() => _livePreviewFailed = true);
      return;
    }
    _livePreviewConnecting = true;
    try {
      final response = await Backend.client.functions.invoke(
        'livekit-token', body: <String, dynamic>{'room_id': roomId});
      final data = Map<String, dynamic>.from(response.data as Map);
      if (!mounted || !widget.active) return;
      final room = livekit.Room();
      _livePreviewRoom = room;
      room.addListener(_onLivePreviewChanged);
      await room.connect(data['url'] as String, data['token'] as String,
        roomOptions: const livekit.RoomOptions(adaptiveStream: true, dynacast: true));
      _onLivePreviewChanged();
      if (mounted) setState(() { _livePreviewFailed = false; _loading = false; });
    } catch (error) {
      debugPrint('ZOONL_LIVE_PREVIEW: $error');
      await _disconnectLivePreview();
      if (mounted) setState(() { _livePreviewFailed = true; _loading = false; });
    } finally {
      _livePreviewConnecting = false;
    }
  }

  Future<void> _disconnectLivePreview() async {
    final room = _livePreviewRoom;
    _livePreviewRoom = null;
    _livePreviewTrack = null;
    _livePreviewSecondTrack = null;
    if (room != null) {
      room.removeListener(_onLivePreviewChanged);
      try { await room.disconnect(); } catch (_) {}
      room.dispose();
    }
  }

  Future<void> _initPlayer() async {
    if (_isPhoto) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (!widget.preload || _initializing || _controller != null) return;
    _initializing = true;
    VideoPlayerController? controller;
    try {
      final uri = Uri.tryParse(widget.video['video_url']?.toString() ?? '');
      if (uri == null || !uri.hasScheme) throw StateError('Short video URL is invalid.');
      controller = VideoPlayerController.networkUrl(uri);
      _controller = controller;
      await controller.initialize();
      if (!mounted || !widget.preload || !identical(_controller, controller)) {
        await controller.dispose();
        return;
      }
      await controller.setLooping(true);
      await controller.setVolume(widget.active && !ShortVideoScreen.studioAudioSuppressed.value ? 1.0 : 0.0);
      await controller.seekTo(Duration.zero);
      if (widget.active && !ShortVideoScreen.studioAudioSuppressed.value) {
        await controller.play();
      } else {
        await controller.pause();
      }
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
    ShortVideoScreen.studioAudioSuppressed.removeListener(_handleStudioAudioSuppression);
    _pulseTimer?.cancel();
    _controller?.dispose();
    unawaited(_disconnectLivePreview());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.video['video_url']?.toString() ?? '';
    final liked = widget.video['liked_by_me'] == true;
    final count = (widget.video['likes_count'] as num?)?.toInt() ?? 0;
  final commentCount = (widget.video['comments_count'] as num?)?.toInt() ?? 0;
  final saveCount = (widget.video['saves_count'] as num?)?.toInt() ?? 0;
  final shareCount = (widget.video['shares_count'] as num?)?.toInt() ?? 0;
  final saved = widget.video['saved_by_me'] == true;
    final avatar = widget.video['author_avatar']?.toString() ?? '';
    final authorIsLive = widget.video['author_is_live'] == true;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(color: Color(0xFF090812)),
      child: Stack(fit: StackFit.expand, children: [
        if (_isLiveFeed)
          GestureDetector(
            onTap: _enterLive,
            child: _livePreviewTrack != null
                ? (_livePreviewSecondTrack != null
                    ? Row(
                        children: [
                          Expanded(child: livekit.VideoTrackRenderer(
                            _livePreviewTrack!, fit: livekit.VideoViewFit.cover)),
                          const SizedBox(width: 2),
                          Expanded(child: livekit.VideoTrackRenderer(
                            _livePreviewSecondTrack!, fit: livekit.VideoViewFit.cover)),
                        ],
                      )
                    : livekit.VideoTrackRenderer(_livePreviewTrack!, fit: livekit.VideoViewFit.cover))
                : ColoredBox(
                    color: const Color(0xFF171323),
                    child: Stack(fit: StackFit.expand, children: [
                      if (avatar.startsWith('http')) Image.network(avatar, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                      if (_livePreviewConnecting || (!_livePreviewFailed && _livePreviewTrack == null))
                        const Center(child: ZoonlBrandLoader(color: Color(0xFFFFD58A))),
                      if (_livePreviewFailed)
                        const Center(child: Icon(Icons.wifi_off_rounded, color: Colors.white70, size: 42)),
                    ]),
                  ),
          )
        else if (_isPhoto)
          Image.network(url, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image, color: Colors.white54, size: 42)))
        else if (_failed)
          const Center(child: Icon(Icons.error_outline, color: Colors.white54, size: 42))
        else if (_loading)
          const Center(child: ZoonlBrandLoader(color: Color(0xFFFFD58A)))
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
        if (_isLiveFeed)
          Positioned(left: 14, top: 54, child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: const Color(0xFFE9234F), borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white, width: 1)),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.circle, color: Colors.white, size: 7), SizedBox(width: 5),
              Text('LIVE NOW', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
            ]),
          )),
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
                    onTap: _enterLive,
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
            if ((widget.video['sound_track_url']?.toString() ?? '').isNotEmpty) ...[
              const SizedBox(height: 6),
              GestureDetector(
                onTap: widget.onUseSound,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xAA21172E),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xCCFFFFFF), width: .8),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.music_note_rounded, color: Colors.white, size: 14),
                    const SizedBox(width: 5),
                    Flexible(child: Text('Use sound • ${widget.video['sound_track_title'] ?? 'Original audio'}',
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800))),
                  ]),
                ),
              ),
            ],
            const SizedBox(height: 5),
            if (_isLiveFeed)
              Text('${(widget.video['viewer_count'] as num?)?.toInt() ?? 0} watching now',
                style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w700))
            else ...[
              Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.visibility_rounded, color: Colors.white, size: 13),
                const SizedBox(width: 4),
                Text('${(widget.video['views_count'] as num?)?.toInt() ?? 0} views',
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
              ]),
              if (widget.video['author_is_me'] == true &&
                  widget.video['viewer_preview'] is List &&
                  (widget.video['viewer_preview'] as List).isNotEmpty) ...[
                const SizedBox(height: 5),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final person in (widget.video['viewer_preview'] as List).take(5))
                    Padding(
                      padding: const EdgeInsets.only(right: 3),
                      child: CircleAvatar(
                        radius: 10,
                        backgroundColor: const Color(0xFF6B5685),
                        backgroundImage: (person['avatar_url']?.toString().startsWith('http') ?? false)
                            ? NetworkImage(person['avatar_url'].toString()) : null,
                        child: (person['avatar_url']?.toString().startsWith('http') ?? false)
                            ? null : const Icon(Icons.person, size: 10, color: Colors.white),
                      ),
                    ),
                ]),
              ],
            ],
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
              onTap: _enterLive,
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
          if (!_isLiveFeed) ...[
            const SizedBox(height: 17),
            InkWell(
              onTap: widget.onLike,
              borderRadius: BorderRadius.circular(30),
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: Icon(
                  liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  color: liked ? const Color(0xFFFF234F) : Colors.white,
                  size: 34,
                  shadows: const [
                    Shadow(color: Color(0xAAFFFFFF), blurRadius: 7),
                    Shadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(0, 1)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text('$count', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
            const SizedBox(height: 18),
            InkWell(
              onTap: widget.onComments,
              borderRadius: BorderRadius.circular(15),
              child: Container(
                width: 43,
                height: 39,
                decoration: BoxDecoration(
                  color: const Color(0x1FFFFFFF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xCCFFFFFF), width: 1.15),
                  boxShadow: const [
                    BoxShadow(color: Color(0x448B9BCB), blurRadius: 9, offset: Offset(0, 3)),
                  ],
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    const Icon(Icons.chat_bubble_outline_rounded, color: Colors.white, size: 25),
                    Positioned(
                      top: 15,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (int i = 0; i < 3; i++)
                            Container(
                              width: 2.7,
                              height: 2.7,
                              margin: const EdgeInsets.symmetric(horizontal: 1.1),
                              decoration: const BoxDecoration(color: Color(0xFFF4F0FF), shape: BoxShape.circle),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text('$commentCount', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
            const SizedBox(height: 13),
            InkWell(
              onTap: widget.onShare,
              borderRadius: BorderRadius.circular(15),
              child: Container(
                width: 43, height: 39,
                decoration: BoxDecoration(
                  color: const Color(0x1FFFFFFF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xCCFFFFFF), width: 1.15),
                  boxShadow: const [BoxShadow(color: Color(0x448B9BCB), blurRadius: 9, offset: Offset(0, 3))],
                ),
                child: const Icon(Icons.reply_rounded, color: Colors.white, size: 26),
              ),
            ),
            const SizedBox(height: 4),
            Text('$shareCount', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            InkWell(
              onTap: widget.onSave,
              borderRadius: BorderRadius.circular(15),
              child: Container(
                width: 43, height: 39,
                decoration: BoxDecoration(
                  color: saved ? const Color(0xAA8C63D7) : const Color(0x1FFFFFFF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: saved ? const Color(0xFFFFD58A) : const Color(0xCCFFFFFF), width: 1.15),
                ),
                child: Icon(saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                  color: saved ? const Color(0xFFFFD58A) : Colors.white, size: 23),
              ),
            ),
            const SizedBox(height: 4),
            Text('$saveCount', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
          ],
          const SizedBox(height: 15),
          InkWell(onTap: widget.onMessage, borderRadius: BorderRadius.circular(30),
            child: const CircleAvatar(radius: 23, backgroundColor: Color(0xAA21152F),
              child: Icon(Icons.send_rounded, color: Colors.white, size: 20))),
        ])),
        if (!_isPhoto && _controller?.value.isPlaying == false && !_loading && !_failed)
          const Center(child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 56)),
      ]),
    );
  }
}


class _ShortCollectionGridCard extends StatefulWidget {
  const _ShortCollectionGridCard({
    super.key,
    required this.video,
    required this.onTap,
  });

  final Map<String, dynamic> video;
  final VoidCallback onTap;

  @override
  State<_ShortCollectionGridCard> createState() => _ShortCollectionGridCardState();
}

class _ShortCollectionGridCardState extends State<_ShortCollectionGridCard> {
  VideoPlayerController? _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    final url = (widget.video['video_url'] ?? '').toString();
    if (url.startsWith('http')) {
      final controller = VideoPlayerController.networkUrl(Uri.parse(url));
      _controller = controller;
      controller.initialize().then((_) async {
        if (!mounted) return;
        await controller.setVolume(0);
        await controller.setLooping(false);
        await controller.seekTo(const Duration(milliseconds: 300));
        await controller.pause();
        if (mounted) setState(() => _ready = true);
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final caption = (widget.video['caption'] ?? 'ZOONL Short Video').toString();
    final views = (widget.video['views_count'] as num?)?.toInt() ?? 0;
    return InkWell(
      onTap: widget.onTap,
      borderRadius: BorderRadius.circular(14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(
              color: const Color(0xFF30233F),
              child: _ready && _controller != null
                  ? FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: _controller!.value.size.width,
                        height: _controller!.value.size.height,
                        child: VideoPlayer(_controller!),
                      ),
                    )
                  : const Center(
                      child: Icon(Icons.play_circle_outline_rounded,
                          color: Colors.white70, size: 42),
                    ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xCC100B19)],
                ),
              ),
            ),
            Positioned(
              left: 9,
              right: 9,
              bottom: 9,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    caption,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.play_arrow_rounded,
                          color: Colors.white, size: 14),
                      Text(
                        '$views',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 10),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
).firstMatch(value);
    if (match == null) {
      if (_publishPeople.isNotEmpty || _publishTags.isNotEmpty) {
        setState(() { _publishPeople = []; _publishTags = []; });
      }
      return;
    }
    final kind = match.group(2)!;
    final term = match.group(3)!.toLowerCase();
    _publishSearchDebounce?.cancel();
    _publishSearchDebounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        if (kind == '@') {
          final rows = await _db.from('user_public_profiles')
              .select('user_id,username,display_name,avatar_url')
              .ilike('username', term + '%').limit(8);
          if (mounted) setState(() { _publishPeople = List<Map<String, dynamic>>.from(rows); _publishTags = []; });
        } else {
          final rows = await _db.from('short_videos').select('hashtags')
              .eq('visibility', 'public').limit(100);
          final counts = <String, int>{};
          for (final row in rows) {
            final values = row['hashtags'];
            if (values is List) for (final raw in values) {
              final tag = raw.toString().replaceFirst('#', '').toLowerCase();
              if (tag.startsWith(term)) counts[tag] = (counts[tag] ?? 0) + 1;
            }
          }
          final tags = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
          if (mounted) setState(() { _publishTags = tags.take(8).toList(); _publishPeople = []; });
        }
      } catch (error) { debugPrint('ZOONL publish autocomplete: $error'); }
    });
  }

  void _insertPublishToken(String value, String prefix, [String? userId]) {
    final text = _caption.text;
    final match = RegExp(r'(^|\s)[@#][A-Za-z0-9_.]{1,30}
    unawaited(const MethodChannel('zoonl_beauty_native').invokeMethod<void>(
      'keepScreenOn', <String, Object?>{'enabled': false},
    ).catchError((_) {}));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    _recordTimer?.cancel();
    _countdownTimer?.cancel();
    if (widget.startInStudio) {
      ShortVideoScreen.studioAudioSuppressed.value = false;
    }
    _musicSearchController.dispose();
    _caption.dispose();
    _publishSearchDebounce?.cancel();
    _publishLocation.dispose();
    _overlayText.dispose();
    _feedPager.dispose();
    _editorPlayer?.dispose();
    unawaited(_musicPlayer.dispose());
    final recorder = _videoRecorder;
    if (recorder != null) unawaited(recorder.stop());
    final cameraTrack = _cameraTrack;
    if (cameraTrack != null) {
      unawaited(cameraTrack.stop().then((_) => cameraTrack.dispose()));
    }
    unawaited(_beautyProcessor?.dispose() ?? Future<void>.value());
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
    unawaited(const MethodChannel('zoonl_beauty_native').invokeMethod<void>(
      'keepScreenOn', <String, Object?>{'enabled': true},
    ).catchError((_) {}));
    setState(() {
      _cameraLoading = true;
      _cameraPreviewReady = false;
      _beautyError = null;
    });
    ZoonlBeautyTrackProcessor? processor;
    livekit.LocalVideoTrack? track;
    try {
      final cameraPermission = await Permission.camera.request();
      if (!cameraPermission.isGranted) {
        throw StateError('Camera permission is required.');
      }
      final microphonePermission = await Permission.microphone.request();
      if (!microphonePermission.isGranted) {
        throw StateError('Microphone permission is required for Short recording.');
      }
      processor = ZoonlBeautyTrackProcessor(
        look: _beautyEnabled ? _shortBeautySettings.filterId : 'natural',
        intensity: _beautyEnabled ? _shortBeautySettings.filterIntensity : 0,
        smoothing: _smoothing,
        whitening: _beautyEnabled ? _shortBeautySettings.whitening : _whitening,
        glow: _glow,
        warmth: _beautyEnabled ? _shortBeautySettings.warmth : 0,
        saturation: _beautyEnabled ? _shortBeautySettings.saturation : 1,
        contrast: _beautyEnabled ? _shortBeautySettings.contrast : 1,
        brightness: _beautyEnabled ? _shortBeautySettings.brightness : 0,
        tint: _beautyEnabled ? _shortBeautySettings.tint : 0,
        lipstick: _lipstick,
        blush: _blush,
        eyeshadow: _eyeshadow,
        eyeliner: _eyeliner,
        eyeBrightness: _eyeBrightness,
        teethWhitening: _teethWhitening,
        faceSlim: _faceSlim,
      );
      track = await livekit.LocalVideoTrack.createCameraTrack(
        livekit.CameraCaptureOptions(
          cameraPosition: _frontCamera
              ? livekit.CameraPosition.front
              : livekit.CameraPosition.back,
          maxFrameRate: 24,
          processor: processor,
        ),
      );
      if (!processor.hasActiveProcessedTrack) {
        throw StateError(processor.diagnostic ?? 'Tencent Xmagic did not attach to the Short Video camera.');
      }
      final sdkFilters = await processor.loadAvailableFilters();
      if (sdkFilters.isEmpty) {
        throw StateError('Tencent Xmagic initialized, but no S1-07 LUT filter assets were found in the installed SDK.');
      }
      _tencentFilters = sdkFilters;
      if (processor != null && !processor.hasActiveProcessedTrack) {
        _beautyError = processor.diagnostic;
        debugPrint('ZOONL_BEAUTY: camera started without live effects: ${processor.diagnostic ?? "processor unavailable"}');
      }
      if (!mounted) {
        await track.stop();
        track.dispose();
        await processor?.dispose();
        return;
      }
      _cameraTrack = track;
      _beautyProcessor = processor;
      _selectedFilter = _beautyEnabled
          ? _tencentFilterName(_shortBeautySettings.filterId)
          : 'Original';
      _recordingUsedBeauty = processor?.hasActiveProcessedTrack == true;
      setState(() {
        _cameraMounted = true;
        _cameraPreviewReady = true;
        _cameraLoading = false;
      });
      if (_beautyError != null) {
        _message('Camera is ready. Beauty filters are temporarily unavailable: $_beautyError');
      }
    } catch (error) {
      try { await track?.stop(); } catch (_) {}
      try { track?.dispose(); } catch (_) {}
      try { await processor?.dispose(); } catch (_) {}
      _cameraTrack = null;
      _beautyProcessor = null;
      _beautyError = error.toString();
      _message('ZOONL camera could not start: $error');
      if (mounted) setState(() {
        _cameraMounted = false;
        _cameraPreviewReady = false;
        _cameraLoading = false;
      });
    }
  }

  Future<void> _disposeCamera() async {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _countingDown = false;
    final recorder = _videoRecorder;
    _videoRecorder = null;
    if (recorder != null) {
      try { await recorder.stop(); } catch (_) {}
    }
    final track = _cameraTrack;
    final processor = _beautyProcessor;
    _cameraTrack = null;
    _beautyProcessor = null;
    _cameraMounted = false;
    _cameraPreviewReady = false;
    if (track != null) {
      try { await track.stop(); } catch (_) {}
      try { track.dispose(); } catch (_) {}
    }
    try { await processor?.dispose(); } catch (_) {}
    if (mounted) setState(() {
      _cameraLoading = false;
      _recording = false;
      _stoppingRecording = false;
    });
  }

  Future<void> _flipCamera() async {
    final track = _cameraTrack;
    if (!_cameraPreviewReady || track == null || _recording || _switchingCamera) return;
    setState(() => _switchingCamera = true);
    try {
      final nextPosition = _frontCamera
          ? livekit.CameraPosition.back
          : livekit.CameraPosition.front;
      await track.setCameraPosition(nextPosition);
      // Camera switching is independent from optional beauty processing.
      if (mounted) setState(() => _frontCamera = !_frontCamera);
    } catch (error) {
      _message('Camera switch failed: $error');
      // Keep the existing preview alive if only the optional effects pipeline
      // failed during a camera switch.
    } finally {
      if (mounted) setState(() => _switchingCamera = false);
    }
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
    await _beautyProcessor?.update(
      look: _beautyEnabled ? _shortBeautySettings.filterId : 'natural',
      intensity: _beautyEnabled ? _shortBeautySettings.filterIntensity : 0,
      smoothing: _smoothing,
      whitening: _whitening,
      glow: _glow,
      warmth: _beautyEnabled ? _shortBeautySettings.warmth : 0,
      saturation: _beautyEnabled ? _shortBeautySettings.saturation : 1,
      contrast: _beautyEnabled ? _shortBeautySettings.contrast : 1,
      brightness: _beautyEnabled ? _shortBeautySettings.brightness : 0,
      tint: _beautyEnabled ? _shortBeautySettings.tint : 0,
      lipstick: _lipstick,
      blush: _blush,
      eyeshadow: _eyeshadow,
      eyeliner: _eyeliner,
      eyeBrightness: _eyeBrightness,
      teethWhitening: _teethWhitening,
      faceSlim: _faceSlim,
    );
    _message(_beautyProcessor?.hasActiveProcessedTrack == true
        ? 'ZOONL camera effects updated live.'
        : 'Camera is running. Live effects are unavailable until the beauty processor attaches.');
  }

  Future<void> _previewShortBeautySettings(ZoonlBeautySettings settings) async {
    final processor = _beautyProcessor;
    if (!_cameraPreviewReady || processor == null ||
        !processor.hasActiveProcessedTrack) {
      _message(processor?.diagnostic ??
          'ZOONL camera effects are not attached. Camera startup must complete with the effects engine active.');
      return;
    }
    try {
      await processor.update(
        look: settings.filterId,
        intensity: settings.filterIntensity,
        smoothing: settings.smoothing,
        whitening: settings.whitening,
        glow: settings.glow,
        warmth: settings.warmth,
        saturation: settings.saturation,
        contrast: settings.contrast,
        brightness: settings.brightness,
        tint: settings.tint,
        lipstick: _lipstick,
        blush: _blush,
        eyeshadow: _eyeshadow,
        eyeliner: _eyeliner,
        eyeBrightness: _eyeBrightness,
        teethWhitening: _teethWhitening,
        faceSlim: _faceSlim,
      );
      if (!mounted) return;
      setState(() {
        _shortBeautySettings = settings;
        _smoothing = settings.smoothing;
        _whitening = settings.whitening;
        _glow = settings.glow;
        _beautyEnabled = settings.filterId != 'natural' ||
            settings.filterIntensity > 0 ||
            settings.whitening > 0 ||
            settings.smoothing > 0;
        _selectedFilter = _tencentFilterName(settings.filterId);
      });
    } catch (error) {
      _message('ZOONL filter could not be applied to the live camera: $error');
    }
  }

  Future<void> _applyMakeupLook(int look) async {
    if (look < 1 || look > 3) return;
    setState(() => _makeupPreset = look);
    _message('Use the Makeup tab to apply Tencent Xmagic makeup materials to the live camera.');
  }

  Future<void> _showZoonlFilterInfo() async {
    await showModalBottomSheet<void>(context: context, backgroundColor: const Color(0xFF17111F),
      builder: (context) => const SafeArea(child: Padding(padding: EdgeInsets.all(22),
        child: Text('Tencent Xmagic S1-07 is processing the live camera track. Beauty controls are sent directly to the active native engine.',
          style: TextStyle(color: Colors.white, height: 1.5)))));
  }

  Future<void> _openRealEffects() async {
    final processor = _beautyProcessor;
    if (!_cameraPreviewReady || processor == null || !processor.hasActiveProcessedTrack) {
      _message(processor?.diagnostic ?? 'Start the camera with Tencent Xmagic active first.');
      return;
    }
    if (_recording) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF21172E),
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .88),
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * .84,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ZoonlTencentBeautyPanel(processor: processor),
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

  Future<void> _capturePhotoWithEffects() async {
    final track = _cameraTrack;
    if (!_cameraPreviewReady || track == null || _recording) return;
    final directory = await getTemporaryDirectory();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final temporaryVideo = '${directory.path}/zoonl_photo_frame_$stamp.mp4';
    final photoPath = '${directory.path}/zoonl_photo_$stamp.png';
    final recorder = rtc.MediaRecorder();
    var started = false;
    try {
      await recorder.start(temporaryVideo, videoTrack: track.mediaStreamTrack);
      started = true;
      await Future<void>.delayed(const Duration(milliseconds: 650));
      await recorder.stop();
      started = false;
      final extracted = await NativeVideoEditor.extractThumbnail(
        VideoThumbnailRequest(
          inputPath: temporaryVideo,
          outputPath: photoPath,
          position: const Duration(milliseconds: 250),
          quality: 100,
        ),
      );
      final bytes = await File(extracted).readAsBytes();
      if (bytes.isEmpty) throw StateError('Processed camera photo is empty.');
      _mediaPath = extracted;
      _photoBytes = bytes;
      _isPhoto = true;
      _recordedWithBeauty = _beautyProcessor?.hasActiveProcessedTrack == true;
      await _disposeCamera();
      await _openEditor();
    } catch (error) {
      _message('Photo capture failed: $error');
    } finally {
      if (started) {
        try { await recorder.stop(); } catch (_) {}
      }
      try {
        final file = File(temporaryVideo);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }
  Future<void> _startRecording() async {
    if (!_cameraPreviewReady || _cameraTrack == null || _recording || _stoppingRecording || _countingDown) {
      _message('Camera preview is not ready yet.'); return;
    }
    final permission = await Permission.microphone.request();
    if (!permission.isGranted) { _message('Microphone permission is required.'); return; }
    if (!mounted || !_cameraPreviewReady) return;
    setState(() { _countingDown = true; _countdownValue = 3; });
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (!mounted || !_cameraPreviewReady) { timer.cancel(); if (mounted) setState(() => _countingDown = false); return; }
      if (_countdownValue > 1) { setState(() => _countdownValue--); return; }
      timer.cancel(); _countdownTimer = null; setState(() => _countingDown = false);
      await _beginNativeRecording();
    });
  }

  Future<void> _beginNativeRecording() async {
    final track = _cameraTrack;
    final processor = _beautyProcessor;
    if (!_cameraPreviewReady || track == null || _recording || _stoppingRecording) return;
    try {
      final directory = await getTemporaryDirectory();
      final path = '${directory.path}/zoonl_short_record_${DateTime.now().microsecondsSinceEpoch}.mp4';
      final recorder = rtc.MediaRecorder();
      await recorder.start(
        path,
        videoTrack: track.mediaStreamTrack,
        audioChannel: rtc.RecorderAudioChannel.INPUT,
      );
      _videoRecorder = recorder;
      _recordingPath = path;
      _recordingUsedBeauty = processor?.hasActiveProcessedTrack == true;
      _recordWatch = Stopwatch()..start();
      if (mounted) setState(() {
        _recording = true;
        _recordSeconds = 0;
      });
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _recording) {
          final elapsed = _recordWatch?.elapsed.inSeconds ?? 0;
          setState(() => _recordSeconds = elapsed.clamp(0, _maxRecordingSeconds));
          if (elapsed >= _maxRecordingSeconds) unawaited(_stopRecording());
        }
      });
    } catch (error) {
      _message('ZOONL processed recording could not start: $error');
    }
  }

  Future<void> _stopRecording() async {
    if (!_recording || _stoppingRecording) return;
    _stoppingRecording = true;
    if (mounted) setState(() {});
    _recordTimer?.cancel();
    _recordTimer = null;
    try {
      final recorder = _videoRecorder;
      final path = _recordingPath;
      if (recorder == null || path == null) {
        throw StateError('The processed recording session is no longer active.');
      }
      await recorder.stop();
      _videoRecorder = null;
      _recordingPath = null;
      _recordWatch?.stop();
      final file = File(path);
      if (!await file.exists() || await file.length() < 1024) {
        throw StateError('ZOONL returned an incomplete processed recording.');
      }
      if ((_recordWatch?.elapsed.inSeconds ?? 0) < 1) {
        await file.delete();
        throw StateError('Record for at least one second before editing.');
      }
      _mediaPath = path;
      _isPhoto = false;
      _recordedWithBeauty = _recordingUsedBeauty;
      _recording = false;
      await _disposeCamera();
      await _openEditor();
      if (mounted && _showEditor) {
        _message('Processed recording saved. Review it, then publish your Short.');
      }
    } catch (error) {
      _message('Processed recording could not be saved: $error');
    } finally {
      _recording = false;
      _stoppingRecording = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _pickVideo() async {
    await _disposeCamera();
    try {
      final file = await _picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(seconds: 60));
      if (file == null) { if (mounted && _tab == 0) unawaited(_openCamera()); return; }
      _mediaPath = file.path;
      _photoBytes = null;
      _sourceDurationMs = 0;
      _editorStickerPath = null;
      _overlayText.clear();
      _isPhoto = false;
      _recordedWithBeauty = false;
      await _openEditor();
    } catch (error) {
      _message('Video could not be selected: $error');
      if (mounted && _tab == 0) unawaited(_openCamera());
    }
  }

  Future<void> _pickPhoto({ImageSource source = ImageSource.gallery}) async {
    await _disposeCamera();
    try {
      final file = await _picker.pickImage(source: source, imageQuality: 100);
      if (file == null) { if (mounted && _tab == 0) unawaited(_openCamera()); return; }
      _mediaPath = file.path;
      _sourceDurationMs = 0;
      _editorStickerPath = null;
      _overlayText.clear();
      _photoBytes = await file.readAsBytes();
      _isPhoto = true;
      _recordedWithBeauty = false;
      _selectedFilter = 'Original';
      await _openEditor();
    } catch (error) {
      _message('Photo could not be selected: $error');
      if (mounted && _tab == 0) unawaited(_openCamera());
    }
  }

  Future<void> _pickEditorSticker() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 95,
      );
      if (file == null || !mounted) return;
      setState(() => _editorStickerPath = file.path);
    } catch (error) {
      _message('Sticker image could not be selected: $error');
    }
  }

  Future<void> _openEditor() async {
    await _editorPlayer?.dispose();
    _editorPlayer = null;
    _editorPreviewError = null;
    _sourceDurationMs = 0;
    if (!_isPhoto && _mediaPath != null) {
      final path = _mediaPath!;
      final player = VideoPlayerController.file(File(path));
      try {
        await player.initialize();
        final durationMs = player.value.duration.inMilliseconds;
        if (durationMs < 1000) {
          throw StateError('A Short must be at least one second long.');
        }
        await player.setLooping(true);
        _sourceDurationMs = durationMs;
        _trimStart = 0;
        _trimEnd = durationMs / 1000.0;
        _speed = 1;
        await player.setPlaybackSpeed(1);
        _editorPlayer = player;
        await player.play();
      } catch (error) {
        await player.dispose();
        // Some Android codecs can be read by Media3 but not by the preview
        // widget. Keep the editor open when the native metadata reader works.
        try {
          final info = await NativeVideoEditor.getMediaInfo(path);
          if (info.duration.inMilliseconds < 1000) {
            throw StateError('A Short must be at least one second long.');
          }
          _sourceDurationMs = info.duration.inMilliseconds;
          _trimStart = 0;
          _trimEnd = info.duration.inMilliseconds / 1000.0;
          _speed = 1;
          _preparedDurationSeconds = info.duration.inSeconds.clamp(1, 60).toInt();
          _editorPreviewError =
              'Video preview is unavailable on this device. The video file is readable and can still be published.';
        } catch (metadataError) {
          _editorPreviewError =
              'Video could not be opened: $metadataError';
        }
      }
    }
    if (mounted) setState(() => _showEditor = true);
    if (_editorPreviewError != null) _message(_editorPreviewError!);
  }

  Future<void> _pickMusic() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.audio,
        allowMultiple: false,
        withData: false,
      );
      if (result == null || result.files.isEmpty) return;
      final selected = result.files.single;
      final path = selected.path;
      if (path == null || !File(path).existsSync()) {
        _message('This audio file is not available locally. Choose a downloaded audio file.');
        return;
      }
      await _musicPlayer.stop();
      await _musicPlayer.setFilePath(path);
      await _musicPlayer.setLoopMode(LoopMode.one);
      if (!mounted) return;
      setState(() {
        _musicPath = path;
        _musicName = selected.name;
        _soundSourceVideoId = null;
        _soundSourceUserId = null;
      });
      await _musicPlayer.play();
    } catch (error) {
      _message('Music could not be selected: $error');
    }
  }


  final TextEditingController _musicSearchController = TextEditingController();
  bool _musicCatalogueLoading = false;
  bool _musicDownloading = false;
  String? _musicCatalogueError;
  List<Map<String, dynamic>> _musicCatalogueTracks = <Map<String, dynamic>>[];

  Future<Map<String, dynamic>> _epidemicMusicRequest(String action, {Map<String, String> query = const <String, String>{}}) async {
    final response = await _db.functions.invoke('zoonl-epidemic-music', method: HttpMethod.get, queryParameters: <String, String>{'action': action, ...query});
    final data = response.data;
    if (response.status < 200 || response.status >= 300) {
      throw StateError(data is Map ? (data['error']?.toString() ?? 'Music request failed') : 'Music request failed');
    }
    if (data is Map) return Map<String, dynamic>.from(data);
    throw StateError('Unexpected music response');
  }

  Future<void> _searchEpidemicMusic(String term) async {
    if (!mounted) return;
    setState(() { _musicCatalogueLoading = true; _musicCatalogueError = null; });
    try {
      final result = await _epidemicMusicRequest('search', query: <String, String>{if (term.trim().isNotEmpty) 'term': term.trim(), 'limit': '30', 'sort': 'Popularity'});
      final raw = result['tracks'];
      final tracks = raw is List ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
      if (mounted) setState(() => _musicCatalogueTracks = tracks);
    } catch (error) {
      if (mounted) setState(() => _musicCatalogueError = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _musicCatalogueLoading = false);
    }
  }

  String _musicArtist(Map<String, dynamic> track) {
    final artists = track['mainArtists'];
    if (artists is List && artists.isNotEmpty) return artists.join(', ');
    return (track['artist'] ?? 'Epidemic Sound').toString();
  }

  Future<void> _previewEpidemicTrack(Map<String, dynamic> track) async {
    final id = track['id']?.toString() ?? '';
    if (id.isEmpty) return;
    try {
      final data = await _epidemicMusicRequest('preview', query: <String, String>{'id': id});
      final streamUrl = (data['url'] ?? data['streamUrl'])?.toString();
      if (streamUrl == null || !streamUrl.startsWith('http')) throw StateError('Preview URL was not returned');
      await _musicPlayer.stop();
      await _musicPlayer.setUrl(streamUrl);
      await _musicPlayer.play();
    } catch (error) { _message('Music preview unavailable: $error'); }
  }

  Future<void> _useEpidemicTrack(Map<String, dynamic> track) async {
    final id = track['id']?.toString() ?? '';
    if (id.isEmpty || _musicDownloading) return;
    setState(() => _musicDownloading = true);
    try {
      final data = await _epidemicMusicRequest('download', query: <String, String>{'id': id});
      final downloadUrl = (data['url'] ?? data['downloadUrl'])?.toString();
      if (downloadUrl == null || !downloadUrl.startsWith('http')) throw StateError('Download URL was not returned');
      final client = HttpClient();
      try {
        final request = await client.getUrl(Uri.parse(downloadUrl));
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) throw StateError('Download failed: ' + response.statusCode.toString());
        final directory = await getTemporaryDirectory();
        final file = File(directory.path + '/zoonl_music_' + id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '') + '.mp3');
        await response.pipe(file.openWrite());
        await _musicPlayer.stop();
        await _musicPlayer.setFilePath(file.path);
        await _musicPlayer.setLoopMode(LoopMode.one);
        if (!mounted) return;
        setState(() { _musicPath = file.path; _musicName = (track['title'] ?? 'Epidemic Sound').toString(); _soundSourceVideoId = null; _soundSourceUserId = null; });
        _message('Music added to your Short Video.');
      } finally { client.close(force: true); }
    } catch (error) { _message('Could not add music: $error'); }
    finally { if (mounted) setState(() => _musicDownloading = false); }
  }

  Future<void> _openMusicStudio() async {
    _musicSearchController.clear();
    await _searchEpidemicMusic('');
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, backgroundColor: const Color(0xFFFFFBFF),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) => StatefulBuilder(builder: (sheetContext, refresh) {
        Future<void> search(String value) async { await _searchEpidemicMusic(value); if (sheetContext.mounted) refresh(() {}); }
        return SafeArea(child: Padding(
          padding: EdgeInsets.fromLTRB(18, 14, 18, MediaQuery.of(sheetContext).viewInsets.bottom + 18),
          child: SizedBox(height: MediaQuery.of(sheetContext).size.height * .78,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: const Color(0xFFD8CFE3), borderRadius: BorderRadius.circular(8)))),
              const SizedBox(height: 15),
              Row(children: [const Expanded(child: Text('Music Studio', style: TextStyle(color: Color(0xFF241638), fontSize: 23, fontWeight: FontWeight.w900))), IconButton(onPressed: () => Navigator.pop(sheetContext), icon: const Icon(Icons.close))]),
              const Text('Search, preview and add creator music', style: TextStyle(color: Color(0xFF766A83), fontSize: 12)),
              const SizedBox(height: 12),
              TextField(controller: _musicSearchController, textInputAction: TextInputAction.search, onSubmitted: search,
                decoration: InputDecoration(hintText: 'Song, artist, mood or genre', prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: IconButton(onPressed: () => search(_musicSearchController.text), icon: const Icon(Icons.arrow_forward_rounded)),
                  filled: true, fillColor: const Color(0xFFF2ECF8), border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none))),
              const SizedBox(height: 10),
              if (_musicCatalogueLoading) const LinearProgressIndicator(minHeight: 2),
              if (_musicCatalogueError != null) Padding(padding: const EdgeInsets.all(8), child: Text(_musicCatalogueError!, style: const TextStyle(color: Colors.red))),
              Expanded(child: ListView.separated(
                itemCount: _musicCatalogueTracks.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, index) {
                  final track = _musicCatalogueTracks[index];
                  final title = (track['title'] ?? 'Untitled').toString();
                  final artist = _musicArtist(track);
                  final id = track['id']?.toString() ?? '';
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(backgroundColor: Color(0xFFEDE4F5), child: Icon(Icons.music_note_rounded, color: Color(0xFF8050C4))),
                    title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF241638), fontWeight: FontWeight.w800)),
                    subtitle: Text(artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF766A83))),
                    trailing: Wrap(children: [
                      IconButton(onPressed: () => _previewEpidemicTrack(track), icon: const Icon(Icons.play_circle_fill_rounded, color: Color(0xFF8050C4), size: 29)),
                      IconButton(onPressed: _musicDownloading ? null : () async { await _useEpidemicTrack(track); if (sheetContext.mounted && _musicPath != null) Navigator.pop(sheetContext); }, icon: const Icon(Icons.add_circle_rounded, color: Color(0xFFEC4F9A), size: 29)),
                    ]),
                  );
                },
              )),
              if (_musicDownloading) const LinearProgressIndicator(),
              const Text('Publishing rights depend on your Epidemic Sound plan.', style: TextStyle(color: Color(0xFF766A83), fontSize: 10)),
            ]),
          ),
        ));
      }),
    );
  }

  String _audioContentType(String extension) {
    switch (extension.toLowerCase()) {
      case 'mp3': return 'audio/mpeg';
      case 'm4a': return 'audio/mp4';
      case 'aac': return 'audio/aac';
      case 'wav': return 'audio/wav';
      case 'ogg': return 'audio/ogg';
      case 'flac': return 'audio/flac';
      default: return 'application/octet-stream';
    }
  }

  Future<void> _removeMusic() async {
    await _musicPlayer.stop();
    if (mounted) setState(() {
      _musicPath = null;
      _musicName = null;
      _soundSourceVideoId = null;
      _soundSourceUserId = null;
    });
  }

  Future<String> _createZoonlShortOutro(Directory directory) async {
    const width = 720;
    const height = 1280;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 720, 1280));
    final background = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF100D20), Color(0xFF211337), Color(0xFF0C1226)],
      ).createShader(const Rect.fromLTWH(0, 0, 720, 1280));
    canvas.drawRect(const Rect.fromLTWH(0, 0, 720, 1280), background);

    final center = const Offset(width / 2, height * .43);
    final ringRect = Rect.fromCircle(center: center, radius: 94);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        colors: [Color(0xFF43E8FF), Color(0xFF4778FF), Color(0xFFB45CFF),
          Color(0xFFFF4E9B), Color(0xFFFFB44C), Color(0xFF43E8FF)],
      ).createShader(ringRect);
    canvas.drawArc(ringRect, -.35, math.pi * 1.82, false, ring);

    final logo = TextPainter(
      text: const TextSpan(text: 'Z', style: TextStyle(
        color: Colors.white, fontSize: 104, fontWeight: FontWeight.w900,
        fontStyle: FontStyle.italic, letterSpacing: -5,
      )),
      textDirection: TextDirection.ltr,
    )..layout();
    logo.paint(canvas, Offset(center.dx - logo.width / 2, center.dy - logo.height / 2 - 4));

    final brand = TextPainter(
      text: const TextSpan(text: 'ZOONL', style: TextStyle(
        color: Colors.white, fontSize: 58, fontWeight: FontWeight.w900,
        letterSpacing: 5,
      )),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 640);
    brand.paint(canvas, Offset((width - brand.width) / 2, height * .61));

    final subtitle = TextPainter(
      text: const TextSpan(text: 'SHORT VIDEO', style: TextStyle(
        color: Color(0xFF8FEAFF), fontSize: 25, fontWeight: FontWeight.w800,
        letterSpacing: 7,
      )),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 640);
    subtitle.paint(canvas, Offset((width - subtitle.width) / 2, height * .61 + 88));

    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(width, height);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes == null) throw StateError('ZOONL outro image could not be encoded.');
        final path = '${directory.path}/zoonl_short_outro_${DateTime.now().microsecondsSinceEpoch}.png';
        await File(path).writeAsBytes(bytes.buffer.asUint8List(), flush: true);
        return path;
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  Future<String> _exportVideoForPublish(String inputPath) async {
    final sourceDuration = _editorPlayer?.value.duration.inMilliseconds ?? _sourceDurationMs;
    final effectiveEnd = sourceDuration > 0
        ? math.min(_trimEnd, sourceDuration / 1000.0)
        : _trimEnd;
    final duration = effectiveEnd - _trimStart;
    if (duration < 1) throw StateError('Select at least one second of video.');
    final outputSeconds = duration / _speed;
    if (outputSeconds > 60.0) {
      throw StateError('The selected clip must be 60 seconds or shorter. Shorten the clip or adjust its speed.');
    }
    final source = File(inputPath);
    if (!await source.exists() || await source.length() < 1024) {
      throw StateError('The recorded video file is missing or incomplete.');
    }
    _preparedDurationSeconds = outputSeconds.round().clamp(1, 60).toInt();
    const nativeExportControls = <String>{
      'saturation', 'contrast', 'warmth', 'brightness', 'tint', 'whitening',
    };
    final beautyParameters = _beautyEnabled && !_recordedWithBeauty
        ? Map<String, double>.fromEntries(
            _shortBeautySettings.toVideoExportParameters().entries.where(
              (entry) => nativeExportControls.contains(entry.key),
            ),
          )
        : const <String, double>{};
    final hasVideoOverlays = !_isPhoto &&
        (_editorStickerPath != null || _overlayText.text.trim().isNotEmpty);

    final isFullLength = sourceDuration > 0 &&
        _trimStart <= 0.01 &&
        effectiveEnd >= sourceDuration / 1000.0 - 0.08;
    final inputExtension = inputPath.split('.').last.toLowerCase();
    const storageVideoExtensions = <String>{'mp4', 'm4v', 'mov', 'webm'};
    // Publishing keeps the actual Short clean. ZOONL branding is added only
    // when the viewer explicitly chooses Export / Save Video.
    if (isFullLength && _speed == 1 && _musicPath == null &&
        beautyParameters.isEmpty && !hasVideoOverlays &&
        storageVideoExtensions.contains(inputExtension)) {
      return inputPath;
    }

    final directory = await getTemporaryDirectory();
    var editedPath = inputPath;
    final needsVideoTransform = !isFullLength || _speed != 1 || beautyParameters.isNotEmpty;
    if (needsVideoTransform) {
      final outputPath = '${directory.path}/zoonl_short_edit_${DateTime.now().microsecondsSinceEpoch}.mp4';
      if (mounted) setState(() { _exportProgress = 0; _uploading = true; });
      editedPath = await NativeVideoEditor.processVideo(
        VideoEditRequest(
          inputPath: inputPath,
          outputPath: outputPath,
          trimStart: Duration(milliseconds: (_trimStart * 1000).round()),
          trimEnd: Duration(milliseconds: (effectiveEnd * 1000).round()),
          speedMultiplier: _speed,
          zoonlBeauty: beautyParameters,
        ),
        onProgress: (progress) {
          if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
        },
      );
      final editedFile = File(editedPath);
      if (!await editedFile.exists() || await editedFile.length() < 1024) {
        throw StateError('Video editor returned an empty export file.');
      }
      _recordedWithBeauty = _recordedWithBeauty || beautyParameters.isNotEmpty;
    }

    if (hasVideoOverlays) {
      final overlays = <VideoOverlay>[];
      final stickerPath = _editorStickerPath;
      if (stickerPath != null && await File(stickerPath).exists()) {
        overlays.add(VideoOverlay.image(
          stickerPath,
          rect: const VideoCropRect(left: 0.70, top: 0.07, width: 0.23, height: 0.19),
          opacity: 1,
          fit: VideoFit.contain,
        ));
      }
      final overlayCaption = _overlayText.text.trim();
      if (overlayCaption.isNotEmpty) {
        overlays.add(VideoOverlay.text(
          overlayCaption,
          rect: const VideoCropRect(left: 0.07, top: 0.76, width: 0.86, height: 0.16),
          fontSize: 38,
          color: 0xFFFFFFFF,
          backgroundColor: 0x99000000,
        ));
      }
      if (overlays.isNotEmpty) {
        final overlayOutput = '${directory.path}/zoonl_short_overlay_${DateTime.now().microsecondsSinceEpoch}.mp4';
        if (mounted) setState(() => _exportProgress = 0);
        editedPath = await NativeVideoEditor.composeVideo(
          VideoCompositionRequest(
            clips: <VideoClip>[VideoClip.video(editedPath, fit: VideoFit.contain)],
            outputPath: overlayOutput,
            settings: const VideoExportSettings(width: 720, height: 1280, frameRate: 30),
            overlays: overlays,
          ),
          onProgress: (progress) {
            if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
          },
        );
      }
    }

    if (_musicPath == null) return editedPath;
    final mixedPath = '${directory.path}/zoonl_short_mix_${DateTime.now().microsecondsSinceEpoch}.mp4';
    if (mounted) setState(() => _exportProgress = 0);
    return NativeVideoEditor.mergeAudioIntoVideo(
      AudioMergeRequest(
        inputVideoPath: editedPath,
        audioPath: _musicPath!,
        outputPath: mixedPath,
        replaceExistingAudio: false,
      ),
      onProgress: (progress) {
        if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
      },
    );
  }

  Future<Uint8List> _normalizePhotoToPng(Uint8List bytes) async {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromList(bytes, completer.complete);
    final image = await completer.future;
    try {
      if (!_beautyEnabled || _recordedWithBeauty) {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw StateError('Photo export failed.');
        return data.buffer.asUint8List();
      }
      final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (raw == null) throw StateError('Photo pixels could not be decoded.');
      final processed = ZoonlBeautyEngine(initial: _shortBeautySettings).processRgba(
        ZoonlRgbaFrame(
          width: image.width,
          height: image.height,
          bytes: raw.buffer.asUint8List(),
          rowStride: image.width * 4,
        ),
      );
      final processedCompleter = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        processed.bytes,
        image.width,
        image.height,
        ui.PixelFormat.rgba8888,
        processedCompleter.complete,
        rowBytes: image.width * 4,
      );
      final processedImage = await processedCompleter.future;
      try {
        final output = await processedImage.toByteData(format: ui.ImageByteFormat.png);
        if (output == null) throw StateError('ZOONL photo effect could not be encoded.');
        _recordedWithBeauty = true;
        return output.buffer.asUint8List();
      } finally {
        processedImage.dispose();
      }
    } finally {
      image.dispose();
    }
  }

  Future<String> _exportPhotoWithMusic(Uint8List photoBytes) async {
    final audioPath = _musicPath;
    if (audioPath == null) throw StateError('Choose a music track first.');
    final directory = await getTemporaryDirectory();
    final photoPath = '${directory.path}/zoonl_short_photo_${DateTime.now().microsecondsSinceEpoch}.png';
    final outputPath = '${directory.path}/zoonl_short_photo_music_${DateTime.now().microsecondsSinceEpoch}.mp4';
    await File(photoPath).writeAsBytes(photoBytes, flush: true);
    if (mounted) setState(() { _exportProgress = 0; _uploading = true; });
    final result = await NativeVideoEditor.composeImageWithAudio(
      ImageVideoComposeRequest(
        imagePath: photoPath,
        audioPath: audioPath,
        outputPath: outputPath,
        targetWidth: 720,
        targetHeight: 1280,
        audioDurationMs: 15000,
        frameRate: 30,
      ),
      onProgress: (progress) {
        if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
      },
    );
    _preparedDurationSeconds = 15;
    return result;
  }

  String _mediaFileExtension(String filePath) {
    final name = filePath.split(Platform.pathSeparator).last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  String? _videoContentType(String extension) {
    switch (extension.toLowerCase()) {
      case 'mp4':
      case 'm4v':
        return 'video/mp4';
      case 'mov':
      case 'qt':
        return 'video/quicktime';
      case 'webm':
        return 'video/webm';
      default:
        return null;
    }
  }

  Future<void> _publishMedia() async {
    final userId = _userId;
    final path = _mediaPath;
    if (userId == null || path == null || !File(path).existsSync()) {
      _message('Sign in and select a valid video or photo first.');
      return;
    }
    if (!_isPhoto && _sourceDurationMs <= 0 &&
        _editorPlayer?.value.isInitialized != true) {
      _message('This video could not be read by the editor. Record it again or choose another video.');
      return;
    }
    if (_uploading) return;
    setState(() { _uploading = true; _exportProgress = 0; });
    String? storagePath;
    String? storageBucket;
    String? soundStoragePath;
    var uploadStage = 'preparing media';
    try {
      final sourceBytes = _isPhoto ? (_photoBytes ?? await File(path).readAsBytes()) : null;
      final normalizedPhoto = _isPhoto ? await _normalizePhotoToPng(sourceBytes!) : null;
      final uploadIsPhoto = _isPhoto && _musicPath == null;
      uploadStage = 'exporting video';
      final uploadPath = _isPhoto
          ? (_musicPath == null ? path : await _exportPhotoWithMusic(normalizedPhoto!))
          : await _exportVideoForPublish(path);
      final objectId = DateTime.now().microsecondsSinceEpoch.toString();
      final ext = uploadIsPhoto ? 'png' : _mediaFileExtension(uploadPath);
      final contentType = uploadIsPhoto ? 'image/png' : _videoContentType(ext);
      if (contentType == null) {
        throw StateError('Unsupported video format .$ext. Choose MP4, MOV, or WebM; other formats are exported to MP4 before upload.');
      }
      storagePath = '$userId/$objectId.$ext';
      final bucketId = _publishVisibility == 'public' ? 'zoonl-shorts' : 'zoonl-shorts-private';
      storageBucket = bucketId;
      final storage = _db.storage.from(bucketId);
      uploadStage = 'uploading media to storage';
      if (uploadIsPhoto) {
        final normalized = normalizedPhoto!;
        if (normalized.length > 100 * 1024 * 1024) {
          throw StateError('Photo is larger than the 100 MB upload limit.');
        }
        await storage.uploadBinary(storagePath, normalized,
          fileOptions: FileOptions(contentType: contentType, cacheControl: '3600', upsert: false));
      } else {
        final file = File(uploadPath);
        if (!await file.exists() || await file.length() < 1024) {
          throw StateError('The exported video file is missing or incomplete.');
        }
        if (await file.length() > 100 * 1024 * 1024) {
          throw StateError('Video is larger than the 100 MB upload limit.');
        }
        await storage.upload(storagePath, file,
          fileOptions: FileOptions(contentType: contentType, cacheControl: '3600', upsert: false));
      }
      final url = storage.getPublicUrl(storagePath);
      String? soundTrackUrl;
      if (_musicPath != null) {
        final soundFile = File(_musicPath!);
        if (!await soundFile.exists() || await soundFile.length() < 256) {
          throw StateError('Selected music file is missing or incomplete.');
        }
        final soundExt = _mediaFileExtension(_musicPath!);
        if (!<String>{'mp3', 'm4a', 'aac', 'wav', 'ogg', 'flac'}.contains(soundExt)) {
          throw StateError('Unsupported music format .$soundExt. Choose MP3, M4A, AAC, WAV, OGG, or FLAC.');
        }
        final soundPath = '$userId/sounds/$objectId.$soundExt';
        soundStoragePath = soundPath;
        uploadStage = 'uploading music track';
        await storage.upload(soundPath, soundFile,
          fileOptions: FileOptions(
            contentType: _audioContentType(soundExt),
            cacheControl: '3600',
            upsert: false,
          ));
        soundTrackUrl = storage.getPublicUrl(soundPath);
      }
      uploadStage = 'saving Short details';
      final duration = uploadIsPhoto ? 1 : _preparedDurationSeconds.clamp(1, 60).toInt();
      final savedShort = await _db.from('short_videos').insert(<String, dynamic>{
        'user_id': userId,
        'storage_path': storagePath,
        'storage_bucket': bucketId,
        'video_url': bucketId == 'zoonl-shorts' ? url : '',
        'caption': _caption.text.trim(),
        'filter_name': _isPhoto
            ? 'Photo • $_selectedFilter'
            : (_recordedWithBeauty ? _selectedFilter : (_musicPath != null ? 'Original + Music' : 'Original')),
        'duration_seconds': duration,
        'media_type': uploadIsPhoto ? 'photo' : 'video',
        'is_public': _publishVisibility == 'public',
        'visibility': _publishVisibility,
        'location_name': _publishLocation.text.trim().isEmpty ? null : _publishLocation.text.trim(),
        'country_name': _publishCountry.isEmpty ? null : _publishCountry,
        'country_code': _publishCountryCode.isEmpty ? null : _publishCountryCode,
        'comments_enabled': _commentsEnabled,
        'downloads_enabled': _downloadsEnabled,
        'duet_enabled': _duetEnabled,
        'stitch_enabled': _stitchEnabled,
        'likes_count': 0,
        'is_filter_baked': _isPhoto || _recordedWithBeauty,
        'sound_track_url': soundTrackUrl,
        'sound_track_title': _musicName,
        'sound_source_video_id': _soundSourceVideoId,
        'sound_source_user_id': _soundSourceUserId,
      }).select('id').single();
      if (savedShort['id'] == null) {
        throw StateError('Storage upload finished, but the Short record was not confirmed.');
      }
      _caption.clear();
      await _musicPlayer.stop();
      await _editorPlayer?.pause();
      await _editorPlayer?.dispose();
      _editorPlayer = null;
      await _disposeCamera();
      if (mounted) setState(() {
        _showEditor = false;
        _showPublishComposer = false;
        _publishLocation.clear();
        _publishVisibility = 'public';
        _mediaPath = null;
        _photoBytes = null;
        _recordWatch = null;
        _recordedWithBeauty = false;
        _musicPath = null;
        _musicName = null;
        _editorStickerPath = null;
        _overlayText.clear();
        _sourceDurationMs = 0;
        _editorPreviewError = null;
        _preparedDurationSeconds = 0;
        _recordSeconds = 0;
        _tab = 1;
      });
      await _loadFeed();
      _message('Your Short is published.');
    } catch (error) {
      final cleanupPaths = <String>[
        if (storagePath != null) storagePath,
        if (soundStoragePath != null) soundStoragePath,
      ];
      if (storagePath != null) {
        try { await _db.storage.from(storageBucket ?? 'zoonl-shorts').remove(<String>[storagePath]); } catch (_) {}
      }
      if (soundStoragePath != null) {
        try { await _db.storage.from('zoonl-shorts').remove(<String>[soundStoragePath]); } catch (_) {}
      }
      _message('Upload failed while $uploadStage: $error');
    } finally {
      if (mounted) setState(() { _uploading = false; _exportProgress = 0; });
    }
  }

  Future<void> _loadFeed() async {
    if (!mounted) return;
    setState(() { _feedLoading = true; _feedError = null; });
    try {
      final current = _userId;
      List<String> followedIds = <String>[];
      if (current != null) {
        final follows = await _db.from('user_follows')
            .select('following_id').eq('follower_id', current);
        followedIds = List<Map<String, dynamic>>.from(follows)
            .map((row) => row['following_id'].toString()).toList();
      }
      List<Map<String, dynamic>> videos = <Map<String, dynamic>>[];
      if (!widget.liveOnly && (!widget.followingOnly || followedIds.isNotEmpty || widget.profileCollection != null || widget.creatorUserId != null)) {
        var query = _db.from('short_videos')
            .select('id,user_id,storage_path,storage_bucket,video_url,caption,filter_name,duration_seconds,media_type,likes_count,views_count,saves_count,shares_count,comments_count,created_at,is_filter_baked,sound_track_url,sound_track_title,sound_source_video_id,sound_source_user_id,visibility,location_name,comments_enabled,downloads_enabled,duet_enabled,stitch_enabled');
        if (widget.creatorUserId != null) {
          query = query.eq('user_id', widget.creatorUserId!);
          if (widget.creatorPublicOnly) {
            query = query.eq('visibility', 'public');
          } else if (widget.creatorUserId != current) {
            query = query.eq('visibility', 'public');
          }
        } else if (widget.profileCollection == 'my' && current != null) {
          query = query.eq('user_id', current);
        } else if (widget.profileCollection == 'saved' && current != null) {
          final savedRows = await _db.from('short_video_saves').select('video_id').eq('user_id', current);
          final savedVideoIds = (savedRows as List).map((row) => row['video_id'].toString()).toList();
          if (savedVideoIds.isEmpty) {
            query = query.inFilter('id', <String>['00000000-0000-0000-0000-000000000000']);
          } else {
            query = query.inFilter('id', savedVideoIds);
          }
        } else if (widget.followingOnly) {
          query = query.eq('visibility', 'public').inFilter('user_id', followedIds);
        } else {
          final mutualIds = <String>[];
          if (current != null && followedIds.isNotEmpty) {
            final mutualRows = await _db.from('user_follows')
                .select('follower_id')
                .eq('following_id', current)
                .inFilter('follower_id', followedIds);
            mutualIds.addAll((mutualRows as List)
                .map((row) => (row as Map)['follower_id'].toString()));
          }
          if (mutualIds.isEmpty) {
            query = query.eq('visibility', 'public');
          } else {
            query = query.or('visibility.eq.public,and(visibility.eq.friends,user_id.in.(${mutualIds.join(",")}))');
          }
        }
        final rows = await query.order('created_at', ascending: false).limit(80);
        videos = List<Map<String, dynamic>>.from(rows);
        for (final video in videos) {
          final bucket = (video['storage_bucket'] ?? 'zoonl-shorts').toString();
          final path = (video['storage_path'] ?? '').toString();
          if (bucket == 'zoonl-shorts-private' && path.isNotEmpty) {
            try {
              video['video_url'] = await _db.storage.from(bucket).createSignedUrl(path, 3600);
            } catch (error) {
              debugPrint('Private Short URL could not be signed: $error');
              video['video_url'] = '';
            }
          }
        }
      }
      // Enforce Following membership again on the client. This prevents any
      // unrelated public Short from leaking into the Following tab if a
      // backend query/policy ever returns a broader result set.
      if (widget.followingOnly && widget.profileCollection == null) {
        final allowedCreators = followedIds.toSet();
        videos.removeWhere((video) =>
            !allowedCreators.contains(video['user_id']?.toString() ?? ''));
      }
      final ids = <String>{...videos.map((row) => row['user_id'].toString()), if (widget.followingOnly) ...followedIds}.toList();
      // Public feed identity must come only from the public profile view.
      // The private profiles table intentionally limits reads to the owner.
      final publicProfiles = ids.isEmpty ? <Map<String, dynamic>>[] :
        List<Map<String, dynamic>>.from(await _db.from('user_public_profiles')
          .select('user_id,zoonl_id,display_name,username,avatar_url').inFilter('user_id', ids));
      final publicById = <String, Map<String, dynamic>>{
        for (final profile in publicProfiles) profile['user_id'].toString(): profile,
      };
      final likedIds = <String>{};
      final savedIds = <String>{};
      final followingSet = <String>{};
      if (current != null) {
        if (videos.isNotEmpty) {
          final likes = await _db.from('short_video_likes').select('video_id').eq('user_id', current);
          for (final like in likes) { likedIds.add(like['video_id'].toString()); }
          final saves = await _db.from('short_video_saves').select('video_id').eq('user_id', current);
          for (final save in saves) { savedIds.add(save['video_id'].toString()); }
        }
        if (ids.isNotEmpty) {
          final follows = await _db.from('user_follows').select('following_id')
              .eq('follower_id', current).inFilter('following_id', ids);
          for (final follow in follows) { followingSet.add(follow['following_id'].toString()); }
        }
      }
      final heartbeatCutoff = DateTime.now().toUtc()
          .subtract(const Duration(seconds: 90)).toIso8601String();
      final sessionRows = widget.profileCollection == null
          ? await _db.from('room_live_sessions')
              .select('room_id').eq('session_status', 'live')
              .gte('last_heartbeat_at', heartbeatCutoff)
          : <Map<String, dynamic>>[];
      final activeRoomIds = (sessionRows as List)
          .map((row) => (row as Map)['room_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty).toSet().toList();
      List<Map<String, dynamic>> liveRows = <Map<String, dynamic>>[];
      if (activeRoomIds.isNotEmpty) {
        var liveQuery = _db.from('live_rooms')
            .select('id,owner_id,room_name,room_type,viewer_count,created_at')
            .eq('is_live', true).eq('is_private', false).eq('is_locked', false)
            .eq('room_type', 'video').inFilter('id', activeRoomIds);
        if (widget.followingOnly) {
          if (followedIds.isNotEmpty) {
            liveQuery = liveQuery.inFilter('owner_id', followedIds);
            liveRows = List<Map<String, dynamic>>.from(
                await liveQuery.order('created_at', ascending: false).limit(30));
          }
        } else {
          liveRows = List<Map<String, dynamic>>.from(
              await liveQuery.order('created_at', ascending: false).limit(30));
        }
      }
      final liveByOwner = <String, Map<String, dynamic>>{};
      for (final room in liveRows) {
        liveByOwner.putIfAbsent(room['owner_id'].toString(), () => room);
      }
      _followingIds
        ..clear()
        ..addAll(followingSet);
      final profileIds = <String>{...ids, ...liveRows.map((room) => room['owner_id'].toString())}.toList();
      final missingLiveProfiles = profileIds.where((id) => !publicById.containsKey(id)).toList();
      if (missingLiveProfiles.isNotEmpty) {
        final extraProfiles = await _db.from('user_public_profiles')
            .select('user_id,zoonl_id,display_name,username,avatar_url')
            .inFilter('user_id', missingLiveProfiles);
        for (final profile in extraProfiles as List) {
          final item = Map<String, dynamic>.from(profile as Map);
          publicById[item['user_id'].toString()] = item;
        }
      }
      for (final video in videos) {
        final userId = video['user_id'].toString();
        final publicProfile = publicById[userId] ?? <String, dynamic>{};
        final displayName = (publicProfile['display_name'] ?? '').toString().trim();
        final username = (publicProfile['username'] ?? '').toString().trim();
        video['author_name'] = displayName.isNotEmpty
            ? displayName
            : (username.isNotEmpty ? username : 'ZOONL Creator');
        video['author_username'] = publicProfile['username'];
        video['author_avatar'] = publicProfile['avatar_url'];
        video['author_zoonl_id'] = publicProfile['zoonl_id'] ?? '';
        video['author_is_me'] = userId == current;
        video['author_is_followed'] = followingSet.contains(userId);
        video['liked_by_me'] = likedIds.contains(video['id'].toString());
        video['saved_by_me'] = savedIds.contains(video['id'].toString());
        final liveRoom = liveByOwner[userId];
        video['author_is_live'] = liveRoom != null;
        video['author_live_room_id'] = liveRoom?['id'];
        video['author_live_room_type'] = liveRoom?['room_type'] ?? 'video';
      }
      final liveItems = <Map<String, dynamic>>[];
      for (final room in liveRows) {
        final ownerId = room['owner_id']?.toString() ?? '';
        if (ownerId.isEmpty) continue;
        final profile = publicById[ownerId] ?? <String, dynamic>{};
        final displayName = (profile['display_name'] ?? '').toString().trim();
        final username = (profile['username'] ?? '').toString().trim();
        liveItems.add(<String, dynamic>{
          'id': 'live_${room['id']}', 'feed_type': 'live', 'user_id': ownerId,
          'storage_path': '', 'video_url': '',
          'caption': (room['room_name'] ?? 'LIVE broadcast').toString(),
          'filter_name': 'LIVE NOW', 'duration_seconds': 0, 'media_type': 'live',
          'likes_count': 0,
          'author_name': displayName.isNotEmpty ? displayName : (username.isNotEmpty ? username : 'ZOONL Host'),
          'author_username': profile['username'], 'author_avatar': profile['avatar_url'],
          'author_zoonl_id': profile['zoonl_id'] ?? '',
          'author_is_me': ownerId == current, 'author_is_followed': followedIds.contains(ownerId),
          'author_is_live': true, 'author_live_room_id': room['id'],
          'author_live_room_type': room['room_type'] ?? 'video',
          'viewer_count': (room['viewer_count'] as num?)?.toInt() ?? 0,
        });
      }
      final followingLive = widget.followingOnly
          ? liveItems.where((item) => followedIds.contains(item['user_id'])).toList()
          : <Map<String, dynamic>>[];
      final mergedFeed = <Map<String, dynamic>>[];
      var nextLive = 0;
      for (var i = 0; i < videos.length; i++) {
        mergedFeed.add(videos[i]);
        final insertLive = widget.followingOnly ? i == 0 : (i + 1) % 5 == 0;
        if (insertLive && nextLive < liveItems.length) mergedFeed.add(liveItems[nextLive++]);
      }
      while (nextLive < liveItems.length && mergedFeed.length < videos.length + 4 &&
          nextLive < (widget.followingOnly ? liveItems.length : 4)) {
        mergedFeed.add(liveItems[nextLive++]);
      }
      if (videos.isEmpty) mergedFeed.addAll(liveItems.skip(nextLive).take(8));
      final startIndex = widget.collectionGrid || mergedFeed.isEmpty
          ? 0
          : widget.initialVideoIndex.clamp(0, mergedFeed.length - 1).toInt();
      if (mounted) setState(() {
        _feed = mergedFeed;
        _followingLive = followingLive;
        _activeFeedIndex = startIndex;
      });
      if (_feedPager.hasClients) _feedPager.jumpToPage(startIndex);
    } catch (error) {
      // Never leave an old creator/video visible when a refresh fails.
      if (mounted) setState(() {
        _feed = <Map<String, dynamic>>[];
        _activeFeedIndex = 0;
        _feedError = 'Short feed could not load: $error';
      });
      _message('Short feed could not load. Tap Retry to load it again.');
    } finally {
      if (mounted) setState(() => _feedLoading = false);
    }
  }

  Future<void> _useVideoSound(Map<String, dynamic> video) async {
    final audioUrl = video['sound_track_url']?.toString() ?? '';
    if (audioUrl.isEmpty) return;
    try {
      final uri = Uri.tryParse(audioUrl);
      if (uri == null || !uri.hasScheme || !<String>{'https','http'}.contains(uri.scheme)) {
        throw StateError('Invalid sound link.');
      }
      final client = HttpClient();
      try {
        final request = await client.getUrl(uri);
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw StateError('Sound download failed (${response.statusCode}).');
        }
        final builder = BytesBuilder(copy: false);
        await for (final chunk in response) {
          builder.add(chunk);
          if (builder.length > 40 * 1024 * 1024) throw StateError('Sound track exceeds 40 MB.');
        }
        final bytes = builder.takeBytes();
        if (bytes.length < 256) throw StateError('Sound track is empty.');
        final directory = await getTemporaryDirectory();
        final extension = _mediaFileExtension(uri.path).isEmpty ? 'm4a' : _mediaFileExtension(uri.path);
        final localPath = '${directory.path}/zoonl_sound_${DateTime.now().microsecondsSinceEpoch}.$extension';
        await File(localPath).writeAsBytes(bytes, flush: true);
        await _musicPlayer.stop();
        await _musicPlayer.setFilePath(localPath);
        await _musicPlayer.setLoopMode(LoopMode.one);
        if (!mounted) return;
        setState(() {
          _musicPath = localPath;
          _musicName = video['sound_track_title']?.toString() ?? video['author_name']?.toString() ?? 'ZOONL Sound';
          _soundSourceVideoId = video['id']?.toString();
          _soundSourceUserId = video['user_id']?.toString();
          _tab = 0;
          _showEditor = false;
        });
        ShortVideoScreen.studioAudioSuppressed.value = true;
        await _musicPlayer.play();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _tab == 0) unawaited(_openCamera());
        });
        _message('Sound added to Studio. Record your own Short.');
      } finally {
        client.close(force: true);
      }
    } catch (error) {
      _message('Could not use this sound: $error');
    }
  }

  Future<void> _onFeedPageChanged(int index) async {
    if (!mounted || index < 0 || index >= _feed.length) return;
    setState(() => _activeFeedIndex = index);
    final video = _feed[index];
    if (video['feed_type'] == 'live' || video['id'] == null) return;
    try {
      final result = await _db.rpc('record_short_video_view',
        params: <String, dynamic>{'p_video_id': video['id']});
      final data = Map<String, dynamic>.from(result as Map);
      if (!mounted) return;
      setState(() {
        video['views_count'] = (data['views_count'] as num?)?.toInt() ??
            (video['views_count'] as num?)?.toInt() ?? 0;
      });
      // Viewer identities are private to the creator. Public viewers only
      // receive the aggregate count from short_videos.views_count.
      if (video['user_id']?.toString() == _userId) {
        final rows = await _db.from('short_video_views')
            .select('viewer_id,viewed_at')
            .eq('video_id', video['id'])
            .order('viewed_at', ascending: false)
            .limit(5);
        final viewerIds = (rows as List)
            .map((row) => (row as Map)['viewer_id'].toString()).toList();
        if (viewerIds.isNotEmpty) {
          final profiles = await _db.from('user_public_profiles')
              .select('user_id,display_name,username,avatar_url')
              .inFilter('user_id', viewerIds);
          final byId = <String, Map<String, dynamic>>{
            for (final item in profiles as List)
              (item as Map)['user_id'].toString(): Map<String, dynamic>.from(item),
          };
          final preview = viewerIds.map((id) => byId[id]).whereType<Map<String, dynamic>>().toList();
          if (mounted) setState(() => video['viewer_preview'] = preview);
        }
      }
    } catch (error) {
      debugPrint('ZOONL Short view tracking failed: $error');
    }
  }

  Future<void> _toggleLike(Map<String, dynamic> video) async {
    try {
      final result = await _db.rpc('toggle_short_video_like',
        params: <String, dynamic>{'p_video_id': video['id']});
      final data = Map<String, dynamic>.from(result as Map);
      if (!mounted) return;
      setState(() {
        video['liked_by_me'] = data['liked'] == true;
        video['likes_count'] = (data['likes_count'] as num?)?.toInt() ?? 0;
      });
    } catch (error) {
      _message('Like could not be saved: $error');
    }
  }

  Future<void> _toggleShortSave(Map<String, dynamic> video) async {
    if (_userId == null) {
      _message('Sign in to save this Short.');
      return;
    }
    try {
      final result = await _db.rpc('toggle_short_video_save',
        params: <String, dynamic>{'p_video_id': video['id']});
      final data = Map<String, dynamic>.from(result as Map);
      if (!mounted) return;
      setState(() {
        video['saved_by_me'] = data['saved'] == true;
        video['saves_count'] = (data['saves_count'] as num?)?.toInt() ?? 0;
      });
    } catch (error) {
      _message('Bookmark could not be saved: $error');
    }
  }

  Future<void> _recordShortShare(Map<String, dynamic> video) async {
    try {
      final result = await _db.rpc('record_short_video_share',
        params: <String, dynamic>{'p_video_id': video['id']});
      final data = Map<String, dynamic>.from(result as Map);
      if (!mounted) return;
      setState(() => video['shares_count'] =
          (data['shares_count'] as num?)?.toInt() ?? 0);
    } catch (error) {
      debugPrint('ZOONL Short share tracking failed: $error');
    }
  }

  Future<void> _exportShortVideo(Map<String, dynamic> video) async {
    if (video['downloads_enabled'] == false) {
      _message('The creator has disabled downloads for this Short.');
      return;
    }
    final url = video['video_url']?.toString() ?? '';
    if (url.isEmpty || video['feed_type'] == 'live' || video['media_type'] == 'photo') {
      _message('Only uploaded Short videos can be exported.');
      return;
    }
    if (!mounted) return;
    try {
      setState(() { _uploading = true; _exportProgress = 0; });
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasScheme ||
          !<String>{'https', 'http'}.contains(uri.scheme)) {
        throw StateError('This Short has an invalid video URL.');
      }
      final client = HttpClient();
      late Uint8List bytes;
      try {
        final request = await client.getUrl(uri);
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw StateError('Video download failed (HTTP ${response.statusCode}).');
        }
        final builder = BytesBuilder(copy: false);
        await for (final chunk in response) {
          builder.add(chunk);
          if (builder.length > 300 * 1024 * 1024) {
            throw StateError('This video is too large to export.');
          }
        }
        bytes = builder.takeBytes();
      } finally {
        client.close(force: true);
      }
      if (bytes.length < 1024) throw StateError('Downloaded Short is empty or incomplete.');
      final directory = await getTemporaryDirectory();
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final sourcePath = '${directory.path}/zoonl_short_export_source_$stamp.mp4';
      final sourceFile = File(sourcePath);
      await sourceFile.writeAsBytes(bytes, flush: true);
      final outroPath = await _createZoonlShortOutro(directory);
      final outputPath = '${directory.path}/zoonl_short_export_branded_$stamp.mp4';
      final exportedPath = await NativeVideoEditor.composeVideo(
        VideoCompositionRequest(
          clips: <VideoClip>[
            VideoClip.video(sourcePath, fit: VideoFit.contain),
            VideoClip.image(outroPath,
              duration: const Duration(seconds: 2), fit: VideoFit.cover),
          ],
          outputPath: outputPath,
          settings: const VideoExportSettings(width: 720, height: 1280, frameRate: 30),
        ),
        onProgress: (progress) {
          if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
        },
      );
      final exportedFile = File(exportedPath);
      if (!await exportedFile.exists() || await exportedFile.length() < 1024) {
        throw StateError('The exported ZOONL video could not be verified.');
      }
      final hasGalleryAccess = await Gal.hasAccess();
      final galleryAccessGranted = hasGalleryAccess || await Gal.requestAccess();
      if (!galleryAccessGranted) {
        throw StateError('Gallery permission was not granted. Allow ZOONL LIVE to add videos to your gallery.');
      }
      await Gal.putVideo(exportedPath, album: 'ZOONL LIVE');
      if (mounted) _message('Export complete. The branded video was saved to your gallery.');
    } catch (error) {
      if (mounted) _message('Video export failed: $error');
    } finally {
      if (mounted) setState(() { _uploading = false; _exportProgress = 0; });
    }
  }

  Future<void> _shareShortVideo(Map<String, dynamic> video) async {
    if ((video['visibility'] ?? 'public') != 'public') {
      _message('Only public Shorts can be shared outside ZOONL.');
      return;
    }
    final url = video['video_url']?.toString() ?? '';
    if (url.isEmpty) return;
    final caption = (video['caption'] ?? 'Watch this Short on ZOONL LIVE').toString();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          decoration: const BoxDecoration(
            color: Color(0xFFFCFBFF),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 38, height: 4, decoration: BoxDecoration(
                color: const Color(0xFFD8D4E2), borderRadius: BorderRadius.circular(8))),
              const SizedBox(height: 16),
              const Align(alignment: Alignment.centerLeft, child: Text(
                'Share this Short',
                style: TextStyle(color: Color(0xFF241B35), fontSize: 19, fontWeight: FontWeight.w900))),
              const SizedBox(height: 5),
              const Align(alignment: Alignment.centerLeft, child: Text(
                'Send it to friends or share it outside ZOONL.',
                style: TextStyle(color: Color(0xFF827A90), fontSize: 12))),
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.spaceAround,
                runSpacing: 18,
                spacing: 8,
                children: [
                  _shareChoice('WhatsApp', Icons.chat_rounded, const Color(0xFF20B96B), () async {
                    Navigator.pop(sheetContext);
                    final target = Uri.parse('https://wa.me/?text=${Uri.encodeComponent('$caption\\n$url')}');
                    try {
                      if (await launchUrl(target, mode: LaunchMode.externalApplication)) {
                        await _recordShortShare(video);
                      } else {
                        _message('WhatsApp could not be opened.');
                      }
                    } catch (error) { _message('WhatsApp share failed: $error'); }
                  }),
                  _shareChoice('ZOONL Inbox', Icons.send_rounded, const Color(0xFF7654D6), () async {
                    Navigator.pop(sheetContext);
                    await Clipboard.setData(ClipboardData(text: url));
                    await _recordShortShare(video);
                    _message('Short link copied. Paste it into a ZOONL chat.');
                  }),
                  _shareChoice('More', Icons.ios_share_rounded, const Color(0xFF4388E8), () async {
                    Navigator.pop(sheetContext);
                    try {
                      final result = await Share.share(
                        '$caption\\n$url',
                        subject: 'ZOONL LIVE Short',
                      );
                      if (result.status == ShareResultStatus.success) {
                        await _recordShortShare(video);
                      }
                    } catch (error) { _message('Sharing failed: $error'); }
                  }),
                  _shareChoice('Copy link', Icons.link_rounded, const Color(0xFF566273), () async {
                    Navigator.pop(sheetContext);
                    await Clipboard.setData(ClipboardData(text: url));
                    await _recordShortShare(video);
                    _message('Short link copied.');
                  }),
                  if (video['media_type'] != 'photo' && video['feed_type'] != 'live')
                    _shareChoice('Save video', Icons.download_rounded, const Color(0xFF18A6B6), () {
                      Navigator.pop(sheetContext);
                      unawaited(_exportShortVideo(video));
                    }),
                  if (video['user_id']?.toString() == _userId)
                    _shareChoice('Delete', Icons.delete_outline_rounded, const Color(0xFFE34F70), () {
                      Navigator.pop(sheetContext);
                      unawaited(_deleteVideo(video));
                    }),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Widget _shareChoice(String label, IconData icon, Color color, VoidCallback onTap) {
    return SizedBox(
      width: 76,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54, height: 54,
              decoration: BoxDecoration(
                color: color.withOpacity(.11),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: color.withOpacity(.20)),
              ),
              child: Icon(icon, color: color, size: 25),
            ),
            const SizedBox(height: 7),
            Text(label, textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF41384F), fontSize: 10, fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleCreatorFollow(Map<String, dynamic> video) async {
    final current = _userId;
    final target = video['user_id']?.toString() ?? '';
    if (current == null || target.isEmpty || target == current) return;
    final wasFollowing = _followingIds.contains(target);
    setState(() {
      if (wasFollowing) { _followingIds.remove(target); }
      else { _followingIds.add(target); }
      video['author_is_followed'] = !wasFollowing;
    });
    try {
      if (wasFollowing) {
        await _db.from('user_follows').delete()
            .eq('follower_id', current).eq('following_id', target);
      } else {
        await _db.from('user_follows').insert({
          'follower_id': current,
          'following_id': target,
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (wasFollowing) { _followingIds.add(target); }
        else { _followingIds.remove(target); }
        video['author_is_followed'] = wasFollowing;
      });
      _message('Follow update failed: $error');
    }
  }

  void _openCreatorProfile(Map<String, dynamic> video) {
    final userId = video['user_id']?.toString() ?? '';
    if (userId.isEmpty) return;
    final person = <String, dynamic>{
      'user_id': userId,
      'zoonl_id': video['author_zoonl_id'] ?? '',
      'display_name': video['author_name'] ?? 'ZOONL Creator',
      'username': video['author_username'] ?? '',
      'avatar_url': video['author_avatar'] ?? '',
    };
    Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => PublicUserProfileScreen(person: person, membership: 'NONE'),
    ));
  }

  void _openCreatorMessage(Map<String, dynamic> video) {
    final userId = video['user_id']?.toString() ?? '';
    if (userId.isEmpty || userId == _userId) return;
    Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => PrivateChatScreen(
        peerId: userId,
        peerName: (video['author_name'] ?? 'ZOONL Creator').toString(),
        peerAvatar: video['author_avatar']?.toString(),
        peerZoonlId: (video['author_zoonl_id'] ?? 'ID').toString(),
      ),
    ));
  }

  Future<void> _openCreatorLive(Map<String, dynamic> video) async {
    final userId = video['user_id']?.toString() ?? '';
    if (userId.isEmpty) return;
    try {
      var roomId = video['author_live_room_id']?.toString() ?? '';
      var roomType = video['author_live_room_type']?.toString() ?? 'video';
      if (roomId.isEmpty) {
        final rows = await _db.from('live_rooms').select('id,room_type')
            .eq('owner_id', userId).eq('is_live', true)
            .eq('is_private', false).eq('is_locked', false)
            .order('created_at', ascending: false).limit(1);
        if (rows is! List || rows.isEmpty) {
          _message('This creator is not live right now.');
          return;
        }
        final room = Map<String, dynamic>.from(rows.first as Map);
        roomId = room['id'].toString();
        roomType = (room['room_type'] ?? 'video').toString();
      }
      if (!mounted) return;
      await Navigator.of(context).push<void>(MaterialPageRoute<void>(
        builder: (_) => LiveScreen(
          userName: (video['author_name'] ?? 'ZOONL Host').toString(),
          userId: (video['author_zoonl_id'] ?? '').toString(),
          joinRoomId: roomId,
          roomType: roomType,
        ),
      ));
    } catch (error) {
      _message('Could not open creator LIVE: $error');
    }
  }

  Future<void> _deleteVideo(Map<String, dynamic> video) async {
    final userId = _userId;
    if (userId == null || video['user_id']?.toString() != userId) {
      _message('You can only delete your own Short.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this Short?'),
        content: const Text('This will remove the video from the feed and delete its uploaded file.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('CANCEL')),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE05272)),
            child: const Text('DELETE'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final storagePath = video['storage_path']?.toString() ?? '';
      if (storagePath.isNotEmpty) {
        final bucket = (video['storage_bucket'] ?? 'zoonl-shorts').toString();
        await _db.storage.from(bucket).remove(<String>[storagePath]);
      }
      await _db.from('short_videos')
          .delete()
          .eq('id', video['id'])
          .eq('user_id', userId);
      if (!mounted) return;
      setState(() {
        _feed.removeWhere((row) => row['id'].toString() == video['id'].toString());
        _activeFeedIndex = _feed.isEmpty ? 0 : _activeFeedIndex.clamp(0, _feed.length - 1);
      });
      _message('Short deleted.');
    } catch (error) {
      _message('Could not delete this Short: $error');
    }
  }

  Future<void> _openComments(Map<String, dynamic> video) async {
    if (video['comments_enabled'] == false) {
      _message('Comments are disabled for this Short.');
      return;
    }
    final controller = TextEditingController();
    final videoId = video['id'].toString();

    Future<List<Map<String, dynamic>>> loadComments() async {
      final rows = await _db.from('short_video_comments')
          .select('id,user_id,comment,created_at')
          .eq('video_id', videoId)
          .order('created_at', ascending: true)
          .limit(100);
      final items = List<Map<String, dynamic>>.from(rows);
      final ids = items.map((row) => row['user_id'].toString()).toSet().toList();
      final publicProfiles = ids.isEmpty ? <Map<String, dynamic>>[] :
        List<Map<String, dynamic>>.from(await _db.from('user_public_profiles')
          .select('user_id,display_name,username,avatar_url').inFilter('user_id', ids));
      final publicById = <String, Map<String, dynamic>>{
        for (final profile in publicProfiles) profile['user_id'].toString(): profile,
      };
      for (final item in items) {
        final profile = publicById[item['user_id'].toString()] ?? <String, dynamic>{};
        item['author_name'] = profile['display_name'] ?? profile['username'] ?? 'ZOONL User';
        item['author_avatar'] = profile['avatar_url'];
      }
      return items;
    }

    try {
      var comments = await loadComments();
      if (!mounted) { controller.dispose(); return; }
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: _panel,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (sheetContext) => StatefulBuilder(
          builder: (context, setSheetState) => SafeArea(
            child: SizedBox(
              height: MediaQuery.of(context).size.height * .72,
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 12 + MediaQuery.of(context).viewInsets.bottom),
                child: Column(children: [
                  Row(children: [
                    const Expanded(child: Text('COMMENTS', style: TextStyle(
                      color: _gold, fontWeight: FontWeight.w900, letterSpacing: .8))),
                    IconButton(onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: const Icon(Icons.close, color: Color(0xFF766A83))),
                  ]),
                  Expanded(
                    child: comments.isEmpty
                        ? const Center(child: Text('No comments yet. Start the conversation.',
                            style: TextStyle(color: Colors.white54, fontSize: 12)))
                        : ListView.separated(
                            itemCount: comments.length,
                            separatorBuilder: (_, __) => const Divider(color: Colors.white12),
                            itemBuilder: (context, index) {
                              final item = comments[index];
                              final avatar = item['author_avatar']?.toString() ?? '';
                              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                CircleAvatar(radius: 16,
                                  backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                                  child: avatar.startsWith('http') ? null :
                                    const Icon(Icons.person, color: Colors.white70, size: 17)),
                                const SizedBox(width: 9),
                                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(item['author_name']?.toString() ?? 'ZOONL User',
                                    style: const TextStyle(color: _gold, fontSize: 11, fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 3),
                                  Text(item['comment']?.toString() ?? '',
                                    style: const TextStyle(color: Colors.white, fontSize: 12)),
                                ])),
                              ]);
                            },
                          ),
                  ),
                  Row(children: [
                    Expanded(child: TextField(
                      controller: controller,
                      maxLength: 300,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: 'Write a comment…',
                        hintStyle: const TextStyle(color: Colors.white38),
                        filled: true,
                        fillColor: const Color(0xFF1B1428),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      ),
                    )),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: () async {
                        final message = controller.text.trim();
                        if (message.isEmpty) return;
                        try {
                          await _db.from('short_video_comments').insert({
                            'video_id': videoId,
                            'user_id': _userId,
                            'comment': message,
                          });
                          controller.clear();
                          final refreshed = await loadComments();
                          if (mounted) setState(() => video['comments_count'] = refreshed.length);
                          if (sheetContext.mounted) setSheetState(() => comments = refreshed);
                        } catch (error) {
                          _message('Comment could not be sent: $error');
                        }
                      },
                      style: IconButton.styleFrom(backgroundColor: const Color(0xFF8E61D8)),
                      icon: const Icon(Icons.send_rounded, color: Colors.white),
                    ),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      _message('Comments could not load: $error');
    } finally {
      controller.dispose();
    }
  }

  String _time(int seconds) =>
      '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';

  Widget _pill(String text, {bool active = false, VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: active ? const LinearGradient(colors: [Color(0xFFB779F5), Color(0xFF7752C8)]) : null,
          color: active ? null : Colors.white.withOpacity(.08),
          border: Border.all(color: active ? _gold : Colors.white24),
        ),
        child: Text(text, style: TextStyle(color: Colors.white, fontSize: 11,
          fontWeight: active ? FontWeight.w900 : FontWeight.w600)),
      ),
    );
  }

  Widget _actionButton({
    required IconData icon, required String label, required Color color,
    required VoidCallback? onTap, double height = 46,
  }) => SizedBox(height: height, child: FilledButton.icon(
    onPressed: onTap,
    style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    icon: Icon(icon, size: 19),
    label: FittedBox(child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900))),
  ));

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

  Future<void> _selectStudioFilter(String filterId) async {
    final settings = _shortBeautySettings.copyWith(
      filterId: filterId,
      filterIntensity: filterId.isEmpty ? 0 : 1,
    );
    await _previewShortBeautySettings(settings);
  }

  Widget _buildQuickFilterRail() {
    final processor = _beautyProcessor;
    if (!_cameraPreviewReady || processor == null || !processor.hasActiveProcessedTrack) {
      return const SizedBox(
        height: 64,
        child: Center(
          child: Text(
            'Start camera to load Tencent Beauty controls',
            style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
      );
    }
    // Render Tencent's complete S1-07 panel directly in Short Video instead
    // of showing the old four-item LUT-only quick-filter strip.
    return SizedBox(
      height: 238,
      child: ZoonlTencentBeautyPanel(
        key: const ValueKey<String>('zoonl-short-tencent-s1-07-panel'),
        processor: processor,
      ),
    );
  }

  Widget _buildStudio() {
    return LayoutBuilder(builder: (context, constraints) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xFFFFF8FD)),
          if (_cameraMounted && _cameraTrack != null)
            livekit.VideoTrackRenderer(
              _cameraTrack!,
              fit: livekit.VideoViewFit.cover,
            )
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
            const Center(child: ZoonlBrandLoader(color: Color(0xFF8DE7E0))),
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
                const Text('RECORD SHORT', style: TextStyle(color: Color(0xFF291B3B), fontWeight: FontWeight.w900, letterSpacing: .8)),
                Text(_recording ? 'Recording  •  ${_time(_recordSeconds)} / ${_time(_maxRecordingSeconds)}' : (_countingDown ? 'Get ready…' : 'Full-screen camera studio'),
                  style: const TextStyle(color: Color(0xFF675A75), fontSize: 11)),
              ])),
              IconButton.filledTonal(
                onPressed: (_recording || _countingDown || _switchingCamera || !_cameraPreviewReady) ? null : _flipCamera,
                icon: _switchingCamera
                    ? const SizedBox(width: 18, height: 18, child: ZoonlBrandLoader(strokeWidth: 2))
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
                  colors: [Color(0x00FFFFFF), Color(0xEFFFFFFF), Color(0xFFFFFFFF)],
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
                _buildQuickFilterRail(),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    onPressed: (_recording || _countingDown) ? null : _pickVideo,
                    icon: const Icon(Icons.video_library_rounded, size: 18),
                    label: const Text('VIDEO'),
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF4C356B),
                      side: const BorderSide(color: Color(0xFFD8C8E8))),
                  )),
                  const SizedBox(width: 7),
                  Expanded(child: OutlinedButton.icon(
                    onPressed: (_recording || _countingDown) ? null : _pickPhoto,
                    icon: const Icon(Icons.photo_library_rounded, size: 18),
                    label: const Text('GALLERY'),
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF4C356B),
                      side: const BorderSide(color: Color(0xFFD8C8E8))),
                  )),
                ]),
                const SizedBox(height: 7),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    onPressed: !_cameraPreviewReady || _recording || _countingDown
                        ? null : _capturePhotoWithEffects,
                    icon: const Icon(Icons.camera_alt_rounded, size: 18),
                    label: const Text('SNAP PHOTO'),
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF4C356B),
                      side: const BorderSide(color: Color(0xFFD8C8E8))),
                  )),
                ]),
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
                                child: ZoonlBrandLoader(strokeWidth: 2.5, color: Colors.white))
                            : Icon(_recording ? Icons.stop_rounded : Icons.fiber_manual_record_rounded,
                                size: 38),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _stoppingRecording ? 'SAVING RECORDING…'
                          : (_recording ? 'STOP • ${_time(_recordSeconds)} / ${_time(_maxRecordingSeconds)}'
                              : (_countingDown ? 'GET READY…' : 'RECORD SHORT VIDEO')),
                      style: const TextStyle(color: Color(0xFF342345),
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


  Future<void> _choosePublishVisibility() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Who can view this post',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 14),
            for (final item in const [
              ('public', 'Everyone', Icons.public_rounded, 'Anyone can discover and watch this Short'),
              ('friends', 'Friends', Icons.people_alt_outlined, 'Followers you follow back'),
              ('private', 'Only you', Icons.lock_outline_rounded, 'Private to your account'),
            ])
              ListTile(
                leading: Icon(item.$3, color: const Color(0xFF21172E)),
                title: Text(item.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(item.$4),
                trailing: Radio<String>(
                  value: item.$1,
                  groupValue: _publishVisibility,
                  activeColor: const Color(0xFFFF2458),
                  onChanged: (value) => Navigator.pop(sheetContext, value),
                ),
                onTap: () => Navigator.pop(sheetContext, item.$1),
              ),
          ]),
        ),
      ),
    );
    if (choice != null && mounted) setState(() => _publishVisibility = choice);
  }

  Widget _buildPublishComposer() {
    final player = _editorPlayer;
    final visibilityLabel = _publishVisibility == 'public'
        ? 'Everyone can view this post'
        : (_publishVisibility == 'friends' ? 'Friends can view this post' : 'Only you can view this post');
    return ColoredBox(
      color: Colors.white,
      child: SafeArea(
        child: Column(children: [
          Expanded(child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
            children: [
              Row(children: [
                IconButton(
                  onPressed: _uploading ? null : () => setState(() => _showPublishComposer = false),
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.black),
                ),
                const Spacer(),
                const Text('POST', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, letterSpacing: 1)),
                const Spacer(),
                const SizedBox(width: 44),
              ]),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: TextField(
                  controller: _caption,
                  maxLength: 180,
                  maxLines: 5,
                  minLines: 3,
                  style: const TextStyle(color: Colors.black, fontSize: 16),
                  decoration: const InputDecoration(
                    hintText: 'Write a caption… Add #hashtags or @mentions',
                    border: InputBorder.none,
                    counterStyle: TextStyle(color: Colors.black45),
                  ),
                )),
                const SizedBox(width: 12),
                Container(
                  width: 104,
                  height: 142,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: const Color(0xFFECECF0),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: _isPhoto && _photoBytes != null
                      ? Image.memory(_photoBytes!, fit: BoxFit.cover)
                      : (player != null && player.value.isInitialized
                          ? VideoPlayer(player)
                          : const Icon(Icons.video_library_outlined, size: 36, color: Colors.black45)),
                ),
              ]),
              const Divider(height: 22),
              if (_publishCountry.isNotEmpty)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.flag_outlined, color: Colors.black),
                  title: const Text('Country', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w700)),
                  subtitle: Text(_publishCountryCode.isEmpty ? _publishCountry : '$_publishCountry • $_publishCountryCode'),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.location_on_outlined, color: Colors.black),
                title: const Text('Location', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w700)),
                subtitle: TextField(
                  controller: _publishLocation,
                  style: const TextStyle(color: Colors.black, fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: 'Add a place (optional)',
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
              const Divider(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.public_rounded, color: Colors.black),
                title: Text(visibilityLabel, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w700)),
                trailing: const Icon(Icons.chevron_right_rounded, color: Colors.black54),
                onTap: _choosePublishVisibility,
              ),
              const Divider(height: 12),
              const Padding(
                padding: EdgeInsets.only(top: 8, bottom: 4),
                child: Text('More options', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow comments', style: TextStyle(color: Colors.black)),
                value: _commentsEnabled,
                activeColor: const Color(0xFFFF2458),
                onChanged: (v) => setState(() => _commentsEnabled = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow downloads', style: TextStyle(color: Colors.black)),
                value: _downloadsEnabled,
                activeColor: const Color(0xFFFF2458),
                onChanged: (v) => setState(() => _downloadsEnabled = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow Duet', style: TextStyle(color: Colors.black)),
                value: _duetEnabled,
                activeColor: const Color(0xFFFF2458),
                onChanged: (v) => setState(() => _duetEnabled = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow Stitch', style: TextStyle(color: Colors.black)),
                value: _stitchEnabled,
                activeColor: const Color(0xFFFF2458),
                onChanged: (v) => setState(() => _stitchEnabled = v),
              ),
            ],
          )),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
            child: SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton.icon(
                onPressed: _uploading ? null : _publishMedia,
                icon: _uploading
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.publish_rounded),
                label: Text(_uploading ? 'PUBLISHING…' : 'POST SHORT'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFF2458),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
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
            _musicPath = null; _musicName = null; _editorStickerPath = null;
            _overlayText.clear(); _sourceDurationMs = 0; _editorPreviewError = null;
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
        child: Stack(fit: StackFit.expand, children: [
          if (_isPhoto && _photoBytes != null)
            Image.memory(_photoBytes!, fit: BoxFit.contain)
          else if (player != null && player.value.isInitialized)
            Center(child: AspectRatio(
              aspectRatio: player.value.aspectRatio,
              child: VideoPlayer(player),
            ))
          else
            Center(child: Text(
              _editorPreviewError ?? 'Loading video preview…',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            )),
          if (!_isPhoto && _editorStickerPath != null)
            Positioned(
              top: 22, right: 18, width: 88, height: 88,
              child: Image.file(File(_editorStickerPath!), fit: BoxFit.contain),
            ),
          if (!_isPhoto && _overlayText.text.trim().isNotEmpty)
            Positioned(
              left: 14, right: 14, bottom: 26,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0x99000000),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Text(_overlayText.text.trim(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ),
            ),
        ])),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: _uploading ? null : _openRealEffects,
        icon: const Icon(Icons.auto_awesome_rounded),
        label: Text(_beautyEnabled ? 'COLOR LOOK: $_selectedFilter' : 'ADD COLOR LOOK'),
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF52366E),
          side: const BorderSide(color: Color(0xFFD7B7F0)),
        ),
      ),
      if (!_isPhoto) ...[
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton.icon(
            onPressed: _uploading ? null : _pickEditorSticker,
            icon: const Icon(Icons.emoji_emotions_outlined, size: 18),
            label: Text(_editorStickerPath == null ? 'ADD STICKER' : 'CHANGE STICKER'),
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white38)),
          )),
          if (_editorStickerPath != null) ...[
            const SizedBox(width: 7),
            IconButton(
              onPressed: _uploading ? null : () => setState(() => _editorStickerPath = null),
              icon: const Icon(Icons.close, color: Colors.white70),
              tooltip: 'Remove sticker',
            ),
          ],
        ]),
        const SizedBox(height: 7),
        TextField(
          controller: _overlayText,
          maxLength: 60,
          onChanged: (_) => setState(() {}),
          style: const TextStyle(color: Color(0xFF2E2140)),
          decoration: InputDecoration(
            labelText: 'Text on video',
            labelStyle: const TextStyle(color: Color(0xFF766A83)),
            hintText: 'Add a short title or caption',
            hintStyle: const TextStyle(color: Color(0xFF988BA5)),
            filled: true, fillColor: const Color(0xFFF4EEF9),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ],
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
          style: const TextStyle(color: Color(0xFF6D607B), fontSize: 11)),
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
        decoration: BoxDecoration(color: const Color(0xFFF6F0FB), borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE5D8EF))),
        child: Row(children: [
          const Icon(Icons.music_note_rounded, color: _gold, size: 22),
          const SizedBox(width: 9),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_musicName ?? 'Add music from Music Studio',
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF2E2140), fontSize: 11, fontWeight: FontWeight.w800)),
            const Text('Choose audio you own or are licensed to use.',
              style: TextStyle(color: Colors.white54, fontSize: 9)),
          ])),
          if (_musicPath != null) ...[
            IconButton(onPressed: () async {
              if (_musicPlayer.playing) { await _musicPlayer.pause(); }
              else { await _musicPlayer.play(); }
              if (mounted) setState(() {});
            }, icon: Icon(_musicPlayer.playing ? Icons.pause_circle : Icons.play_circle,
              color: const Color(0xFF8050C4), size: 27)),
            IconButton(onPressed: _removeMusic,
              icon: const Icon(Icons.close, color: Colors.white70)),
          ],
          TextButton(onPressed: _uploading ? null : _openMusicStudio,
            child: const Text('MUSIC STUDIO')),
          TextButton(onPressed: _uploading ? null : _pickMusic,
            child: const Text('MY FILES')),
        ]),
      ),
      const SizedBox(height: 12),
      TextField(controller: _caption, maxLength: 180,
        style: const TextStyle(color: Color(0xFF2E2140)),
        decoration: InputDecoration(labelText: 'Caption',
          labelStyle: const TextStyle(color: Color(0xFF766A83)),
          hintText: 'Write something about your Short…',
          hintStyle: const TextStyle(color: Color(0xFF988BA5)),
          filled: true, fillColor: const Color(0xFFF4EEF9),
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
      _actionButton(icon: Icons.arrow_forward_rounded,
        label: 'NEXT • POST SETTINGS',
        color: const Color(0xFFFF2458), onTap: _uploading ? null : () async {
          await player?.pause();
          if (mounted) setState(() => _showPublishComposer = true);
        }, height: 54),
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
          const Center(child: ZoonlBrandLoader(color: Color(0xFF8DE7E0)))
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
            Text(widget.profileCollection == 'my' ? 'No videos uploaded yet' : widget.profileCollection == 'saved' ? 'No saved videos yet' : (widget.liveOnly ? 'No LIVE broadcasts right now' : (widget.followingOnly ? 'No Following videos yet' : 'No Shorts yet')),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(widget.profileCollection == 'my' ? 'Your uploaded Shorts will appear here.' : widget.profileCollection == 'saved' ? 'Videos you bookmark will appear in this private collection.' : (widget.liveOnly ? 'Public video broadcasts will appear here while they are live.' : 'Create or discover short videos.'),
              style: const TextStyle(color: Colors.white70, fontSize: 11), textAlign: TextAlign.center),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => unawaited(_loadFeed()),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('REFRESH FEED'),
            ),
          ]))
        else if ((widget.profileCollection != null || widget.creatorUserId != null) && widget.collectionGrid)
          GridView.builder(
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 24),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 9,
              mainAxisSpacing: 10,
              childAspectRatio: .72,
            ),
            itemCount: _feed.length,
            itemBuilder: (context, index) {
              final video = _feed[index];
              return _ShortCollectionGridCard(
                key: ValueKey(video['id']),
                video: video,
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => ShortVideoScreen(
                    profileCollection: widget.profileCollection,
                    creatorUserId: widget.creatorUserId,
                    creatorPublicOnly: widget.creatorPublicOnly,
                    collectionGrid: false,
                    initialVideoIndex: index,
                  ),
                )),
              );
            },
          )
        else
          PageView.builder(
            controller: _feedPager,
            scrollDirection: Axis.vertical,
            allowImplicitScrolling: true,
            itemCount: _feed.length,
            onPageChanged: _onFeedPageChanged,
            itemBuilder: (context, index) {
              final video = _feed[index];
              return _ShortFeedTile(
                key: ValueKey(video['id']),
                video: video,
                active: index == _activeFeedIndex,
                preload: index == _activeFeedIndex || index == _activeFeedIndex + 1,
                canDelete: video['user_id']?.toString() == _userId,
                onLike: () => _toggleLike(video),
                onComments: () => _openComments(video),
                onShare: () => _shareShortVideo(video),
                onSave: () => _toggleShortSave(video),
                onDelete: () => _deleteVideo(video),
                onOpenProfile: () => _openCreatorProfile(video),
                onFollow: () => _toggleCreatorFollow(video),
                onMessage: () => _openCreatorMessage(video),
                onOpenLive: () => _openCreatorLive(video),
                onUseSound: () => _useVideoSound(video),
              );
            },
          ),
        if (widget.followingOnly && _followingLive.isNotEmpty)
          Positioned(
            left: 10, right: 10, top: 7,
            child: SafeArea(bottom: false, child: SizedBox(
              height: 76,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _followingLive.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final item = _followingLive[index];
                  final avatar = item['author_avatar']?.toString() ?? '';
                  return GestureDetector(
                    onTap: () => _openCreatorLive(item),
                    child: SizedBox(width: 62, child: Column(children: [
                      Container(padding: const EdgeInsets.all(2.5),
                        decoration: const BoxDecoration(shape: BoxShape.circle,
                          gradient: LinearGradient(colors: [Color(0xFFFF3D68), Color(0xFFFFA24C), Color(0xFFB65CFF)]),
                          boxShadow: [BoxShadow(color: Color(0x66FF3D68), blurRadius: 8)]),
                        child: CircleAvatar(radius: 22, backgroundColor: const Color(0xFF39264D),
                          backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                          child: avatar.startsWith('http') ? null : const Icon(Icons.person, color: Colors.white70))),
                      const SizedBox(height: 3),
                      Text((item['author_name'] ?? 'LIVE').toString(), maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w800)),
                    ])),
                  );
                },
              ),
            )),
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
      body: _showPublishComposer
          ? _buildPublishComposer()
          : (_showEditor
          ? SafeArea(child: _buildEditor())
          : (_tab == 0 ? _buildStudio() : _buildFeed())),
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
    required this.preload,
    required this.canDelete,
    required this.onLike,
    required this.onComments,
    required this.onShare,
    required this.onSave,
    required this.onDelete,
    required this.onOpenProfile,
    required this.onFollow,
    required this.onMessage,
    required this.onOpenLive,
    required this.onUseSound,
  });
  final Map<String, dynamic> video;
  final bool active;
  final bool preload;
  final bool canDelete;
  final VoidCallback onLike;
  final VoidCallback onComments;
  final VoidCallback onShare;
  final VoidCallback onSave;
  final VoidCallback onDelete;
  final VoidCallback onOpenProfile;
  final VoidCallback onFollow;
  final VoidCallback onMessage;
  final Future<void> Function() onOpenLive;
  final Future<void> Function() onUseSound;

  @override
  State<_ShortFeedTile> createState() => _ShortFeedTileState();
}

class _ShortFeedTileState extends State<_ShortFeedTile> {
  VideoPlayerController? _controller;
  livekit.Room? _livePreviewRoom;
  livekit.RemoteVideoTrack? _livePreviewTrack;
  livekit.RemoteVideoTrack? _livePreviewSecondTrack;
  bool _livePreviewConnecting = false;
  bool _livePreviewFailed = false;
  bool _loading = true;
  bool _failed = false;
  bool _livePulse = true;
  Timer? _pulseTimer;

  bool get _isLiveFeed => widget.video['feed_type'] == 'live';

  bool get _isPhoto {
    if (_isLiveFeed) return false;
    final type = widget.video['media_type']?.toString();
    if (type != null) return type == 'photo';
    final path = widget.video['storage_path']?.toString().toLowerCase() ?? '';
    return path.endsWith('.png') || path.endsWith('.jpg') || path.endsWith('.jpeg') || path.endsWith('.webp');
  }

  @override
  void initState() {
    super.initState();
    ShortVideoScreen.studioAudioSuppressed.addListener(_handleStudioAudioSuppression);
    if (_isLiveFeed) {
      if (widget.active) unawaited(_connectLivePreview());
    } else {
      _initPlayer();
    }
    _pulseTimer = Timer.periodic(const Duration(milliseconds: 650), (_) {
      if (mounted && widget.video['author_is_live'] == true) {
        setState(() => _livePulse = !_livePulse);
      }
    });
  }

  bool _initializing = false;

  void _handleStudioAudioSuppression() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (ShortVideoScreen.studioAudioSuppressed.value || !widget.active) {
      unawaited(controller.setVolume(0));
      unawaited(controller.pause());
    } else {
      unawaited(controller.setVolume(1));
      unawaited(controller.play());
    }
  }

  @override
  void didUpdateWidget(covariant _ShortFeedTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isLiveFeed) {
      if (widget.active && !oldWidget.active) unawaited(_connectLivePreview());
      if (!widget.active && oldWidget.active) unawaited(_disconnectLivePreview());
      return;
    }
    if (!widget.preload) {
      final previous = _controller;
      _controller = null;
      if (previous != null) unawaited(previous.dispose());
      if (mounted) setState(() { _loading = true; _failed = false; });
      return;
    }
    if (widget.preload && !oldWidget.preload) {
      unawaited(_initPlayer());
      return;
    }
    if (widget.active != oldWidget.active) unawaited(_syncPlayback());
  }

  Future<void> _syncPlayback() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      if (widget.active && !ShortVideoScreen.studioAudioSuppressed.value) {
        await controller.setVolume(1);
        await controller.play();
      } else {
        await controller.setVolume(0);
        await controller.pause();
      }
    } catch (_) {}
  }

  Future<void> _enterLive() async {
    final controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      try { await controller.setVolume(0); await controller.pause(); } catch (_) {}
    }
    if (_isLiveFeed) await _disconnectLivePreview();
    try { await widget.onOpenLive(); } finally {
      if (!mounted) return;
      if (_isLiveFeed && widget.active) unawaited(_connectLivePreview());
      else if (widget.active) unawaited(_syncPlayback());
    }
  }

  void _onLivePreviewChanged() {
    final room = _livePreviewRoom;
    if (room == null) return;
    for (final participant in room.remoteParticipants.values) {
      for (final publication in participant.videoTrackPublications) {
        if (!publication.subscribed) unawaited(publication.subscribe());
      }
      for (final publication in participant.audioTrackPublications) {
        if (!publication.subscribed) unawaited(publication.subscribe());
      }
    }
    final nextTracks = <livekit.RemoteVideoTrack>[];
    for (final participant in room.remoteParticipants.values) {
      for (final publication in participant.videoTrackPublications) {
        final track = publication.track;
        if (publication.subscribed && track != null) {
          nextTracks.add(track);
          if (nextTracks.length == 2) break;
        }
      }
      if (nextTracks.length == 2) break;
    }
    final first = nextTracks.isNotEmpty ? nextTracks.first : null;
    final second = nextTracks.length > 1 ? nextTracks[1] : null;
    if (mounted && (!identical(first, _livePreviewTrack) ||
        !identical(second, _livePreviewSecondTrack))) {
      setState(() {
        _livePreviewTrack = first;
        _livePreviewSecondTrack = second;
      });
    }
  }

  Future<void> _connectLivePreview() async {
    if (!widget.active || _livePreviewRoom != null || _livePreviewConnecting || !mounted) return;
    final roomId = widget.video['author_live_room_id']?.toString() ?? '';
    if (roomId.isEmpty) {
      if (mounted) setState(() => _livePreviewFailed = true);
      return;
    }
    _livePreviewConnecting = true;
    try {
      final response = await Backend.client.functions.invoke(
        'livekit-token', body: <String, dynamic>{'room_id': roomId});
      final data = Map<String, dynamic>.from(response.data as Map);
      if (!mounted || !widget.active) return;
      final room = livekit.Room();
      _livePreviewRoom = room;
      room.addListener(_onLivePreviewChanged);
      await room.connect(data['url'] as String, data['token'] as String,
        roomOptions: const livekit.RoomOptions(adaptiveStream: true, dynacast: true));
      _onLivePreviewChanged();
      if (mounted) setState(() { _livePreviewFailed = false; _loading = false; });
    } catch (error) {
      debugPrint('ZOONL_LIVE_PREVIEW: $error');
      await _disconnectLivePreview();
      if (mounted) setState(() { _livePreviewFailed = true; _loading = false; });
    } finally {
      _livePreviewConnecting = false;
    }
  }

  Future<void> _disconnectLivePreview() async {
    final room = _livePreviewRoom;
    _livePreviewRoom = null;
    _livePreviewTrack = null;
    _livePreviewSecondTrack = null;
    if (room != null) {
      room.removeListener(_onLivePreviewChanged);
      try { await room.disconnect(); } catch (_) {}
      room.dispose();
    }
  }

  Future<void> _initPlayer() async {
    if (_isPhoto) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (!widget.preload || _initializing || _controller != null) return;
    _initializing = true;
    VideoPlayerController? controller;
    try {
      final uri = Uri.tryParse(widget.video['video_url']?.toString() ?? '');
      if (uri == null || !uri.hasScheme) throw StateError('Short video URL is invalid.');
      controller = VideoPlayerController.networkUrl(uri);
      _controller = controller;
      await controller.initialize();
      if (!mounted || !widget.preload || !identical(_controller, controller)) {
        await controller.dispose();
        return;
      }
      await controller.setLooping(true);
      await controller.setVolume(widget.active && !ShortVideoScreen.studioAudioSuppressed.value ? 1.0 : 0.0);
      await controller.seekTo(Duration.zero);
      if (widget.active && !ShortVideoScreen.studioAudioSuppressed.value) {
        await controller.play();
      } else {
        await controller.pause();
      }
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
    ShortVideoScreen.studioAudioSuppressed.removeListener(_handleStudioAudioSuppression);
    _pulseTimer?.cancel();
    _controller?.dispose();
    unawaited(_disconnectLivePreview());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.video['video_url']?.toString() ?? '';
    final liked = widget.video['liked_by_me'] == true;
    final count = (widget.video['likes_count'] as num?)?.toInt() ?? 0;
  final commentCount = (widget.video['comments_count'] as num?)?.toInt() ?? 0;
  final saveCount = (widget.video['saves_count'] as num?)?.toInt() ?? 0;
  final shareCount = (widget.video['shares_count'] as num?)?.toInt() ?? 0;
  final saved = widget.video['saved_by_me'] == true;
    final avatar = widget.video['author_avatar']?.toString() ?? '';
    final authorIsLive = widget.video['author_is_live'] == true;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(color: Color(0xFF090812)),
      child: Stack(fit: StackFit.expand, children: [
        if (_isLiveFeed)
          GestureDetector(
            onTap: _enterLive,
            child: _livePreviewTrack != null
                ? (_livePreviewSecondTrack != null
                    ? Row(
                        children: [
                          Expanded(child: livekit.VideoTrackRenderer(
                            _livePreviewTrack!, fit: livekit.VideoViewFit.cover)),
                          const SizedBox(width: 2),
                          Expanded(child: livekit.VideoTrackRenderer(
                            _livePreviewSecondTrack!, fit: livekit.VideoViewFit.cover)),
                        ],
                      )
                    : livekit.VideoTrackRenderer(_livePreviewTrack!, fit: livekit.VideoViewFit.cover))
                : ColoredBox(
                    color: const Color(0xFF171323),
                    child: Stack(fit: StackFit.expand, children: [
                      if (avatar.startsWith('http')) Image.network(avatar, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                      if (_livePreviewConnecting || (!_livePreviewFailed && _livePreviewTrack == null))
                        const Center(child: ZoonlBrandLoader(color: Color(0xFFFFD58A))),
                      if (_livePreviewFailed)
                        const Center(child: Icon(Icons.wifi_off_rounded, color: Colors.white70, size: 42)),
                    ]),
                  ),
          )
        else if (_isPhoto)
          Image.network(url, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image, color: Colors.white54, size: 42)))
        else if (_failed)
          const Center(child: Icon(Icons.error_outline, color: Colors.white54, size: 42))
        else if (_loading)
          const Center(child: ZoonlBrandLoader(color: Color(0xFFFFD58A)))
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
        if (_isLiveFeed)
          Positioned(left: 14, top: 54, child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: const Color(0xFFE9234F), borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white, width: 1)),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.circle, color: Colors.white, size: 7), SizedBox(width: 5),
              Text('LIVE NOW', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
            ]),
          )),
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
                    onTap: _enterLive,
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
            if ((widget.video['sound_track_url']?.toString() ?? '').isNotEmpty) ...[
              const SizedBox(height: 6),
              GestureDetector(
                onTap: widget.onUseSound,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xAA21172E),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xCCFFFFFF), width: .8),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.music_note_rounded, color: Colors.white, size: 14),
                    const SizedBox(width: 5),
                    Flexible(child: Text('Use sound • ${widget.video['sound_track_title'] ?? 'Original audio'}',
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800))),
                  ]),
                ),
              ),
            ],
            const SizedBox(height: 5),
            if (_isLiveFeed)
              Text('${(widget.video['viewer_count'] as num?)?.toInt() ?? 0} watching now',
                style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w700))
            else ...[
              Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.visibility_rounded, color: Colors.white, size: 13),
                const SizedBox(width: 4),
                Text('${(widget.video['views_count'] as num?)?.toInt() ?? 0} views',
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
              ]),
              if (widget.video['author_is_me'] == true &&
                  widget.video['viewer_preview'] is List &&
                  (widget.video['viewer_preview'] as List).isNotEmpty) ...[
                const SizedBox(height: 5),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final person in (widget.video['viewer_preview'] as List).take(5))
                    Padding(
                      padding: const EdgeInsets.only(right: 3),
                      child: CircleAvatar(
                        radius: 10,
                        backgroundColor: const Color(0xFF6B5685),
                        backgroundImage: (person['avatar_url']?.toString().startsWith('http') ?? false)
                            ? NetworkImage(person['avatar_url'].toString()) : null,
                        child: (person['avatar_url']?.toString().startsWith('http') ?? false)
                            ? null : const Icon(Icons.person, size: 10, color: Colors.white),
                      ),
                    ),
                ]),
              ],
            ],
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
              onTap: _enterLive,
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
          if (!_isLiveFeed) ...[
            const SizedBox(height: 17),
            InkWell(
              onTap: widget.onLike,
              borderRadius: BorderRadius.circular(30),
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: Icon(
                  liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  color: liked ? const Color(0xFFFF234F) : Colors.white,
                  size: 34,
                  shadows: const [
                    Shadow(color: Color(0xAAFFFFFF), blurRadius: 7),
                    Shadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(0, 1)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text('$count', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
            const SizedBox(height: 18),
            InkWell(
              onTap: widget.onComments,
              borderRadius: BorderRadius.circular(15),
              child: Container(
                width: 43,
                height: 39,
                decoration: BoxDecoration(
                  color: const Color(0x1FFFFFFF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xCCFFFFFF), width: 1.15),
                  boxShadow: const [
                    BoxShadow(color: Color(0x448B9BCB), blurRadius: 9, offset: Offset(0, 3)),
                  ],
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    const Icon(Icons.chat_bubble_outline_rounded, color: Colors.white, size: 25),
                    Positioned(
                      top: 15,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (int i = 0; i < 3; i++)
                            Container(
                              width: 2.7,
                              height: 2.7,
                              margin: const EdgeInsets.symmetric(horizontal: 1.1),
                              decoration: const BoxDecoration(color: Color(0xFFF4F0FF), shape: BoxShape.circle),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text('$commentCount', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
            const SizedBox(height: 13),
            InkWell(
              onTap: widget.onShare,
              borderRadius: BorderRadius.circular(15),
              child: Container(
                width: 43, height: 39,
                decoration: BoxDecoration(
                  color: const Color(0x1FFFFFFF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xCCFFFFFF), width: 1.15),
                  boxShadow: const [BoxShadow(color: Color(0x448B9BCB), blurRadius: 9, offset: Offset(0, 3))],
                ),
                child: const Icon(Icons.reply_rounded, color: Colors.white, size: 26),
              ),
            ),
            const SizedBox(height: 4),
            Text('$shareCount', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            InkWell(
              onTap: widget.onSave,
              borderRadius: BorderRadius.circular(15),
              child: Container(
                width: 43, height: 39,
                decoration: BoxDecoration(
                  color: saved ? const Color(0xAA8C63D7) : const Color(0x1FFFFFFF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: saved ? const Color(0xFFFFD58A) : const Color(0xCCFFFFFF), width: 1.15),
                ),
                child: Icon(saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                  color: saved ? const Color(0xFFFFD58A) : Colors.white, size: 23),
              ),
            ),
            const SizedBox(height: 4),
            Text('$saveCount', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
          ],
          const SizedBox(height: 15),
          InkWell(onTap: widget.onMessage, borderRadius: BorderRadius.circular(30),
            child: const CircleAvatar(radius: 23, backgroundColor: Color(0xAA21152F),
              child: Icon(Icons.send_rounded, color: Colors.white, size: 20))),
        ])),
        if (!_isPhoto && _controller?.value.isPlaying == false && !_loading && !_failed)
          const Center(child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 56)),
      ]),
    );
  }
}


class _ShortCollectionGridCard extends StatefulWidget {
  const _ShortCollectionGridCard({
    super.key,
    required this.video,
    required this.onTap,
  });

  final Map<String, dynamic> video;
  final VoidCallback onTap;

  @override
  State<_ShortCollectionGridCard> createState() => _ShortCollectionGridCardState();
}

class _ShortCollectionGridCardState extends State<_ShortCollectionGridCard> {
  VideoPlayerController? _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    final url = (widget.video['video_url'] ?? '').toString();
    if (url.startsWith('http')) {
      final controller = VideoPlayerController.networkUrl(Uri.parse(url));
      _controller = controller;
      controller.initialize().then((_) async {
        if (!mounted) return;
        await controller.setVolume(0);
        await controller.setLooping(false);
        await controller.seekTo(const Duration(milliseconds: 300));
        await controller.pause();
        if (mounted) setState(() => _ready = true);
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final caption = (widget.video['caption'] ?? 'ZOONL Short Video').toString();
    final views = (widget.video['views_count'] as num?)?.toInt() ?? 0;
    return InkWell(
      onTap: widget.onTap,
      borderRadius: BorderRadius.circular(14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(
              color: const Color(0xFF30233F),
              child: _ready && _controller != null
                  ? FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: _controller!.value.size.width,
                        height: _controller!.value.size.height,
                        child: VideoPlayer(_controller!),
                      ),
                    )
                  : const Center(
                      child: Icon(Icons.play_circle_outline_rounded,
                          color: Colors.white70, size: 42),
                    ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xCC100B19)],
                ),
              ),
            ),
            Positioned(
              left: 9,
              right: 9,
              bottom: 9,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    caption,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.play_arrow_rounded,
                          color: Colors.white, size: 14),
                      Text(
                        '$views',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 10),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
).firstMatch(text);
    final start = match?.start ?? text.length;
    final leading = match?.group(1) ?? (text.isEmpty ? '' : ' ');
    final next = text.substring(0, start) + leading + prefix + value + ' ';
    _caption.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: next.length));
    if (userId != null) _mentionedUserIds.add(userId);
    setState(() { _publishPeople = []; _publishTags = []; });
  }

  Future<void> _searchPublishPlace(String query) async {
    _publishSearchDebounce?.cancel();
    _publishSearchDebounce = Timer(const Duration(milliseconds: 450), () async {
      if (query.trim().length < 3) { if (mounted) setState(() => _publishPlaces = []); return; }
      HttpClient? client;
      try {
        client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
        final uri = Uri.https('photon.komoot.io', '/api/', {'q': query.trim(), 'limit': '7', 'lang': 'en'});
        final request = await client.getUrl(uri);
        request.headers.set(HttpHeaders.userAgentHeader, 'ZOONL-LIVE/1.0');
        final response = await request.close();
        if (response.statusCode != 200) throw HttpException('Place search HTTP ' + response.statusCode.toString());
        final data = jsonDecode(await response.transform(utf8.decoder).join()) as Map<String, dynamic>;
        final places = <Map<String, dynamic>>[];
        for (final raw in (data['features'] as List? ?? const [])) {
          final item = raw as Map<String, dynamic>;
          final props = (item['properties'] as Map?)?.cast<String, dynamic>() ?? {};
          final coords = (item['geometry'] as Map?)?['coordinates'] as List?;
          if (coords == null || coords.length < 2) continue;
          final label = [props['name'], props['street'], props['city'], props['state'], props['country']]
              .where((v) => v != null && v.toString().trim().isNotEmpty).map((v) => v.toString().trim()).toSet().join(', ');
          if (label.isNotEmpty) places.add({'label': label, 'longitude': coords[0], 'latitude': coords[1]});
        }
        if (mounted) setState(() => _publishPlaces = places);
      } catch (error) {
        debugPrint('ZOONL place search: $error');
        if (mounted) setState(() => _publishPlaces = []);
      } finally { client?.close(force: true); }
    });
  }

  void _selectPublishPlace(Map<String, dynamic> place) {
    setState(() {
      _publishLocation.text = place['label'].toString();
      _publishLatitude = (place['latitude'] as num).toDouble();
      _publishLongitude = (place['longitude'] as num).toDouble();
      _publishPlaces = [];
    });
  }

  @override
  void dispose() {
    unawaited(const MethodChannel('zoonl_beauty_native').invokeMethod<void>(
      'keepScreenOn', <String, Object?>{'enabled': false},
    ).catchError((_) {}));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    _recordTimer?.cancel();
    _countdownTimer?.cancel();
    if (widget.startInStudio) {
      ShortVideoScreen.studioAudioSuppressed.value = false;
    }
    _musicSearchController.dispose();
    _caption.dispose();
    _publishSearchDebounce?.cancel();
    _publishLocation.dispose();
    _overlayText.dispose();
    _feedPager.dispose();
    _editorPlayer?.dispose();
    unawaited(_musicPlayer.dispose());
    final recorder = _videoRecorder;
    if (recorder != null) unawaited(recorder.stop());
    final cameraTrack = _cameraTrack;
    if (cameraTrack != null) {
      unawaited(cameraTrack.stop().then((_) => cameraTrack.dispose()));
    }
    unawaited(_beautyProcessor?.dispose() ?? Future<void>.value());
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
    unawaited(const MethodChannel('zoonl_beauty_native').invokeMethod<void>(
      'keepScreenOn', <String, Object?>{'enabled': true},
    ).catchError((_) {}));
    setState(() {
      _cameraLoading = true;
      _cameraPreviewReady = false;
      _beautyError = null;
    });
    ZoonlBeautyTrackProcessor? processor;
    livekit.LocalVideoTrack? track;
    try {
      final cameraPermission = await Permission.camera.request();
      if (!cameraPermission.isGranted) {
        throw StateError('Camera permission is required.');
      }
      final microphonePermission = await Permission.microphone.request();
      if (!microphonePermission.isGranted) {
        throw StateError('Microphone permission is required for Short recording.');
      }
      processor = ZoonlBeautyTrackProcessor(
        look: _beautyEnabled ? _shortBeautySettings.filterId : 'natural',
        intensity: _beautyEnabled ? _shortBeautySettings.filterIntensity : 0,
        smoothing: _smoothing,
        whitening: _beautyEnabled ? _shortBeautySettings.whitening : _whitening,
        glow: _glow,
        warmth: _beautyEnabled ? _shortBeautySettings.warmth : 0,
        saturation: _beautyEnabled ? _shortBeautySettings.saturation : 1,
        contrast: _beautyEnabled ? _shortBeautySettings.contrast : 1,
        brightness: _beautyEnabled ? _shortBeautySettings.brightness : 0,
        tint: _beautyEnabled ? _shortBeautySettings.tint : 0,
        lipstick: _lipstick,
        blush: _blush,
        eyeshadow: _eyeshadow,
        eyeliner: _eyeliner,
        eyeBrightness: _eyeBrightness,
        teethWhitening: _teethWhitening,
        faceSlim: _faceSlim,
      );
      track = await livekit.LocalVideoTrack.createCameraTrack(
        livekit.CameraCaptureOptions(
          cameraPosition: _frontCamera
              ? livekit.CameraPosition.front
              : livekit.CameraPosition.back,
          maxFrameRate: 24,
          processor: processor,
        ),
      );
      if (!processor.hasActiveProcessedTrack) {
        throw StateError(processor.diagnostic ?? 'Tencent Xmagic did not attach to the Short Video camera.');
      }
      final sdkFilters = await processor.loadAvailableFilters();
      if (sdkFilters.isEmpty) {
        throw StateError('Tencent Xmagic initialized, but no S1-07 LUT filter assets were found in the installed SDK.');
      }
      _tencentFilters = sdkFilters;
      if (processor != null && !processor.hasActiveProcessedTrack) {
        _beautyError = processor.diagnostic;
        debugPrint('ZOONL_BEAUTY: camera started without live effects: ${processor.diagnostic ?? "processor unavailable"}');
      }
      if (!mounted) {
        await track.stop();
        track.dispose();
        await processor?.dispose();
        return;
      }
      _cameraTrack = track;
      _beautyProcessor = processor;
      _selectedFilter = _beautyEnabled
          ? _tencentFilterName(_shortBeautySettings.filterId)
          : 'Original';
      _recordingUsedBeauty = processor?.hasActiveProcessedTrack == true;
      setState(() {
        _cameraMounted = true;
        _cameraPreviewReady = true;
        _cameraLoading = false;
      });
      if (_beautyError != null) {
        _message('Camera is ready. Beauty filters are temporarily unavailable: $_beautyError');
      }
    } catch (error) {
      try { await track?.stop(); } catch (_) {}
      try { track?.dispose(); } catch (_) {}
      try { await processor?.dispose(); } catch (_) {}
      _cameraTrack = null;
      _beautyProcessor = null;
      _beautyError = error.toString();
      _message('ZOONL camera could not start: $error');
      if (mounted) setState(() {
        _cameraMounted = false;
        _cameraPreviewReady = false;
        _cameraLoading = false;
      });
    }
  }

  Future<void> _disposeCamera() async {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _countingDown = false;
    final recorder = _videoRecorder;
    _videoRecorder = null;
    if (recorder != null) {
      try { await recorder.stop(); } catch (_) {}
    }
    final track = _cameraTrack;
    final processor = _beautyProcessor;
    _cameraTrack = null;
    _beautyProcessor = null;
    _cameraMounted = false;
    _cameraPreviewReady = false;
    if (track != null) {
      try { await track.stop(); } catch (_) {}
      try { track.dispose(); } catch (_) {}
    }
    try { await processor?.dispose(); } catch (_) {}
    if (mounted) setState(() {
      _cameraLoading = false;
      _recording = false;
      _stoppingRecording = false;
    });
  }

  Future<void> _flipCamera() async {
    final track = _cameraTrack;
    if (!_cameraPreviewReady || track == null || _recording || _switchingCamera) return;
    setState(() => _switchingCamera = true);
    try {
      final nextPosition = _frontCamera
          ? livekit.CameraPosition.back
          : livekit.CameraPosition.front;
      await track.setCameraPosition(nextPosition);
      // Camera switching is independent from optional beauty processing.
      if (mounted) setState(() => _frontCamera = !_frontCamera);
    } catch (error) {
      _message('Camera switch failed: $error');
      // Keep the existing preview alive if only the optional effects pipeline
      // failed during a camera switch.
    } finally {
      if (mounted) setState(() => _switchingCamera = false);
    }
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
    await _beautyProcessor?.update(
      look: _beautyEnabled ? _shortBeautySettings.filterId : 'natural',
      intensity: _beautyEnabled ? _shortBeautySettings.filterIntensity : 0,
      smoothing: _smoothing,
      whitening: _whitening,
      glow: _glow,
      warmth: _beautyEnabled ? _shortBeautySettings.warmth : 0,
      saturation: _beautyEnabled ? _shortBeautySettings.saturation : 1,
      contrast: _beautyEnabled ? _shortBeautySettings.contrast : 1,
      brightness: _beautyEnabled ? _shortBeautySettings.brightness : 0,
      tint: _beautyEnabled ? _shortBeautySettings.tint : 0,
      lipstick: _lipstick,
      blush: _blush,
      eyeshadow: _eyeshadow,
      eyeliner: _eyeliner,
      eyeBrightness: _eyeBrightness,
      teethWhitening: _teethWhitening,
      faceSlim: _faceSlim,
    );
    _message(_beautyProcessor?.hasActiveProcessedTrack == true
        ? 'ZOONL camera effects updated live.'
        : 'Camera is running. Live effects are unavailable until the beauty processor attaches.');
  }

  Future<void> _previewShortBeautySettings(ZoonlBeautySettings settings) async {
    final processor = _beautyProcessor;
    if (!_cameraPreviewReady || processor == null ||
        !processor.hasActiveProcessedTrack) {
      _message(processor?.diagnostic ??
          'ZOONL camera effects are not attached. Camera startup must complete with the effects engine active.');
      return;
    }
    try {
      await processor.update(
        look: settings.filterId,
        intensity: settings.filterIntensity,
        smoothing: settings.smoothing,
        whitening: settings.whitening,
        glow: settings.glow,
        warmth: settings.warmth,
        saturation: settings.saturation,
        contrast: settings.contrast,
        brightness: settings.brightness,
        tint: settings.tint,
        lipstick: _lipstick,
        blush: _blush,
        eyeshadow: _eyeshadow,
        eyeliner: _eyeliner,
        eyeBrightness: _eyeBrightness,
        teethWhitening: _teethWhitening,
        faceSlim: _faceSlim,
      );
      if (!mounted) return;
      setState(() {
        _shortBeautySettings = settings;
        _smoothing = settings.smoothing;
        _whitening = settings.whitening;
        _glow = settings.glow;
        _beautyEnabled = settings.filterId != 'natural' ||
            settings.filterIntensity > 0 ||
            settings.whitening > 0 ||
            settings.smoothing > 0;
        _selectedFilter = _tencentFilterName(settings.filterId);
      });
    } catch (error) {
      _message('ZOONL filter could not be applied to the live camera: $error');
    }
  }

  Future<void> _applyMakeupLook(int look) async {
    if (look < 1 || look > 3) return;
    setState(() => _makeupPreset = look);
    _message('Use the Makeup tab to apply Tencent Xmagic makeup materials to the live camera.');
  }

  Future<void> _showZoonlFilterInfo() async {
    await showModalBottomSheet<void>(context: context, backgroundColor: const Color(0xFF17111F),
      builder: (context) => const SafeArea(child: Padding(padding: EdgeInsets.all(22),
        child: Text('Tencent Xmagic S1-07 is processing the live camera track. Beauty controls are sent directly to the active native engine.',
          style: TextStyle(color: Colors.white, height: 1.5)))));
  }

  Future<void> _openRealEffects() async {
    final processor = _beautyProcessor;
    if (!_cameraPreviewReady || processor == null || !processor.hasActiveProcessedTrack) {
      _message(processor?.diagnostic ?? 'Start the camera with Tencent Xmagic active first.');
      return;
    }
    if (_recording) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF21172E),
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .88),
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * .84,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ZoonlTencentBeautyPanel(processor: processor),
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

  Future<void> _capturePhotoWithEffects() async {
    final track = _cameraTrack;
    if (!_cameraPreviewReady || track == null || _recording) return;
    final directory = await getTemporaryDirectory();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final temporaryVideo = '${directory.path}/zoonl_photo_frame_$stamp.mp4';
    final photoPath = '${directory.path}/zoonl_photo_$stamp.png';
    final recorder = rtc.MediaRecorder();
    var started = false;
    try {
      await recorder.start(temporaryVideo, videoTrack: track.mediaStreamTrack);
      started = true;
      await Future<void>.delayed(const Duration(milliseconds: 650));
      await recorder.stop();
      started = false;
      final extracted = await NativeVideoEditor.extractThumbnail(
        VideoThumbnailRequest(
          inputPath: temporaryVideo,
          outputPath: photoPath,
          position: const Duration(milliseconds: 250),
          quality: 100,
        ),
      );
      final bytes = await File(extracted).readAsBytes();
      if (bytes.isEmpty) throw StateError('Processed camera photo is empty.');
      _mediaPath = extracted;
      _photoBytes = bytes;
      _isPhoto = true;
      _recordedWithBeauty = _beautyProcessor?.hasActiveProcessedTrack == true;
      await _disposeCamera();
      await _openEditor();
    } catch (error) {
      _message('Photo capture failed: $error');
    } finally {
      if (started) {
        try { await recorder.stop(); } catch (_) {}
      }
      try {
        final file = File(temporaryVideo);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }
  Future<void> _startRecording() async {
    if (!_cameraPreviewReady || _cameraTrack == null || _recording || _stoppingRecording || _countingDown) {
      _message('Camera preview is not ready yet.'); return;
    }
    final permission = await Permission.microphone.request();
    if (!permission.isGranted) { _message('Microphone permission is required.'); return; }
    if (!mounted || !_cameraPreviewReady) return;
    setState(() { _countingDown = true; _countdownValue = 3; });
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (!mounted || !_cameraPreviewReady) { timer.cancel(); if (mounted) setState(() => _countingDown = false); return; }
      if (_countdownValue > 1) { setState(() => _countdownValue--); return; }
      timer.cancel(); _countdownTimer = null; setState(() => _countingDown = false);
      await _beginNativeRecording();
    });
  }

  Future<void> _beginNativeRecording() async {
    final track = _cameraTrack;
    final processor = _beautyProcessor;
    if (!_cameraPreviewReady || track == null || _recording || _stoppingRecording) return;
    try {
      final directory = await getTemporaryDirectory();
      final path = '${directory.path}/zoonl_short_record_${DateTime.now().microsecondsSinceEpoch}.mp4';
      final recorder = rtc.MediaRecorder();
      await recorder.start(
        path,
        videoTrack: track.mediaStreamTrack,
        audioChannel: rtc.RecorderAudioChannel.INPUT,
      );
      _videoRecorder = recorder;
      _recordingPath = path;
      _recordingUsedBeauty = processor?.hasActiveProcessedTrack == true;
      _recordWatch = Stopwatch()..start();
      if (mounted) setState(() {
        _recording = true;
        _recordSeconds = 0;
      });
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _recording) {
          final elapsed = _recordWatch?.elapsed.inSeconds ?? 0;
          setState(() => _recordSeconds = elapsed.clamp(0, _maxRecordingSeconds));
          if (elapsed >= _maxRecordingSeconds) unawaited(_stopRecording());
        }
      });
    } catch (error) {
      _message('ZOONL processed recording could not start: $error');
    }
  }

  Future<void> _stopRecording() async {
    if (!_recording || _stoppingRecording) return;
    _stoppingRecording = true;
    if (mounted) setState(() {});
    _recordTimer?.cancel();
    _recordTimer = null;
    try {
      final recorder = _videoRecorder;
      final path = _recordingPath;
      if (recorder == null || path == null) {
        throw StateError('The processed recording session is no longer active.');
      }
      await recorder.stop();
      _videoRecorder = null;
      _recordingPath = null;
      _recordWatch?.stop();
      final file = File(path);
      if (!await file.exists() || await file.length() < 1024) {
        throw StateError('ZOONL returned an incomplete processed recording.');
      }
      if ((_recordWatch?.elapsed.inSeconds ?? 0) < 1) {
        await file.delete();
        throw StateError('Record for at least one second before editing.');
      }
      _mediaPath = path;
      _isPhoto = false;
      _recordedWithBeauty = _recordingUsedBeauty;
      _recording = false;
      await _disposeCamera();
      await _openEditor();
      if (mounted && _showEditor) {
        _message('Processed recording saved. Review it, then publish your Short.');
      }
    } catch (error) {
      _message('Processed recording could not be saved: $error');
    } finally {
      _recording = false;
      _stoppingRecording = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _pickVideo() async {
    await _disposeCamera();
    try {
      final file = await _picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(seconds: 60));
      if (file == null) { if (mounted && _tab == 0) unawaited(_openCamera()); return; }
      _mediaPath = file.path;
      _photoBytes = null;
      _sourceDurationMs = 0;
      _editorStickerPath = null;
      _overlayText.clear();
      _isPhoto = false;
      _recordedWithBeauty = false;
      await _openEditor();
    } catch (error) {
      _message('Video could not be selected: $error');
      if (mounted && _tab == 0) unawaited(_openCamera());
    }
  }

  Future<void> _pickPhoto({ImageSource source = ImageSource.gallery}) async {
    await _disposeCamera();
    try {
      final file = await _picker.pickImage(source: source, imageQuality: 100);
      if (file == null) { if (mounted && _tab == 0) unawaited(_openCamera()); return; }
      _mediaPath = file.path;
      _sourceDurationMs = 0;
      _editorStickerPath = null;
      _overlayText.clear();
      _photoBytes = await file.readAsBytes();
      _isPhoto = true;
      _recordedWithBeauty = false;
      _selectedFilter = 'Original';
      await _openEditor();
    } catch (error) {
      _message('Photo could not be selected: $error');
      if (mounted && _tab == 0) unawaited(_openCamera());
    }
  }

  Future<void> _pickEditorSticker() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 95,
      );
      if (file == null || !mounted) return;
      setState(() => _editorStickerPath = file.path);
    } catch (error) {
      _message('Sticker image could not be selected: $error');
    }
  }

  Future<void> _openEditor() async {
    await _editorPlayer?.dispose();
    _editorPlayer = null;
    _editorPreviewError = null;
    _sourceDurationMs = 0;
    if (!_isPhoto && _mediaPath != null) {
      final path = _mediaPath!;
      final player = VideoPlayerController.file(File(path));
      try {
        await player.initialize();
        final durationMs = player.value.duration.inMilliseconds;
        if (durationMs < 1000) {
          throw StateError('A Short must be at least one second long.');
        }
        await player.setLooping(true);
        _sourceDurationMs = durationMs;
        _trimStart = 0;
        _trimEnd = durationMs / 1000.0;
        _speed = 1;
        await player.setPlaybackSpeed(1);
        _editorPlayer = player;
        await player.play();
      } catch (error) {
        await player.dispose();
        // Some Android codecs can be read by Media3 but not by the preview
        // widget. Keep the editor open when the native metadata reader works.
        try {
          final info = await NativeVideoEditor.getMediaInfo(path);
          if (info.duration.inMilliseconds < 1000) {
            throw StateError('A Short must be at least one second long.');
          }
          _sourceDurationMs = info.duration.inMilliseconds;
          _trimStart = 0;
          _trimEnd = info.duration.inMilliseconds / 1000.0;
          _speed = 1;
          _preparedDurationSeconds = info.duration.inSeconds.clamp(1, 60).toInt();
          _editorPreviewError =
              'Video preview is unavailable on this device. The video file is readable and can still be published.';
        } catch (metadataError) {
          _editorPreviewError =
              'Video could not be opened: $metadataError';
        }
      }
    }
    if (mounted) setState(() => _showEditor = true);
    if (_editorPreviewError != null) _message(_editorPreviewError!);
  }

  Future<void> _pickMusic() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.audio,
        allowMultiple: false,
        withData: false,
      );
      if (result == null || result.files.isEmpty) return;
      final selected = result.files.single;
      final path = selected.path;
      if (path == null || !File(path).existsSync()) {
        _message('This audio file is not available locally. Choose a downloaded audio file.');
        return;
      }
      await _musicPlayer.stop();
      await _musicPlayer.setFilePath(path);
      await _musicPlayer.setLoopMode(LoopMode.one);
      if (!mounted) return;
      setState(() {
        _musicPath = path;
        _musicName = selected.name;
        _soundSourceVideoId = null;
        _soundSourceUserId = null;
      });
      await _musicPlayer.play();
    } catch (error) {
      _message('Music could not be selected: $error');
    }
  }


  final TextEditingController _musicSearchController = TextEditingController();
  bool _musicCatalogueLoading = false;
  bool _musicDownloading = false;
  String? _musicCatalogueError;
  List<Map<String, dynamic>> _musicCatalogueTracks = <Map<String, dynamic>>[];

  Future<Map<String, dynamic>> _epidemicMusicRequest(String action, {Map<String, String> query = const <String, String>{}}) async {
    final response = await _db.functions.invoke('zoonl-epidemic-music', method: HttpMethod.get, queryParameters: <String, String>{'action': action, ...query});
    final data = response.data;
    if (response.status < 200 || response.status >= 300) {
      throw StateError(data is Map ? (data['error']?.toString() ?? 'Music request failed') : 'Music request failed');
    }
    if (data is Map) return Map<String, dynamic>.from(data);
    throw StateError('Unexpected music response');
  }

  Future<void> _searchEpidemicMusic(String term) async {
    if (!mounted) return;
    setState(() { _musicCatalogueLoading = true; _musicCatalogueError = null; });
    try {
      final result = await _epidemicMusicRequest('search', query: <String, String>{if (term.trim().isNotEmpty) 'term': term.trim(), 'limit': '30', 'sort': 'Popularity'});
      final raw = result['tracks'];
      final tracks = raw is List ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
      if (mounted) setState(() => _musicCatalogueTracks = tracks);
    } catch (error) {
      if (mounted) setState(() => _musicCatalogueError = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _musicCatalogueLoading = false);
    }
  }

  String _musicArtist(Map<String, dynamic> track) {
    final artists = track['mainArtists'];
    if (artists is List && artists.isNotEmpty) return artists.join(', ');
    return (track['artist'] ?? 'Epidemic Sound').toString();
  }

  Future<void> _previewEpidemicTrack(Map<String, dynamic> track) async {
    final id = track['id']?.toString() ?? '';
    if (id.isEmpty) return;
    try {
      final data = await _epidemicMusicRequest('preview', query: <String, String>{'id': id});
      final streamUrl = (data['url'] ?? data['streamUrl'])?.toString();
      if (streamUrl == null || !streamUrl.startsWith('http')) throw StateError('Preview URL was not returned');
      await _musicPlayer.stop();
      await _musicPlayer.setUrl(streamUrl);
      await _musicPlayer.play();
    } catch (error) { _message('Music preview unavailable: $error'); }
  }

  Future<void> _useEpidemicTrack(Map<String, dynamic> track) async {
    final id = track['id']?.toString() ?? '';
    if (id.isEmpty || _musicDownloading) return;
    setState(() => _musicDownloading = true);
    try {
      final data = await _epidemicMusicRequest('download', query: <String, String>{'id': id});
      final downloadUrl = (data['url'] ?? data['downloadUrl'])?.toString();
      if (downloadUrl == null || !downloadUrl.startsWith('http')) throw StateError('Download URL was not returned');
      final client = HttpClient();
      try {
        final request = await client.getUrl(Uri.parse(downloadUrl));
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) throw StateError('Download failed: ' + response.statusCode.toString());
        final directory = await getTemporaryDirectory();
        final file = File(directory.path + '/zoonl_music_' + id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '') + '.mp3');
        await response.pipe(file.openWrite());
        await _musicPlayer.stop();
        await _musicPlayer.setFilePath(file.path);
        await _musicPlayer.setLoopMode(LoopMode.one);
        if (!mounted) return;
        setState(() { _musicPath = file.path; _musicName = (track['title'] ?? 'Epidemic Sound').toString(); _soundSourceVideoId = null; _soundSourceUserId = null; });
        _message('Music added to your Short Video.');
      } finally { client.close(force: true); }
    } catch (error) { _message('Could not add music: $error'); }
    finally { if (mounted) setState(() => _musicDownloading = false); }
  }

  Future<void> _openMusicStudio() async {
    _musicSearchController.clear();
    await _searchEpidemicMusic('');
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, backgroundColor: const Color(0xFFFFFBFF),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) => StatefulBuilder(builder: (sheetContext, refresh) {
        Future<void> search(String value) async { await _searchEpidemicMusic(value); if (sheetContext.mounted) refresh(() {}); }
        return SafeArea(child: Padding(
          padding: EdgeInsets.fromLTRB(18, 14, 18, MediaQuery.of(sheetContext).viewInsets.bottom + 18),
          child: SizedBox(height: MediaQuery.of(sheetContext).size.height * .78,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: const Color(0xFFD8CFE3), borderRadius: BorderRadius.circular(8)))),
              const SizedBox(height: 15),
              Row(children: [const Expanded(child: Text('Music Studio', style: TextStyle(color: Color(0xFF241638), fontSize: 23, fontWeight: FontWeight.w900))), IconButton(onPressed: () => Navigator.pop(sheetContext), icon: const Icon(Icons.close))]),
              const Text('Search, preview and add creator music', style: TextStyle(color: Color(0xFF766A83), fontSize: 12)),
              const SizedBox(height: 12),
              TextField(controller: _musicSearchController, textInputAction: TextInputAction.search, onSubmitted: search,
                decoration: InputDecoration(hintText: 'Song, artist, mood or genre', prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: IconButton(onPressed: () => search(_musicSearchController.text), icon: const Icon(Icons.arrow_forward_rounded)),
                  filled: true, fillColor: const Color(0xFFF2ECF8), border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none))),
              const SizedBox(height: 10),
              if (_musicCatalogueLoading) const LinearProgressIndicator(minHeight: 2),
              if (_musicCatalogueError != null) Padding(padding: const EdgeInsets.all(8), child: Text(_musicCatalogueError!, style: const TextStyle(color: Colors.red))),
              Expanded(child: ListView.separated(
                itemCount: _musicCatalogueTracks.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, index) {
                  final track = _musicCatalogueTracks[index];
                  final title = (track['title'] ?? 'Untitled').toString();
                  final artist = _musicArtist(track);
                  final id = track['id']?.toString() ?? '';
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(backgroundColor: Color(0xFFEDE4F5), child: Icon(Icons.music_note_rounded, color: Color(0xFF8050C4))),
                    title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF241638), fontWeight: FontWeight.w800)),
                    subtitle: Text(artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF766A83))),
                    trailing: Wrap(children: [
                      IconButton(onPressed: () => _previewEpidemicTrack(track), icon: const Icon(Icons.play_circle_fill_rounded, color: Color(0xFF8050C4), size: 29)),
                      IconButton(onPressed: _musicDownloading ? null : () async { await _useEpidemicTrack(track); if (sheetContext.mounted && _musicPath != null) Navigator.pop(sheetContext); }, icon: const Icon(Icons.add_circle_rounded, color: Color(0xFFEC4F9A), size: 29)),
                    ]),
                  );
                },
              )),
              if (_musicDownloading) const LinearProgressIndicator(),
              const Text('Publishing rights depend on your Epidemic Sound plan.', style: TextStyle(color: Color(0xFF766A83), fontSize: 10)),
            ]),
          ),
        ));
      }),
    );
  }

  String _audioContentType(String extension) {
    switch (extension.toLowerCase()) {
      case 'mp3': return 'audio/mpeg';
      case 'm4a': return 'audio/mp4';
      case 'aac': return 'audio/aac';
      case 'wav': return 'audio/wav';
      case 'ogg': return 'audio/ogg';
      case 'flac': return 'audio/flac';
      default: return 'application/octet-stream';
    }
  }

  Future<void> _removeMusic() async {
    await _musicPlayer.stop();
    if (mounted) setState(() {
      _musicPath = null;
      _musicName = null;
      _soundSourceVideoId = null;
      _soundSourceUserId = null;
    });
  }

  Future<String> _createZoonlShortOutro(Directory directory) async {
    const width = 720;
    const height = 1280;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 720, 1280));
    final background = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF100D20), Color(0xFF211337), Color(0xFF0C1226)],
      ).createShader(const Rect.fromLTWH(0, 0, 720, 1280));
    canvas.drawRect(const Rect.fromLTWH(0, 0, 720, 1280), background);

    final center = const Offset(width / 2, height * .43);
    final ringRect = Rect.fromCircle(center: center, radius: 94);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        colors: [Color(0xFF43E8FF), Color(0xFF4778FF), Color(0xFFB45CFF),
          Color(0xFFFF4E9B), Color(0xFFFFB44C), Color(0xFF43E8FF)],
      ).createShader(ringRect);
    canvas.drawArc(ringRect, -.35, math.pi * 1.82, false, ring);

    final logo = TextPainter(
      text: const TextSpan(text: 'Z', style: TextStyle(
        color: Colors.white, fontSize: 104, fontWeight: FontWeight.w900,
        fontStyle: FontStyle.italic, letterSpacing: -5,
      )),
      textDirection: TextDirection.ltr,
    )..layout();
    logo.paint(canvas, Offset(center.dx - logo.width / 2, center.dy - logo.height / 2 - 4));

    final brand = TextPainter(
      text: const TextSpan(text: 'ZOONL', style: TextStyle(
        color: Colors.white, fontSize: 58, fontWeight: FontWeight.w900,
        letterSpacing: 5,
      )),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 640);
    brand.paint(canvas, Offset((width - brand.width) / 2, height * .61));

    final subtitle = TextPainter(
      text: const TextSpan(text: 'SHORT VIDEO', style: TextStyle(
        color: Color(0xFF8FEAFF), fontSize: 25, fontWeight: FontWeight.w800,
        letterSpacing: 7,
      )),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 640);
    subtitle.paint(canvas, Offset((width - subtitle.width) / 2, height * .61 + 88));

    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(width, height);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes == null) throw StateError('ZOONL outro image could not be encoded.');
        final path = '${directory.path}/zoonl_short_outro_${DateTime.now().microsecondsSinceEpoch}.png';
        await File(path).writeAsBytes(bytes.buffer.asUint8List(), flush: true);
        return path;
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  Future<String> _exportVideoForPublish(String inputPath) async {
    final sourceDuration = _editorPlayer?.value.duration.inMilliseconds ?? _sourceDurationMs;
    final effectiveEnd = sourceDuration > 0
        ? math.min(_trimEnd, sourceDuration / 1000.0)
        : _trimEnd;
    final duration = effectiveEnd - _trimStart;
    if (duration < 1) throw StateError('Select at least one second of video.');
    final outputSeconds = duration / _speed;
    if (outputSeconds > 60.0) {
      throw StateError('The selected clip must be 60 seconds or shorter. Shorten the clip or adjust its speed.');
    }
    final source = File(inputPath);
    if (!await source.exists() || await source.length() < 1024) {
      throw StateError('The recorded video file is missing or incomplete.');
    }
    _preparedDurationSeconds = outputSeconds.round().clamp(1, 60).toInt();
    const nativeExportControls = <String>{
      'saturation', 'contrast', 'warmth', 'brightness', 'tint', 'whitening',
    };
    final beautyParameters = _beautyEnabled && !_recordedWithBeauty
        ? Map<String, double>.fromEntries(
            _shortBeautySettings.toVideoExportParameters().entries.where(
              (entry) => nativeExportControls.contains(entry.key),
            ),
          )
        : const <String, double>{};
    final hasVideoOverlays = !_isPhoto &&
        (_editorStickerPath != null || _overlayText.text.trim().isNotEmpty);

    final isFullLength = sourceDuration > 0 &&
        _trimStart <= 0.01 &&
        effectiveEnd >= sourceDuration / 1000.0 - 0.08;
    final inputExtension = inputPath.split('.').last.toLowerCase();
    const storageVideoExtensions = <String>{'mp4', 'm4v', 'mov', 'webm'};
    // Publishing keeps the actual Short clean. ZOONL branding is added only
    // when the viewer explicitly chooses Export / Save Video.
    if (isFullLength && _speed == 1 && _musicPath == null &&
        beautyParameters.isEmpty && !hasVideoOverlays &&
        storageVideoExtensions.contains(inputExtension)) {
      return inputPath;
    }

    final directory = await getTemporaryDirectory();
    var editedPath = inputPath;
    final needsVideoTransform = !isFullLength || _speed != 1 || beautyParameters.isNotEmpty;
    if (needsVideoTransform) {
      final outputPath = '${directory.path}/zoonl_short_edit_${DateTime.now().microsecondsSinceEpoch}.mp4';
      if (mounted) setState(() { _exportProgress = 0; _uploading = true; });
      editedPath = await NativeVideoEditor.processVideo(
        VideoEditRequest(
          inputPath: inputPath,
          outputPath: outputPath,
          trimStart: Duration(milliseconds: (_trimStart * 1000).round()),
          trimEnd: Duration(milliseconds: (effectiveEnd * 1000).round()),
          speedMultiplier: _speed,
          zoonlBeauty: beautyParameters,
        ),
        onProgress: (progress) {
          if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
        },
      );
      final editedFile = File(editedPath);
      if (!await editedFile.exists() || await editedFile.length() < 1024) {
        throw StateError('Video editor returned an empty export file.');
      }
      _recordedWithBeauty = _recordedWithBeauty || beautyParameters.isNotEmpty;
    }

    if (hasVideoOverlays) {
      final overlays = <VideoOverlay>[];
      final stickerPath = _editorStickerPath;
      if (stickerPath != null && await File(stickerPath).exists()) {
        overlays.add(VideoOverlay.image(
          stickerPath,
          rect: const VideoCropRect(left: 0.70, top: 0.07, width: 0.23, height: 0.19),
          opacity: 1,
          fit: VideoFit.contain,
        ));
      }
      final overlayCaption = _overlayText.text.trim();
      if (overlayCaption.isNotEmpty) {
        overlays.add(VideoOverlay.text(
          overlayCaption,
          rect: const VideoCropRect(left: 0.07, top: 0.76, width: 0.86, height: 0.16),
          fontSize: 38,
          color: 0xFFFFFFFF,
          backgroundColor: 0x99000000,
        ));
      }
      if (overlays.isNotEmpty) {
        final overlayOutput = '${directory.path}/zoonl_short_overlay_${DateTime.now().microsecondsSinceEpoch}.mp4';
        if (mounted) setState(() => _exportProgress = 0);
        editedPath = await NativeVideoEditor.composeVideo(
          VideoCompositionRequest(
            clips: <VideoClip>[VideoClip.video(editedPath, fit: VideoFit.contain)],
            outputPath: overlayOutput,
            settings: const VideoExportSettings(width: 720, height: 1280, frameRate: 30),
            overlays: overlays,
          ),
          onProgress: (progress) {
            if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
          },
        );
      }
    }

    if (_musicPath == null) return editedPath;
    final mixedPath = '${directory.path}/zoonl_short_mix_${DateTime.now().microsecondsSinceEpoch}.mp4';
    if (mounted) setState(() => _exportProgress = 0);
    return NativeVideoEditor.mergeAudioIntoVideo(
      AudioMergeRequest(
        inputVideoPath: editedPath,
        audioPath: _musicPath!,
        outputPath: mixedPath,
        replaceExistingAudio: false,
      ),
      onProgress: (progress) {
        if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
      },
    );
  }

  Future<Uint8List> _normalizePhotoToPng(Uint8List bytes) async {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromList(bytes, completer.complete);
    final image = await completer.future;
    try {
      if (!_beautyEnabled || _recordedWithBeauty) {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw StateError('Photo export failed.');
        return data.buffer.asUint8List();
      }
      final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (raw == null) throw StateError('Photo pixels could not be decoded.');
      final processed = ZoonlBeautyEngine(initial: _shortBeautySettings).processRgba(
        ZoonlRgbaFrame(
          width: image.width,
          height: image.height,
          bytes: raw.buffer.asUint8List(),
          rowStride: image.width * 4,
        ),
      );
      final processedCompleter = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        processed.bytes,
        image.width,
        image.height,
        ui.PixelFormat.rgba8888,
        processedCompleter.complete,
        rowBytes: image.width * 4,
      );
      final processedImage = await processedCompleter.future;
      try {
        final output = await processedImage.toByteData(format: ui.ImageByteFormat.png);
        if (output == null) throw StateError('ZOONL photo effect could not be encoded.');
        _recordedWithBeauty = true;
        return output.buffer.asUint8List();
      } finally {
        processedImage.dispose();
      }
    } finally {
      image.dispose();
    }
  }

  Future<String> _exportPhotoWithMusic(Uint8List photoBytes) async {
    final audioPath = _musicPath;
    if (audioPath == null) throw StateError('Choose a music track first.');
    final directory = await getTemporaryDirectory();
    final photoPath = '${directory.path}/zoonl_short_photo_${DateTime.now().microsecondsSinceEpoch}.png';
    final outputPath = '${directory.path}/zoonl_short_photo_music_${DateTime.now().microsecondsSinceEpoch}.mp4';
    await File(photoPath).writeAsBytes(photoBytes, flush: true);
    if (mounted) setState(() { _exportProgress = 0; _uploading = true; });
    final result = await NativeVideoEditor.composeImageWithAudio(
      ImageVideoComposeRequest(
        imagePath: photoPath,
        audioPath: audioPath,
        outputPath: outputPath,
        targetWidth: 720,
        targetHeight: 1280,
        audioDurationMs: 15000,
        frameRate: 30,
      ),
      onProgress: (progress) {
        if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
      },
    );
    _preparedDurationSeconds = 15;
    return result;
  }

  String _mediaFileExtension(String filePath) {
    final name = filePath.split(Platform.pathSeparator).last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  String? _videoContentType(String extension) {
    switch (extension.toLowerCase()) {
      case 'mp4':
      case 'm4v':
        return 'video/mp4';
      case 'mov':
      case 'qt':
        return 'video/quicktime';
      case 'webm':
        return 'video/webm';
      default:
        return null;
    }
  }

  Future<void> _publishMedia() async {
    final userId = _userId;
    final path = _mediaPath;
    if (userId == null || path == null || !File(path).existsSync()) {
      _message('Sign in and select a valid video or photo first.');
      return;
    }
    if (!_isPhoto && _sourceDurationMs <= 0 &&
        _editorPlayer?.value.isInitialized != true) {
      _message('This video could not be read by the editor. Record it again or choose another video.');
      return;
    }
    if (_uploading) return;
    setState(() { _uploading = true; _exportProgress = 0; });
    String? storagePath;
    String? storageBucket;
    String? soundStoragePath;
    var uploadStage = 'preparing media';
    try {
      final sourceBytes = _isPhoto ? (_photoBytes ?? await File(path).readAsBytes()) : null;
      final normalizedPhoto = _isPhoto ? await _normalizePhotoToPng(sourceBytes!) : null;
      final uploadIsPhoto = _isPhoto && _musicPath == null;
      uploadStage = 'exporting video';
      final uploadPath = _isPhoto
          ? (_musicPath == null ? path : await _exportPhotoWithMusic(normalizedPhoto!))
          : await _exportVideoForPublish(path);
      final objectId = DateTime.now().microsecondsSinceEpoch.toString();
      final ext = uploadIsPhoto ? 'png' : _mediaFileExtension(uploadPath);
      final contentType = uploadIsPhoto ? 'image/png' : _videoContentType(ext);
      if (contentType == null) {
        throw StateError('Unsupported video format .$ext. Choose MP4, MOV, or WebM; other formats are exported to MP4 before upload.');
      }
      storagePath = '$userId/$objectId.$ext';
      final bucketId = _publishVisibility == 'public' ? 'zoonl-shorts' : 'zoonl-shorts-private';
      storageBucket = bucketId;
      final storage = _db.storage.from(bucketId);
      uploadStage = 'uploading media to storage';
      if (uploadIsPhoto) {
        final normalized = normalizedPhoto!;
        if (normalized.length > 100 * 1024 * 1024) {
          throw StateError('Photo is larger than the 100 MB upload limit.');
        }
        await storage.uploadBinary(storagePath, normalized,
          fileOptions: FileOptions(contentType: contentType, cacheControl: '3600', upsert: false));
      } else {
        final file = File(uploadPath);
        if (!await file.exists() || await file.length() < 1024) {
          throw StateError('The exported video file is missing or incomplete.');
        }
        if (await file.length() > 100 * 1024 * 1024) {
          throw StateError('Video is larger than the 100 MB upload limit.');
        }
        await storage.upload(storagePath, file,
          fileOptions: FileOptions(contentType: contentType, cacheControl: '3600', upsert: false));
      }
      final url = storage.getPublicUrl(storagePath);
      String? soundTrackUrl;
      if (_musicPath != null) {
        final soundFile = File(_musicPath!);
        if (!await soundFile.exists() || await soundFile.length() < 256) {
          throw StateError('Selected music file is missing or incomplete.');
        }
        final soundExt = _mediaFileExtension(_musicPath!);
        if (!<String>{'mp3', 'm4a', 'aac', 'wav', 'ogg', 'flac'}.contains(soundExt)) {
          throw StateError('Unsupported music format .$soundExt. Choose MP3, M4A, AAC, WAV, OGG, or FLAC.');
        }
        final soundPath = '$userId/sounds/$objectId.$soundExt';
        soundStoragePath = soundPath;
        uploadStage = 'uploading music track';
        await storage.upload(soundPath, soundFile,
          fileOptions: FileOptions(
            contentType: _audioContentType(soundExt),
            cacheControl: '3600',
            upsert: false,
          ));
        soundTrackUrl = storage.getPublicUrl(soundPath);
      }
      uploadStage = 'saving Short details';
      final duration = uploadIsPhoto ? 1 : _preparedDurationSeconds.clamp(1, 60).toInt();
      final savedShort = await _db.from('short_videos').insert(<String, dynamic>{
        'user_id': userId,
        'storage_path': storagePath,
        'storage_bucket': bucketId,
        'video_url': bucketId == 'zoonl-shorts' ? url : '',
        'caption': _caption.text.trim(),
        'filter_name': _isPhoto
            ? 'Photo • $_selectedFilter'
            : (_recordedWithBeauty ? _selectedFilter : (_musicPath != null ? 'Original + Music' : 'Original')),
        'duration_seconds': duration,
        'media_type': uploadIsPhoto ? 'photo' : 'video',
        'is_public': _publishVisibility == 'public',
        'visibility': _publishVisibility,
        'location_name': _publishLocation.text.trim().isEmpty ? null : _publishLocation.text.trim(),
        'country_name': _publishCountry.isEmpty ? null : _publishCountry,
        'country_code': _publishCountryCode.isEmpty ? null : _publishCountryCode,
        'comments_enabled': _commentsEnabled,
        'downloads_enabled': _downloadsEnabled,
        'duet_enabled': _duetEnabled,
        'stitch_enabled': _stitchEnabled,
        'likes_count': 0,
        'is_filter_baked': _isPhoto || _recordedWithBeauty,
        'sound_track_url': soundTrackUrl,
        'sound_track_title': _musicName,
        'sound_source_video_id': _soundSourceVideoId,
        'sound_source_user_id': _soundSourceUserId,
      }).select('id').single();
      if (savedShort['id'] == null) {
        throw StateError('Storage upload finished, but the Short record was not confirmed.');
      }
      _caption.clear();
      await _musicPlayer.stop();
      await _editorPlayer?.pause();
      await _editorPlayer?.dispose();
      _editorPlayer = null;
      await _disposeCamera();
      if (mounted) setState(() {
        _showEditor = false;
        _showPublishComposer = false;
        _publishLocation.clear();
        _publishVisibility = 'public';
        _mediaPath = null;
        _photoBytes = null;
        _recordWatch = null;
        _recordedWithBeauty = false;
        _musicPath = null;
        _musicName = null;
        _editorStickerPath = null;
        _overlayText.clear();
        _sourceDurationMs = 0;
        _editorPreviewError = null;
        _preparedDurationSeconds = 0;
        _recordSeconds = 0;
        _tab = 1;
      });
      await _loadFeed();
      _message('Your Short is published.');
    } catch (error) {
      final cleanupPaths = <String>[
        if (storagePath != null) storagePath,
        if (soundStoragePath != null) soundStoragePath,
      ];
      if (storagePath != null) {
        try { await _db.storage.from(storageBucket ?? 'zoonl-shorts').remove(<String>[storagePath]); } catch (_) {}
      }
      if (soundStoragePath != null) {
        try { await _db.storage.from('zoonl-shorts').remove(<String>[soundStoragePath]); } catch (_) {}
      }
      _message('Upload failed while $uploadStage: $error');
    } finally {
      if (mounted) setState(() { _uploading = false; _exportProgress = 0; });
    }
  }

  Future<void> _loadFeed() async {
    if (!mounted) return;
    setState(() { _feedLoading = true; _feedError = null; });
    try {
      final current = _userId;
      List<String> followedIds = <String>[];
      if (current != null) {
        final follows = await _db.from('user_follows')
            .select('following_id').eq('follower_id', current);
        followedIds = List<Map<String, dynamic>>.from(follows)
            .map((row) => row['following_id'].toString()).toList();
      }
      List<Map<String, dynamic>> videos = <Map<String, dynamic>>[];
      if (!widget.liveOnly && (!widget.followingOnly || followedIds.isNotEmpty || widget.profileCollection != null || widget.creatorUserId != null)) {
        var query = _db.from('short_videos')
            .select('id,user_id,storage_path,storage_bucket,video_url,caption,filter_name,duration_seconds,media_type,likes_count,views_count,saves_count,shares_count,comments_count,created_at,is_filter_baked,sound_track_url,sound_track_title,sound_source_video_id,sound_source_user_id,visibility,location_name,comments_enabled,downloads_enabled,duet_enabled,stitch_enabled');
        if (widget.creatorUserId != null) {
          query = query.eq('user_id', widget.creatorUserId!);
          if (widget.creatorPublicOnly) {
            query = query.eq('visibility', 'public');
          } else if (widget.creatorUserId != current) {
            query = query.eq('visibility', 'public');
          }
        } else if (widget.profileCollection == 'my' && current != null) {
          query = query.eq('user_id', current);
        } else if (widget.profileCollection == 'saved' && current != null) {
          final savedRows = await _db.from('short_video_saves').select('video_id').eq('user_id', current);
          final savedVideoIds = (savedRows as List).map((row) => row['video_id'].toString()).toList();
          if (savedVideoIds.isEmpty) {
            query = query.inFilter('id', <String>['00000000-0000-0000-0000-000000000000']);
          } else {
            query = query.inFilter('id', savedVideoIds);
          }
        } else if (widget.followingOnly) {
          query = query.eq('visibility', 'public').inFilter('user_id', followedIds);
        } else {
          final mutualIds = <String>[];
          if (current != null && followedIds.isNotEmpty) {
            final mutualRows = await _db.from('user_follows')
                .select('follower_id')
                .eq('following_id', current)
                .inFilter('follower_id', followedIds);
            mutualIds.addAll((mutualRows as List)
                .map((row) => (row as Map)['follower_id'].toString()));
          }
          if (mutualIds.isEmpty) {
            query = query.eq('visibility', 'public');
          } else {
            query = query.or('visibility.eq.public,and(visibility.eq.friends,user_id.in.(${mutualIds.join(",")}))');
          }
        }
        final rows = await query.order('created_at', ascending: false).limit(80);
        videos = List<Map<String, dynamic>>.from(rows);
        for (final video in videos) {
          final bucket = (video['storage_bucket'] ?? 'zoonl-shorts').toString();
          final path = (video['storage_path'] ?? '').toString();
          if (bucket == 'zoonl-shorts-private' && path.isNotEmpty) {
            try {
              video['video_url'] = await _db.storage.from(bucket).createSignedUrl(path, 3600);
            } catch (error) {
              debugPrint('Private Short URL could not be signed: $error');
              video['video_url'] = '';
            }
          }
        }
      }
      // Enforce Following membership again on the client. This prevents any
      // unrelated public Short from leaking into the Following tab if a
      // backend query/policy ever returns a broader result set.
      if (widget.followingOnly && widget.profileCollection == null) {
        final allowedCreators = followedIds.toSet();
        videos.removeWhere((video) =>
            !allowedCreators.contains(video['user_id']?.toString() ?? ''));
      }
      final ids = <String>{...videos.map((row) => row['user_id'].toString()), if (widget.followingOnly) ...followedIds}.toList();
      // Public feed identity must come only from the public profile view.
      // The private profiles table intentionally limits reads to the owner.
      final publicProfiles = ids.isEmpty ? <Map<String, dynamic>>[] :
        List<Map<String, dynamic>>.from(await _db.from('user_public_profiles')
          .select('user_id,zoonl_id,display_name,username,avatar_url').inFilter('user_id', ids));
      final publicById = <String, Map<String, dynamic>>{
        for (final profile in publicProfiles) profile['user_id'].toString(): profile,
      };
      final likedIds = <String>{};
      final savedIds = <String>{};
      final followingSet = <String>{};
      if (current != null) {
        if (videos.isNotEmpty) {
          final likes = await _db.from('short_video_likes').select('video_id').eq('user_id', current);
          for (final like in likes) { likedIds.add(like['video_id'].toString()); }
          final saves = await _db.from('short_video_saves').select('video_id').eq('user_id', current);
          for (final save in saves) { savedIds.add(save['video_id'].toString()); }
        }
        if (ids.isNotEmpty) {
          final follows = await _db.from('user_follows').select('following_id')
              .eq('follower_id', current).inFilter('following_id', ids);
          for (final follow in follows) { followingSet.add(follow['following_id'].toString()); }
        }
      }
      final heartbeatCutoff = DateTime.now().toUtc()
          .subtract(const Duration(seconds: 90)).toIso8601String();
      final sessionRows = widget.profileCollection == null
          ? await _db.from('room_live_sessions')
              .select('room_id').eq('session_status', 'live')
              .gte('last_heartbeat_at', heartbeatCutoff)
          : <Map<String, dynamic>>[];
      final activeRoomIds = (sessionRows as List)
          .map((row) => (row as Map)['room_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty).toSet().toList();
      List<Map<String, dynamic>> liveRows = <Map<String, dynamic>>[];
      if (activeRoomIds.isNotEmpty) {
        var liveQuery = _db.from('live_rooms')
            .select('id,owner_id,room_name,room_type,viewer_count,created_at')
            .eq('is_live', true).eq('is_private', false).eq('is_locked', false)
            .eq('room_type', 'video').inFilter('id', activeRoomIds);
        if (widget.followingOnly) {
          if (followedIds.isNotEmpty) {
            liveQuery = liveQuery.inFilter('owner_id', followedIds);
            liveRows = List<Map<String, dynamic>>.from(
                await liveQuery.order('created_at', ascending: false).limit(30));
          }
        } else {
          liveRows = List<Map<String, dynamic>>.from(
              await liveQuery.order('created_at', ascending: false).limit(30));
        }
      }
      final liveByOwner = <String, Map<String, dynamic>>{};
      for (final room in liveRows) {
        liveByOwner.putIfAbsent(room['owner_id'].toString(), () => room);
      }
      _followingIds
        ..clear()
        ..addAll(followingSet);
      final profileIds = <String>{...ids, ...liveRows.map((room) => room['owner_id'].toString())}.toList();
      final missingLiveProfiles = profileIds.where((id) => !publicById.containsKey(id)).toList();
      if (missingLiveProfiles.isNotEmpty) {
        final extraProfiles = await _db.from('user_public_profiles')
            .select('user_id,zoonl_id,display_name,username,avatar_url')
            .inFilter('user_id', missingLiveProfiles);
        for (final profile in extraProfiles as List) {
          final item = Map<String, dynamic>.from(profile as Map);
          publicById[item['user_id'].toString()] = item;
        }
      }
      for (final video in videos) {
        final userId = video['user_id'].toString();
        final publicProfile = publicById[userId] ?? <String, dynamic>{};
        final displayName = (publicProfile['display_name'] ?? '').toString().trim();
        final username = (publicProfile['username'] ?? '').toString().trim();
        video['author_name'] = displayName.isNotEmpty
            ? displayName
            : (username.isNotEmpty ? username : 'ZOONL Creator');
        video['author_username'] = publicProfile['username'];
        video['author_avatar'] = publicProfile['avatar_url'];
        video['author_zoonl_id'] = publicProfile['zoonl_id'] ?? '';
        video['author_is_me'] = userId == current;
        video['author_is_followed'] = followingSet.contains(userId);
        video['liked_by_me'] = likedIds.contains(video['id'].toString());
        video['saved_by_me'] = savedIds.contains(video['id'].toString());
        final liveRoom = liveByOwner[userId];
        video['author_is_live'] = liveRoom != null;
        video['author_live_room_id'] = liveRoom?['id'];
        video['author_live_room_type'] = liveRoom?['room_type'] ?? 'video';
      }
      final liveItems = <Map<String, dynamic>>[];
      for (final room in liveRows) {
        final ownerId = room['owner_id']?.toString() ?? '';
        if (ownerId.isEmpty) continue;
        final profile = publicById[ownerId] ?? <String, dynamic>{};
        final displayName = (profile['display_name'] ?? '').toString().trim();
        final username = (profile['username'] ?? '').toString().trim();
        liveItems.add(<String, dynamic>{
          'id': 'live_${room['id']}', 'feed_type': 'live', 'user_id': ownerId,
          'storage_path': '', 'video_url': '',
          'caption': (room['room_name'] ?? 'LIVE broadcast').toString(),
          'filter_name': 'LIVE NOW', 'duration_seconds': 0, 'media_type': 'live',
          'likes_count': 0,
          'author_name': displayName.isNotEmpty ? displayName : (username.isNotEmpty ? username : 'ZOONL Host'),
          'author_username': profile['username'], 'author_avatar': profile['avatar_url'],
          'author_zoonl_id': profile['zoonl_id'] ?? '',
          'author_is_me': ownerId == current, 'author_is_followed': followedIds.contains(ownerId),
          'author_is_live': true, 'author_live_room_id': room['id'],
          'author_live_room_type': room['room_type'] ?? 'video',
          'viewer_count': (room['viewer_count'] as num?)?.toInt() ?? 0,
        });
      }
      final followingLive = widget.followingOnly
          ? liveItems.where((item) => followedIds.contains(item['user_id'])).toList()
          : <Map<String, dynamic>>[];
      final mergedFeed = <Map<String, dynamic>>[];
      var nextLive = 0;
      for (var i = 0; i < videos.length; i++) {
        mergedFeed.add(videos[i]);
        final insertLive = widget.followingOnly ? i == 0 : (i + 1) % 5 == 0;
        if (insertLive && nextLive < liveItems.length) mergedFeed.add(liveItems[nextLive++]);
      }
      while (nextLive < liveItems.length && mergedFeed.length < videos.length + 4 &&
          nextLive < (widget.followingOnly ? liveItems.length : 4)) {
        mergedFeed.add(liveItems[nextLive++]);
      }
      if (videos.isEmpty) mergedFeed.addAll(liveItems.skip(nextLive).take(8));
      final startIndex = widget.collectionGrid || mergedFeed.isEmpty
          ? 0
          : widget.initialVideoIndex.clamp(0, mergedFeed.length - 1).toInt();
      if (mounted) setState(() {
        _feed = mergedFeed;
        _followingLive = followingLive;
        _activeFeedIndex = startIndex;
      });
      if (_feedPager.hasClients) _feedPager.jumpToPage(startIndex);
    } catch (error) {
      // Never leave an old creator/video visible when a refresh fails.
      if (mounted) setState(() {
        _feed = <Map<String, dynamic>>[];
        _activeFeedIndex = 0;
        _feedError = 'Short feed could not load: $error';
      });
      _message('Short feed could not load. Tap Retry to load it again.');
    } finally {
      if (mounted) setState(() => _feedLoading = false);
    }
  }

  Future<void> _useVideoSound(Map<String, dynamic> video) async {
    final audioUrl = video['sound_track_url']?.toString() ?? '';
    if (audioUrl.isEmpty) return;
    try {
      final uri = Uri.tryParse(audioUrl);
      if (uri == null || !uri.hasScheme || !<String>{'https','http'}.contains(uri.scheme)) {
        throw StateError('Invalid sound link.');
      }
      final client = HttpClient();
      try {
        final request = await client.getUrl(uri);
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw StateError('Sound download failed (${response.statusCode}).');
        }
        final builder = BytesBuilder(copy: false);
        await for (final chunk in response) {
          builder.add(chunk);
          if (builder.length > 40 * 1024 * 1024) throw StateError('Sound track exceeds 40 MB.');
        }
        final bytes = builder.takeBytes();
        if (bytes.length < 256) throw StateError('Sound track is empty.');
        final directory = await getTemporaryDirectory();
        final extension = _mediaFileExtension(uri.path).isEmpty ? 'm4a' : _mediaFileExtension(uri.path);
        final localPath = '${directory.path}/zoonl_sound_${DateTime.now().microsecondsSinceEpoch}.$extension';
        await File(localPath).writeAsBytes(bytes, flush: true);
        await _musicPlayer.stop();
        await _musicPlayer.setFilePath(localPath);
        await _musicPlayer.setLoopMode(LoopMode.one);
        if (!mounted) return;
        setState(() {
          _musicPath = localPath;
          _musicName = video['sound_track_title']?.toString() ?? video['author_name']?.toString() ?? 'ZOONL Sound';
          _soundSourceVideoId = video['id']?.toString();
          _soundSourceUserId = video['user_id']?.toString();
          _tab = 0;
          _showEditor = false;
        });
        ShortVideoScreen.studioAudioSuppressed.value = true;
        await _musicPlayer.play();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _tab == 0) unawaited(_openCamera());
        });
        _message('Sound added to Studio. Record your own Short.');
      } finally {
        client.close(force: true);
      }
    } catch (error) {
      _message('Could not use this sound: $error');
    }
  }

  Future<void> _onFeedPageChanged(int index) async {
    if (!mounted || index < 0 || index >= _feed.length) return;
    setState(() => _activeFeedIndex = index);
    final video = _feed[index];
    if (video['feed_type'] == 'live' || video['id'] == null) return;
    try {
      final result = await _db.rpc('record_short_video_view',
        params: <String, dynamic>{'p_video_id': video['id']});
      final data = Map<String, dynamic>.from(result as Map);
      if (!mounted) return;
      setState(() {
        video['views_count'] = (data['views_count'] as num?)?.toInt() ??
            (video['views_count'] as num?)?.toInt() ?? 0;
      });
      // Viewer identities are private to the creator. Public viewers only
      // receive the aggregate count from short_videos.views_count.
      if (video['user_id']?.toString() == _userId) {
        final rows = await _db.from('short_video_views')
            .select('viewer_id,viewed_at')
            .eq('video_id', video['id'])
            .order('viewed_at', ascending: false)
            .limit(5);
        final viewerIds = (rows as List)
            .map((row) => (row as Map)['viewer_id'].toString()).toList();
        if (viewerIds.isNotEmpty) {
          final profiles = await _db.from('user_public_profiles')
              .select('user_id,display_name,username,avatar_url')
              .inFilter('user_id', viewerIds);
          final byId = <String, Map<String, dynamic>>{
            for (final item in profiles as List)
              (item as Map)['user_id'].toString(): Map<String, dynamic>.from(item),
          };
          final preview = viewerIds.map((id) => byId[id]).whereType<Map<String, dynamic>>().toList();
          if (mounted) setState(() => video['viewer_preview'] = preview);
        }
      }
    } catch (error) {
      debugPrint('ZOONL Short view tracking failed: $error');
    }
  }

  Future<void> _toggleLike(Map<String, dynamic> video) async {
    try {
      final result = await _db.rpc('toggle_short_video_like',
        params: <String, dynamic>{'p_video_id': video['id']});
      final data = Map<String, dynamic>.from(result as Map);
      if (!mounted) return;
      setState(() {
        video['liked_by_me'] = data['liked'] == true;
        video['likes_count'] = (data['likes_count'] as num?)?.toInt() ?? 0;
      });
    } catch (error) {
      _message('Like could not be saved: $error');
    }
  }

  Future<void> _toggleShortSave(Map<String, dynamic> video) async {
    if (_userId == null) {
      _message('Sign in to save this Short.');
      return;
    }
    try {
      final result = await _db.rpc('toggle_short_video_save',
        params: <String, dynamic>{'p_video_id': video['id']});
      final data = Map<String, dynamic>.from(result as Map);
      if (!mounted) return;
      setState(() {
        video['saved_by_me'] = data['saved'] == true;
        video['saves_count'] = (data['saves_count'] as num?)?.toInt() ?? 0;
      });
    } catch (error) {
      _message('Bookmark could not be saved: $error');
    }
  }

  Future<void> _recordShortShare(Map<String, dynamic> video) async {
    try {
      final result = await _db.rpc('record_short_video_share',
        params: <String, dynamic>{'p_video_id': video['id']});
      final data = Map<String, dynamic>.from(result as Map);
      if (!mounted) return;
      setState(() => video['shares_count'] =
          (data['shares_count'] as num?)?.toInt() ?? 0);
    } catch (error) {
      debugPrint('ZOONL Short share tracking failed: $error');
    }
  }

  Future<void> _exportShortVideo(Map<String, dynamic> video) async {
    if (video['downloads_enabled'] == false) {
      _message('The creator has disabled downloads for this Short.');
      return;
    }
    final url = video['video_url']?.toString() ?? '';
    if (url.isEmpty || video['feed_type'] == 'live' || video['media_type'] == 'photo') {
      _message('Only uploaded Short videos can be exported.');
      return;
    }
    if (!mounted) return;
    try {
      setState(() { _uploading = true; _exportProgress = 0; });
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasScheme ||
          !<String>{'https', 'http'}.contains(uri.scheme)) {
        throw StateError('This Short has an invalid video URL.');
      }
      final client = HttpClient();
      late Uint8List bytes;
      try {
        final request = await client.getUrl(uri);
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw StateError('Video download failed (HTTP ${response.statusCode}).');
        }
        final builder = BytesBuilder(copy: false);
        await for (final chunk in response) {
          builder.add(chunk);
          if (builder.length > 300 * 1024 * 1024) {
            throw StateError('This video is too large to export.');
          }
        }
        bytes = builder.takeBytes();
      } finally {
        client.close(force: true);
      }
      if (bytes.length < 1024) throw StateError('Downloaded Short is empty or incomplete.');
      final directory = await getTemporaryDirectory();
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final sourcePath = '${directory.path}/zoonl_short_export_source_$stamp.mp4';
      final sourceFile = File(sourcePath);
      await sourceFile.writeAsBytes(bytes, flush: true);
      final outroPath = await _createZoonlShortOutro(directory);
      final outputPath = '${directory.path}/zoonl_short_export_branded_$stamp.mp4';
      final exportedPath = await NativeVideoEditor.composeVideo(
        VideoCompositionRequest(
          clips: <VideoClip>[
            VideoClip.video(sourcePath, fit: VideoFit.contain),
            VideoClip.image(outroPath,
              duration: const Duration(seconds: 2), fit: VideoFit.cover),
          ],
          outputPath: outputPath,
          settings: const VideoExportSettings(width: 720, height: 1280, frameRate: 30),
        ),
        onProgress: (progress) {
          if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
        },
      );
      final exportedFile = File(exportedPath);
      if (!await exportedFile.exists() || await exportedFile.length() < 1024) {
        throw StateError('The exported ZOONL video could not be verified.');
      }
      final hasGalleryAccess = await Gal.hasAccess();
      final galleryAccessGranted = hasGalleryAccess || await Gal.requestAccess();
      if (!galleryAccessGranted) {
        throw StateError('Gallery permission was not granted. Allow ZOONL LIVE to add videos to your gallery.');
      }
      await Gal.putVideo(exportedPath, album: 'ZOONL LIVE');
      if (mounted) _message('Export complete. The branded video was saved to your gallery.');
    } catch (error) {
      if (mounted) _message('Video export failed: $error');
    } finally {
      if (mounted) setState(() { _uploading = false; _exportProgress = 0; });
    }
  }

  Future<void> _shareShortVideo(Map<String, dynamic> video) async {
    if ((video['visibility'] ?? 'public') != 'public') {
      _message('Only public Shorts can be shared outside ZOONL.');
      return;
    }
    final url = video['video_url']?.toString() ?? '';
    if (url.isEmpty) return;
    final caption = (video['caption'] ?? 'Watch this Short on ZOONL LIVE').toString();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          decoration: const BoxDecoration(
            color: Color(0xFFFCFBFF),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 38, height: 4, decoration: BoxDecoration(
                color: const Color(0xFFD8D4E2), borderRadius: BorderRadius.circular(8))),
              const SizedBox(height: 16),
              const Align(alignment: Alignment.centerLeft, child: Text(
                'Share this Short',
                style: TextStyle(color: Color(0xFF241B35), fontSize: 19, fontWeight: FontWeight.w900))),
              const SizedBox(height: 5),
              const Align(alignment: Alignment.centerLeft, child: Text(
                'Send it to friends or share it outside ZOONL.',
                style: TextStyle(color: Color(0xFF827A90), fontSize: 12))),
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.spaceAround,
                runSpacing: 18,
                spacing: 8,
                children: [
                  _shareChoice('WhatsApp', Icons.chat_rounded, const Color(0xFF20B96B), () async {
                    Navigator.pop(sheetContext);
                    final target = Uri.parse('https://wa.me/?text=${Uri.encodeComponent('$caption\\n$url')}');
                    try {
                      if (await launchUrl(target, mode: LaunchMode.externalApplication)) {
                        await _recordShortShare(video);
                      } else {
                        _message('WhatsApp could not be opened.');
                      }
                    } catch (error) { _message('WhatsApp share failed: $error'); }
                  }),
                  _shareChoice('ZOONL Inbox', Icons.send_rounded, const Color(0xFF7654D6), () async {
                    Navigator.pop(sheetContext);
                    await Clipboard.setData(ClipboardData(text: url));
                    await _recordShortShare(video);
                    _message('Short link copied. Paste it into a ZOONL chat.');
                  }),
                  _shareChoice('More', Icons.ios_share_rounded, const Color(0xFF4388E8), () async {
                    Navigator.pop(sheetContext);
                    try {
                      final result = await Share.share(
                        '$caption\\n$url',
                        subject: 'ZOONL LIVE Short',
                      );
                      if (result.status == ShareResultStatus.success) {
                        await _recordShortShare(video);
                      }
                    } catch (error) { _message('Sharing failed: $error'); }
                  }),
                  _shareChoice('Copy link', Icons.link_rounded, const Color(0xFF566273), () async {
                    Navigator.pop(sheetContext);
                    await Clipboard.setData(ClipboardData(text: url));
                    await _recordShortShare(video);
                    _message('Short link copied.');
                  }),
                  if (video['media_type'] != 'photo' && video['feed_type'] != 'live')
                    _shareChoice('Save video', Icons.download_rounded, const Color(0xFF18A6B6), () {
                      Navigator.pop(sheetContext);
                      unawaited(_exportShortVideo(video));
                    }),
                  if (video['user_id']?.toString() == _userId)
                    _shareChoice('Delete', Icons.delete_outline_rounded, const Color(0xFFE34F70), () {
                      Navigator.pop(sheetContext);
                      unawaited(_deleteVideo(video));
                    }),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Widget _shareChoice(String label, IconData icon, Color color, VoidCallback onTap) {
    return SizedBox(
      width: 76,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54, height: 54,
              decoration: BoxDecoration(
                color: color.withOpacity(.11),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: color.withOpacity(.20)),
              ),
              child: Icon(icon, color: color, size: 25),
            ),
            const SizedBox(height: 7),
            Text(label, textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF41384F), fontSize: 10, fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleCreatorFollow(Map<String, dynamic> video) async {
    final current = _userId;
    final target = video['user_id']?.toString() ?? '';
    if (current == null || target.isEmpty || target == current) return;
    final wasFollowing = _followingIds.contains(target);
    setState(() {
      if (wasFollowing) { _followingIds.remove(target); }
      else { _followingIds.add(target); }
      video['author_is_followed'] = !wasFollowing;
    });
    try {
      if (wasFollowing) {
        await _db.from('user_follows').delete()
            .eq('follower_id', current).eq('following_id', target);
      } else {
        await _db.from('user_follows').insert({
          'follower_id': current,
          'following_id': target,
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (wasFollowing) { _followingIds.add(target); }
        else { _followingIds.remove(target); }
        video['author_is_followed'] = wasFollowing;
      });
      _message('Follow update failed: $error');
    }
  }

  void _openCreatorProfile(Map<String, dynamic> video) {
    final userId = video['user_id']?.toString() ?? '';
    if (userId.isEmpty) return;
    final person = <String, dynamic>{
      'user_id': userId,
      'zoonl_id': video['author_zoonl_id'] ?? '',
      'display_name': video['author_name'] ?? 'ZOONL Creator',
      'username': video['author_username'] ?? '',
      'avatar_url': video['author_avatar'] ?? '',
    };
    Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => PublicUserProfileScreen(person: person, membership: 'NONE'),
    ));
  }

  void _openCreatorMessage(Map<String, dynamic> video) {
    final userId = video['user_id']?.toString() ?? '';
    if (userId.isEmpty || userId == _userId) return;
    Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => PrivateChatScreen(
        peerId: userId,
        peerName: (video['author_name'] ?? 'ZOONL Creator').toString(),
        peerAvatar: video['author_avatar']?.toString(),
        peerZoonlId: (video['author_zoonl_id'] ?? 'ID').toString(),
      ),
    ));
  }

  Future<void> _openCreatorLive(Map<String, dynamic> video) async {
    final userId = video['user_id']?.toString() ?? '';
    if (userId.isEmpty) return;
    try {
      var roomId = video['author_live_room_id']?.toString() ?? '';
      var roomType = video['author_live_room_type']?.toString() ?? 'video';
      if (roomId.isEmpty) {
        final rows = await _db.from('live_rooms').select('id,room_type')
            .eq('owner_id', userId).eq('is_live', true)
            .eq('is_private', false).eq('is_locked', false)
            .order('created_at', ascending: false).limit(1);
        if (rows is! List || rows.isEmpty) {
          _message('This creator is not live right now.');
          return;
        }
        final room = Map<String, dynamic>.from(rows.first as Map);
        roomId = room['id'].toString();
        roomType = (room['room_type'] ?? 'video').toString();
      }
      if (!mounted) return;
      await Navigator.of(context).push<void>(MaterialPageRoute<void>(
        builder: (_) => LiveScreen(
          userName: (video['author_name'] ?? 'ZOONL Host').toString(),
          userId: (video['author_zoonl_id'] ?? '').toString(),
          joinRoomId: roomId,
          roomType: roomType,
        ),
      ));
    } catch (error) {
      _message('Could not open creator LIVE: $error');
    }
  }

  Future<void> _deleteVideo(Map<String, dynamic> video) async {
    final userId = _userId;
    if (userId == null || video['user_id']?.toString() != userId) {
      _message('You can only delete your own Short.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this Short?'),
        content: const Text('This will remove the video from the feed and delete its uploaded file.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('CANCEL')),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE05272)),
            child: const Text('DELETE'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final storagePath = video['storage_path']?.toString() ?? '';
      if (storagePath.isNotEmpty) {
        final bucket = (video['storage_bucket'] ?? 'zoonl-shorts').toString();
        await _db.storage.from(bucket).remove(<String>[storagePath]);
      }
      await _db.from('short_videos')
          .delete()
          .eq('id', video['id'])
          .eq('user_id', userId);
      if (!mounted) return;
      setState(() {
        _feed.removeWhere((row) => row['id'].toString() == video['id'].toString());
        _activeFeedIndex = _feed.isEmpty ? 0 : _activeFeedIndex.clamp(0, _feed.length - 1);
      });
      _message('Short deleted.');
    } catch (error) {
      _message('Could not delete this Short: $error');
    }
  }

  Future<void> _openComments(Map<String, dynamic> video) async {
    if (video['comments_enabled'] == false) {
      _message('Comments are disabled for this Short.');
      return;
    }
    final controller = TextEditingController();
    final videoId = video['id'].toString();

    Future<List<Map<String, dynamic>>> loadComments() async {
      final rows = await _db.from('short_video_comments')
          .select('id,user_id,comment,created_at')
          .eq('video_id', videoId)
          .order('created_at', ascending: true)
          .limit(100);
      final items = List<Map<String, dynamic>>.from(rows);
      final ids = items.map((row) => row['user_id'].toString()).toSet().toList();
      final publicProfiles = ids.isEmpty ? <Map<String, dynamic>>[] :
        List<Map<String, dynamic>>.from(await _db.from('user_public_profiles')
          .select('user_id,display_name,username,avatar_url').inFilter('user_id', ids));
      final publicById = <String, Map<String, dynamic>>{
        for (final profile in publicProfiles) profile['user_id'].toString(): profile,
      };
      for (final item in items) {
        final profile = publicById[item['user_id'].toString()] ?? <String, dynamic>{};
        item['author_name'] = profile['display_name'] ?? profile['username'] ?? 'ZOONL User';
        item['author_avatar'] = profile['avatar_url'];
      }
      return items;
    }

    try {
      var comments = await loadComments();
      if (!mounted) { controller.dispose(); return; }
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: _panel,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (sheetContext) => StatefulBuilder(
          builder: (context, setSheetState) => SafeArea(
            child: SizedBox(
              height: MediaQuery.of(context).size.height * .72,
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 12 + MediaQuery.of(context).viewInsets.bottom),
                child: Column(children: [
                  Row(children: [
                    const Expanded(child: Text('COMMENTS', style: TextStyle(
                      color: _gold, fontWeight: FontWeight.w900, letterSpacing: .8))),
                    IconButton(onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: const Icon(Icons.close, color: Color(0xFF766A83))),
                  ]),
                  Expanded(
                    child: comments.isEmpty
                        ? const Center(child: Text('No comments yet. Start the conversation.',
                            style: TextStyle(color: Colors.white54, fontSize: 12)))
                        : ListView.separated(
                            itemCount: comments.length,
                            separatorBuilder: (_, __) => const Divider(color: Colors.white12),
                            itemBuilder: (context, index) {
                              final item = comments[index];
                              final avatar = item['author_avatar']?.toString() ?? '';
                              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                CircleAvatar(radius: 16,
                                  backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                                  child: avatar.startsWith('http') ? null :
                                    const Icon(Icons.person, color: Colors.white70, size: 17)),
                                const SizedBox(width: 9),
                                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(item['author_name']?.toString() ?? 'ZOONL User',
                                    style: const TextStyle(color: _gold, fontSize: 11, fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 3),
                                  Text(item['comment']?.toString() ?? '',
                                    style: const TextStyle(color: Colors.white, fontSize: 12)),
                                ])),
                              ]);
                            },
                          ),
                  ),
                  Row(children: [
                    Expanded(child: TextField(
                      controller: controller,
                      maxLength: 300,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: 'Write a comment…',
                        hintStyle: const TextStyle(color: Colors.white38),
                        filled: true,
                        fillColor: const Color(0xFF1B1428),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      ),
                    )),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: () async {
                        final message = controller.text.trim();
                        if (message.isEmpty) return;
                        try {
                          await _db.from('short_video_comments').insert({
                            'video_id': videoId,
                            'user_id': _userId,
                            'comment': message,
                          });
                          controller.clear();
                          final refreshed = await loadComments();
                          if (mounted) setState(() => video['comments_count'] = refreshed.length);
                          if (sheetContext.mounted) setSheetState(() => comments = refreshed);
                        } catch (error) {
                          _message('Comment could not be sent: $error');
                        }
                      },
                      style: IconButton.styleFrom(backgroundColor: const Color(0xFF8E61D8)),
                      icon: const Icon(Icons.send_rounded, color: Colors.white),
                    ),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      _message('Comments could not load: $error');
    } finally {
      controller.dispose();
    }
  }

  String _time(int seconds) =>
      '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';

  Widget _pill(String text, {bool active = false, VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: active ? const LinearGradient(colors: [Color(0xFFB779F5), Color(0xFF7752C8)]) : null,
          color: active ? null : Colors.white.withOpacity(.08),
          border: Border.all(color: active ? _gold : Colors.white24),
        ),
        child: Text(text, style: TextStyle(color: Colors.white, fontSize: 11,
          fontWeight: active ? FontWeight.w900 : FontWeight.w600)),
      ),
    );
  }

  Widget _actionButton({
    required IconData icon, required String label, required Color color,
    required VoidCallback? onTap, double height = 46,
  }) => SizedBox(height: height, child: FilledButton.icon(
    onPressed: onTap,
    style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    icon: Icon(icon, size: 19),
    label: FittedBox(child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900))),
  ));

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

  Future<void> _selectStudioFilter(String filterId) async {
    final settings = _shortBeautySettings.copyWith(
      filterId: filterId,
      filterIntensity: filterId.isEmpty ? 0 : 1,
    );
    await _previewShortBeautySettings(settings);
  }

  Widget _buildQuickFilterRail() {
    final processor = _beautyProcessor;
    if (!_cameraPreviewReady || processor == null || !processor.hasActiveProcessedTrack) {
      return const SizedBox(
        height: 64,
        child: Center(
          child: Text(
            'Start camera to load Tencent Beauty controls',
            style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
      );
    }
    // Render Tencent's complete S1-07 panel directly in Short Video instead
    // of showing the old four-item LUT-only quick-filter strip.
    return SizedBox(
      height: 238,
      child: ZoonlTencentBeautyPanel(
        key: const ValueKey<String>('zoonl-short-tencent-s1-07-panel'),
        processor: processor,
      ),
    );
  }

  Widget _buildStudio() {
    return LayoutBuilder(builder: (context, constraints) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xFFFFF8FD)),
          if (_cameraMounted && _cameraTrack != null)
            livekit.VideoTrackRenderer(
              _cameraTrack!,
              fit: livekit.VideoViewFit.cover,
            )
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
            const Center(child: ZoonlBrandLoader(color: Color(0xFF8DE7E0))),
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
                const Text('RECORD SHORT', style: TextStyle(color: Color(0xFF291B3B), fontWeight: FontWeight.w900, letterSpacing: .8)),
                Text(_recording ? 'Recording  •  ${_time(_recordSeconds)} / ${_time(_maxRecordingSeconds)}' : (_countingDown ? 'Get ready…' : 'Full-screen camera studio'),
                  style: const TextStyle(color: Color(0xFF675A75), fontSize: 11)),
              ])),
              IconButton.filledTonal(
                onPressed: (_recording || _countingDown || _switchingCamera || !_cameraPreviewReady) ? null : _flipCamera,
                icon: _switchingCamera
                    ? const SizedBox(width: 18, height: 18, child: ZoonlBrandLoader(strokeWidth: 2))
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
                  colors: [Color(0x00FFFFFF), Color(0xEFFFFFFF), Color(0xFFFFFFFF)],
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
                _buildQuickFilterRail(),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    onPressed: (_recording || _countingDown) ? null : _pickVideo,
                    icon: const Icon(Icons.video_library_rounded, size: 18),
                    label: const Text('VIDEO'),
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF4C356B),
                      side: const BorderSide(color: Color(0xFFD8C8E8))),
                  )),
                  const SizedBox(width: 7),
                  Expanded(child: OutlinedButton.icon(
                    onPressed: (_recording || _countingDown) ? null : _pickPhoto,
                    icon: const Icon(Icons.photo_library_rounded, size: 18),
                    label: const Text('GALLERY'),
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF4C356B),
                      side: const BorderSide(color: Color(0xFFD8C8E8))),
                  )),
                ]),
                const SizedBox(height: 7),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    onPressed: !_cameraPreviewReady || _recording || _countingDown
                        ? null : _capturePhotoWithEffects,
                    icon: const Icon(Icons.camera_alt_rounded, size: 18),
                    label: const Text('SNAP PHOTO'),
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF4C356B),
                      side: const BorderSide(color: Color(0xFFD8C8E8))),
                  )),
                ]),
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
                                child: ZoonlBrandLoader(strokeWidth: 2.5, color: Colors.white))
                            : Icon(_recording ? Icons.stop_rounded : Icons.fiber_manual_record_rounded,
                                size: 38),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _stoppingRecording ? 'SAVING RECORDING…'
                          : (_recording ? 'STOP • ${_time(_recordSeconds)} / ${_time(_maxRecordingSeconds)}'
                              : (_countingDown ? 'GET READY…' : 'RECORD SHORT VIDEO')),
                      style: const TextStyle(color: Color(0xFF342345),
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


  Future<void> _choosePublishVisibility() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Who can view this post',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 14),
            for (final item in const [
              ('public', 'Everyone', Icons.public_rounded, 'Anyone can discover and watch this Short'),
              ('friends', 'Friends', Icons.people_alt_outlined, 'Followers you follow back'),
              ('private', 'Only you', Icons.lock_outline_rounded, 'Private to your account'),
            ])
              ListTile(
                leading: Icon(item.$3, color: const Color(0xFF21172E)),
                title: Text(item.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(item.$4),
                trailing: Radio<String>(
                  value: item.$1,
                  groupValue: _publishVisibility,
                  activeColor: const Color(0xFFFF2458),
                  onChanged: (value) => Navigator.pop(sheetContext, value),
                ),
                onTap: () => Navigator.pop(sheetContext, item.$1),
              ),
          ]),
        ),
      ),
    );
    if (choice != null && mounted) setState(() => _publishVisibility = choice);
  }

  Widget _buildPublishComposer() {
    final player = _editorPlayer;
    final visibilityLabel = _publishVisibility == 'public'
        ? 'Everyone can view this post'
        : (_publishVisibility == 'friends' ? 'Friends can view this post' : 'Only you can view this post');
    return ColoredBox(
      color: Colors.white,
      child: SafeArea(
        child: Column(children: [
          Expanded(child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
            children: [
              Row(children: [
                IconButton(
                  onPressed: _uploading ? null : () => setState(() => _showPublishComposer = false),
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.black),
                ),
                const Spacer(),
                const Text('POST', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, letterSpacing: 1)),
                const Spacer(),
                const SizedBox(width: 44),
              ]),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: TextField(
                  controller: _caption,
                  maxLength: 180,
                  maxLines: 5,
                  minLines: 3,
                  style: const TextStyle(color: Colors.black, fontSize: 16),
                  decoration: const InputDecoration(
                    hintText: 'Write a caption… Add #hashtags or @mentions',
                    border: InputBorder.none,
                    counterStyle: TextStyle(color: Colors.black45),
                  ),
                )),
                const SizedBox(width: 12),
                Container(
                  width: 104,
                  height: 142,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: const Color(0xFFECECF0),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: _isPhoto && _photoBytes != null
                      ? Image.memory(_photoBytes!, fit: BoxFit.cover)
                      : (player != null && player.value.isInitialized
                          ? VideoPlayer(player)
                          : const Icon(Icons.video_library_outlined, size: 36, color: Colors.black45)),
                ),
              ]),
              const Divider(height: 22),
              if (_publishCountry.isNotEmpty)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.flag_outlined, color: Colors.black),
                  title: const Text('Country', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w700)),
                  subtitle: Text(_publishCountryCode.isEmpty ? _publishCountry : '$_publishCountry • $_publishCountryCode'),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.location_on_outlined, color: Colors.black),
                title: const Text('Location', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w700)),
                subtitle: TextField(
                  controller: _publishLocation,
                  style: const TextStyle(color: Colors.black, fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: 'Add a place (optional)',
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
              const Divider(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.public_rounded, color: Colors.black),
                title: Text(visibilityLabel, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w700)),
                trailing: const Icon(Icons.chevron_right_rounded, color: Colors.black54),
                onTap: _choosePublishVisibility,
              ),
              const Divider(height: 12),
              const Padding(
                padding: EdgeInsets.only(top: 8, bottom: 4),
                child: Text('More options', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow comments', style: TextStyle(color: Colors.black)),
                value: _commentsEnabled,
                activeColor: const Color(0xFFFF2458),
                onChanged: (v) => setState(() => _commentsEnabled = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow downloads', style: TextStyle(color: Colors.black)),
                value: _downloadsEnabled,
                activeColor: const Color(0xFFFF2458),
                onChanged: (v) => setState(() => _downloadsEnabled = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow Duet', style: TextStyle(color: Colors.black)),
                value: _duetEnabled,
                activeColor: const Color(0xFFFF2458),
                onChanged: (v) => setState(() => _duetEnabled = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow Stitch', style: TextStyle(color: Colors.black)),
                value: _stitchEnabled,
                activeColor: const Color(0xFFFF2458),
                onChanged: (v) => setState(() => _stitchEnabled = v),
              ),
            ],
          )),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
            child: SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton.icon(
                onPressed: _uploading ? null : _publishMedia,
                icon: _uploading
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.publish_rounded),
                label: Text(_uploading ? 'PUBLISHING…' : 'POST SHORT'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFF2458),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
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
            _musicPath = null; _musicName = null; _editorStickerPath = null;
            _overlayText.clear(); _sourceDurationMs = 0; _editorPreviewError = null;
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
        child: Stack(fit: StackFit.expand, children: [
          if (_isPhoto && _photoBytes != null)
            Image.memory(_photoBytes!, fit: BoxFit.contain)
          else if (player != null && player.value.isInitialized)
            Center(child: AspectRatio(
              aspectRatio: player.value.aspectRatio,
              child: VideoPlayer(player),
            ))
          else
            Center(child: Text(
              _editorPreviewError ?? 'Loading video preview…',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            )),
          if (!_isPhoto && _editorStickerPath != null)
            Positioned(
              top: 22, right: 18, width: 88, height: 88,
              child: Image.file(File(_editorStickerPath!), fit: BoxFit.contain),
            ),
          if (!_isPhoto && _overlayText.text.trim().isNotEmpty)
            Positioned(
              left: 14, right: 14, bottom: 26,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0x99000000),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Text(_overlayText.text.trim(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ),
            ),
        ])),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: _uploading ? null : _openRealEffects,
        icon: const Icon(Icons.auto_awesome_rounded),
        label: Text(_beautyEnabled ? 'COLOR LOOK: $_selectedFilter' : 'ADD COLOR LOOK'),
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF52366E),
          side: const BorderSide(color: Color(0xFFD7B7F0)),
        ),
      ),
      if (!_isPhoto) ...[
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton.icon(
            onPressed: _uploading ? null : _pickEditorSticker,
            icon: const Icon(Icons.emoji_emotions_outlined, size: 18),
            label: Text(_editorStickerPath == null ? 'ADD STICKER' : 'CHANGE STICKER'),
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white38)),
          )),
          if (_editorStickerPath != null) ...[
            const SizedBox(width: 7),
            IconButton(
              onPressed: _uploading ? null : () => setState(() => _editorStickerPath = null),
              icon: const Icon(Icons.close, color: Colors.white70),
              tooltip: 'Remove sticker',
            ),
          ],
        ]),
        const SizedBox(height: 7),
        TextField(
          controller: _overlayText,
          maxLength: 60,
          onChanged: (_) => setState(() {}),
          style: const TextStyle(color: Color(0xFF2E2140)),
          decoration: InputDecoration(
            labelText: 'Text on video',
            labelStyle: const TextStyle(color: Color(0xFF766A83)),
            hintText: 'Add a short title or caption',
            hintStyle: const TextStyle(color: Color(0xFF988BA5)),
            filled: true, fillColor: const Color(0xFFF4EEF9),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ],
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
          style: const TextStyle(color: Color(0xFF6D607B), fontSize: 11)),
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
        decoration: BoxDecoration(color: const Color(0xFFF6F0FB), borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE5D8EF))),
        child: Row(children: [
          const Icon(Icons.music_note_rounded, color: _gold, size: 22),
          const SizedBox(width: 9),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_musicName ?? 'Add music from Music Studio',
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF2E2140), fontSize: 11, fontWeight: FontWeight.w800)),
            const Text('Choose audio you own or are licensed to use.',
              style: TextStyle(color: Colors.white54, fontSize: 9)),
          ])),
          if (_musicPath != null) ...[
            IconButton(onPressed: () async {
              if (_musicPlayer.playing) { await _musicPlayer.pause(); }
              else { await _musicPlayer.play(); }
              if (mounted) setState(() {});
            }, icon: Icon(_musicPlayer.playing ? Icons.pause_circle : Icons.play_circle,
              color: const Color(0xFF8050C4), size: 27)),
            IconButton(onPressed: _removeMusic,
              icon: const Icon(Icons.close, color: Colors.white70)),
          ],
          TextButton(onPressed: _uploading ? null : _openMusicStudio,
            child: const Text('MUSIC STUDIO')),
          TextButton(onPressed: _uploading ? null : _pickMusic,
            child: const Text('MY FILES')),
        ]),
      ),
      const SizedBox(height: 12),
      TextField(controller: _caption, maxLength: 180,
        style: const TextStyle(color: Color(0xFF2E2140)),
        decoration: InputDecoration(labelText: 'Caption',
          labelStyle: const TextStyle(color: Color(0xFF766A83)),
          hintText: 'Write something about your Short…',
          hintStyle: const TextStyle(color: Color(0xFF988BA5)),
          filled: true, fillColor: const Color(0xFFF4EEF9),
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
      _actionButton(icon: Icons.arrow_forward_rounded,
        label: 'NEXT • POST SETTINGS',
        color: const Color(0xFFFF2458), onTap: _uploading ? null : () async {
          await player?.pause();
          if (mounted) setState(() => _showPublishComposer = true);
        }, height: 54),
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
          const Center(child: ZoonlBrandLoader(color: Color(0xFF8DE7E0)))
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
            Text(widget.profileCollection == 'my' ? 'No videos uploaded yet' : widget.profileCollection == 'saved' ? 'No saved videos yet' : (widget.liveOnly ? 'No LIVE broadcasts right now' : (widget.followingOnly ? 'No Following videos yet' : 'No Shorts yet')),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(widget.profileCollection == 'my' ? 'Your uploaded Shorts will appear here.' : widget.profileCollection == 'saved' ? 'Videos you bookmark will appear in this private collection.' : (widget.liveOnly ? 'Public video broadcasts will appear here while they are live.' : 'Create or discover short videos.'),
              style: const TextStyle(color: Colors.white70, fontSize: 11), textAlign: TextAlign.center),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => unawaited(_loadFeed()),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('REFRESH FEED'),
            ),
          ]))
        else if ((widget.profileCollection != null || widget.creatorUserId != null) && widget.collectionGrid)
          GridView.builder(
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 24),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 9,
              mainAxisSpacing: 10,
              childAspectRatio: .72,
            ),
            itemCount: _feed.length,
            itemBuilder: (context, index) {
              final video = _feed[index];
              return _ShortCollectionGridCard(
                key: ValueKey(video['id']),
                video: video,
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => ShortVideoScreen(
                    profileCollection: widget.profileCollection,
                    creatorUserId: widget.creatorUserId,
                    creatorPublicOnly: widget.creatorPublicOnly,
                    collectionGrid: false,
                    initialVideoIndex: index,
                  ),
                )),
              );
            },
          )
        else
          PageView.builder(
            controller: _feedPager,
            scrollDirection: Axis.vertical,
            allowImplicitScrolling: true,
            itemCount: _feed.length,
            onPageChanged: _onFeedPageChanged,
            itemBuilder: (context, index) {
              final video = _feed[index];
              return _ShortFeedTile(
                key: ValueKey(video['id']),
                video: video,
                active: index == _activeFeedIndex,
                preload: index == _activeFeedIndex || index == _activeFeedIndex + 1,
                canDelete: video['user_id']?.toString() == _userId,
                onLike: () => _toggleLike(video),
                onComments: () => _openComments(video),
                onShare: () => _shareShortVideo(video),
                onSave: () => _toggleShortSave(video),
                onDelete: () => _deleteVideo(video),
                onOpenProfile: () => _openCreatorProfile(video),
                onFollow: () => _toggleCreatorFollow(video),
                onMessage: () => _openCreatorMessage(video),
                onOpenLive: () => _openCreatorLive(video),
                onUseSound: () => _useVideoSound(video),
              );
            },
          ),
        if (widget.followingOnly && _followingLive.isNotEmpty)
          Positioned(
            left: 10, right: 10, top: 7,
            child: SafeArea(bottom: false, child: SizedBox(
              height: 76,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _followingLive.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final item = _followingLive[index];
                  final avatar = item['author_avatar']?.toString() ?? '';
                  return GestureDetector(
                    onTap: () => _openCreatorLive(item),
                    child: SizedBox(width: 62, child: Column(children: [
                      Container(padding: const EdgeInsets.all(2.5),
                        decoration: const BoxDecoration(shape: BoxShape.circle,
                          gradient: LinearGradient(colors: [Color(0xFFFF3D68), Color(0xFFFFA24C), Color(0xFFB65CFF)]),
                          boxShadow: [BoxShadow(color: Color(0x66FF3D68), blurRadius: 8)]),
                        child: CircleAvatar(radius: 22, backgroundColor: const Color(0xFF39264D),
                          backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                          child: avatar.startsWith('http') ? null : const Icon(Icons.person, color: Colors.white70))),
                      const SizedBox(height: 3),
                      Text((item['author_name'] ?? 'LIVE').toString(), maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w800)),
                    ])),
                  );
                },
              ),
            )),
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
      body: _showPublishComposer
          ? _buildPublishComposer()
          : (_showEditor
          ? SafeArea(child: _buildEditor())
          : (_tab == 0 ? _buildStudio() : _buildFeed())),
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
    required this.preload,
    required this.canDelete,
    required this.onLike,
    required this.onComments,
    required this.onShare,
    required this.onSave,
    required this.onDelete,
    required this.onOpenProfile,
    required this.onFollow,
    required this.onMessage,
    required this.onOpenLive,
    required this.onUseSound,
  });
  final Map<String, dynamic> video;
  final bool active;
  final bool preload;
  final bool canDelete;
  final VoidCallback onLike;
  final VoidCallback onComments;
  final VoidCallback onShare;
  final VoidCallback onSave;
  final VoidCallback onDelete;
  final VoidCallback onOpenProfile;
  final VoidCallback onFollow;
  final VoidCallback onMessage;
  final Future<void> Function() onOpenLive;
  final Future<void> Function() onUseSound;

  @override
  State<_ShortFeedTile> createState() => _ShortFeedTileState();
}

class _ShortFeedTileState extends State<_ShortFeedTile> {
  VideoPlayerController? _controller;
  livekit.Room? _livePreviewRoom;
  livekit.RemoteVideoTrack? _livePreviewTrack;
  livekit.RemoteVideoTrack? _livePreviewSecondTrack;
  bool _livePreviewConnecting = false;
  bool _livePreviewFailed = false;
  bool _loading = true;
  bool _failed = false;
  bool _livePulse = true;
  Timer? _pulseTimer;

  bool get _isLiveFeed => widget.video['feed_type'] == 'live';

  bool get _isPhoto {
    if (_isLiveFeed) return false;
    final type = widget.video['media_type']?.toString();
    if (type != null) return type == 'photo';
    final path = widget.video['storage_path']?.toString().toLowerCase() ?? '';
    return path.endsWith('.png') || path.endsWith('.jpg') || path.endsWith('.jpeg') || path.endsWith('.webp');
  }

  @override
  void initState() {
    super.initState();
    ShortVideoScreen.studioAudioSuppressed.addListener(_handleStudioAudioSuppression);
    if (_isLiveFeed) {
      if (widget.active) unawaited(_connectLivePreview());
    } else {
      _initPlayer();
    }
    _pulseTimer = Timer.periodic(const Duration(milliseconds: 650), (_) {
      if (mounted && widget.video['author_is_live'] == true) {
        setState(() => _livePulse = !_livePulse);
      }
    });
  }

  bool _initializing = false;

  void _handleStudioAudioSuppression() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (ShortVideoScreen.studioAudioSuppressed.value || !widget.active) {
      unawaited(controller.setVolume(0));
      unawaited(controller.pause());
    } else {
      unawaited(controller.setVolume(1));
      unawaited(controller.play());
    }
  }

  @override
  void didUpdateWidget(covariant _ShortFeedTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isLiveFeed) {
      if (widget.active && !oldWidget.active) unawaited(_connectLivePreview());
      if (!widget.active && oldWidget.active) unawaited(_disconnectLivePreview());
      return;
    }
    if (!widget.preload) {
      final previous = _controller;
      _controller = null;
      if (previous != null) unawaited(previous.dispose());
      if (mounted) setState(() { _loading = true; _failed = false; });
      return;
    }
    if (widget.preload && !oldWidget.preload) {
      unawaited(_initPlayer());
      return;
    }
    if (widget.active != oldWidget.active) unawaited(_syncPlayback());
  }

  Future<void> _syncPlayback() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      if (widget.active && !ShortVideoScreen.studioAudioSuppressed.value) {
        await controller.setVolume(1);
        await controller.play();
      } else {
        await controller.setVolume(0);
        await controller.pause();
      }
    } catch (_) {}
  }

  Future<void> _enterLive() async {
    final controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      try { await controller.setVolume(0); await controller.pause(); } catch (_) {}
    }
    if (_isLiveFeed) await _disconnectLivePreview();
    try { await widget.onOpenLive(); } finally {
      if (!mounted) return;
      if (_isLiveFeed && widget.active) unawaited(_connectLivePreview());
      else if (widget.active) unawaited(_syncPlayback());
    }
  }

  void _onLivePreviewChanged() {
    final room = _livePreviewRoom;
    if (room == null) return;
    for (final participant in room.remoteParticipants.values) {
      for (final publication in participant.videoTrackPublications) {
        if (!publication.subscribed) unawaited(publication.subscribe());
      }
      for (final publication in participant.audioTrackPublications) {
        if (!publication.subscribed) unawaited(publication.subscribe());
      }
    }
    final nextTracks = <livekit.RemoteVideoTrack>[];
    for (final participant in room.remoteParticipants.values) {
      for (final publication in participant.videoTrackPublications) {
        final track = publication.track;
        if (publication.subscribed && track != null) {
          nextTracks.add(track);
          if (nextTracks.length == 2) break;
        }
      }
      if (nextTracks.length == 2) break;
    }
    final first = nextTracks.isNotEmpty ? nextTracks.first : null;
    final second = nextTracks.length > 1 ? nextTracks[1] : null;
    if (mounted && (!identical(first, _livePreviewTrack) ||
        !identical(second, _livePreviewSecondTrack))) {
      setState(() {
        _livePreviewTrack = first;
        _livePreviewSecondTrack = second;
      });
    }
  }

  Future<void> _connectLivePreview() async {
    if (!widget.active || _livePreviewRoom != null || _livePreviewConnecting || !mounted) return;
    final roomId = widget.video['author_live_room_id']?.toString() ?? '';
    if (roomId.isEmpty) {
      if (mounted) setState(() => _livePreviewFailed = true);
      return;
    }
    _livePreviewConnecting = true;
    try {
      final response = await Backend.client.functions.invoke(
        'livekit-token', body: <String, dynamic>{'room_id': roomId});
      final data = Map<String, dynamic>.from(response.data as Map);
      if (!mounted || !widget.active) return;
      final room = livekit.Room();
      _livePreviewRoom = room;
      room.addListener(_onLivePreviewChanged);
      await room.connect(data['url'] as String, data['token'] as String,
        roomOptions: const livekit.RoomOptions(adaptiveStream: true, dynacast: true));
      _onLivePreviewChanged();
      if (mounted) setState(() { _livePreviewFailed = false; _loading = false; });
    } catch (error) {
      debugPrint('ZOONL_LIVE_PREVIEW: $error');
      await _disconnectLivePreview();
      if (mounted) setState(() { _livePreviewFailed = true; _loading = false; });
    } finally {
      _livePreviewConnecting = false;
    }
  }

  Future<void> _disconnectLivePreview() async {
    final room = _livePreviewRoom;
    _livePreviewRoom = null;
    _livePreviewTrack = null;
    _livePreviewSecondTrack = null;
    if (room != null) {
      room.removeListener(_onLivePreviewChanged);
      try { await room.disconnect(); } catch (_) {}
      room.dispose();
    }
  }

  Future<void> _initPlayer() async {
    if (_isPhoto) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (!widget.preload || _initializing || _controller != null) return;
    _initializing = true;
    VideoPlayerController? controller;
    try {
      final uri = Uri.tryParse(widget.video['video_url']?.toString() ?? '');
      if (uri == null || !uri.hasScheme) throw StateError('Short video URL is invalid.');
      controller = VideoPlayerController.networkUrl(uri);
      _controller = controller;
      await controller.initialize();
      if (!mounted || !widget.preload || !identical(_controller, controller)) {
        await controller.dispose();
        return;
      }
      await controller.setLooping(true);
      await controller.setVolume(widget.active && !ShortVideoScreen.studioAudioSuppressed.value ? 1.0 : 0.0);
      await controller.seekTo(Duration.zero);
      if (widget.active && !ShortVideoScreen.studioAudioSuppressed.value) {
        await controller.play();
      } else {
        await controller.pause();
      }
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
    ShortVideoScreen.studioAudioSuppressed.removeListener(_handleStudioAudioSuppression);
    _pulseTimer?.cancel();
    _controller?.dispose();
    unawaited(_disconnectLivePreview());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.video['video_url']?.toString() ?? '';
    final liked = widget.video['liked_by_me'] == true;
    final count = (widget.video['likes_count'] as num?)?.toInt() ?? 0;
  final commentCount = (widget.video['comments_count'] as num?)?.toInt() ?? 0;
  final saveCount = (widget.video['saves_count'] as num?)?.toInt() ?? 0;
  final shareCount = (widget.video['shares_count'] as num?)?.toInt() ?? 0;
  final saved = widget.video['saved_by_me'] == true;
    final avatar = widget.video['author_avatar']?.toString() ?? '';
    final authorIsLive = widget.video['author_is_live'] == true;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(color: Color(0xFF090812)),
      child: Stack(fit: StackFit.expand, children: [
        if (_isLiveFeed)
          GestureDetector(
            onTap: _enterLive,
            child: _livePreviewTrack != null
                ? (_livePreviewSecondTrack != null
                    ? Row(
                        children: [
                          Expanded(child: livekit.VideoTrackRenderer(
                            _livePreviewTrack!, fit: livekit.VideoViewFit.cover)),
                          const SizedBox(width: 2),
                          Expanded(child: livekit.VideoTrackRenderer(
                            _livePreviewSecondTrack!, fit: livekit.VideoViewFit.cover)),
                        ],
                      )
                    : livekit.VideoTrackRenderer(_livePreviewTrack!, fit: livekit.VideoViewFit.cover))
                : ColoredBox(
                    color: const Color(0xFF171323),
                    child: Stack(fit: StackFit.expand, children: [
                      if (avatar.startsWith('http')) Image.network(avatar, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                      if (_livePreviewConnecting || (!_livePreviewFailed && _livePreviewTrack == null))
                        const Center(child: ZoonlBrandLoader(color: Color(0xFFFFD58A))),
                      if (_livePreviewFailed)
                        const Center(child: Icon(Icons.wifi_off_rounded, color: Colors.white70, size: 42)),
                    ]),
                  ),
          )
        else if (_isPhoto)
          Image.network(url, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image, color: Colors.white54, size: 42)))
        else if (_failed)
          const Center(child: Icon(Icons.error_outline, color: Colors.white54, size: 42))
        else if (_loading)
          const Center(child: ZoonlBrandLoader(color: Color(0xFFFFD58A)))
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
        if (_isLiveFeed)
          Positioned(left: 14, top: 54, child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: const Color(0xFFE9234F), borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white, width: 1)),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.circle, color: Colors.white, size: 7), SizedBox(width: 5),
              Text('LIVE NOW', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
            ]),
          )),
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
                    onTap: _enterLive,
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
            if ((widget.video['sound_track_url']?.toString() ?? '').isNotEmpty) ...[
              const SizedBox(height: 6),
              GestureDetector(
                onTap: widget.onUseSound,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xAA21172E),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xCCFFFFFF), width: .8),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.music_note_rounded, color: Colors.white, size: 14),
                    const SizedBox(width: 5),
                    Flexible(child: Text('Use sound • ${widget.video['sound_track_title'] ?? 'Original audio'}',
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800))),
                  ]),
                ),
              ),
            ],
            const SizedBox(height: 5),
            if (_isLiveFeed)
              Text('${(widget.video['viewer_count'] as num?)?.toInt() ?? 0} watching now',
                style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w700))
            else ...[
              Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.visibility_rounded, color: Colors.white, size: 13),
                const SizedBox(width: 4),
                Text('${(widget.video['views_count'] as num?)?.toInt() ?? 0} views',
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
              ]),
              if (widget.video['author_is_me'] == true &&
                  widget.video['viewer_preview'] is List &&
                  (widget.video['viewer_preview'] as List).isNotEmpty) ...[
                const SizedBox(height: 5),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final person in (widget.video['viewer_preview'] as List).take(5))
                    Padding(
                      padding: const EdgeInsets.only(right: 3),
                      child: CircleAvatar(
                        radius: 10,
                        backgroundColor: const Color(0xFF6B5685),
                        backgroundImage: (person['avatar_url']?.toString().startsWith('http') ?? false)
                            ? NetworkImage(person['avatar_url'].toString()) : null,
                        child: (person['avatar_url']?.toString().startsWith('http') ?? false)
                            ? null : const Icon(Icons.person, size: 10, color: Colors.white),
                      ),
                    ),
                ]),
              ],
            ],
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
              onTap: _enterLive,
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
          if (!_isLiveFeed) ...[
            const SizedBox(height: 17),
            InkWell(
              onTap: widget.onLike,
              borderRadius: BorderRadius.circular(30),
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: Icon(
                  liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  color: liked ? const Color(0xFFFF234F) : Colors.white,
                  size: 34,
                  shadows: const [
                    Shadow(color: Color(0xAAFFFFFF), blurRadius: 7),
                    Shadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(0, 1)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text('$count', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
            const SizedBox(height: 18),
            InkWell(
              onTap: widget.onComments,
              borderRadius: BorderRadius.circular(15),
              child: Container(
                width: 43,
                height: 39,
                decoration: BoxDecoration(
                  color: const Color(0x1FFFFFFF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xCCFFFFFF), width: 1.15),
                  boxShadow: const [
                    BoxShadow(color: Color(0x448B9BCB), blurRadius: 9, offset: Offset(0, 3)),
                  ],
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    const Icon(Icons.chat_bubble_outline_rounded, color: Colors.white, size: 25),
                    Positioned(
                      top: 15,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (int i = 0; i < 3; i++)
                            Container(
                              width: 2.7,
                              height: 2.7,
                              margin: const EdgeInsets.symmetric(horizontal: 1.1),
                              decoration: const BoxDecoration(color: Color(0xFFF4F0FF), shape: BoxShape.circle),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text('$commentCount', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
            const SizedBox(height: 13),
            InkWell(
              onTap: widget.onShare,
              borderRadius: BorderRadius.circular(15),
              child: Container(
                width: 43, height: 39,
                decoration: BoxDecoration(
                  color: const Color(0x1FFFFFFF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xCCFFFFFF), width: 1.15),
                  boxShadow: const [BoxShadow(color: Color(0x448B9BCB), blurRadius: 9, offset: Offset(0, 3))],
                ),
                child: const Icon(Icons.reply_rounded, color: Colors.white, size: 26),
              ),
            ),
            const SizedBox(height: 4),
            Text('$shareCount', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            InkWell(
              onTap: widget.onSave,
              borderRadius: BorderRadius.circular(15),
              child: Container(
                width: 43, height: 39,
                decoration: BoxDecoration(
                  color: saved ? const Color(0xAA8C63D7) : const Color(0x1FFFFFFF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: saved ? const Color(0xFFFFD58A) : const Color(0xCCFFFFFF), width: 1.15),
                ),
                child: Icon(saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                  color: saved ? const Color(0xFFFFD58A) : Colors.white, size: 23),
              ),
            ),
            const SizedBox(height: 4),
            Text('$saveCount', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
          ],
          const SizedBox(height: 15),
          InkWell(onTap: widget.onMessage, borderRadius: BorderRadius.circular(30),
            child: const CircleAvatar(radius: 23, backgroundColor: Color(0xAA21152F),
              child: Icon(Icons.send_rounded, color: Colors.white, size: 20))),
        ])),
        if (!_isPhoto && _controller?.value.isPlaying == false && !_loading && !_failed)
          const Center(child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 56)),
      ]),
    );
  }
}


class _ShortCollectionGridCard extends StatefulWidget {
  const _ShortCollectionGridCard({
    super.key,
    required this.video,
    required this.onTap,
  });

  final Map<String, dynamic> video;
  final VoidCallback onTap;

  @override
  State<_ShortCollectionGridCard> createState() => _ShortCollectionGridCardState();
}

class _ShortCollectionGridCardState extends State<_ShortCollectionGridCard> {
  VideoPlayerController? _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    final url = (widget.video['video_url'] ?? '').toString();
    if (url.startsWith('http')) {
      final controller = VideoPlayerController.networkUrl(Uri.parse(url));
      _controller = controller;
      controller.initialize().then((_) async {
        if (!mounted) return;
        await controller.setVolume(0);
        await controller.setLooping(false);
        await controller.seekTo(const Duration(milliseconds: 300));
        await controller.pause();
        if (mounted) setState(() => _ready = true);
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final caption = (widget.video['caption'] ?? 'ZOONL Short Video').toString();
    final views = (widget.video['views_count'] as num?)?.toInt() ?? 0;
    return InkWell(
      onTap: widget.onTap,
      borderRadius: BorderRadius.circular(14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(
              color: const Color(0xFF30233F),
              child: _ready && _controller != null
                  ? FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: _controller!.value.size.width,
                        height: _controller!.value.size.height,
                        child: VideoPlayer(_controller!),
                      ),
                    )
                  : const Center(
                      child: Icon(Icons.play_circle_outline_rounded,
                          color: Colors.white70, size: 42),
                    ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xCC100B19)],
                ),
              ),
            ),
            Positioned(
              left: 9,
              right: 9,
              bottom: 9,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    caption,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.play_arrow_rounded,
                          color: Colors.white, size: 14),
                      Text(
                        '$views',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 10),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
