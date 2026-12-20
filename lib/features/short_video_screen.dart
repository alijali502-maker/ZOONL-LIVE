
import 'dart:async';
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
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import '../core/backend.dart';
import '../camera_studio/zoonl_beauty_engine.dart';
import '../camera_studio/zoonl_beauty_track_processor.dart';
import '../public_user_profile_screen.dart';
import '../private_inbox_screen.dart';
import 'live_screen.dart';

class ShortVideoScreen extends StatefulWidget {
  // Shared across feed routes so the underlying For You player is muted while
  // a separate Create/Record route is open.
  static final ValueNotifier<bool> studioAudioSuppressed = ValueNotifier<bool>(false);

  const ShortVideoScreen({super.key, this.followingOnly = false, this.liveOnly = false, this.onExitFullScreen, this.startInStudio = false});
  final bool followingOnly;
  final bool liveOnly;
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
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    if (widget.startInStudio) {
      _tab = 0;
      ShortVideoScreen.studioAudioSuppressed.value = true;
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
    if (widget.startInStudio) {
      ShortVideoScreen.studioAudioSuppressed.value = false;
    }
    _caption.dispose();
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
    if (!_cameraPreviewReady || _beautyProcessor == null) {
      _message('Start the camera with Tencent Beauty active before opening effects.');
      return;
    }
    if (_recording) return;

    // Official Tencent Xmagic effectName values from the S1-07 parameter table.
    // Every slider below is sent to the same XmagicApi instance that processes
    // the LiveKit camera frames.
    final groups = <Map<String, Object>>[
      {
        'title': 'Skin',
        'items': <Map<String, Object>>[
          {'label':'Brighten','name':'beauty.lutFoundationAlpha','min':0.0,'max':100.0},
          {'label':'Smooth skin','name':'smooth.smooth','min':0.0,'max':100.0},
          {'label':'Texture smooth','name':'smooth.smooth2','min':0.0,'max':100.0},
          {'label':'Realistic smooth','name':'smooth.smooth3','min':0.0,'max':100.0},
          {'label':'Classic smooth','name':'smooth.smooth4','min':0.0,'max':100.0},
          {'label':'Soft focus','name':'smooth.smooth5','min':0.0,'max':100.0},
          {'label':'AI skin retouch','name':'beauty.skinRetouchAI','min':0.0,'max':100.0},
          {'label':'Skin highlight','name':'beauty.skinHighlight','min':0.0,'max':100.0},
          {'label':'Rosy skin','name':'smooth.rosy','min':0.0,'max':100.0},
        ],
      },
      {
        'title': 'Image',
        'items': <Map<String, Object>>[
          {'label':'Contrast','name':'beauty.imageContrastAlpha','min':-100.0,'max':100.0},
          {'label':'Saturation','name':'smooth.saturation','min':-100.0,'max':100.0},
          {'label':'Sharpness','name':'beauty.lutClearAlpha','min':0.0,'max':100.0},
          {'label':'Sharpen','name':'smooth.sharpen','min':0.0,'max':100.0},
          {'label':'Brightness','name':'beauty.imageBrightness','min':-100.0,'max':100.0},
          {'label':'Denoise','name':'postEffect.denoise','min':0.0,'max':100.0},
          {'label':'Warmth','name':'beauty.imageWarmth','min':-100.0,'max':100.0},
          {'label':'Tint','name':'beauty.imageTint','min':-100.0,'max':100.0},
        ],
      },
      {
        'title': 'Eyes',
        'items': <Map<String, Object>>[
          {'label':'Big eyes','name':'basicV7.enlargeEye','min':0.0,'max':100.0},
          {'label':'Bright eyes','name':'beauty.eyeLighten','min':0.0,'max':100.0},
          {'label':'Eye distance','name':'basicV7.eyeDistance','min':-100.0,'max':100.0},
          {'label':'Eye corners','name':'basicV7.eyeAngle','min':-100.0,'max':100.0},
          {'label':'Eye width','name':'basicV7.eyeWidth','min':-100.0,'max':100.0},
          {'label':'Eye height','name':'basicV7.eyeHeight','min':-100.0,'max':100.0},
          {'label':'Eye position','name':'basicV7.eyePosition','min':-100.0,'max':100.0},
          {'label':'Outer eye corner','name':'basicV7.eyeOutCorner','min':-100.0,'max':100.0},
          {'label':'Eye bags','name':'beauty.removeEyeBags','min':0.0,'max':100.0},
          {'label':'Eyebrow angle','name':'basicV7.eyebrowAngle','min':-100.0,'max':100.0},
          {'label':'Eyebrow distance','name':'basicV7.eyebrowDistance','min':-100.0,'max':100.0},
          {'label':'Eyebrow height','name':'basicV7.eyebrowHeight','min':-100.0,'max':100.0},
          {'label':'Eyebrow length','name':'basicV7.eyebrowLength','min':-100.0,'max':100.0},
          {'label':'Eyebrow thickness','name':'basicV7.eyebrowThickness','min':-100.0,'max':100.0},
          {'label':'Eyebrow ridge','name':'basicV7.eyebrowRidge','min':-100.0,'max':100.0},
        ],
      },
      {
        'title': 'Face',
        'items': <Map<String, Object>>[
          {'label':'Face width','name':'basicV7.thinFace','min':0.0,'max':100.0},
          {'label':'Natural face','name':'basicV7.natureFace','min':0.0,'max':100.0},
          {'label':'V face','name':'basicV7.vFace','min':0.0,'max':100.0},
          {'label':'Jaw line','name':'basicV7.faceJaw','min':0.0,'max':100.0},
          {'label':'Face length','name':'basicV7.shortFace','min':0.0,'max':100.0},
          {'label':'Face shape','name':'liquefaction.basic3','min':0.0,'max':100.0},
          {'label':'Chin','name':'basicV7.chin','min':-100.0,'max':100.0},
          {'label':'Forehead','name':'basicV7.forehead','min':-100.0,'max':100.0},
          {'label':'Forehead 2','name':'basicV7.forehead2','min':-100.0,'max':100.0},
          {'label':'Nose size','name':'basicV7.thinNose','min':0.0,'max':100.0},
          {'label':'Nose wings','name':'basicV7.noseWing','min':-100.0,'max':100.0},
          {'label':'Nose position','name':'basicV7.noseHeight','min':-100.0,'max':100.0},
          {'label':'Nose bridge','name':'basicV7.noseBridgeWidth','min':-100.0,'max':100.0},
          {'label':'Nasion','name':'basicV7.nasion','min':-100.0,'max':100.0},
          {'label':'White teeth','name':'beauty.toothWhiten','min':0.0,'max':100.0},
          {'label':'Lip shape','name':'basicV7.mouthSize','min':-100.0,'max':100.0},
          {'label':'Lip height','name':'basicV7.mouthHeight','min':-100.0,'max':100.0},
          {'label':'Lip width','name':'basicV7.mouthWidth','min':-100.0,'max':100.0},
          {'label':'Lip position','name':'basicV7.mouthPosition','min':-100.0,'max':100.0},
          {'label':'Smile','name':'basicV7.smileFace','min':-100.0,'max':100.0},
          {'label':'Wrinkle softening','name':'beauty.removeWrinkle','min':0.0,'max':100.0},
          {'label':'Smile line softening','name':'beauty.removeLawLine','min':0.0,'max':100.0},
          {'label':'Cheekbone','name':'basicV7.cheekboneThin','min':0.0,'max':100.0},
        ],
      },
      {
        'title': 'Makeup',
        'items': <Map<String, Object>>[
          {'label':'Lipstick','name':'beauty.faceFeatureLipsLut','min':0.0,'max':100.0,'material':'lips_fuguhong'},
          {'label':'Blush','name':'beauty.faceFeatureRedCheek','min':0.0,'max':100.0,'material':'saihong_jianyue'},
          {'label':'Contour','name':'beauty.faceFeatureSoftlight','min':0.0,'max':100.0,'material':'liti_ziran'},
          {'label':'Eyeshadow','name':'beauty.faceFeatureEyesMakeup.eyeShadow','min':0.0,'max':100.0,'material':'eyes_makeup_eye_shadow_0'},
          {'label':'Eyeliner','name':'beauty.faceFeatureEyesMakeup.eyeLiner','min':0.0,'max':100.0,'material':'eyes_makeup_eye_liner_0'},
          {'label':'Eyelashes','name':'beauty.faceFeatureEyesMakeup.eyelash','min':0.0,'max':100.0,'material':'eyes_makeup_eyelash_0'},
          {'label':'Eyebrows','name':'beauty.faceFeatureEyesMakeup.eyebrow','min':0.0,'max':100.0,'material':'eyes_makeup_eyebrow_0'},
          {'label':'Eyeball','name':'beauty.faceFeatureEyesMakeup.eyeball','min':0.0,'max':100.0,'material':'eyes_makeup_eyeball_0'},
          {'label':'Eyelids','name':'beauty.faceFeatureEyesMakeup.eyelids','min':0.0,'max':100.0,'material':'eyes_makeup_eyelids_kaishan'},
          {'label':'Eye sequins','name':'beauty.faceFeatureEyesMakeup.eyeSequins','min':0.0,'max':100.0,'material':'eyes_makeup_eye_sequins_0'},
        ],
      },
      {'title': 'Filters', 'items': <Map<String, Object>>[]},
    ];

    var selectedFilterId = _beautyEnabled ? _shortBeautySettings.filterId : 'natural';
    final values = <String, double>{};
    for (final group in groups) {
      for (final item in group['items'] as List<Map<String, Object>>) {
        values[item['name'] as String] = 0;
      }
    }
    final processor = _beautyProcessor!;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF21172E),
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .88),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, updateSheet) => DefaultTabController(
          length: groups.length,
          child: SafeArea(
            child: SizedBox(
              height: MediaQuery.of(sheetContext).size.height * .82,
              child: Column(
                children: [
                  const SizedBox(height: 14),
                  const Text('TENCENT XMAGIC BEAUTY STUDIO',
                    style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900, letterSpacing: .6)),
                  const SizedBox(height: 4),
                  const Text('Live S1-07 controls connected to the camera',
                    style: TextStyle(color: Colors.white60, fontSize: 10)),
                  const SizedBox(height: 12),
                  TabBar(
                    isScrollable: true,
                    indicatorColor: const Color(0xFFFFD58A),
                    labelColor: const Color(0xFFFFD58A),
                    unselectedLabelColor: Colors.white60,
                    tabs: groups.map((group) => Tab(text: group['title'] as String)).toList(),
                  ),
                  Expanded(
                    child: TabBarView(
                      children: groups.map((group) {
                        if (group['title'] == 'Filters') {
                          return GridView.builder(
                            padding: const EdgeInsets.all(14),
                            itemCount: _tencentFilters.length + 1,
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 10,
                              childAspectRatio: 1,
                            ),
                            itemBuilder: (context, index) {
                              final original = index == 0;
                              final filter = original ? null : _tencentFilters[index - 1];
                              final id = filter?['id'] ?? 'natural';
                              final name = filter?['name'] ?? 'Original';
                              final selected = selectedFilterId == id;
                              return InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () {
                                  final next = original
                                      ? const ZoonlBeautySettings()
                                      : _shortBeautySettings.copyWith(filterId: id, filterIntensity: 1);
                                  updateSheet(() => selectedFilterId = id);
                                  unawaited(_previewShortBeautySettings(next));
                                },
                                child: Container(
                                  alignment: Alignment.bottomLeft,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(16),
                                    gradient: LinearGradient(
                                      colors: original
                                          ? const [Color(0xFF48404F), Color(0xFF17131F)]
                                          : const [Color(0xFF7654C8), Color(0xFF2D9FAE)],
                                    ),
                                    border: Border.all(
                                      color: selected ? const Color(0xFFFFD58A) : Colors.white24,
                                      width: selected ? 2 : 1,
                                    ),
                                  ),
                                  child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                                ),
                              );
                            },
                          );
                        }
                        final items = group['items'] as List<Map<String, Object>>;
                        return ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final item = items[index];
                            final name = item['name'] as String;
                            final min = item['min'] as double;
                            final max = item['max'] as double;
                            final value = values[name] ?? 0;
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(children: [
                                    Expanded(child: Text(item['label'] as String,
                                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600))),
                                    Text(value.round().toString(),
                                      style: const TextStyle(color: Color(0xFFFFD58A), fontSize: 11, fontWeight: FontWeight.w800)),
                                  ]),
                                  Slider(
                                    value: value.clamp(min, max).toDouble(),
                                    min: min,
                                    max: max,
                                    activeColor: const Color(0xFFCE9BFF),
                                    inactiveColor: Colors.white12,
                                    onChanged: (next) {
                                      updateSheet(() => values[name] = next);
                                      final material = item['material'] as String?;
                                      unawaited(processor.applyTencentEffect(
                                        effectName: name,
                                        effectValue: next.round(),
                                        materialHint: material,
                                      ));
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      }).toList(),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Row(children: [
                      Expanded(child: OutlinedButton(
                        onPressed: () {
                          for (final group in groups) {
                            for (final item in group['items'] as List<Map<String, Object>>) {
                              final name = item['name'] as String;
                              values[name] = 0;
                              unawaited(processor.applyTencentEffect(effectName: name, effectValue: 0));
                            }
                          }
                          updateSheet(() {});
                        },
                        child: const Text('RESET ALL'),
                      )),
                      const SizedBox(width: 10),
                      Expanded(child: FilledButton(
                        onPressed: () => Navigator.pop(sheetContext),
                        child: const Text('DONE'),
                      )),
                    ]),
                  ),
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

  Future<void> _openEditor() async {
    await _editorPlayer?.dispose();
    _editorPlayer = null;
    if (!_isPhoto && _mediaPath != null) {
      final player = VideoPlayerController.file(File(_mediaPath!));
      await player.initialize();
      if (player.value.duration.inMilliseconds < 1000) {
        await player.dispose();
        _message('A Short must be at least one second long.');
        return;
      }
      await player.setLooping(true);
      _trimStart = 0;
      _trimEnd = player.value.duration.inMilliseconds / 1000.0;
      _speed = 1;
      await player.setPlaybackSpeed(1);
      _editorPlayer = player;
      await player.play();
    }
    if (mounted) setState(() => _showEditor = true);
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
      });
      await _musicPlayer.play();
    } catch (error) {
      _message('Music could not be selected: $error');
    }
  }

  Future<void> _removeMusic() async {
    await _musicPlayer.stop();
    if (mounted) setState(() {
      _musicPath = null;
      _musicName = null;
    });
  }

  Future<String> _exportVideoForPublish(String inputPath) async {
    final sourceDuration = _editorPlayer?.value.duration.inMilliseconds ?? 0;
    final effectiveEnd = sourceDuration > 0
        ? math.min(_trimEnd, sourceDuration / 1000.0)
        : _trimEnd;
    final duration = effectiveEnd - _trimStart;
    if (duration < 1) throw StateError('Select at least one second of video.');
    final outputSeconds = duration / _speed;
    if (outputSeconds > 60.0) {
      throw StateError('At this speed, the edited Short would exceed the 60-second limit. Shorten the selected clip.');
    }
    final source = File(inputPath);
    if (!await source.exists() || await source.length() < 1024) {
      throw StateError('The recorded video file is missing or incomplete.');
    }
    _preparedDurationSeconds = outputSeconds.round().clamp(1, 60).toInt();
    // The native_video_editor export shader currently implements these six
    // controls. Keep face retouch and unsupported spatial effects out of its
    // request instead of sending keys that its strict validator rejects.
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

    final isFullLength = _trimStart <= 0.01 &&
        sourceDuration > 0 &&
        effectiveEnd >= sourceDuration / 1000.0 - 0.08;
    final inputExtension = inputPath.split('.').last.toLowerCase();
    const storageVideoExtensions = <String>{'mp4', 'm4v', 'mov', 'webm'};
    if (isFullLength && _speed == 1 && _musicPath == null &&
        beautyParameters.isEmpty &&
        storageVideoExtensions.contains(inputExtension)) {
      return inputPath;
    }

    final directory = await getTemporaryDirectory();
    final outputPath = '${directory.path}/zoonl_short_edit_${DateTime.now().microsecondsSinceEpoch}.mp4';
    if (mounted) setState(() { _exportProgress = 0; _uploading = true; });
    final editedPath = await NativeVideoEditor.processVideo(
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
    _recordedWithBeauty = beautyParameters.isNotEmpty;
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
    if (_uploading) return;
    setState(() { _uploading = true; _exportProgress = 0; });
    String? storagePath;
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
      final storage = _db.storage.from('zoonl-shorts');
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
      uploadStage = 'saving Short details';
      final duration = uploadIsPhoto ? 1 : _preparedDurationSeconds.clamp(1, 60).toInt();
      final savedShort = await _db.from('short_videos').insert(<String, dynamic>{
        'user_id': userId,
        'storage_path': storagePath,
        'video_url': url,
        'caption': _caption.text.trim(),
        'filter_name': _isPhoto
            ? 'Photo • $_selectedFilter'
            : (_recordedWithBeauty ? _selectedFilter : (_musicPath != null ? 'Original + Music' : 'Original')),
        'duration_seconds': duration,
        'media_type': uploadIsPhoto ? 'photo' : 'video',
        'is_public': true,
        'likes_count': 0,
        'is_filter_baked': _isPhoto || _recordedWithBeauty,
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
        _mediaPath = null;
        _photoBytes = null;
        _recordWatch = null;
        _recordedWithBeauty = false;
        _musicPath = null;
        _musicName = null;
        _preparedDurationSeconds = 0;
        _recordSeconds = 0;
        _tab = 1;
      });
      await _loadFeed();
      _message('Your Short is published.');
    } catch (error) {
      if (storagePath != null) {
        try { await _db.storage.from('zoonl-shorts').remove(<String>[storagePath]); } catch (_) {}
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
      if (!widget.liveOnly && (!widget.followingOnly || followedIds.isNotEmpty)) {
        var query = _db.from('short_videos')
            .select('id,user_id,storage_path,video_url,caption,filter_name,duration_seconds,media_type,likes_count,created_at,is_filter_baked')
            .eq('is_public', true);
        if (widget.followingOnly) query = query.inFilter('user_id', followedIds);
        final rows = await query.order('created_at', ascending: false).limit(80);
        videos = List<Map<String, dynamic>>.from(rows);
      }
      // Enforce Following membership again on the client. This prevents any
      // unrelated public Short from leaking into the Following tab if a
      // backend query/policy ever returns a broader result set.
      if (widget.followingOnly) {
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
      final followingSet = <String>{};
      if (current != null) {
        if (videos.isNotEmpty) {
          final likes = await _db.from('short_video_likes').select('video_id').eq('user_id', current);
          for (final like in likes) { likedIds.add(like['video_id'].toString()); }
        }
        if (ids.isNotEmpty) {
          final follows = await _db.from('user_follows').select('following_id')
              .eq('follower_id', current).inFilter('following_id', ids);
          for (final follow in follows) { followingSet.add(follow['following_id'].toString()); }
        }
      }
      final heartbeatCutoff = DateTime.now().toUtc()
          .subtract(const Duration(seconds: 90)).toIso8601String();
      final sessionRows = await _db.from('room_live_sessions')
          .select('room_id').eq('session_status', 'live')
          .gte('last_heartbeat_at', heartbeatCutoff);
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
      if (mounted) setState(() {
        _feed = mergedFeed;
        _followingLive = followingLive;
        _activeFeedIndex = 0;
      });
      if (_feedPager.hasClients) _feedPager.jumpToPage(0);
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
        await _db.storage.from('zoonl-shorts').remove(<String>[storagePath]);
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
                      icon: const Icon(Icons.close, color: Colors.white70)),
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
    final selectedId = _beautyEnabled ? _shortBeautySettings.filterId : 'natural';
    final quickLooks = _tencentFilters.take(7).toList();
    return SizedBox(
      height: 86,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        children: [
          for (final look in quickLooks)
            GestureDetector(
              onTap: (_recording || _countingDown || !_cameraPreviewReady)
                  ? null : () => unawaited(_selectStudioFilter(look['id'] ?? '')),
              child: SizedBox(
                width: 66,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: const [Color(0xFF6F54C9), Color(0xFF2D9FAE)],
                        ),
                        border: Border.all(
                          color: selectedId == (look['id'] ?? '') ? const Color(0xFFFFD58A) : Colors.white54,
                          width: selectedId == (look['id'] ?? '') ? 3 : 1,
                        ),
                        boxShadow: selectedId == (look['id'] ?? '')
                            ? const [BoxShadow(color: Color(0x88B98AFF), blurRadius: 10)]
                            : const [],
                      ),
                      child: Icon(
                        Icons.auto_awesome_rounded,
                        color: Colors.white,
                        size: 23,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(look['name'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
            ),
          GestureDetector(
            onTap: (_recording || _countingDown) ? null : _openRealEffects,
            child: const SizedBox(
              width: 66,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                CircleAvatar(radius: 27, backgroundColor: Color(0xFF7658D6),
                  child: Icon(Icons.more_horiz_rounded, color: Colors.white, size: 28)),
                SizedBox(height: 4),
                Text('More', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900)),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStudio() {
    return LayoutBuilder(builder: (context, constraints) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xFF090812)),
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
                _buildQuickFilterRail(),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    onPressed: (_recording || _countingDown) ? null : _pickVideo,
                    icon: const Icon(Icons.video_library_rounded, size: 18),
                    label: const Text('VIDEO'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38)),
                  )),
                  const SizedBox(width: 7),
                  Expanded(child: OutlinedButton.icon(
                    onPressed: (_recording || _countingDown) ? null : _pickPhoto,
                    icon: const Icon(Icons.photo_library_rounded, size: 18),
                    label: const Text('GALLERY'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38)),
                  )),
                ]),
                const SizedBox(height: 7),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    onPressed: !_cameraPreviewReady || _recording || _countingDown
                        ? null : _capturePhotoWithEffects,
                    icon: const Icon(Icons.camera_alt_rounded, size: 18),
                    label: const Text('SNAP PHOTO'),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38)),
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
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: _uploading ? null : _openRealEffects,
        icon: const Icon(Icons.auto_awesome_rounded),
        label: Text(_beautyEnabled ? 'COLOR LOOK: $_selectedFilter' : 'ADD COLOR LOOK'),
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: _gold),
        ),
      ),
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
            Text(widget.liveOnly ? 'No LIVE broadcasts right now' : (widget.followingOnly ? 'No Following videos yet' : 'No Shorts yet'),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(widget.liveOnly ? 'Public video broadcasts will appear here while they are live.' : 'Create or discover short videos.',
              style: const TextStyle(color: Colors.white70, fontSize: 11), textAlign: TextAlign.center),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => unawaited(_loadFeed()),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('REFRESH FEED'),
            ),
          ]))
        else
          PageView.builder(
            controller: _feedPager,
            scrollDirection: Axis.vertical,
            allowImplicitScrolling: true,
            itemCount: _feed.length,
            onPageChanged: (index) => setState(() => _activeFeedIndex = index),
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
    required this.preload,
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
  final bool preload;
  final bool canDelete;
  final VoidCallback onLike;
  final VoidCallback onComments;
  final VoidCallback onShare;
  final VoidCallback onDelete;
  final VoidCallback onOpenProfile;
  final VoidCallback onFollow;
  final VoidCallback onMessage;
  final Future<void> Function() onOpenLive;

  @override
  State<_ShortFeedTile> createState() => _ShortFeedTileState();
}

class _ShortFeedTileState extends State<_ShortFeedTile> {
  VideoPlayerController? _controller;
  livekit.Room? _livePreviewRoom;
  livekit.RemoteVideoTrack? _livePreviewTrack;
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
    livekit.RemoteVideoTrack? nextTrack;
    for (final participant in room.remoteParticipants.values) {
      for (final publication in participant.videoTrackPublications) {
        final track = publication.track;
        if (publication.subscribed && track != null) {
          nextTrack = track;
          break;
        }
      }
      if (nextTrack != null) break;
    }
    if (mounted && !identical(nextTrack, _livePreviewTrack)) {
      setState(() => _livePreviewTrack = nextTrack);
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
                ? livekit.VideoTrackRenderer(_livePreviewTrack!, fit: livekit.VideoViewFit.cover)
                : ColoredBox(
                    color: const Color(0xFF171323),
                    child: Stack(fit: StackFit.expand, children: [
                      if (avatar.startsWith('http')) Image.network(avatar, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                      if (_livePreviewConnecting || (!_livePreviewFailed && _livePreviewTrack == null))
                        const Center(child: CircularProgressIndicator(color: Color(0xFFFFD58A))),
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
            const SizedBox(height: 5),
            if (_isLiveFeed)
              Text('${(widget.video['viewer_count'] as num?)?.toInt() ?? 0} watching now',
                style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w700))
            else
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
          ],
          const SizedBox(height: 15),
          InkWell(onTap: widget.onMessage, borderRadius: BorderRadius.circular(30),
            child: const CircleAvatar(radius: 23, backgroundColor: Color(0xAA21152F),
              child: Icon(Icons.send_rounded, color: Colors.white, size: 20))),
          if (widget.canDelete && !_isLiveFeed) ...[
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
