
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
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';
import 'package:nosmai_effects_sdk/nosmai_effects_sdk.dart';

import '../core/backend.dart';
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

  bool _nosmaiInitialized = false;
  bool _beautyPrepared = false;
  bool _beautyEnabled = false;
  bool _cameraMounted = false;
  bool _cameraPreviewReady = false;
  bool _previewInitializationInProgress = false;
  bool _loadingNosmaiFilters = false;
  bool _applyingNosmaiFilter = false;
  bool _switchingCamera = false;
  String _filterCatalogMessage = 'Loading Nosmai filter catalog…';
  List<NosmaiFilter> _nosmaiFilters = <NosmaiFilter>[];
  NosmaiFilter? _activeNosmaiFilter;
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
    // NosmaiCameraPreview owns its PlatformView disposal. Do not start an
    // asynchronous global camera teardown from State.dispose().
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
    try {
      final cameraPermission = await Permission.camera.request();
      if (!cameraPermission.isGranted) throw StateError('Camera permission is required.');
      if (!NosmaiFlutter.instance.isInitialized) {
        const licenseKey = String.fromEnvironment('NOSMAI_ANDROID_LICENSE_KEY');
        if (licenseKey.isEmpty) {
          throw StateError('Nosmai Android license key was not included in this build.');
        }
        final initialized = await NosmaiFlutter.initialize(licenseKey);
        if (!initialized) throw StateError('Nosmai rejected the license key for this app identity.');
      }
      _nosmaiInitialized = true;
      if (!mounted) return;
      setState(() {
        _cameraMounted = true;
        _cameraLoading = true;
      });
    } catch (error) {
      _beautyError = error.toString();
      _message('Nosmai camera could not start: $error');
      if (mounted) setState(() => _cameraLoading = false);
    }
  }

  void _onNosmaiPreviewInitialized() {
    unawaited(_finishNosmaiPreviewInitialization());
  }

  Future<void> _finishNosmaiPreviewInitialization() async {
    if (_previewInitializationInProgress || _cameraPreviewReady) return;
    _previewInitializationInProgress = true;
    try {
      final nosmai = NosmaiFlutter.instance;
      final beautyEnabled = await nosmai.isBeautyFilterEnabled();
      final prepared = await nosmai.prepareBeautyFilters();
      if (prepared && beautyEnabled) {
        await nosmai.applySkinSmoothing(_smoothing);
        await nosmai.applySkinWhitening(_whitening);
        await nosmai.applySharpening(_glow);
      }
      if (!mounted) return;
      setState(() {
        _beautyEnabled = beautyEnabled;
        _beautyPrepared = prepared && beautyEnabled;
        _cameraPreviewReady = true;
        _cameraLoading = false;
        _beautyError = !beautyEnabled
            ? 'Nosmai Beauty & Makeup is not enabled for this project license.'
            : (!prepared ? 'Nosmai Beauty resources could not be prepared.' : null);
      });
      if (!_beautyPrepared) {
        _message(_beautyError!);
      }
      unawaited(_loadNosmaiFilters());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _beautyEnabled = false;
        _beautyPrepared = false;
        _cameraPreviewReady = true;
        _cameraLoading = false;
        _beautyError = 'Camera is ready, but Nosmai Beauty could not initialize: $error';
      });
      _message(_beautyError!);
      unawaited(_loadNosmaiFilters());
    } finally {
      _previewInitializationInProgress = false;
    }
  }

  Future<void> _loadNosmaiFilters() async {
    if (!_nosmaiInitialized || _loadingNosmaiFilters) return;
    setState(() => _loadingNosmaiFilters = true);
    final nosmai = NosmaiFlutter.instance;
    final collected = <NosmaiFilter>[];
    final errors = <String>[];
    try {
      // Production local filters are manifest-discovered and returned by category.
      try {
        final localGroups = await nosmai.getAllLocalFilters(forceRefresh: true);
        for (final group in localGroups.values) {
          collected.addAll(group);
        }
      } catch (error) {
        errors.add('Local catalog: $error');
        try {
          collected.addAll(await nosmai.getLocalFilters(forceRefresh: true));
        } catch (fallbackError) {
          errors.add('Local fallback: $fallbackError');
        }
      }

      // Request every licensed Cloud Filter category and let the SDK follow
      // pagination. One unavailable category must not hide the other results.
      bool cloudEnabled = false;
      try {
        cloudEnabled = await nosmai.isCloudFilterEnabled();
      } catch (error) {
        errors.add('Cloud capability: $error');
      }
      if (cloudEnabled) {
        for (final cloudType in NosmaiCloudFilterType.values) {
          try {
            collected.addAll(await nosmai.getCloudFilters(
              filterType: cloudType,
              limit: 50,
              fetchAllPages: true,
            ));
          } catch (error) {
            errors.add('${cloudType.name}: $error');
          }
        }
      } else {
        errors.add('Cloud Filters are not enabled for this Nosmai project/license.');
      }

      final unique = <String, NosmaiFilter>{};
      for (final filter in collected) {
        final key = filter.isCloudFilter
            ? 'cloud:${filter.cloudIdentifier}'
            : 'local:${filter.type}:${filter.path}';
        unique[key] = filter;
      }
      final filters = unique.values.toList()
        ..sort((a, b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
      if (!mounted) return;
      setState(() {
        _nosmaiFilters = filters;
        _filterCatalogMessage = filters.isEmpty
            ? (errors.isEmpty
                ? 'No local filter packages or licensed Cloud Filters were returned by Nosmai.'
                : 'Nosmai returned no filters. Check project licensing, local manifests, and catalog access.')
            : '${filters.length} Nosmai filters and effects loaded'
                '${errors.isEmpty ? '' : ' • some categories unavailable'}';
      });
      if (filters.isEmpty && errors.isNotEmpty) {
        _message('Nosmai filter catalog check: ${errors.take(2).join(' | ')}');
      }
    } catch (error) {
      if (mounted) {
        setState(() => _filterCatalogMessage = 'Nosmai catalog could not be read: $error');
        _message('Nosmai filter catalog failed: $error');
      }
    } finally {
      if (mounted) setState(() => _loadingNosmaiFilters = false);
    }
  }

  Future<void> _disposeCamera() async {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _countingDown = false;
    if (_recording) {
      try {
        await _stopRecording();
      } catch (_) {}
    }
    if (_nosmaiInitialized && _cameraMounted) {
      try {
        await NosmaiFlutter.instance.endCameraSession();
      } catch (error) {
        _beautyError = 'Camera session cleanup reported: $error';
      }
    }
    if (mounted) {
      setState(() {
        _cameraMounted = false;
        _cameraPreviewReady = false;
        _cameraLoading = false;
      });
    } else {
      _cameraMounted = false;
      _cameraPreviewReady = false;
    }
  }

  Future<void> _flipCamera() async {
    if (!_cameraPreviewReady || _recording || !_nosmaiInitialized || _switchingCamera) return;
    setState(() => _switchingCamera = true);
    try {
      final switched = await NosmaiFlutter.instance.switchCamera();
      if (!switched) {
        _message('Nosmai could not switch the camera. Wait for the preview, then try again.');
      } else if (mounted) {
        setState(() => _frontCamera = !_frontCamera);
      }
    } catch (error) {
      _message('Camera switch failed: $error');
    } finally {
      if (mounted) setState(() => _switchingCamera = false);
    }
  }

  Future<void> _applyBeauty({
    double? smoothing,
    double? whitening,
    double? glow,
    double? teethWhitening,
    double? faceSlim,
  }) async {
    if (!mounted) return;
    if (!_beautyPrepared || !_nosmaiInitialized || !_cameraPreviewReady) {
      _message(_beautyError ?? 'Nosmai Beauty is not ready for this project.');
      return;
    }
    setState(() {
      if (smoothing != null) _smoothing = smoothing.clamp(0.0, 1.0).toDouble();
      if (whitening != null) _whitening = whitening.clamp(0.0, 1.0).toDouble();
      if (glow != null) _glow = glow.clamp(0.0, 1.0).toDouble();
      if (teethWhitening != null) _teethWhitening = teethWhitening.clamp(0.0, 1.0).toDouble();
      if (faceSlim != null) _faceSlim = faceSlim.clamp(-1.0, 1.0).toDouble();
    });
    final nosmai = NosmaiFlutter.instance;
    try {
      if (smoothing != null) await nosmai.applySkinSmoothing(_smoothing);
      if (whitening != null) await nosmai.applySkinWhitening(_whitening);
      if (glow != null) await nosmai.applySharpening(_glow);
      if (teethWhitening != null) await nosmai.applyTeethWhitening(_teethWhitening);
      if (faceSlim != null) {
        await nosmai.setReshape(type: NosmaiReshapeType.faceSlim, value: _faceSlim);
      }
      _recordingUsedBeauty = true;
    } catch (error) {
      _message('Nosmai beauty control could not be applied: $error');
    }
  }

  Future<void> _applyMakeupLook(int look) async {
    if (!_beautyPrepared || !_cameraPreviewReady || !_nosmaiInitialized) {
      _message(_beautyError ?? 'Nosmai Beauty & Makeup is not enabled or ready.');
      return;
    }
    if (look < 1 || look > 3) return;
    try {
      final nosmai = NosmaiFlutter.instance;
      await nosmai.removeAllMakeup();
      late final bool lipstick;
      late final bool eyeshadow;
      late final bool blush;
      late final bool lashes;
      late final bool brows;
      if (look == 1) {
        lipstick = await nosmai.applyLipstick(style: NosmaiLipstickStyle.natural, intensity: .45);
        eyeshadow = await nosmai.applyEyeshadow(style: NosmaiEyeshadowStyle.natural, intensity: .25);
        blush = await nosmai.applyBlusher(style: NosmaiBlusherStyle.natural, intensity: .35);
        lashes = await nosmai.applyEyelash(style: NosmaiEyelashStyle.natural, intensity: .35);
        brows = await nosmai.applyEyebrow(style: NosmaiEyebrowStyle.natural, intensity: .35);
      } else if (look == 2) {
        lipstick = await nosmai.applyLipstick(style: NosmaiLipstickStyle.classic, intensity: .55);
        eyeshadow = await nosmai.applyEyeshadow(style: NosmaiEyeshadowStyle.shimmer, intensity: .40);
        blush = await nosmai.applyBlusher(style: NosmaiBlusherStyle.round, intensity: .40);
        lashes = await nosmai.applyEyelash(style: NosmaiEyelashStyle.wispy, intensity: .55);
        brows = await nosmai.applyEyebrow(style: NosmaiEyebrowStyle.arched, intensity: .45);
      } else {
        lipstick = await nosmai.applyLipstick(style: NosmaiLipstickStyle.matte, intensity: .75);
        eyeshadow = await nosmai.applyEyeshadow(style: NosmaiEyeshadowStyle.smokey, intensity: .60);
        blush = await nosmai.applyBlusher(style: NosmaiBlusherStyle.contour, intensity: .45);
        lashes = await nosmai.applyEyelash(style: NosmaiEyelashStyle.dramatic, intensity: .65);
        brows = await nosmai.applyEyebrow(style: NosmaiEyebrowStyle.bold, intensity: .55);
      }
      if (!lipstick || !eyeshadow || !blush || !lashes || !brows) {
        throw StateError('Nosmai rejected one or more makeup layers. Check Beauty & Makeup access in Nosmai Console.');
      }
      if (!mounted) return;
      setState(() => _makeupPreset = look);
      _recordingUsedBeauty = true;
      _message(look == 1 ? 'Natural makeup applied.' : look == 2 ? 'Soft Glam makeup applied.' : 'Glam makeup applied.');
    } catch (error) {
      try { await NosmaiFlutter.instance.removeAllMakeup(); } catch (_) {}
      if (mounted) setState(() => _makeupPreset = 0);
      _message('Makeup look could not be applied: $error');
    }
  }

  Future<void> _selectNosmaiFilter(NosmaiFilter filter) async {
    if (_applyingNosmaiFilter || !_cameraPreviewReady) return;
    setState(() => _applyingNosmaiFilter = true);
    try {
      final nosmai = NosmaiFlutter.instance;
      String path = filter.path;
      if (filter.isCloudFilter) {
        final cachedPathExists = path.isNotEmpty && await File(path).exists();
        if (!filter.isDownloaded || !cachedPathExists) {
          final response = await nosmai.downloadCloudFilter(filter.cloudIdentifier);
          final success = response['success'] == true;
          final downloadedPath = response['path'];
          if (!success || downloadedPath is! String || downloadedPath.isEmpty ||
              !await File(downloadedPath).exists()) {
            throw StateError(response['error']?.toString() ??
                'Nosmai did not return a completed local filter package.');
          }
          path = downloadedPath;
        }
      }
      if (path.isEmpty) throw StateError('Nosmai did not provide a local effect package path.');
      final applied = await nosmai.applyEffect(path);
      if (!applied) throw StateError('Nosmai did not apply this effect package.');
      if (!mounted) return;
      setState(() {
        _activeNosmaiFilter = filter;
        _selectedFilter = filter.displayName;
        _recordingUsedBeauty = true;
      });
    } catch (error) {
      _message('Filter could not be applied: $error');
    } finally {
      if (mounted) setState(() => _applyingNosmaiFilter = false);
    }
  }

  Future<void> _clearNosmaiFilters() async {
    if (!_nosmaiInitialized || !_cameraPreviewReady) return;
    try {
      await NosmaiFlutter.instance.clearAll();
      if (_beautyPrepared) {
        await NosmaiFlutter.instance.removeAllBeautyEffects();
        await NosmaiFlutter.instance.applySkinSmoothing(0);
        await NosmaiFlutter.instance.applySkinWhitening(0);
        await NosmaiFlutter.instance.applySharpening(0);
        await NosmaiFlutter.instance.applyTeethWhitening(0);
        await NosmaiFlutter.instance.setReshape(type: NosmaiReshapeType.faceSlim, value: 0);
      }
      if (mounted) setState(() {
        _activeNosmaiFilter = null;
        _selectedFilter = 'Original';
        _smoothing = 0;
        _whitening = 0;
        _glow = 0;
        _teethWhitening = 0;
        _faceSlim = 0;
        _makeupPreset = 0;
      });
    } catch (error) {
      _message('Could not reset Nosmai effects: $error');
    }
  }

  Future<void> _showAllNosmaiFilters() async {
    if (!_cameraPreviewReady) {
      _message('Wait until the Nosmai camera preview is ready.');
      return;
    }
    String searchQuery = '';
    String selectedCategory = 'all';
    const categories = <String, String>{
      'all': 'All',
      'filter': 'Filters',
      'beautyEffect': 'Beauty',
      'effect': 'AR Effects',
      'background': 'Backgrounds',
      'game': 'Games',
      'beauty': 'Legacy Beauty',
      'unknown': 'Other',
    };
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF17111F),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final query = searchQuery.trim().toLowerCase();
          final visibleFilters = _nosmaiFilters.where((filter) {
            final matchesCategory = selectedCategory == 'all' ||
                filter.filterCategory.name == selectedCategory;
            final searchable = '${filter.displayName} ${filter.name} ${filter.description} '
                '${filter.category ?? ''} ${(filter.tags ?? const <String>[]).join(' ')}'
                .toLowerCase();
            return matchesCategory && (query.isEmpty || searchable.contains(query));
          }).toList();
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(context).size.height * .86,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
                  child: Row(children: [
                    const Expanded(child: Text('NOSMAI FILTER & EFFECT LIBRARY',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: .4))),
                    IconButton(onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(Icons.close, color: Colors.white70)),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                  child: TextField(
                    onChanged: (value) => setSheetState(() => searchQuery = value),
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Search filters, makeup, effects…',
                      hintStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                      prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFFFFD58A)),
                      filled: true, fillColor: const Color(0xFF2A2038),
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none),
                    ),
                  ),
                ),
                SizedBox(
                  height: 42,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    children: categories.entries.map((entry) => Padding(
                      padding: const EdgeInsets.only(right: 7),
                      child: ChoiceChip(
                        label: Text(entry.value),
                        selected: selectedCategory == entry.key,
                        onSelected: (_) => setSheetState(() => selectedCategory = entry.key),
                        selectedColor: const Color(0xFF7752C8),
                        backgroundColor: const Color(0xFF2A2038),
                        labelStyle: TextStyle(color: Colors.white,
                          fontSize: 10, fontWeight: selectedCategory == entry.key
                              ? FontWeight.w900 : FontWeight.w600),
                        side: BorderSide(color: selectedCategory == entry.key
                            ? const Color(0xFFFFD58A) : Colors.white24),
                      ),
                    )).toList(),
                  ),
                ),
                if (_loadingNosmaiFilters)
                  const Padding(padding: EdgeInsets.only(top: 6),
                    child: LinearProgressIndicator(minHeight: 2)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
                  child: Align(alignment: Alignment.centerLeft,
                    child: Text('${visibleFilters.length} AVAILABLE • ${_applyingNosmaiFilter ? 'APPLYING…' : 'TAP TO DOWNLOAD & APPLY'}',
                      style: const TextStyle(color: Colors.white60, fontSize: 9,
                        fontWeight: FontWeight.w800, letterSpacing: .5))),
                ),
                Expanded(
                  child: visibleFilters.isEmpty
                      ? Center(child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            _nosmaiFilters.isEmpty ? _filterCatalogMessage : 'No Nosmai items match this search/category.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                        ))
                      : GridView.builder(
                          padding: const EdgeInsets.all(12),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3, crossAxisSpacing: 10,
                            mainAxisSpacing: 12, childAspectRatio: .72,
                          ),
                          itemCount: visibleFilters.length,
                          itemBuilder: (context, index) {
                            final filter = visibleFilters[index];
                            final selected = _activeNosmaiFilter?.id == filter.id &&
                                _activeNosmaiFilter?.type == filter.type;
                            return InkWell(
                              onTap: _applyingNosmaiFilter ? null : () {
                                Navigator.pop(sheetContext);
                                unawaited(_selectNosmaiFilter(filter));
                              },
                              borderRadius: BorderRadius.circular(13),
                              child: Column(children: [
                                Expanded(
                                  child: Container(
                                    width: double.infinity,
                                    clipBehavior: Clip.antiAlias,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF30253D),
                                      borderRadius: BorderRadius.circular(13),
                                      border: Border.all(
                                        color: selected ? const Color(0xFF8DE7E0) : Colors.white24,
                                        width: selected ? 2 : 1,
                                      ),
                                    ),
                                    child: NosmaiFilterPreview(
                                      filter: filter, width: 150, height: 170,
                                      fit: BoxFit.cover,
                                      placeholder: (_) => const Center(
                                        child: Icon(Icons.auto_awesome, color: Colors.white54)),
                                      errorBuilder: (_) => const Center(
                                        child: Icon(Icons.image_not_supported_outlined, color: Colors.white54)),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(filter.displayName, maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white,
                                    fontSize: 10, fontWeight: FontWeight.w800)),
                                Text(categories[filter.filterCategory.name] ??
                                    filter.filterCategory.name,
                                  maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white54, fontSize: 8)),
                              ]),
                            );
                          },
                        ),
                ),
                if (_applyingNosmaiFilter)
                  const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text('Downloading and applying selected Nosmai package…',
                      style: TextStyle(color: Color(0xFFFFD58A), fontSize: 10))),
              ]),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openRealEffects() async {
    if (!_cameraPreviewReady || !_nosmaiInitialized) {
      _message('Nosmai camera preview is not ready yet.');
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF21172E),
      builder: (sheetContext) => StatefulBuilder(builder: (context, setSheetState) {
        return SafeArea(child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(18, 18, 18, MediaQuery.of(context).padding.bottom + 22),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('NOSMAI BEAUTY & MAKEUP', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: .7)),
            if (!_beautyPrepared)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_beautyError ?? 'Beauty & Makeup is not enabled for this Nosmai project.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFFFFC078), fontSize: 11)),
              ),
            const SizedBox(height: 12),
            _beautySlider('Skin smoothing', _smoothing, (v) { setSheetState(() {}); unawaited(_applyBeauty(smoothing: v)); }),
            _beautySlider('Skin whitening', _whitening, (v) { setSheetState(() {}); unawaited(_applyBeauty(whitening: v)); }),
            _beautySlider('Sharpening', _glow, (v) { setSheetState(() {}); unawaited(_applyBeauty(glow: v)); }),
            _beautySlider('Teeth whitening', _teethWhitening, (v) { setSheetState(() {}); unawaited(_applyBeauty(teethWhitening: v)); }),
            _beautySlider('Face reshape', (_faceSlim + 1) / 2, (v) { setSheetState(() {}); unawaited(_applyBeauty(faceSlim: v * 2 - 1)); }),
            const SizedBox(height: 10),
            const Align(alignment: Alignment.centerLeft,
              child: Text('MAKEUP LOOKS', style: TextStyle(color: Color(0xFFFFD58A), fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .8))),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              ChoiceChip(label: const Text('NATURAL'), selected: _makeupPreset == 1,
                onSelected: _beautyPrepared && !_recording ? (_) { setSheetState(() {}); unawaited(_applyMakeupLook(1)); } : null),
              ChoiceChip(label: const Text('SOFT GLAM'), selected: _makeupPreset == 2,
                onSelected: _beautyPrepared && !_recording ? (_) { setSheetState(() {}); unawaited(_applyMakeupLook(2)); } : null),
              ChoiceChip(label: const Text('GLAM'), selected: _makeupPreset == 3,
                onSelected: _beautyPrepared && !_recording ? (_) { setSheetState(() {}); unawaited(_applyMakeupLook(3)); } : null),
            ]),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: OutlinedButton(
              onPressed: !_beautyPrepared || _recording ? null : () async {
                await NosmaiFlutter.instance.removeAllBeautyEffects();
                await NosmaiFlutter.instance.applySkinSmoothing(0);
                await NosmaiFlutter.instance.applySkinWhitening(0);
                await NosmaiFlutter.instance.applySharpening(0);
                await NosmaiFlutter.instance.applyTeethWhitening(0);
                await NosmaiFlutter.instance.setReshape(type: NosmaiReshapeType.faceSlim, value: 0);
                if (mounted) setState(() {
                  _smoothing = 0; _whitening = 0; _glow = 0;
                  _teethWhitening = 0; _faceSlim = 0; _makeupPreset = 0;
                });
                setSheetState(() {});
              },
              child: const Text('RESET BEAUTY & MAKEUP'),
            )),
          ]),
        ));
      }),
    );
  }

  Future<void> _capturePhotoWithEffects() async {
    if (!_cameraPreviewReady || !_nosmaiInitialized || _recording) return;
    try {
      final result = await NosmaiFlutter.instance.capturePhoto();
      if (!result.success) throw StateError(result.error ?? 'Nosmai photo capture failed.');
      Uint8List? bytes;
      if (result.imagePath != null && await File(result.imagePath!).exists()) {
        bytes = await File(result.imagePath!).readAsBytes();
      } else if (result.imageData != null) {
        bytes = Uint8List.fromList(result.imageData!);
      }
      if (bytes == null || bytes.isEmpty) throw StateError('Nosmai returned an empty photo.');
      final dir = await getTemporaryDirectory();
      final path = result.imagePath ?? '${dir.path}/zoonl_nosmai_photo_${DateTime.now().microsecondsSinceEpoch}.jpg';
      if (result.imagePath == null) await File(path).writeAsBytes(bytes, flush: true);
      _mediaPath = path;
      _photoBytes = bytes;
      _isPhoto = true;
      _recordedWithBeauty = true;
      await _disposeCamera();
      await _openEditor();
    } catch (error) {
      _message('Photo capture failed: $error');
    }
  }

  Future<void> _startRecording() async {
    if (!_cameraPreviewReady || !_nosmaiInitialized || _recording || _stoppingRecording || _countingDown) {
      _message('Nosmai camera preview is not ready yet.');
      return;
    }
    final micPermission = await Permission.microphone.request();
    if (!micPermission.isGranted) {
      _message('Microphone permission is required to record a video.');
      return;
    }
    if (!mounted || !_cameraPreviewReady) return;
    setState(() { _countingDown = true; _countdownValue = 3; });
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (!mounted || !_cameraPreviewReady) {
        timer.cancel();
        if (mounted) setState(() => _countingDown = false);
        return;
      }
      if (_countdownValue > 1) { setState(() => _countdownValue--); return; }
      timer.cancel();
      _countdownTimer = null;
      setState(() => _countingDown = false);
      await _beginNativeRecording();
    });
  }

  Future<void> _beginNativeRecording() async {
    if (!_cameraPreviewReady || _recording || _stoppingRecording) return;
    try {
      final started = await NosmaiFlutter.instance.startRecording();
      if (!started) throw StateError('Nosmai did not start recording. Wait for the camera preview to become ready.');
      _recordingUsedBeauty = _activeNosmaiFilter != null || _smoothing > 0 || _whitening > 0 ||
          _glow > 0 || _teethWhitening > 0 || _faceSlim != 0 || _makeupPreset != 0;
      _recordWatch = Stopwatch()..start();
      if (mounted) setState(() { _recording = true; _recordSeconds = 0; });
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _recording) {
          final elapsed = _recordWatch?.elapsed.inSeconds ?? 0;
          setState(() => _recordSeconds = elapsed.clamp(0, _maxRecordingSeconds));
          if (elapsed >= _maxRecordingSeconds) unawaited(_stopRecording());
        }
      });
    } catch (error) { _message('Recording could not start: $error'); }
  }
  Future<void> _stopRecording() async {
    if (!_recording || _stoppingRecording) return;
    _stoppingRecording = true;
    if (mounted) setState(() {});
    _recordTimer?.cancel();
    _recordTimer = null;
    try {
      final result = await NosmaiFlutter.instance.stopRecording();
      _recordWatch?.stop();
      if (!result.success || result.videoPath == null) {
        throw StateError(result.error ?? 'Nosmai could not finalize the video.');
      }
      if (result.duration < 1) {
        try { await File(result.videoPath!).delete(); } catch (_) {}
        _message('Record for at least one second before editing.');
        return;
      }
      final recordedFile = File(result.videoPath!);
      if (!await recordedFile.exists() || await recordedFile.length() < 1024) {
        throw StateError('Nosmai returned an incomplete recording file.');
      }
      _mediaPath = result.videoPath!;
      _isPhoto = false;
      _recordedWithBeauty = _recordingUsedBeauty;
      await _disposeCamera();
      await _openEditor();
      if (mounted && _showEditor) {
        _message('Nosmai recording finalized. Review the clip, then tap PUBLISH SHORT.');
      }
    } catch (error) {
      _message('Recording could not be saved: $error');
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
    final duration = _trimEnd - _trimStart;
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

    // Do not re-encode a normal recording just to upload it. The editor's
    // native export is only needed when the user actually trims, changes speed,
    // or adds music. This avoids an unnecessary failure point on the default
    // record -> publish path.
    final sourceDuration = _editorPlayer?.value.duration.inMilliseconds ?? 0;
    final isFullLength = _trimStart <= 0.01 &&
        sourceDuration > 0 &&
        _trimEnd >= sourceDuration / 1000.0 - 0.08;
    final inputExtension = inputPath.split('.').last.toLowerCase();
    const storageVideoExtensions = <String>{'mp4', 'm4v', 'mov', 'webm'};
    if (isFullLength && _speed == 1 && _musicPath == null &&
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
        trimEnd: Duration(milliseconds: (_trimEnd * 1000).round()),
        speedMultiplier: _speed,
      ),
      onProgress: (progress) {
        if (mounted) setState(() => _exportProgress = progress.clamp(0.0, 1.0).toDouble());
      },
    );
    final editedFile = File(editedPath);
    if (!await editedFile.exists() || await editedFile.length() < 1024) {
      throw StateError('Video editor returned an empty export file.');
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
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) throw StateError('Photo export failed.');
    return data.buffer.asUint8List();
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
      List<String> followedIds = <String>[];
      if (widget.followingOnly) {
        final current = _userId;
        if (current != null) {
          final follows = await _db.from('user_follows')
              .select('following_id').eq('follower_id', current);
          followedIds = List<Map<String, dynamic>>.from(follows)
              .map((row) => row['following_id'].toString()).toList();
        }
      }
      var query = _db.from('short_videos')
          .select('id,user_id,storage_path,video_url,caption,filter_name,duration_seconds,media_type,likes_count,created_at,is_filter_baked')
          .eq('is_public', true);
      if (widget.followingOnly) {
        if (followedIds.isEmpty) {
          if (mounted) setState(() { _feed = <Map<String, dynamic>>[]; _activeFeedIndex = 0; });
          return;
        }
        query = query.inFilter('user_id', followedIds);
      }
      final rows = await query.order('created_at', ascending: false).limit(80);
      final videos = List<Map<String, dynamic>>.from(rows);
      final ids = videos.map((row) => row['user_id'].toString()).toSet().toList();
      // Public feed identity must come only from the public profile view.
      // The private profiles table intentionally limits reads to the owner.
      final publicProfiles = ids.isEmpty ? <Map<String, dynamic>>[] :
        List<Map<String, dynamic>>.from(await _db.from('user_public_profiles')
          .select('user_id,zoonl_id,display_name,username,avatar_url').inFilter('user_id', ids));
      final publicById = <String, Map<String, dynamic>>{
        for (final profile in publicProfiles) profile['user_id'].toString(): profile,
      };
      final likedIds = <String>{};
      final current = _userId;
      final followingSet = <String>{};
      if (current != null && videos.isNotEmpty) {
        final likes = await _db.from('short_video_likes').select('video_id').eq('user_id', current);
        for (final like in likes) { likedIds.add(like['video_id'].toString()); }
        final follows = await _db.from('user_follows').select('following_id')
            .eq('follower_id', current).inFilter('following_id', ids);
        for (final follow in follows) { followingSet.add(follow['following_id'].toString()); }
      }
      final liveRows = videos.isEmpty ? <Map<String, dynamic>>[] :
          List<Map<String, dynamic>>.from(await _db.from('live_rooms')
              .select('id,owner_id,room_type').eq('is_live', true)
              .eq('is_private', false).eq('is_locked', false)
              .inFilter('owner_id', ids)
              .order('created_at', ascending: false));
      final liveByOwner = <String, Map<String, dynamic>>{};
      for (final room in liveRows) {
        liveByOwner.putIfAbsent(room['owner_id'].toString(), () => room);
      }
      _followingIds
        ..clear()
        ..addAll(followingSet);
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
      if (mounted) setState(() {
        _feed = videos;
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

  Widget _buildStudio() {
    return LayoutBuilder(builder: (context, constraints) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xFF090812)),
          if (_cameraMounted && _nosmaiInitialized)
            RepaintBoundary(child: NosmaiCameraPreview(
              onInitialized: _onNosmaiPreviewInitialized,
              onError: (error) {
                if (mounted) setState(() {
                  _beautyError = error;
                  _cameraLoading = false;
                });
              },
            ))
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
                    onPressed: !_cameraPreviewReady || _recording || _countingDown || _applyingNosmaiFilter
                        ? null : _showAllNosmaiFilters,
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
                    label: const Text('BEGIN BEAUTY • MAKEUP • LENS • ACCESSORIES'),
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
