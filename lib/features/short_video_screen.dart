
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:native_video_editor/native_video_editor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as webrtc;
import 'package:image_picker/image_picker.dart';
import 'package:livekit_client/livekit_client.dart'
    show CameraCaptureOptions, CameraPosition, LocalVideoTrack, LocalVideoTrackExt, VideoTrackRenderer;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';
import 'package:utd_video_effects_kit/utd_video_effects_kit.dart';

import '../camera_studio/zoonl_beauty_track_processor.dart';
import '../core/backend.dart';

class ShortVideoScreen extends StatefulWidget {
  const ShortVideoScreen({super.key});

  @override
  State<ShortVideoScreen> createState() => _ShortVideoScreenState();
}

class _ShortVideoScreenState extends State<ShortVideoScreen>
    with WidgetsBindingObserver {
  static const Color _ink = Color(0xFF160F25);
  static const Color _panel = Color(0xFF281B3C);
  static const Color _gold = Color(0xFFFFD58A);
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _caption = TextEditingController();
  final PageController _feedPager = PageController();
  final AudioPlayer _musicPlayer = AudioPlayer();

  LocalVideoTrack? _cameraTrack;
  ZoonlBeautyTrackProcessor? _processor;
  webrtc.MediaRecorder? _recorder;
  VideoPlayerController? _editorPlayer;
  Timer? _recordTimer;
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
  bool _uploading = false;
  bool _feedLoading = true;
  bool _frontCamera = true;
  bool _showEditor = false;
  bool _isPhoto = false;
  bool _recordedWithBeauty = false;
  String _selectedFilter = 'Natural';
  String? _mediaPath;
  Uint8List? _photoBytes;
  int _recordSeconds = 0;
  int _activeFeedIndex = 0;
  int _tab = 0;
  double _smoothing = .42;
  double _whitening = .20;
  double _glow = .16;
  double _warmth = 0;
  List<Map<String, dynamic>> _feed = <Map<String, dynamic>>[];

  SupabaseClient get _db => Backend.client;
  String? get _userId => _db.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadFeed());
    unawaited(_openCamera());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (_recording) {
        unawaited(() async {
          await _stopRecording();
          await _disposeCamera();
        }());
      } else {
        unawaited(_disposeCamera());
      }
    } else if (state == AppLifecycleState.resumed && _tab == 0 && !_showEditor) {
      unawaited(_openCamera());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recordTimer?.cancel();
    _caption.dispose();
    _feedPager.dispose();
    _editorPlayer?.dispose();
    unawaited(_musicPlayer.dispose());
    unawaited(_disposeCamera());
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
    if (_cameraLoading || _cameraTrack != null || !mounted || _showEditor || _tab != 0) return;
    setState(() => _cameraLoading = true);
    LocalVideoTrack? nextTrack;
    ZoonlBeautyTrackProcessor? nextProcessor;
    try {
      final cameraPermission = await Permission.camera.request();
      if (!cameraPermission.isGranted) throw StateError('Camera permission is required.');
      final micPermission = await Permission.microphone.request();
      if (!micPermission.isGranted) throw StateError('Microphone permission is required.');

      nextProcessor = ZoonlBeautyTrackProcessor(
        look: _selectedFilter,
        intensity: .75,
        smoothing: _smoothing,
        whitening: _whitening,
        glow: _glow,
        warmth: _warmth,
      );
      if (!nextProcessor.effects.isSupported) {
        throw StateError('Native beauty engine is not supported on this device.');
      }
      nextTrack = await LocalVideoTrack.createCameraTrack(CameraCaptureOptions(
        cameraPosition: _frontCamera ? CameraPosition.front : CameraPosition.back,
        maxFrameRate: 30,
        processor: nextProcessor,
      ));
      if (!nextProcessor.hasActiveProcessedTrack) {
        throw StateError(nextProcessor.diagnostic ?? 'Beauty engine returned no processed camera track.');
      }
      if (!mounted) {
        await nextTrack.stop();
        nextTrack.dispose();
        await nextProcessor.dispose();
        return;
      }
      _cameraTrack = nextTrack;
      _processor = nextProcessor;
      nextTrack = null;
      nextProcessor = null;
      setState(() {});
    } catch (error) {
      try { await nextTrack?.stop(); nextTrack?.dispose(); } catch (_) {}
      try { await nextProcessor?.dispose(); } catch (_) {}
      _message('Camera could not start: $error');
    } finally {
      if (mounted) setState(() => _cameraLoading = false);
    }
  }

  Future<void> _disposeCamera() async {
    final track = _cameraTrack;
    final processor = _processor;
    _cameraTrack = null;
    _processor = null;
    if (track != null) {
      try { await track.stop(); } catch (_) {}
      try { track.dispose(); } catch (_) {}
    }
    if (processor != null) {
      try { await processor.dispose(); } catch (_) {}
    }
    if (mounted) setState(() {});
  }

  Future<void> _flipCamera() async {
    final track = _cameraTrack;
    if (track == null || _recording) return;
    try {
      await track.setCameraPosition(_frontCamera ? CameraPosition.back : CameraPosition.front);
      if (mounted) setState(() => _frontCamera = !_frontCamera);
    } catch (error) {
      _message('Camera switch failed: $error');
    }
  }

  Future<void> _applyBeauty({double? smoothing, double? whitening, double? glow, double? warmth}) async {
    setState(() {
      if (smoothing != null) _smoothing = smoothing;
      if (whitening != null) _whitening = whitening;
      if (glow != null) _glow = glow;
      if (warmth != null) _warmth = warmth;
    });
    final processor = _processor;
    if (processor == null) return;
    await processor.update(
      look: _selectedFilter, intensity: .75, smoothing: _smoothing,
      whitening: _whitening, glow: _glow, warmth: _warmth,
    );
  }

  Future<void> _selectFilter(String filter) async {
    if (_selectedFilter == filter) return;
    setState(() => _selectedFilter = filter);
    final processor = _processor;
    if (processor != null && processor.hasActiveProcessedTrack) {
      await processor.update(
        look: _selectedFilter,
        intensity: .75,
        smoothing: _smoothing,
        whitening: _whitening,
        glow: _glow,
        warmth: _warmth,
      );
    }
  }

  Widget _filterChoices() {
    const filters = <String>[
      'Natural', 'Vivid', 'Cinema', 'Warm', 'Sunset', 'Cool',
      'Ice', 'Rose', 'Peach', 'Mint', 'Lavender', 'Soft Glow', 'Mono',
    ];
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      children: filters.map((filter) => ChoiceChip(
        label: Text(filter),
        selected: _selectedFilter == filter,
        onSelected: _uploading ? null : (_) => _selectFilter(filter),
        selectedColor: const Color(0xFF9B63D6),
        backgroundColor: const Color(0xFF38294B),
        labelStyle: TextStyle(
          color: _selectedFilter == filter ? Colors.white : Colors.white70,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
        side: BorderSide(
          color: _selectedFilter == filter ? _gold : Colors.white24,
        ),
        showCheckmark: false,
      )).toList(),
    );
  }

  Future<void> _openRealEffects() async {
    final processor = _processor;
    if (processor == null || !processor.hasActiveProcessedTrack) {
      _message('Start the camera first to use face effects.');
      return;
    }
    try {
      await VideoEffectsSheet.show(context, processor: processor.effects, heightFactor: .84);
    } catch (error) {
      _message('Beauty effects could not open: $error');
    }
  }

  Future<void> _startRecording() async {
    final processor = _processor;
    if (_cameraTrack == null || processor == null || !processor.hasActiveProcessedTrack) {
      _message('Processed camera is not ready.');
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/zoonl_short_${DateTime.now().millisecondsSinceEpoch}.mp4';
      final recorder = webrtc.MediaRecorder();
      await recorder.start(
        path,
        videoTrack: processor.processedTrack,
        audioChannel: Platform.isAndroid ? webrtc.RecorderAudioChannel.INPUT : null,
      );
      _recorder = recorder;
      _recordingPath = path;
      _recordWatch = Stopwatch()..start();
      setState(() { _recording = true; _recordSeconds = 0; });
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _recording) {
          setState(() => _recordSeconds = _recordWatch?.elapsed.inSeconds ?? 0);
          if (_recordSeconds >= 60) unawaited(_stopRecording());
        }
      });
    } catch (error) {
      _recorder = null;
      _message('Recording could not start: $error');
    }
  }

  Future<void> _stopRecording() async {
    if (!_recording) return;
    _recordTimer?.cancel();
    _recordTimer = null;
    try {
      await _recorder?.stop();
      _recordWatch?.stop();
      _recorder = null;
      if ((_recordWatch?.elapsed.inSeconds ?? 0) < 1) {
        _message('Record for at least one second before editing.');
        return;
      }
      final recordedPath = _recordingPath;
      _recordingPath = null;
      if (recordedPath == null || !File(recordedPath).existsSync()) {
        throw StateError('Recorded file was not found.');
      }
      if (await File(recordedPath).length() < 1024) {
        throw StateError('The recorded video is empty or incomplete.');
      }
      _mediaPath = recordedPath;
      _isPhoto = false;
      _recordedWithBeauty = true;
      await _disposeCamera();
      await _openEditor();
    } catch (error) {
      _message('Recording could not be saved: $error');
    } finally {
      if (mounted) setState(() => _recording = false);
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

  Future<Uint8List> _bakePhotoFilter(Uint8List bytes) async {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromList(bytes, completer.complete);
    final image = await completer.future;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()
      ..filterQuality = FilterQuality.high
      ..colorFilter = ColorFilter.matrix(_photoMatrix(_selectedFilter));
    final rect = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    canvas.drawImageRect(image, rect, rect, paint);
    final picture = recorder.endRecording();
    final output = await picture.toImage(image.width, image.height);
    final data = await output.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    output.dispose();
    picture.dispose();
    if (data == null) throw StateError('Photo filter export failed.');
    return data.buffer.asUint8List();
  }

  List<double> _photoMatrix(String filter) {
    switch (filter) {
      case 'Mono':
        const r = .2126, g = .7152, b = .0722;
        return <double>[r,g,b,0,0, r,g,b,0,0, r,g,b,0,0, 0,0,0,1,0];
      case 'Warm':
        return <double>[1.08,0,0,0,7, 0,1.02,0,0,2, 0,0,.92,0,-5, 0,0,0,1,0];
      case 'Sunset':
        return <double>[1.12,0,0,0,10, 0,1.02,0,0,0, 0,0,.90,0,-7, 0,0,0,1,0];
      case 'Cool':
      case 'Ice':
        return <double>[.96,0,0,0,-2, 0,1.02,0,0,2, 0,0,1.10,0,9, 0,0,0,1,0];
      case 'Rose':
      case 'Peach':
        return <double>[1.08,0,0,0,8, 0,.98,0,0,-1, 0,0,1.02,0,2, 0,0,0,1,0];
      case 'Vivid':
        return <double>[1.18,0,0,0,0, 0,1.18,0,0,0, 0,0,1.18,0,0, 0,0,0,1,0];
      case 'Cinema':
        return <double>[1.10,0,0,0,-4, 0,1.02,0,0,-2, 0,0,1.12,0,4, 0,0,0,1,0];
      case 'Mint':
        return <double>[.98,0,0,0,-2, 0,1.08,0,0,5, 0,0,1.00,0,1, 0,0,0,1,0];
      case 'Lavender':
        return <double>[1.03,0,0,0,4, 0,.98,0,0,0, 0,0,1.10,0,8, 0,0,0,1,0];
      case 'Soft Glow':
        return <double>[1.02,0,0,0,7, 0,1.02,0,0,7, 0,0,1.02,0,7, 0,0,0,1,0];
      default:
        return <double>[1,0,0,0,0, 0,1,0,0,0, 0,0,1,0,0, 0,0,0,1,0];
    }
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
    final duration = _trimEnd - _trimStart;
    if (duration < 1) throw StateError('Select at least one second of video.');
    final outputSeconds = duration / _speed;
    if (outputSeconds > 60.0) {
      throw StateError('At this speed, the edited Short would exceed the 60-second limit. Shorten the selected clip.');
    }
    final directory = await getTemporaryDirectory();
    final outputPath = '${directory.path}/zoonl_short_edit_${DateTime.now().microsecondsSinceEpoch}.mp4';
    if (mounted) setState(() { _exportProgress = 0; _uploading = true; });
    final editedPath = await NativeVideoEditor.processVideo(
      VideoEditRequest(
        inputPath: inputPath,
        outputPath: outputPath,
        trimStart: Duration(milliseconds: (_trimStart * 1000).round()),
        trimEnd: Duration(milliseconds: (_trimEnd * 1000).round()),
        speedMultiplier: _speed,
      ),
      onProgress: (progress) {
        if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
      },
    );
    _preparedDurationSeconds = outputSeconds.round().clamp(1, 60).toInt();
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

  Future<String> _exportPhotoWithMusic(Uint8List filteredPhoto) async {
    final audioPath = _musicPath;
    if (audioPath == null) throw StateError('Choose a music track first.');
    final directory = await getTemporaryDirectory();
    final photoPath = '${directory.path}/zoonl_short_photo_${DateTime.now().microsecondsSinceEpoch}.png';
    final outputPath = '${directory.path}/zoonl_short_photo_music_${DateTime.now().microsecondsSinceEpoch}.mp4';
    await File(photoPath).writeAsBytes(filteredPhoto, flush: true);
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
    try {
      final sourceBytes = _isPhoto ? (_photoBytes ?? await File(path).readAsBytes()) : null;
      final filteredPhoto = _isPhoto ? await _bakePhotoFilter(sourceBytes!) : null;
      final uploadIsPhoto = _isPhoto && _musicPath == null;
      final uploadPath = _isPhoto
          ? (_musicPath == null ? path : await _exportPhotoWithMusic(filteredPhoto!))
          : await _exportVideoForPublish(path);
      final objectId = DateTime.now().microsecondsSinceEpoch.toString();
      final ext = uploadIsPhoto ? 'png' : 'mp4';
      storagePath = '$userId/$objectId.$ext';
      final storage = _db.storage.from('zoonl-shorts');
      if (uploadIsPhoto) {
        final filtered = filteredPhoto!;
        if (filtered.length > 100 * 1024 * 1024) {
          throw StateError('Photo is larger than the 100 MB upload limit.');
        }
        await storage.uploadBinary(storagePath, filtered,
          fileOptions: const FileOptions(contentType: 'image/png', cacheControl: '3600', upsert: false));
      } else {
        final file = File(uploadPath);
        if (await file.length() > 100 * 1024 * 1024) {
          throw StateError('Edited video is larger than the 100 MB upload limit.');
        }
        await storage.upload(storagePath, file,
          fileOptions: const FileOptions(contentType: 'video/mp4', cacheControl: '3600', upsert: false));
      }
      final url = storage.getPublicUrl(storagePath);
      final duration = uploadIsPhoto ? 1 : _preparedDurationSeconds.clamp(1, 60).toInt();
      await _db.from('short_videos').insert(<String, dynamic>{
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
      });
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
      _message('Upload failed: $error');
    } finally {
      if (mounted) setState(() { _uploading = false; _exportProgress = 0; });
    }
  }

  Future<void> _loadFeed() async {
    if (!mounted) return;
    setState(() => _feedLoading = true);
    try {
      final rows = await _db.from('short_videos')
          .select('id,user_id,storage_path,video_url,caption,filter_name,duration_seconds,media_type,likes_count,created_at,is_filter_baked')
          .eq('is_public', true).order('created_at', ascending: false).limit(80);
      final videos = List<Map<String, dynamic>>.from(rows);
      final ids = videos.map((row) => row['user_id'].toString()).toSet().toList();
      final profiles = ids.isEmpty ? <Map<String, dynamic>>[] :
        List<Map<String, dynamic>>.from(await _db.from('profiles')
          .select('id,display_name,username,avatar_url').inFilter('id', ids));
      final byId = <String, Map<String, dynamic>>{
        for (final profile in profiles) profile['id'].toString(): profile,
      };
      final likedIds = <String>{};
      final current = _userId;
      if (current != null && videos.isNotEmpty) {
        final likes = await _db.from('short_video_likes').select('video_id').eq('user_id', current);
        for (final like in likes) { likedIds.add(like['video_id'].toString()); }
      }
      for (final video in videos) {
        final profile = byId[video['user_id'].toString()] ?? <String, dynamic>{};
        video['author_name'] = profile['display_name'] ?? profile['username'] ?? 'ZOONL Creator';
        video['author_avatar'] = profile['avatar_url'];
        video['liked_by_me'] = likedIds.contains(video['id'].toString());
      }
      if (mounted) setState(() {
        _feed = videos;
        _activeFeedIndex = 0;
      });
      if (_feedPager.hasClients) _feedPager.jumpToPage(0);
    } catch (error) {
      _message('Short feed could not load: $error');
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
      final profiles = ids.isEmpty ? <Map<String, dynamic>>[] :
        List<Map<String, dynamic>>.from(await _db.from('profiles')
          .select('id,display_name,username,avatar_url').inFilter('id', ids));
      final byId = <String, Map<String, dynamic>>{
        for (final profile in profiles) profile['id'].toString(): profile,
      };
      for (final item in items) {
        final profile = byId[item['user_id'].toString()] ?? <String, dynamic>{};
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

  Widget _buildStudio() {
    final track = _cameraTrack;
    return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
      Container(
        height: 390,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(24),
          border: Border.all(color: _gold.withOpacity(.65), width: 1.2),
          boxShadow: const [BoxShadow(color: Color(0x553C1F61), blurRadius: 20, offset: Offset(0, 8))]),
        child: Stack(fit: StackFit.expand, children: [
          if (track != null) VideoTrackRenderer(track)
          else const DecoratedBox(
            decoration: BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: [Color(0xFF50366F), Color(0xFF1A1429), Color(0xFF33244D)])),
            child: Center(child: Icon(Icons.camera_alt_rounded, color: Colors.white54, size: 58))),
          if (_cameraLoading) const Center(child: CircularProgressIndicator(color: _gold)),
          if (track == null && !_cameraLoading)
            Center(child: FilledButton.icon(onPressed: _openCamera,
              icon: const Icon(Icons.camera_alt), label: const Text('START CAMERA'))),
          Positioned(top: 12, left: 12, child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(color: const Color(0xCC21152F), borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _gold.withOpacity(.8))),
            child: Text(_recording ? '● REC  ${_time(_recordSeconds)}' : 'ZOONL CREATOR STUDIO',
              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)))),
          Positioned(top: 8, right: 8, child: IconButton.filled(
            onPressed: _recording ? null : _flipCamera,
            style: IconButton.styleFrom(backgroundColor: const Color(0xCC21152F)),
            icon: const Icon(Icons.flip_camera_android, color: Colors.white))),
          if (_recording) const Positioned.fill(child: IgnorePointer(child: DecoratedBox(
            decoration: BoxDecoration(border: Border.fromBorderSide(BorderSide(color: Color(0xFFFF5C7A), width: 4)))))),
        ]),
      ),
      const SizedBox(height: 13),
      Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('1. BEAUTY & FILTERS', style: TextStyle(color: _gold, fontSize: 12, fontWeight: FontWeight.w900)),
          const SizedBox(height: 9),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF49315F), Color(0xFF29203F), Color(0xFF1D1930)],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0x88D9B7FF)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.auto_awesome_rounded, color: _gold, size: 22),
                const SizedBox(width: 8),
                const Expanded(child: Text('FULL BEAUTY & EFFECTS LIBRARY',
                  style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  decoration: BoxDecoration(color: const Color(0x44E6C47A), borderRadius: BorderRadius.circular(20)),
                  child: const Text('46+ LOOKS', style: TextStyle(color: _gold, fontSize: 8, fontWeight: FontWeight.w900)),
                ),
              ]),
              const SizedBox(height: 7),
              const Text(
                'Open the native effects studio to choose each effect individually. Your selected effects are applied to the processed camera recording.',
                style: TextStyle(color: Colors.white70, fontSize: 10, height: 1.35),
              ),
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: const [
                _EffectsCategoryPill(icon: Icons.face_retouching_natural, label: 'BEAUTY'),
                _EffectsCategoryPill(icon: Icons.palette_outlined, label: 'FILTERS'),
                _EffectsCategoryPill(icon: Icons.brush_rounded, label: 'MAKEUP'),
                _EffectsCategoryPill(icon: Icons.emoji_emotions_rounded, label: 'STICKERS & AR'),
              ]),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: track == null || _recording ? null : _openRealEffects,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF9B63D6),
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                  icon: const Icon(Icons.tune_rounded),
                  label: const Text('OPEN COMPLETE EFFECTS STUDIO',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11)),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 10),
          const Text('LIVE + SHORT CAMERA FILTERS',
            style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w900)),
          const SizedBox(height: 7),
          _filterChoices(),
          const SizedBox(height: 9),
          _beautySlider('Skin smoothing', _smoothing, (v) => _applyBeauty(smoothing: v)),
          _beautySlider('Skin brightness', _whitening, (v) => _applyBeauty(whitening: v)),
          _beautySlider('Soft glow', _glow, (v) => _applyBeauty(glow: v)),
          _beautySlider('Warm tone', (_warmth + 1) / 2, (v) => _applyBeauty(warmth: v * 2 - 1)),
        ]),
      ),
      const SizedBox(height: 13),
      const Text('2. CREATE', style: TextStyle(color: _gold, fontSize: 12, fontWeight: FontWeight.w900)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _actionButton(icon: Icons.photo_library_rounded, label: 'IMPORT VIDEO',
          color: const Color(0xFF6F9EEB), onTap: _recording ? null : _pickVideo)),
        const SizedBox(width: 8),
        Expanded(child: _actionButton(icon: Icons.image_rounded, label: 'GALLERY PHOTO',
          color: const Color(0xFFE17BB0), onTap: _recording ? null : _pickPhoto)),
      ]),
      const SizedBox(height: 8),
      _actionButton(icon: Icons.camera_alt_rounded, label: 'TAKE A PHOTO',
        color: const Color(0xFFB96EAA), onTap: _recording ? null : () => _pickPhoto(source: ImageSource.camera)),
      const SizedBox(height: 9),
      _actionButton(
        icon: _recording ? Icons.stop_circle_rounded : Icons.fiber_manual_record_rounded,
        label: _recording ? 'STOP & EDIT  •  ${_time(_recordSeconds)}' : 'RECORD SHORT VIDEO',
        color: _recording ? const Color(0xFFE44F73) : const Color(0xFFB65FE2),
        onTap: track == null || _cameraLoading ? null : (_recording ? _stopRecording : _startRecording),
        height: 54,
      ),
      const SizedBox(height: 8),
      const Text(
        'Camera recordings use the same native face-aware processor as Live. Imported videos remain original; imported photos receive the selected colour filter before upload.',
        style: TextStyle(color: Colors.white54, fontSize: 10, height: 1.4)),
    ]);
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
            ? ColorFiltered(colorFilter: ColorFilter.matrix(_photoMatrix(_selectedFilter)), child: Image.memory(_photoBytes!, fit: BoxFit.contain))
            : player != null && player.value.isInitialized
                ? AspectRatio(aspectRatio: player.value.aspectRatio, child: VideoPlayer(player))
                : const Center(child: CircularProgressIndicator(color: _gold))),
      if (_isPhoto) ...[
        const SizedBox(height: 10),
        const Text('PHOTO FILTER', style: TextStyle(color: _gold, fontSize: 11, fontWeight: FontWeight.w900)),
        const SizedBox(height: 7),
        _filterChoices(),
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

  Widget _buildFeed() {
    if (_feedLoading) return const Center(child: CircularProgressIndicator(color: _gold));
    if (_feed.isEmpty) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.video_library_outlined, color: _gold, size: 54),
        const SizedBox(height: 12),
        const Text('No Shorts yet', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
        const SizedBox(height: 6),
        const Text('Create the first Short in Creator Studio.', style: TextStyle(color: Colors.white54, fontSize: 11)),
        const SizedBox(height: 14),
        FilledButton.icon(onPressed: () => setState(() => _tab = 0),
          icon: const Icon(Icons.add), label: const Text('CREATE SHORT')),
      ]));
    }
    return PageView.builder(
      controller: _feedPager, scrollDirection: Axis.vertical, itemCount: _feed.length,
      onPageChanged: (index) => setState(() => _activeFeedIndex = index),
      itemBuilder: (context, index) {
        final video = _feed[index];
        return _ShortFeedTile(
          key: ValueKey(video['id']),
          video: video,
          active: index == _activeFeedIndex,
          onLike: () => _toggleLike(video),
          onComments: () => _openComments(video),
          onShare: () async {
            await Clipboard.setData(ClipboardData(text: video['video_url'].toString()));
            _message('Short link copied.');
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _ink,
      body: SafeArea(child: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Row(children: [
            const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('ZOONL SHORTS', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: .7)),
              Text('Create • Edit • Share', style: TextStyle(color: Colors.white54, fontSize: 10)),
            ])),
            IconButton(onPressed: _loadFeed, tooltip: 'Refresh feed',
              icon: const Icon(Icons.refresh_rounded, color: Colors.white70)),
          ])),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
          Expanded(child: _pill('CREATOR STUDIO', active: _tab == 0, onTap: () async {
            setState(() => _tab = 0);
            if (!_showEditor) await _openCamera();
          })),
          const SizedBox(width: 8),
          Expanded(child: _pill('FOR YOU', active: _tab == 1, onTap: () async {
            if (_recording) await _stopRecording();
            await _disposeCamera();
            setState(() => _tab = 1);
            await _loadFeed();
          })),
        ])),
        const SizedBox(height: 8),
        Expanded(child: _showEditor ? _buildEditor() : (_tab == 0 ? _buildStudio() : _buildFeed())),
      ])),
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
  const _ShortFeedTile({super.key, required this.video, required this.active, required this.onLike, required this.onComments, required this.onShare});
  final Map<String, dynamic> video;
  final bool active;
  final VoidCallback onLike;
  final VoidCallback onComments;
  final VoidCallback onShare;

  @override
  State<_ShortFeedTile> createState() => _ShortFeedTileState();
}

class _ShortFeedTileState extends State<_ShortFeedTile> {
  VideoPlayerController? _controller;
  bool _loading = true;
  bool _failed = false;

  bool get _isPhoto {
    final type = widget.video['media_type']?.toString();
    if (type != null) return type == 'photo';
    final path = widget.video['storage_path']?.toString().toLowerCase() ?? '';
    return path.endsWith('.png') || path.endsWith('.jpg') || path.endsWith('.jpeg') || path.endsWith('.webp');
  }

  @override
  void initState() { super.initState(); _initPlayer(); }

  @override
  void didUpdateWidget(covariant _ShortFeedTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active && _controller?.value.isInitialized == true) {
      if (widget.active) { _controller?.play(); } else { _controller?.pause(); }
    }
  }

  Future<void> _initPlayer() async {
    if (_isPhoto) { if (mounted) setState(() => _loading = false); return; }
    try {
      final controller = VideoPlayerController.networkUrl(Uri.parse(widget.video['video_url'].toString()));
      _controller = controller;
      await controller.initialize();
      await controller.setLooping(true);
      if (widget.active) await controller.play();
      if (mounted) setState(() => _loading = false);
    } catch (_) {
      if (mounted) setState(() { _loading = false; _failed = true; });
    }
  }

  @override
  void dispose() { _controller?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final url = widget.video['video_url']?.toString() ?? '';
    final liked = widget.video['liked_by_me'] == true;
    final count = (widget.video['likes_count'] as num?)?.toInt() ?? 0;
    final avatar = widget.video['author_avatar']?.toString() ?? '';
    return Container(
      margin: const EdgeInsets.fromLTRB(2, 2, 2, 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: const Color(0xFF21172E), borderRadius: BorderRadius.circular(18)),
      child: Stack(fit: StackFit.expand, children: [
        if (_isPhoto)
          Image.network(url, fit: BoxFit.contain,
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
        Positioned(left: 14, right: 76, bottom: 18, child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              CircleAvatar(radius: 15, backgroundColor: const Color(0xFF5D477B),
                backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                child: avatar.startsWith('http') ? null : const Icon(Icons.person, color: Colors.white, size: 17)),
              const SizedBox(width: 8),
              Expanded(child: Text(widget.video['author_name']?.toString() ?? 'ZOONL Creator',
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12))),
            ]),
            const SizedBox(height: 9),
            Text(widget.video['caption']?.toString() ?? '', maxLines: 3, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.35)),
            const SizedBox(height: 5),
            Text(widget.video['filter_name']?.toString() ?? 'Natural',
              style: const TextStyle(color: Color(0xFFFFD58A), fontSize: 9, fontWeight: FontWeight.w800)),
          ])),
        Positioned(right: 10, bottom: 24, child: Column(children: [
          InkWell(onTap: widget.onLike, borderRadius: BorderRadius.circular(30),
            child: Container(padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(color: const Color(0xAA21152F), shape: BoxShape.circle,
                border: Border.all(color: Colors.white24)),
              child: Icon(liked ? Icons.favorite : Icons.favorite_border,
                color: liked ? const Color(0xFFFF6E9A) : Colors.white, size: 25))),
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
        ])),
        if (!_isPhoto && _controller?.value.isPlaying == false && !_loading && !_failed)
          const Center(child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 56)),
      ]),
    );
  }
}
