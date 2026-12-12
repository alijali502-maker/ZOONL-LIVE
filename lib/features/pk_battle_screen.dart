
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:livekit_client/livekit_client.dart' show Room, RoomOptions, VideoTrack, VideoTrackRenderer, RemoteAudioTrack, LocalVideoTrack, LocalAudioTrack, TrackSource, CameraCaptureOptions, CameraPosition;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/zoonl_theme.dart';

enum PkMode { friend, sixPlayer, random }

class PkBattleScreen extends StatefulWidget {
  final String currentUserName;
  final String currentUserId;
  final String roomId;
  final bool canCreateBattle;
  final LocalVideoTrack? sourceVideoTrack;
  final LocalAudioTrack? sourceAudioTrack;
  final bool sourceCameraEnabled;
  final bool sourceMicEnabled;
  const PkBattleScreen({
    super.key,
    required this.currentUserName,
    required this.currentUserId,
    required this.roomId,
    this.canCreateBattle = true,
    this.sourceVideoTrack,
    this.sourceAudioTrack,
    this.sourceCameraEnabled = true,
    this.sourceMicEnabled = true,
  });
  @override
  State<PkBattleScreen> createState() => _PkBattleScreenState();
}

class _PkBattleScreenState extends State<PkBattleScreen> {
  final SupabaseClient _db = Supabase.instance.client;
  final TextEditingController _opponentId = TextEditingController();
  final TextEditingController _brandName = TextEditingController();
  Timer? _poller;
  bool _loading = true;
  bool _busy = false;
  bool _refreshing = false;
  bool _waitingRandom = false;
  bool _finishing = false;
  bool _ignoreLatestBattle = false;
  PkMode _mode = PkMode.friend;
  int _duration = 5;
  int? _battleId;
  Map<String,dynamic>? _battle;
  List<Map<String,dynamic>> _participants = [];
  List<Map<String,dynamic>> _invitations = [];
  Map<String,Map<String,dynamic>> _profiles = {};
  String? _error;
  Room? _pkRoom;
  int? _pkRoomBattleId;
  bool _pkConnecting = false;
  bool _pkMicEnabled = true;
  bool _pkCameraEnabled = true;
  String? _pkMediaError;
  LocalVideoTrack? _pkLocalVideoTrack;
  LocalAudioTrack? _pkLocalAudioTrack;
  final Set<String> _mutedPkRemoteIds = <String>{};

  String? get _uid => _db.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _load();
    _poller = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_waitingRandom) {
        _pollRandomQueue();
      } else {
        _load(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _poller?.cancel();
    unawaited(_disconnectPkMedia());
    _opponentId.dispose();
    _brandName.dispose();
    super.dispose();
  }

  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _load({bool silent = false}) async {
    final uid = _uid;
    if (uid == null || _refreshing) return;
    _refreshing = true;
    if (!silent && mounted) setState(() { _loading = true; _error = null; });
    try {
      final mineRaw = await _db.from('pk_participants')
          .select('battle_id,team_number,score,status,joined_at')
          .eq('user_id', uid)
          .order('joined_at', ascending: false)
          .limit(12);
      final mine = mineRaw.map((e) => Map<String,dynamic>.from(e)).toList();
      Map<String,dynamic>? battle;
      List<Map<String,dynamic>> participants = [];
      final id = _ignoreLatestBattle ? null : (_battleId ?? (mine.isEmpty ? null : (mine.first['battle_id'] as num).toInt()));
      if (id != null) {
        final battleRaw = await _db.from('pk_battles').select('*').eq('id', id).maybeSingle();
        if (battleRaw != null) {
          battle = Map<String,dynamic>.from(battleRaw);
          final participantRaw = await _db.from('pk_participants')
              .select('battle_id,user_id,team_number,score,status,joined_at')
              .eq('battle_id', id)
              .order('team_number')
              .order('joined_at');
          participants = participantRaw.map((e) => Map<String,dynamic>.from(e)).toList();
        }
      }

      final inviteRaw = await _db.from('pk_invitations')
          .select('id,battle_id,inviter_id,created_at')
          .eq('invited_user_id', uid)
          .eq('invitation_status', 'pending')
          .order('created_at', ascending: false)
          .limit(20);
      final invitations = inviteRaw.map((e) => Map<String,dynamic>.from(e)).toList();

      final ids = <String>{
        ...participants.map((e) => (e['user_id'] ?? '').toString()),
        ...invitations.map((e) => (e['inviter_id'] ?? '').toString()),
      }..removeWhere((e) => e.isEmpty);
      final profiles = <String,Map<String,dynamic>>{};
      if (ids.isNotEmpty) {
        final profileRaw = await _db.from('user_public_profiles')
            .select('user_id,zoonl_id,display_name,username,avatar_url')
            .inFilter('user_id', ids.toList());
        for (final row in profileRaw) {
          final data = Map<String,dynamic>.from(row);
          profiles[(data['user_id'] ?? '').toString()] = data;
        }
      }
      if (!mounted) return;
      setState(() {
        _battleId = battle == null ? null : (battle['id'] as num).toInt();
        _battle = battle;
        _participants = participants;
        _invitations = invitations;
        _profiles = profiles;
        _loading = false;
        _error = null;
      });
      if (battle != null && (battle['battle_status'] == 'waiting' || battle['battle_status'] == 'active') &&
          participants.any((p) => p['user_id']?.toString() == uid)) {
        unawaited(_connectPkMedia((battle['id'] as num).toInt()));
      } else {
        unawaited(_disconnectPkMedia());
      }
      if (battle != null && battle['battle_status'] == 'active' && _remainingSeconds == 0) {
        _finishBattle();
      }
    } catch (e) {
      if (mounted && !silent) setState(() { _loading = false; _error = e.toString(); });
    } finally {
      _refreshing = false;
    }
  }

  int get _remainingSeconds {
    if (_battle == null || _battle!['battle_status'] != 'active') return 0;
    final start = DateTime.tryParse((_battle!['started_at'] ?? '').toString());
    final duration = (_battle!['duration_minutes'] as num?)?.toInt() ?? 5;
    if (start == null) return duration * 60;
    final end = start.add(Duration(minutes: duration));
    final seconds = end.difference(DateTime.now().toUtc()).inSeconds;
    return seconds < 0 ? 0 : seconds;
  }

  String get _countdown {
    final seconds = _remainingSeconds;
    return (seconds ~/ 60).toString().padLeft(2,'0') + ':' +
        (seconds % 60).toString().padLeft(2,'0');
  }

  Future<void> _createBattle() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final brand = _brandName.text.trim();
      final raw = await _db.rpc('pk_create_live_battle', params: {
        'p_battle_type': _mode == PkMode.friend ? 'friend' : 'multi',
        'p_max_participants': _mode == PkMode.friend ? 2 : 6,
        'p_duration_minutes': _duration,
        'p_room_id': widget.roomId,
        'p_brand_name': brand.isEmpty ? null : brand,
      });
      final id = raw is num ? raw.toInt() : int.parse(raw.toString());
      setState(() { _battleId = id; _waitingRandom = false; _ignoreLatestBattle = false; });
      _message(brand.isEmpty ? 'PK room created. Invite your opponents.' : 'Brand PK room created. Invite your opponents.');
      await _load();
    } catch (e) {
      _message('PK could not be created: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _joinRandomQueue() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final raw = await _db.rpc('pk_join_random_queue');
      if (raw == null) {
        setState(() { _waitingRandom = true; _battleId = null; _battle = null; _ignoreLatestBattle = false; });
        _message('Searching for a random PK opponent. You can leave the queue at any time.');
      } else {
        final id = raw is num ? raw.toInt() : int.parse(raw.toString());
        setState(() { _battleId = id; _waitingRandom = false; _ignoreLatestBattle = false; });
        await _load();
      }
    } catch (e) {
      _message('Random matchmaking failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pollRandomQueue() async {
    if (!_waitingRandom || _busy || _refreshing) return;
    try {
      final raw = await _db.rpc('pk_join_random_queue');
      if (raw != null) {
        final id = raw is num ? raw.toInt() : int.parse(raw.toString());
        if (!mounted) return;
        setState(() { _battleId = id; _waitingRandom = false; });
        await _load();
      }
    } catch (_) {}
  }

  Future<void> _leaveRandomQueue() async {
    try {
      await _db.rpc('pk_leave_random_queue');
      if (mounted) setState(() => _waitingRandom = false);
      _message('Random PK queue left.');
    } catch (e) { _message('Could not leave queue: $e'); }
  }

  Future<void> _inviteById() async {
    if (_battleId == null) return;
    _opponentId.clear();
    final id = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFFFFFBFF),
      title: const Text('Invite by ZOONL ID', style: TextStyle(color: Color(0xFF50366F), fontWeight: FontWeight.w900)),
      content: TextField(controller: _opponentId, keyboardType: TextInputType.number,
        decoration: const InputDecoration(labelText: 'Opponent ZOONL ID')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCEL')),
        FilledButton(onPressed: () => Navigator.pop(ctx, _opponentId.text.trim()), child: const Text('SEND INVITE')),
      ],
    ));
    if (id == null || id.isEmpty) return;
    try {
      await _db.rpc('pk_invite_user', params: {'p_battle_id': _battleId, 'p_target_zoonl_id': id});
      _message('PK invitation sent to ZOONL ID ' + id + '.');
      await _load();
    } catch (e) { _message('Invitation failed: $e'); }
  }

  Future<List<Map<String,dynamic>>> _loadFriends() async {
    final uid = _uid;
    if (uid == null) return [];
    final rows = await _db.from('friendships').select('user_one,user_two')
        .or('user_one.eq.$uid,user_two.eq.$uid');
    final ids = <String>{};
    for (final row in rows) {
      final one = (row['user_one'] ?? '').toString();
      final two = (row['user_two'] ?? '').toString();
      final friend = one == uid ? two : one;
      if (friend.isNotEmpty && friend != uid) ids.add(friend);
    }
    if (ids.isEmpty) return [];
    final profiles = await _db.from('user_public_profiles')
        .select('user_id,zoonl_id,display_name,username,avatar_url')
        .inFilter('user_id', ids.toList())
        .order('display_name');
    return profiles.map((e) => Map<String,dynamic>.from(e))
        .where((e) => (e['zoonl_id'] ?? '').toString().isNotEmpty).toList();
  }

  Future<void> _inviteFriends() async {
    if (_battleId == null) return;
    try {
      final friends = await _loadFriends();
      if (friends.isEmpty) { _message('No friends with a ZOONL ID were found.'); return; }
      final selected = await showDialog<List<String>>(context: context, builder: (ctx) {
        final chosen = <String>{};
        return StatefulBuilder(builder: (ctx,setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFFFFFBFF),
          title: const Text('Invite Friends to PK'),
          content: SizedBox(width: 440,height: 380,child: ListView(children: [
            for (final friend in friends)
              CheckboxListTile(
                value: chosen.contains((friend['zoonl_id'] ?? '').toString()),
                onChanged: (value) => setDialogState(() {
                  final id = (friend['zoonl_id'] ?? '').toString();
                  if (value == true) chosen.add(id); else chosen.remove(id);
                }),
                secondary: CircleAvatar(
                  backgroundImage: (friend['avatar_url'] ?? '').toString().startsWith('http')
                      ? NetworkImage(friend['avatar_url'].toString()) : null,
                  child: (friend['avatar_url'] ?? '').toString().startsWith('http') ? null : const Icon(Icons.person),
                ),
                title: Text((friend['display_name'] ?? friend['username'] ?? 'ZOONL Friend').toString()),
                subtitle: Text('ZOONL ID ' + (friend['zoonl_id'] ?? '').toString()),
              ),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCEL')),
            FilledButton(onPressed: () => Navigator.pop(ctx, chosen.toList()), child: Text('INVITE ' + chosen.length.toString())),
          ],
        ));
      });
      if (selected == null || selected.isEmpty) return;
      var sent = 0;
      for (final id in selected) {
        try {
          await _db.rpc('pk_invite_user', params: {'p_battle_id': _battleId, 'p_target_zoonl_id': id});
          sent++;
        } catch (_) {}
      }
      _message('Sent ' + sent.toString() + ' PK invitation(s).');
      await _load();
    } catch (e) { _message('Friend list could not load: $e'); }
  }

  Future<void> _respond(int invitationId, bool accept) async {
    try {
      final raw = await _db.rpc('pk_respond_invitation', params: {
        'p_invitation_id': invitationId, 'p_accept': accept,
      });
      final id = raw is num ? raw.toInt() : int.tryParse(raw.toString());
      if (accept && id != null) setState(() { _battleId = id; _ignoreLatestBattle = false; });
      _message(accept ? 'PK invitation accepted.' : 'PK invitation declined.');
      await _load();
    } catch (e) { _message('Invitation response failed: $e'); }
  }

  Future<void> _startBattle() async {
    if (_battleId == null) return;
    try {
      final result = await _db.rpc('pk_start_battle', params: {'p_battle_id': _battleId});
      _message(result.toString());
      await _load();
    } catch (e) { _message('PK could not start: $e'); }
  }

  Future<void> _connectPkMedia(int battleId) async {
    if (_pkRoomBattleId == battleId && _pkRoom != null) return;
    if (_pkConnecting) return;
    _pkConnecting = true;
    try {
      await _disconnectPkMedia();
      final micPermission = await Permission.microphone.request();
      final cameraPermission = await Permission.camera.request();
      final response = await _db.functions.invoke('livekit-token',
        body: {'pk_battle_id': battleId});
      final data = Map<String, dynamic>.from(response.data as Map);
      final room = Room();
      _pkRoom = room;
      _pkRoomBattleId = battleId;
      room.addListener(_onPkRoomChanged);
      await room.connect(
        data['url'] as String,
        data['token'] as String,
        roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true),
      );
      final localParticipant = room.localParticipant;
      final sourceVideo = widget.sourceVideoTrack;
      final sourceAudio = widget.sourceAudioTrack;

      // Clone the already-running live tracks when the participant is
      // broadcasting elsewhere. This avoids opening the same camera/mic
      // hardware a second time for the PK room.
      if (cameraPermission.isGranted && sourceVideo != null && widget.sourceCameraEnabled) {
        final clonedStream = await sourceVideo.mediaStream.clone();
        final clonedVideos = clonedStream.getVideoTracks();
        if (clonedVideos.isNotEmpty) {
          final clonedTrack = LocalVideoTrack(
            TrackSource.camera, clonedStream, clonedVideos.first, sourceVideo.currentOptions);
          _pkLocalVideoTrack = clonedTrack;
          await localParticipant?.publishVideoTrack(clonedTrack);
        } else {
          await clonedStream.dispose();
        }
      } else if (sourceVideo == null && cameraPermission.isGranted) {
        await localParticipant?.setCameraEnabled(true,
          cameraCaptureOptions: const CameraCaptureOptions(
            cameraPosition: CameraPosition.front, maxFrameRate: 24));
      } else {
        await localParticipant?.setCameraEnabled(false);
      }

      if (micPermission.isGranted && sourceAudio != null && widget.sourceMicEnabled) {
        final clonedStream = await sourceAudio.mediaStream.clone();
        final clonedAudios = clonedStream.getAudioTracks();
        if (clonedAudios.isNotEmpty) {
          final clonedTrack = LocalAudioTrack(
            TrackSource.microphone, clonedStream, clonedAudios.first, sourceAudio.currentOptions);
          _pkLocalAudioTrack = clonedTrack;
          await localParticipant?.publishAudioTrack(clonedTrack);
        } else {
          await clonedStream.dispose();
        }
      } else if (sourceAudio == null) {
        await localParticipant?.setMicrophoneEnabled(micPermission.isGranted);
      } else {
        await localParticipant?.setMicrophoneEnabled(false);
      }

      if (mounted) setState(() {
        _pkMicEnabled = micPermission.isGranted &&
            (sourceAudio == null || widget.sourceMicEnabled);
        _pkCameraEnabled = cameraPermission.isGranted &&
            (sourceVideo == null || widget.sourceCameraEnabled);
        _pkMediaError = null;
      });
    } catch (error) {
      if (mounted) setState(() => _pkMediaError = error.toString());
      await _disconnectPkMedia();
    } finally {
      _pkConnecting = false;
    }
  }

  void _onPkRoomChanged() {
    final room = _pkRoom;
    if (room != null && _mutedPkRemoteIds.isNotEmpty) {
      for (final participant in room.remoteParticipants.values) {
        if (!_mutedPkRemoteIds.contains(participant.identity)) continue;
        for (final publication in participant.audioTrackPublications) {
          final track = publication.track;
          if (track is RemoteAudioTrack) track.mediaStreamTrack.enabled = false;
        }
      }
    }
    if (mounted) setState(() {});
  }

  void _togglePkRemoteMute(String identity) {
    final participant = _pkRoom?.remoteParticipants[identity];
    if (participant == null) return;
    final mute = !_mutedPkRemoteIds.contains(identity);
    for (final publication in participant.audioTrackPublications) {
      final track = publication.track;
      if (track is RemoteAudioTrack) track.mediaStreamTrack.enabled = !mute;
    }
    if (mounted) setState(() {
      if (mute) { _mutedPkRemoteIds.add(identity); }
      else { _mutedPkRemoteIds.remove(identity); }
    });
  }

  Future<void> _disconnectPkMedia() async {
    final room = _pkRoom;
    _pkRoom = null;
    _pkRoomBattleId = null;
    if (room == null) return;
    room.removeListener(_onPkRoomChanged);
    try { await room.disconnect(); } catch (_) {}
    try { await _pkLocalVideoTrack?.stop(); } catch (_) {}
    try { await _pkLocalAudioTrack?.stop(); } catch (_) {}
    _pkLocalVideoTrack = null;
    _pkLocalAudioTrack = null;
    room.dispose();
  }

  Future<void> _togglePkMic() async {
    final participant = _pkRoom?.localParticipant;
    if (participant == null) return;
    final next = !_pkMicEnabled;
    try {
      await participant.setMicrophoneEnabled(next);
      if (mounted) setState(() => _pkMicEnabled = next);
    } catch (error) { _message('Microphone control failed: $error'); }
  }

  Future<void> _togglePkCamera() async {
    final participant = _pkRoom?.localParticipant;
    if (participant == null) return;
    final next = !_pkCameraEnabled;
    try {
      await participant.setCameraEnabled(next,
        cameraCaptureOptions: next ? const CameraCaptureOptions(
          cameraPosition: CameraPosition.front, maxFrameRate: 24) : null);
      if (mounted) setState(() => _pkCameraEnabled = next);
    } catch (error) { _message('Camera control failed: $error'); }
  }

  VideoTrack? _localPkVideoTrack() {
    final publications = _pkRoom?.localParticipant?.videoTrackPublications;
    if (publications == null) return null;
    for (final publication in publications) {
      final track = publication.track;
      if (track is VideoTrack) return track;
    }
    return null;
  }

  Widget _pkVideoTile({
    required String userId,
    required String label,
    required VideoTrack? track,
    bool local = false,
    bool muted = false,
    VoidCallback? onToggleMute,
  }) {
    final profile = _profiles[userId] ?? const <String, dynamic>{};
    final avatar = (profile['avatar_url'] ?? '').toString();
    return Container(
      height: 220,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF21172F),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: local ? const Color(0xFFFFD98A) : const Color(0xFF9CCED0), width: 1.5),
      ),
      child: Stack(fit: StackFit.expand, children: [
        if (track != null)
          VideoTrackRenderer(track)
        else if (avatar.startsWith('http'))
          Image.network(avatar, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF302044),
              child: Icon(Icons.person, color: Colors.white54, size: 52)))
        else
          const ColoredBox(color: Color(0xFF302044),
            child: Icon(Icons.person, color: Colors.white54, size: 52)),
        if (!local && onToggleMute != null)
          Positioned(top: 3, right: 3,
            child: IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              padding: EdgeInsets.zero,
              onPressed: onToggleMute,
              style: IconButton.styleFrom(backgroundColor: const Color(0xCC1B1428)),
              icon: Icon(muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                color: muted ? const Color(0xFFFFB0A8) : Colors.white, size: 18),
            )),
        Positioned(left: 7, right: 7, bottom: 7,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(color: const Color(0xCC1B1428), borderRadius: BorderRadius.circular(10)),
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
          )),
      ]),
    );
  }

  List<Widget> _buildPkVideoTiles() {
    final room = _pkRoom;
    final tiles = <Widget>[
      _pkVideoTile(
        userId: _uid ?? widget.currentUserId,
        label: '${widget.currentUserName} • YOU',
        track: _localPkVideoTrack(),
        local: true,
      ),
    ];
    if (room != null) {
      for (final participant in room.remoteParticipants.values) {
        VideoTrack? track;
        for (final publication in participant.videoTrackPublications) {
          final candidate = publication.track;
          if (publication.subscribed && candidate is VideoTrack) {
            track = candidate;
            break;
          }
        }
        tiles.add(_pkVideoTile(
          userId: participant.identity,
          label: _displayName(participant.identity),
          track: track,
          muted: _mutedPkRemoteIds.contains(participant.identity),
          onToggleMute: () => _togglePkRemoteMute(participant.identity),
        ));
      }
    }
    if (tiles.length == 1 && _battle?['battle_status'] == 'waiting') {
      tiles.add(Container(
        decoration: BoxDecoration(color: const Color(0xFF241A32),
          borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0x66FFFFFF))),
        child: const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.hourglass_top_rounded, color: Color(0xFFFFE0A0), size: 34),
          SizedBox(height: 7),
          Text('WAITING FOR OPPONENT', textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w900)),
        ])),
      ));
    }
    return tiles;
  }

  Widget _pkMediaStage() {
    final room = _pkRoom;
    final tiles = _buildPkVideoTiles();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF322344),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x88E6C47A)),
      ),
      child: Column(children: [
        Row(children: [
          const Expanded(child: Text('LIVE PK VIDEO • BOTH SIDES',
            style: TextStyle(color: Color(0xFFFFE0A0), fontWeight: FontWeight.w900, fontSize: 11))),
          if (_pkConnecting || room == null)
            const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70)),
        ]),
        if (_pkMediaError != null)
          Padding(padding: const EdgeInsets.symmetric(vertical: 7),
            child: Text('Camera connection: $_pkMediaError',
              style: const TextStyle(color: Color(0xFFFFB5B5), fontSize: 10))),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          childAspectRatio: .78,
          children: tiles,
        ),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          FilledButton.icon(
            onPressed: room == null ? null : _togglePkMic,
            icon: Icon(_pkMicEnabled ? Icons.mic : Icons.mic_off),
            label: Text(_pkMicEnabled ? 'MUTE MIC' : 'UNMUTE MIC'),
            style: FilledButton.styleFrom(backgroundColor: _pkMicEnabled ? const Color(0xFF6C558B) : Colors.redAccent),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: room == null ? null : _togglePkCamera,
            icon: Icon(_pkCameraEnabled ? Icons.videocam : Icons.videocam_off),
            label: Text(_pkCameraEnabled ? 'CAMERA ON' : 'CAMERA OFF'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF4D8290)),
          ),
        ]),
      ]),
    );
  }

  Future<void> _finishBattle() async {
    if (_battleId == null || _finishing) return;
    _finishing = true;
    try {
      final result = await _db.rpc('pk_finish_battle', params: {'p_battle_id': _battleId});
      _message(result.toString());
      await _load();
    } catch (e) { _message('PK result could not be saved: $e'); }
    finally { _finishing = false; }
  }

  String _displayName(String uid) {
    final p = _profiles[uid];
    return (p?['display_name'] ?? p?['username'] ?? 'ZOONL User').toString();
  }

  Widget _participantCard(Map<String,dynamic> row) {
    final uid = (row['user_id'] ?? '').toString();
    final profile = _profiles[uid];
    final avatar = (profile?['avatar_url'] ?? '').toString();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15),
        border: Border.all(color: const Color(0xFFE6D9F3))),
      child: Row(children: [
        CircleAvatar(radius: 22, backgroundColor: const Color(0xFFEFE7F8),
          backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
          child: avatar.startsWith('http') ? null : const Icon(Icons.person, color: Color(0xFF805AA6))),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_displayName(uid), style: const TextStyle(color: Color(0xFF49365E), fontWeight: FontWeight.w900)),
          Text('Team ' + (row['team_number'] ?? 1).toString() + ' • ' + (row['status'] ?? 'joined').toString(),
            style: const TextStyle(color: Color(0xFF8A7C98), fontSize: 10)),
        ])),
        Text((row['score'] ?? 0).toString(), style: const TextStyle(color: Color(0xFF3A9C88), fontSize: 18, fontWeight: FontWeight.w900)),
        const SizedBox(width: 5),
        const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 22),
      ]),
    );
  }

  Widget _battleCard() {
    final battle = _battle!;
    final status = (battle['battle_status'] ?? '').toString();
    final settings = battle['settings'] is Map ? Map<String,dynamic>.from(battle['settings']) : <String,dynamic>{};
    final brand = (settings['brand_name'] ?? '').toString();
    final max = (battle['max_participants'] as num?)?.toInt() ?? 2;
    final creator = (battle['created_by'] ?? '').toString() == _uid;
    final canInvite = status == 'waiting' && creator;
    final canStart = canInvite && _participants.length == max;
    final remaining = _remainingSeconds;
    final teamOneScore = _participants.where((p) => (p['team_number'] as num?)?.toInt() == 1)
        .fold<int>(0, (sum, p) => sum + ((p['score'] as num?)?.toInt() ?? 0));
    final teamTwoScore = _participants.where((p) => (p['team_number'] as num?)?.toInt() == 2)
        .fold<int>(0, (sum, p) => sum + ((p['score'] as num?)?.toInt() ?? 0));
    final winningTeam = (settings['winner_team_number'] as num?)?.toInt();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFFF1E7FF), Color(0xFFE3F8FA), Color(0xFFFFEEF4)]),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFD9C6ED)),
        boxShadow: const [BoxShadow(color: Color(0x227B5BA0), blurRadius: 12, offset: Offset(0,5))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.sports_mma_rounded, color: Color(0xFF8058A8), size: 28),
          const SizedBox(width: 8),
          Expanded(child: Text(brand.isEmpty ? 'ZOONL PK MATCH' : 'BRAND PK • ' + brand,
            style: const TextStyle(color: Color(0xFF51366F), fontWeight: FontWeight.w900, fontSize: 16))),
          Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(color: status == 'active' ? const Color(0xFFD5F5E9) : const Color(0xFFE9DFFF), borderRadius: BorderRadius.circular(20)),
            child: Text(status.toUpperCase(), style: const TextStyle(color: Color(0xFF5A4774), fontSize: 9, fontWeight: FontWeight.w900))),
        ]),
        const SizedBox(height: 8),
        Text('Battle #' + (battle['id'] ?? '').toString() + ' • ' + (battle['duration_minutes'] ?? 5).toString() + ' minutes • ' +
          _participants.length.toString() + '/' + max.toString() + ' players',
          style: const TextStyle(color: Color(0xFF7D708C), fontSize: 11)),
        if (status == 'active') Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Center(child: Text(_countdown, style: const TextStyle(color: Color(0xFF684A92), fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: 2))),
        ),
        if (status == 'waiting' || status == 'active') _pkMediaStage(),
        const SizedBox(height: 10),
        const Text('TEAM GIFT SCORE', style: TextStyle(color: Color(0xFF72548F), fontWeight: FontWeight.w900, letterSpacing: 1)),
        const SizedBox(height: 7),
        Row(children: [
          Expanded(child: Container(padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(color: const Color(0xFFE9E0FA), borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              const Text('TEAM 1', style: TextStyle(color: Color(0xFF71518E), fontSize: 10, fontWeight: FontWeight.w900)),
              Text(teamOneScore.toString(), style: const TextStyle(color: Color(0xFF4E3A6B), fontSize: 20, fontWeight: FontWeight.w900)),
            ]))),
          const SizedBox(width: 8),
          Expanded(child: Container(padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(color: const Color(0xFFDDF4F0), borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              const Text('TEAM 2', style: TextStyle(color: Color(0xFF438F86), fontSize: 10, fontWeight: FontWeight.w900)),
              Text(teamTwoScore.toString(), style: const TextStyle(color: Color(0xFF347C75), fontSize: 20, fontWeight: FontWeight.w900)),
            ]))),
        ]),
        const SizedBox(height: 8),
        for (final participant in _participants) _participantCard(participant),
        if (status == 'completed')
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFFFFE7B0), Color(0xFFDFF6E9)]),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              (battle['winner_user_id'] == null || (battle['winner_user_id'] ?? '').toString().isEmpty)
                  ? 'MATCH RESULT: TIE'
                  : 'TEAM ' + (winningTeam ?? 0).toString() + ' WINS • MVP: ' + _displayName(battle['winner_user_id'].toString()),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF4E4163), fontWeight: FontWeight.w900),
            ),
          ),
        if (canInvite) ...[
          const SizedBox(height: 7),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: _inviteById, icon: const Icon(Icons.tag), label: const Text('INVITE BY ID'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(onPressed: _inviteFriends, icon: const Icon(Icons.people_alt_rounded), label: const Text('INVITE FRIENDS'))),
          ]),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: canStart ? _startBattle : null,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(canStart ? 'START PK MATCH' : 'WAITING FOR ALL ' + max.toString() + ' PLAYERS'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8058A8), foregroundColor: Colors.white),
          )),
        ],
        if (status == 'active' && remaining == 0)
          SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: _finishBattle, icon: const Icon(Icons.flag_rounded), label: const Text('FINISH MATCH & SAVE RESULT'))),
        if (status == 'completed')
          SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: () => setState(() {
              _ignoreLatestBattle = true;
              _battleId = null;
              _battle = null;
              _participants = [];
            }),
            icon: const Icon(Icons.add_circle_outline_rounded),
            label: const Text('CREATE ANOTHER PK MATCH'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8058A8), foregroundColor: Colors.white),
          )),
        const SizedBox(height: 7),
        const Text('Only normal gifts count toward the score. Gift earnings follow the normal gift system. No bets, stakes or extra PK bonus.',
          style: TextStyle(color: Color(0xFF7C718B), fontSize: 10)),
      ]),
    );
  }

  Widget _invitationCard(Map<String,dynamic> row) {
    final id = (row['id'] as num).toInt();
    final inviter = (row['inviter_id'] ?? '').toString();
    return Card(color: Colors.white, child: ListTile(
      leading: const Icon(Icons.mail_rounded, color: Color(0xFF8B64B7)),
      title: Text(_displayName(inviter) + ' invited you to PK'),
      subtitle: Text('Battle #' + (row['battle_id'] ?? '').toString()),
      trailing: Wrap(spacing: 2, children: [
        IconButton(onPressed: () => _respond(id, true), icon: const Icon(Icons.check_circle, color: Color(0xFF39A88A))),
        IconButton(onPressed: () => _respond(id, false), icon: const Icon(Icons.cancel_outlined, color: Color(0xFFB46A7D))),
      ]),
    ));
  }

  Widget _waitingForInvitePanel() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE7DDF2)),
      ),
      child: const Column(children: [
        Icon(Icons.sports_mma_rounded, color: Color(0xFF8058A8), size: 42),
        SizedBox(height: 9),
        Text('PK INVITATIONS', style: TextStyle(
          color: Color(0xFF5A3D7C), fontWeight: FontWeight.w900)),
        SizedBox(height: 5),
        Text('Your accepted PK invitations will appear here.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFF806F91), fontSize: 11)),
      ]),
    );
  }

  Widget _createPanel() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE7DDF2)),
        boxShadow: const [BoxShadow(color: Color(0x117B5BA0), blurRadius: 10, offset: Offset(0,4))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('CREATE A PK MATCH', style: TextStyle(color: Color(0xFF5A3D7C), fontWeight: FontWeight.w900, letterSpacing: .8)),
        const SizedBox(height: 10),
        SegmentedButton<PkMode>(
          segments: const [
            ButtonSegment(value: PkMode.friend, label: Text('1 vs 1'), icon: Icon(Icons.person)),
            ButtonSegment(value: PkMode.sixPlayer, label: Text('6 Players'), icon: Icon(Icons.groups_rounded)),
            ButtonSegment(value: PkMode.random, label: Text('Random'), icon: Icon(Icons.shuffle_rounded)),
          ],
          selected: {_mode},
          onSelectionChanged: (value) => setState(() => _mode = value.first),
        ),
        if (_mode != PkMode.random) ...[
          const SizedBox(height: 12),
          const Text('MATCH DURATION', style: TextStyle(color: Color(0xFF8061A8), fontSize: 10, fontWeight: FontWeight.w900)),
          const SizedBox(height: 5),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 5, label: Text('5 min')),
              ButtonSegment(value: 10, label: Text('10 min')),
            ],
            selected: {_duration},
            onSelectionChanged: (value) => setState(() => _duration = value.first),
          ),
          const SizedBox(height: 12),
          TextField(controller: _brandName,
            decoration: const InputDecoration(
              labelText: 'Brand / Sponsor name (optional)',
              hintText: 'Add a brand name if this match is sponsored',
              prefixIcon: Icon(Icons.verified_outlined),
            )),
          const SizedBox(height: 6),
          const Text('A brand label is displayed on the match. Use a brand name only with permission.',
            style: TextStyle(color: Color(0xFF8B8095), fontSize: 10)),
        ],
        const SizedBox(height: 14),
        SizedBox(width: double.infinity, child: FilledButton.icon(
          onPressed: _busy ? null : (_mode == PkMode.random ? _joinRandomQueue : _createBattle),
          icon: Icon(_mode == PkMode.random ? Icons.shuffle_rounded : Icons.add_circle_outline),
          label: Text(_busy ? 'PLEASE WAIT…' : (_mode == PkMode.random ? 'FIND RANDOM OPPONENT' : 'CREATE PK MATCH')),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8058A8), foregroundColor: Colors.white),
        )),
        if (_waitingRandom) ...[
          const SizedBox(height: 10),
          const Center(child: Text('SEARCHING FOR AN OPPONENT…', style: TextStyle(color: Color(0xFF8058A8), fontWeight: FontWeight.w900))),
          Center(child: TextButton(onPressed: _leaveRandomQueue, child: const Text('LEAVE QUEUE'))),
        ],
      ]),
    );
  }

  Widget _buildBattleArena() {
    final battle = _battle!;
    final status = (battle['battle_status'] ?? '').toString();
    final max = (battle['max_participants'] as num?)?.toInt() ?? 2;
    final creator = (battle['created_by'] ?? '').toString() == _uid;
    final canStart = creator && status == 'waiting' && _participants.length == max;
    final teamOneScore = _participants.where((p) => (p['team_number'] as num?)?.toInt() == 1)
        .fold<int>(0, (sum, p) => sum + ((p['score'] as num?)?.toInt() ?? 0));
    final teamTwoScore = _participants.where((p) => (p['team_number'] as num?)?.toInt() == 2)
        .fold<int>(0, (sum, p) => sum + ((p['score'] as num?)?.toInt() ?? 0));
    final tiles = _buildPkVideoTiles();
    return Scaffold(
      backgroundColor: const Color(0xFF100D18),
      body: Stack(fit: StackFit.expand, children: [
        Positioned.fill(
          child: GridView.count(
            padding: const EdgeInsets.fromLTRB(8, 86, 8, 222),
            crossAxisCount: 2,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: tiles.length <= 2 ? .58 : .88,
            children: tiles,
          ),
        ),
        Positioned(top: 0, left: 0, right: 0,
          child: SafeArea(bottom: false, child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xEE1B1428), Color(0xAA1B1428)])),
            child: Row(children: [
              IconButton(onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white)),
              const Expanded(child: Text('ZOONL PK LIVE MATCH',
                style: TextStyle(color: Color(0xFFFFE0A0), fontSize: 13, fontWeight: FontWeight.w900))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: status == 'active' ? const Color(0xFF1F765C) : const Color(0xFF6C558B),
                  borderRadius: BorderRadius.circular(18)),
                child: Text(status.toUpperCase(), style: const TextStyle(
                  color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900))),
              const SizedBox(width: 7),
              if (status == 'active')
                Text(_countdown, style: const TextStyle(
                  color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
            ]),
          )),
        ),
        Positioned(left: 8, right: 8, bottom: 0,
          child: SafeArea(top: false, child: Container(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
            decoration: BoxDecoration(
              color: const Color(0xF01B1428),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              border: Border.all(color: const Color(0x88E6C47A)),
              boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, -5))],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Expanded(child: _pkScorePill('TEAM 1', teamOneScore, const Color(0xFFB99AE6))),
                const SizedBox(width: 8),
                Expanded(child: _pkScorePill('TEAM 2', teamTwoScore, const Color(0xFF82C9C1))),
              ]),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                FilledButton.icon(
                  onPressed: _pkRoom == null ? null : _togglePkMic,
                  icon: Icon(_pkMicEnabled ? Icons.mic : Icons.mic_off),
                  label: Text(_pkMicEnabled ? 'MUTE MIC' : 'UNMUTE MIC'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _pkMicEnabled ? const Color(0xFF6C558B) : Colors.redAccent),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _pkRoom == null ? null : _togglePkCamera,
                  icon: Icon(_pkCameraEnabled ? Icons.videocam : Icons.videocam_off),
                  label: Text(_pkCameraEnabled ? 'CAMERA ON' : 'CAMERA OFF'),
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF4D8290)),
                ),
              ]),
              if (status == 'waiting' && creator) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    onPressed: _inviteById, icon: const Icon(Icons.tag), label: const Text('INVITE BY ID'))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton.icon(
                    onPressed: _inviteFriends, icon: const Icon(Icons.people_alt_rounded), label: const Text('INVITE FRIENDS'))),
                ]),
                SizedBox(width: double.infinity, child: FilledButton.icon(
                  onPressed: canStart ? _startBattle : null,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(canStart ? 'START PK MATCH' : 'WAITING FOR PLAYERS ${_participants.length}/$max'),
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8058A8), foregroundColor: Colors.white),
                )),
              ],
              if (status == 'waiting' && !creator)
                const Padding(padding: EdgeInsets.only(top: 7),
                  child: Text('Waiting for the match host to start the PK.',
                    style: TextStyle(color: Colors.white70, fontSize: 10))),
              if (status == 'active' && _remainingSeconds == 0)
                SizedBox(width: double.infinity, child: FilledButton.icon(
                  onPressed: _finishBattle, icon: const Icon(Icons.flag_rounded),
                  label: const Text('FINISH MATCH & SAVE RESULT'))),
            ]),
          )),
        ),
        if (_pkMediaError != null)
          Positioned(left: 12, right: 12, top: 92,
            child: IgnorePointer(child: Text('Media connection: $_pkMediaError',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFFFB5B5), fontSize: 10)))),
      ]),
    );
  }

  Widget _pkScorePill(String label, int score, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withOpacity(.18),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(.55)),
      ),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(label, style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w900)),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text('$score', style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
          const SizedBox(width: 4),
          const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 16),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(
      backgroundColor: Color(0xFF100D18),
      body: Center(child: CircularProgressIndicator(color: Color(0xFFFFE0A0))),
    );
    if (_battle != null && (_battle!['battle_status'] == 'waiting' || _battle!['battle_status'] == 'active')) {
      return _buildBattleArena();
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF7F2FB),
      appBar: AppBar(
        title: const Text('ZOONL PK MATCH'),
        backgroundColor: const Color(0xFFF0E8F8),
        foregroundColor: const Color(0xFF4D3868),
        actions: [IconButton(onPressed: () => _load(), icon: const Icon(Icons.refresh_rounded))],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF7C5BA9), Color(0xFF9D82C8), Color(0xFF64C7C4)]),
              borderRadius: BorderRadius.circular(22),
              boxShadow: const [BoxShadow(color: Color(0x33745A9B), blurRadius: 16, offset: Offset(0,6))],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('PK MATCH ARENA', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 1)),
              const SizedBox(height: 6),
              Text('Live host: ' + widget.currentUserName, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
              const SizedBox(height: 7),
              const Text('Gift score only • Standard gift earnings • No betting or extra PK bonus',
                style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          ),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
          const SizedBox(height: 14),
          if (_battle == null && widget.canCreateBattle) _createPanel()
          else if (_battle == null) _waitingForInvitePanel()
          else _battleCard(),
          if (_invitations.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('PK INVITATIONS', style: TextStyle(color: Color(0xFF634781), fontWeight: FontWeight.w900, letterSpacing: 1)),
            const SizedBox(height: 7),
            for (final invitation in _invitations) _invitationCard(invitation),
          ],
        ]),
      ),
    );
  }
}
