
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:livekit_client/livekit_client.dart' show Room, RoomOptions, CameraCaptureOptions, CameraPosition, VideoTrack, VideoTrackRenderer, RemoteAudioTrack, LocalVideoTrack, LocalAudioTrack, TrackSource;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/zoonl_theme.dart';


class _PkVersusIntro extends StatefulWidget {
  const _PkVersusIntro({
    required this.leftName,
    required this.rightName,
    required this.leftAvatar,
    required this.rightAvatar,
    required this.onComplete,
  });

  final String leftName;
  final String rightName;
  final String leftAvatar;
  final String rightAvatar;
  final VoidCallback onComplete;

  @override
  State<_PkVersusIntro> createState() => _PkVersusIntroState();
}

class _PkVersusIntroState extends State<_PkVersusIntro>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2700),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward().whenComplete(() {
      if (mounted) widget.onComplete();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _fighter({
    required String avatar,
    required String name,
    required Alignment begin,
    required Alignment end,
    required bool fromLeft,
    required double t,
  }) {
    final eased = Curves.easeOutBack.transform(t.clamp(0.0, 1.0).toDouble());
    final x = fromLeft ? (-1.25 + 1.25 * eased) : (1.25 - 1.25 * eased);
    final angle = fromLeft ? (1.05 * (1 - eased)) : (-1.05 * (1 - eased));
    final scale = .58 + .42 * eased;
    return Align(
      alignment: Alignment(x, -.03),
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, .0028)
          ..rotateY(angle)
          ..scale(scale),
        child: Container(
          width: 142,
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: fromLeft
                  ? const [Color(0xFFFFE5A8), Color(0xFFFF4E91), Color(0xFF6D2ED3)]
                  : const [Color(0xFFB9F7FF), Color(0xFF35A9D6), Color(0xFF5141C8)],
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFFFFF4D7), width: 2),
            boxShadow: [
              BoxShadow(
                color: (fromLeft ? const Color(0xFFFF4E91) : const Color(0xFF35D9FF))
                    .withOpacity(.65),
                blurRadius: 24,
                spreadRadius: 3,
              ),
            ],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 106,
              height: 106,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFFFFF3D2),
                boxShadow: const [
                  BoxShadow(color: Color(0xAA000000), blurRadius: 12, offset: Offset(0, 5)),
                ],
              ),
              child: ClipOval(
                child: avatar.startsWith('http')
                    ? Image.network(avatar, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const ColoredBox(
                          color: Color(0xFF39264E),
                          child: Icon(Icons.person, color: Colors.white, size: 58),
                        ))
                    : const ColoredBox(
                        color: Color(0xFF39264E),
                        child: Icon(Icons.person, color: Colors.white, size: 58),
                      ),
              ),
            ),
            const SizedBox(height: 7),
            Text(name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 11,
                fontWeight: FontWeight.w900, shadows: [
                  Shadow(color: Colors.black87, blurRadius: 5),
                ])),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final clash = Curves.easeOut.transform(((t - .56) / .20).clamp(0.0, 1.0).toDouble());
        final fade = t < .84 ? 1.0 : (1 - (t - .84) / .16).clamp(0.0, 1.0);
        final pulse = math.sin(clash * math.pi);
        return IgnorePointer(
          child: Opacity(
            opacity: fade,
            child: Container(
              color: const Color(0xE90B0716),
              child: Stack(fit: StackFit.expand, children: [
                Positioned.fill(
                  child: CustomPaint(painter: _PkIntroBurstPainter(progress: t)),
                ),
                _fighter(
                  avatar: widget.leftAvatar,
                  name: widget.leftName,
                  begin: Alignment.centerLeft,
                  end: Alignment.center,
                  fromLeft: true,
                  t: t,
                ),
                _fighter(
                  avatar: widget.rightAvatar,
                  name: widget.rightName,
                  begin: Alignment.centerRight,
                  end: Alignment.center,
                  fromLeft: false,
                  t: t,
                ),
                Center(
                  child: Transform.scale(
                    scale: .45 + (1.0 * clash) + pulse * .18,
                    child: Opacity(
                      opacity: clash.clamp(0.0, 1.0).toDouble(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 9),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFFE16B), Color(0xFFFF7B3D), Color(0xFFE52C83)],
                          ),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Colors.white, width: 2),
                          boxShadow: const [
                            BoxShadow(color: Color(0xFFFF8A36), blurRadius: 30, spreadRadius: 8),
                          ],
                        ),
                        child: const Text('VS', style: TextStyle(
                          color: Colors.white, fontSize: 46, fontWeight: FontWeight.w900,
                          letterSpacing: 3, shadows: [
                            Shadow(color: Color(0xFF6A174B), blurRadius: 8, offset: Offset(0, 4)),
                          ],
                        )),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0, right: 0, bottom: MediaQuery.of(context).size.height * .18,
                  child: const Text('PK MATCH STARTING',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFFFFE6A7), fontSize: 12,
                      fontWeight: FontWeight.w900, letterSpacing: 2)),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}

class _PkIntroBurstPainter extends CustomPainter {
  const _PkIntroBurstPainter({required this.progress});
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final burst = Curves.easeOut.transform(((progress - .48) / .28).clamp(0.0, 1.0));
    final paint = Paint()..style = PaintingStyle.stroke..strokeCap = StrokeCap.round;
    for (var i = 0; i < 26; i++) {
      final angle = (math.pi * 2 * i / 26) + .12;
      final start = 18 + burst * 10;
      final end = start + burst * (size.shortestSide * (.25 + (i % 4) * .035));
      paint
        ..strokeWidth = i % 3 == 0 ? 3 : 1.5
        ..color = (i.isEven ? const Color(0xFFFFD56E) : const Color(0xFF73E9FF))
            .withOpacity((burst * (1 - (progress > .86 ? (progress - .86) / .14 : 0))).clamp(0.0, .9));
      canvas.drawLine(
        center + Offset(math.cos(angle) * start, math.sin(angle) * start),
        center + Offset(math.cos(angle) * end, math.sin(angle) * end),
        paint,
      );
    }
    final glow = Paint()
      ..color = const Color(0x66FFB44D).withOpacity(burst * .65)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28);
    canvas.drawCircle(center, 38 + burst * 88, glow);
  }

  @override
  bool shouldRepaint(covariant _PkIntroBurstPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

enum PkMode { friend, sixPlayer, random }

class PkBattleScreen extends StatefulWidget {
  final String currentUserName;
  final String currentUserId;
  final String roomId;
  final int? initialBattleId;
  final PkMode initialMode;
  final bool canCreateBattle;
  final bool embeddedInLiveRoom;
  final LocalVideoTrack? sourceVideoTrack;
  final LocalAudioTrack? sourceAudioTrack;
  final bool sourceCameraEnabled;
  final bool sourceMicEnabled;
  const PkBattleScreen({
    super.key,
    required this.currentUserName,
    required this.currentUserId,
    required this.roomId,
    this.initialBattleId,
    this.initialMode = PkMode.friend,
    this.canCreateBattle = true,
    this.embeddedInLiveRoom = false,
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
  RealtimeChannel? _battleChannel;
  int? _subscribedBattleId;
  int _pollTick = 0;
  bool _loading = false;
  bool _busy = false;
  bool _refreshing = false;
  bool _waitingRandom = false;
  DateTime? _randomSearchStartedAt;
  bool _finishing = false;
  bool _showVersusIntro = false;
  bool _ignoreLatestBattle = false;
  PkMode _mode = PkMode.friend;
  int _duration = 5;
  int? _battleId;
  Map<String,dynamic>? _battle;
  List<Map<String,dynamic>> _participants = [];
  List<Map<String,dynamic>> _invitations = [];
  List<Map<String,dynamic>> _pkChatMessages = [];
  Map<String,Map<String,dynamic>> _profiles = {};
  Map<int, List<Map<String, dynamic>>> _pkSupportersByTeam = <int, List<Map<String, dynamic>>>{};
  int _pkWins = 0;
  int _pkLosses = 0;
  String? _error;
  Room? _pkRoom;
  int? _pkRoomBattleId;
  bool _pkRoomSpectator = false;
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
    _mode = widget.initialMode;
    _battleId = widget.initialBattleId;
    _load(silent: true);
    _poller = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_waitingRandom) {
        _pollRandomQueue();
      } else {
        if (_battle?['battle_status'] == 'active' || _battle?['battle_status'] == 'completed') {
          if (mounted) setState(() {});
        }
        if (_battle?['battle_status'] == 'active' && _remainingSeconds == 0) {
          unawaited(_finishBattle());
        }
        if (++_pollTick % 5 == 0) _load(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _poller?.cancel();
    if (_waitingRandom) unawaited(_leaveRandomQueue());
    final channel = _battleChannel;
    _battleChannel = null;
    if (channel != null) unawaited(_db.removeChannel(channel).then<void>((_) {}));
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

      // A viewer is not a PK participant. Resolve the broadcaster of the
      // room being watched, then discover that broadcaster's active PK.
      final roomOwnerRaw = await _db.from('live_rooms')
          .select('owner_id')
          .eq('id', widget.roomId)
          .maybeSingle();
      final roomOwnerId = (roomOwnerRaw?['owner_id'] ?? '').toString();
      List<Map<String, dynamic>> ownerRows = [];
      if (roomOwnerId.isNotEmpty) {
        final ownerRaw = await _db.from('pk_participants')
            .select('battle_id,team_number,score,status,joined_at')
            .eq('user_id', roomOwnerId)
            .order('joined_at', ascending: false)
            .limit(12);
        ownerRows = ownerRaw.map((e) => Map<String, dynamic>.from(e)).toList();
      }

      int? ownerBattleId;
      for (final row in ownerRows) {
        final candidateId = (row['battle_id'] as num?)?.toInt();
        if (candidateId == null) continue;
        final candidate = await _db.from('pk_battles')
            .select('battle_status')
            .eq('id', candidateId)
            .maybeSingle();
        final candidateStatus = (candidate?['battle_status'] ?? '').toString();
        final isMine = mine.any((item) => (item['battle_id'] as num?)?.toInt() == candidateId);
        if (candidateStatus == 'active' ||
            (candidateStatus == 'waiting' && (widget.canCreateBattle || isMine))) {
          ownerBattleId = candidateId;
          break;
        }
      }

      final id = _ignoreLatestBattle
          ? null
          : (_battleId ?? ownerBattleId ??
              (mine.isEmpty ? null : (mine.first['battle_id'] as num).toInt()));

      Map<String,dynamic>? battle;
      List<Map<String,dynamic>> participants = [];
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

      var wins = 0;
      var losses = 0;
      try {
        final historyRows = await _db.from('pk_participants')
            .select('battle_id,team_number')
            .eq('user_id', uid)
            .order('joined_at', ascending: false)
            .limit(60);
        final history = historyRows.map((e) => Map<String, dynamic>.from(e)).toList();
        final ids = history.map((e) => (e['battle_id'] as num?)?.toInt()).whereType<int>().toSet().toList();
        if (ids.isNotEmpty) {
          final results = await _db.from('pk_battles').select('id,settings')
              .inFilter('id', ids).eq('battle_status', 'completed');
          final byId = <int, Map<String, dynamic>>{
            for (final row in results) (row['id'] as num).toInt(): Map<String, dynamic>.from(row),
          };
          final counted = <int>{};
          for (final row in history) {
            final id = (row['battle_id'] as num?)?.toInt();
            if (id == null || !counted.add(id)) continue;
            final result = byId[id];
            if (result == null) continue;
            final settings = result['settings'] is Map ? Map<String, dynamic>.from(result['settings']) : <String, dynamic>{};
            final winner = (settings['winner_team_number'] as num?)?.toInt();
            if (winner == null) continue;
            if ((row['team_number'] as num?)?.toInt() == winner) { wins++; } else { losses++; }
          }
        }
      } catch (historyError) {
        debugPrint('ZOONL_PK: history unavailable: $historyError');
      }

      final inviteRaw = await _db.from('pk_invitations')
          .select('id,battle_id,inviter_id,created_at')
          .eq('invited_user_id', uid)
          .eq('invitation_status', 'pending')
          .order('created_at', ascending: false)
          .limit(20);
      final invitations = inviteRaw.map((e) => Map<String,dynamic>.from(e)).toList();

      final supportersByTeam = <int, List<Map<String, dynamic>>>{1: [], 2: []};
      final supporterIds = <String>{};
      final chatMessages = <Map<String, dynamic>>[];
      if (battle != null && battle['battle_status'] == 'active' &&
          participants.isNotEmpty && battle['started_at'] != null) {
        final participantIds = participants
            .map((p) => (p['user_id'] ?? '').toString())
            .where((value) => value.isNotEmpty)
            .toSet()
            .toList();
        final teamByReceiver = <String, int>{
          for (final p in participants)
            (p['user_id'] ?? '').toString(): (p['team_number'] as num?)?.toInt() ?? 1,
        };
        if (participantIds.isNotEmpty) {
          final liveRoomRows = await _db.from('live_rooms')
              .select('id,owner_id')
              .inFilter('owner_id', participantIds)
              .eq('is_live', true);
          final liveRoomIds = liveRoomRows
              .map((r) => (r['id'] ?? '').toString())
              .where((value) => value.isNotEmpty)
              .toSet()
              .toList();
          if (liveRoomIds.isNotEmpty) {
            final startedAt = DateTime.tryParse(battle['started_at'].toString());
            if (startedAt != null) {
              try {
                final chatRows = await _db.from('chat_messages')
                    .select('room_id,sender_id,message,created_at')
                    .inFilter('room_id', liveRoomIds)
                    .gte('created_at', startedAt.toIso8601String())
                    .order('created_at', ascending: true)
                    .limit(30);
                for (final row in chatRows) {
                  final chat = Map<String, dynamic>.from(row);
                  chatMessages.add(chat);
                  final sender = (chat['sender_id'] ?? '').toString();
                  if (sender.isNotEmpty) supporterIds.add(sender);
                }
              } catch (_) {}
            }
            final endedAt = DateTime.tryParse((battle['ended_at'] ?? '').toString());
            if (startedAt != null) {
              final transactionQuery = _db.from('zoonl_live_gift_transactions')
                  .select('sender_id,receiver_id,coins_spent,zoonl_gift_name')
                  .inFilter('room_id', liveRoomIds)
                  .inFilter('receiver_id', participantIds)
                  .gte('created_at', startedAt.toIso8601String());
              final transactionRows = endedAt == null
                  ? await transactionQuery
                  : await transactionQuery.lte('created_at', endedAt.toIso8601String());

              final totals = <int, Map<String, Map<String, dynamic>>>{1: {}, 2: {}};
              for (final raw in transactionRows) {
                final tx = Map<String, dynamic>.from(raw);
                final senderId = (tx['sender_id'] ?? '').toString();
                final receiverId = (tx['receiver_id'] ?? '').toString();
                final team = teamByReceiver[receiverId];
                if (senderId.isEmpty || team == null || !totals.containsKey(team)) continue;
                final coins = (tx['coins_spent'] as num?)?.toInt() ?? 0;
                if (coins <= 0) continue;
                final bucket = totals[team]!;
                final donor = bucket.putIfAbsent(senderId, () => <String, dynamic>{
                  'user_id': senderId,
                  'coins': 0,
                  'gift_count': 0,
                  'gift_names': <String>{},
                });
                donor['coins'] = ((donor['coins'] as num?)?.toInt() ?? 0) + coins;
                donor['gift_count'] = ((donor['gift_count'] as num?)?.toInt() ?? 0) + 1;
                final giftName = (tx['zoonl_gift_name'] ?? '').toString();
                if (giftName.isNotEmpty) (donor['gift_names'] as Set<String>).add(giftName);
                supporterIds.add(senderId);
              }
              for (final team in [1, 2]) {
                final donors = totals[team]!.values.toList()
                  ..sort((a, b) => ((b['coins'] as num?)?.toInt() ?? 0)
                      .compareTo((a['coins'] as num?)?.toInt() ?? 0));
                supportersByTeam[team] = donors.take(5).toList();
              }
            }
          }
        }
      }

      final ids = <String>{
        ...participants.map((e) => (e['user_id'] ?? '').toString()),
        ...invitations.map((e) => (e['inviter_id'] ?? '').toString()),
        ...supporterIds,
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
      final previousBattleStatus = (_battle?['battle_status'] ?? '').toString();
      final nextBattleStatus = (battle?['battle_status'] ?? '').toString();
      final nextBattleId = (battle?['id'] as num?)?.toInt();
      final previousBattleId = (_battle?['id'] as num?)?.toInt();
      final startedAt = DateTime.tryParse((battle?['started_at'] ?? '').toString());
      final battleJustStarted = nextBattleStatus == 'active' &&
          (previousBattleStatus == 'waiting' ||
           (previousBattleId != nextBattleId && startedAt != null &&
            DateTime.now().toUtc().difference(startedAt.toUtc()) < const Duration(seconds: 8)));
      setState(() {
        _showVersusIntro = battleJustStarted;
        _battleId = battle == null ? null : (battle['id'] as num).toInt();
        _battle = battle;
        _participants = participants;
        _invitations = invitations;
        _pkChatMessages = chatMessages;
        _profiles = profiles;
        _pkSupportersByTeam = supportersByTeam;
        _pkWins = wins;
        _pkLosses = losses;
        _loading = false;
        _error = null;
      });

      if (battle != null) unawaited(_subscribeBattleRealtime((battle['id'] as num).toInt()));
            if (battle != null && battle['battle_status'] == 'cancelled') {
        WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) Navigator.of(context).maybePop(); });
      }
      if (battle != null && battle['battle_status'] == 'completed' && !_resultWindowOpen(battle)) {
        WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) Navigator.of(context).maybePop(); });
      }
      final isParticipant = participants.any((p) => p['user_id']?.toString() == uid);
      final roomOwnerIsParticipant = roomOwnerId.isNotEmpty &&
          participants.any((p) => p['user_id']?.toString() == roomOwnerId);
      final canWatchAsViewer = battle != null &&
          battle['battle_status'] == 'active' &&
          roomOwnerIsParticipant;
      if (battle != null && participants.length >= 2 &&
          (battle['battle_status'] == 'waiting' || battle['battle_status'] == 'active') &&
          (isParticipant || canWatchAsViewer)) {
        unawaited(_connectPkMedia(
          (battle['id'] as num).toInt(),
          spectator: !isParticipant,
        ));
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

  Future<void> _subscribeBattleRealtime(int battleId) async {
    if (_subscribedBattleId == battleId) return;
    final old = _battleChannel;
    _battleChannel = null;
    _subscribedBattleId = battleId;
    if (old != null) await _db.removeChannel(old);
    final channel = _db.channel('pk_battle_live_$battleId')
      .onPostgresChanges(
        event: PostgresChangeEvent.update, schema: 'public', table: 'pk_battles',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'id', value: battleId),
        callback: (_) => unawaited(_load(silent: true)),
      )
      .onPostgresChanges(
        event: PostgresChangeEvent.insert, schema: 'public', table: 'pk_participants',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'battle_id', value: battleId),
        callback: (_) => unawaited(_load(silent: true)),
      )
      .onPostgresChanges(
        event: PostgresChangeEvent.update, schema: 'public', table: 'pk_participants',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'battle_id', value: battleId),
        callback: (_) => unawaited(_load(silent: true)),
      )
      .onPostgresChanges(
        event: PostgresChangeEvent.insert, schema: 'public', table: 'pk_invitations',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'battle_id', value: battleId),
        callback: (_) => unawaited(_load(silent: true)),
      );
    _battleChannel = channel;
    await channel.subscribe();
  }

  bool _resultWindowOpen(Map<String, dynamic> battle) {
    if (battle['battle_status'] != 'completed') return false;
    final ended = DateTime.tryParse((battle['ended_at'] ?? '').toString());
    return ended != null && DateTime.now().toUtc().difference(ended.toUtc()) < const Duration(minutes: 1);
  }

  int get _resultSecondsLeft {
    final ended = DateTime.tryParse((_battle?['ended_at'] ?? '').toString());
    if (ended == null) return 0;
    return (60 - DateTime.now().toUtc().difference(ended.toUtc()).inSeconds).clamp(0, 60).toInt();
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
      await _load(silent: true);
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
        setState(() { _waitingRandom = true; _randomSearchStartedAt = DateTime.now(); _battleId = null; _battle = null; _ignoreLatestBattle = false; });
        _message('Searching for a random PK opponent. You can leave the queue at any time.');
      } else {
        final id = raw is num ? raw.toInt() : int.parse(raw.toString());
        setState(() { _battleId = id; _waitingRandom = false; _randomSearchStartedAt = null; _ignoreLatestBattle = false; });
        await _load(silent: true);
      }
    } catch (e) {
      _message('Random matchmaking failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pollRandomQueue() async {
    if (!_waitingRandom || _busy || _refreshing) return;
    final started = _randomSearchStartedAt;
    if (started != null && DateTime.now().difference(started) >= const Duration(seconds: 30)) {
      await _leaveRandomQueue();
      if (mounted) _message('No Random PK host was found in 30 seconds. You can search again.');
      return;
    }
    if (mounted) setState(() {});
    try {
      final raw = await _db.rpc('pk_join_random_queue');
      if (raw != null) {
        final id = raw is num ? raw.toInt() : int.parse(raw.toString());
        if (!mounted) return;
        setState(() { _battleId = id; _waitingRandom = false; _randomSearchStartedAt = null; });
        await _load(silent: true);
      }
    } catch (_) {}
  }

  Future<void> _leaveRandomQueue() async {
    try {
      await _db.rpc('pk_leave_random_queue');
      if (mounted) setState(() { _waitingRandom = false; _randomSearchStartedAt = null; });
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
      await _load(silent: true);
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
      await _load(silent: true);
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
      await _load(silent: true);
    } catch (e) { _message('Invitation response failed: $e'); }
  }

  Future<void> _startBattle() async {
    if (_battleId == null) return;
    try {
      final result = await _db.rpc('pk_start_battle', params: {'p_battle_id': _battleId});
      _message(result.toString());
      await _load(silent: true);
    } catch (e) { _message('PK could not start: $e'); }
  }

  Future<void> _connectPkMedia(int battleId, {required bool spectator}) async {
    if (_pkRoomBattleId == battleId && _pkRoom != null && _pkRoomSpectator == spectator) return;
    if (_pkConnecting) return;
    _pkConnecting = true;
    try {
      await _disconnectPkMedia();
      PermissionStatus? micPermission;
      PermissionStatus? cameraPermission;
      if (!spectator) {
        // The live screen already owns the active camera and microphone.
        // Reuse only its published tracks; never request/reopen hardware for PK.
        micPermission = widget.sourceAudioTrack == null
            ? await Permission.microphone.request()
            : PermissionStatus.granted;
        cameraPermission = widget.sourceVideoTrack == null
            ? await Permission.camera.request()
            : PermissionStatus.granted;
      }
      final response = await _db.functions.invoke('livekit-token', body: {
        'pk_battle_id': battleId,
        if (spectator) 'watch_room_id': widget.roomId,
      });
      final data = Map<String, dynamic>.from(response.data as Map);
      final room = Room();
      _pkRoom = room;
      _pkRoomBattleId = battleId;
      _pkRoomSpectator = spectator;
      room.addListener(_onPkRoomChanged);
      await room.connect(
        data['url'] as String,
        data['token'] as String,
        roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true),
      );

      if (!spectator) {
        final localParticipant = room.localParticipant;
        final sourceVideo = widget.sourceVideoTrack;
        final sourceAudio = widget.sourceAudioTrack;

        // Clone the already-running live tracks when the participant is
        // broadcasting elsewhere. This avoids opening the same camera/mic
        // hardware a second time for the PK room.
        if (cameraPermission?.isGranted == true && sourceVideo != null && widget.sourceCameraEnabled) {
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
        } else if (sourceVideo == null && cameraPermission?.isGranted == true) {
          // If the Live room has no published local camera track, let PK
          // capture its own camera rather than silently disabling PK video.
          await localParticipant?.setCameraEnabled(true,
            cameraCaptureOptions: const CameraCaptureOptions(
              cameraPosition: CameraPosition.front, maxFrameRate: 24));
        } else {
          await localParticipant?.setCameraEnabled(false);
        }

        if (micPermission?.isGranted == true && sourceAudio != null && widget.sourceMicEnabled) {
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
          await localParticipant?.setMicrophoneEnabled(micPermission?.isGranted == true);
        } else {
          await localParticipant?.setMicrophoneEnabled(false);
        }
      }

      if (mounted) setState(() {
        _pkMicEnabled = !spectator && micPermission?.isGranted == true &&
            (widget.sourceAudioTrack == null || widget.sourceMicEnabled);
        _pkCameraEnabled = !spectator && cameraPermission?.isGranted == true &&
            (widget.sourceVideoTrack == null || widget.sourceCameraEnabled);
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
    _pkRoomSpectator = false;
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
    final track = _pkLocalAudioTrack;
    final participant = _pkRoom?.localParticipant;
    if (track == null && participant == null) return;
    final next = !_pkMicEnabled;
    try {
      if (track != null) {
        track.mediaStreamTrack.enabled = next;
      } else {
        await participant!.setMicrophoneEnabled(next);
      }
      if (mounted) setState(() => _pkMicEnabled = next);
    } catch (error) { _message('Microphone control failed: $error'); }
  }

  Future<void> _togglePkCamera() async {
    final track = _pkLocalVideoTrack;
    final participant = _pkRoom?.localParticipant;
    if (track == null && participant == null) return;
    final next = !_pkCameraEnabled;
    try {
      if (track != null) {
        track.mediaStreamTrack.enabled = next;
      } else {
        await participant!.setCameraEnabled(next,
          cameraCaptureOptions: next ? const CameraCaptureOptions(
            cameraPosition: CameraPosition.front, maxFrameRate: 24) : null);
      }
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
  }) {
    final profile = _profiles[userId] ?? const <String, dynamic>{};
    final avatar = (profile['avatar_url'] ?? '').toString();
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF21172F),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: local ? const Color(0xFFFFD98A) : const Color(0xFF82D6D5),
          width: 1.7,
        ),
        boxShadow: const [
          BoxShadow(color: Color(0x55000000), blurRadius: 12, offset: Offset(0, 5)),
        ],
      ),
      child: Stack(fit: StackFit.expand, children: [
        if (track != null)
          VideoTrackRenderer(track)
        else if (avatar.startsWith('http'))
          Image.network(avatar, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const ColoredBox(
              color: Color(0xFF302044),
              child: Icon(Icons.person, color: Colors.white54, size: 52),
            ))
        else
          const ColoredBox(
            color: Color(0xFF302044),
            child: Icon(Icons.person, color: Colors.white54, size: 52),
          ),
        Positioned(left: 7, right: 7, top: 7,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xCC171222),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0x66FFFFFF)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              CircleAvatar(
                radius: 13,
                backgroundColor: const Color(0xFF79658C),
                backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                child: avatar.startsWith('http') ? null : const Icon(Icons.person, size: 15, color: Colors.white),
              ),
              const SizedBox(width: 6),
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900))),
            ]),
          )),
      ]),
    );
  }

  VideoTrack? _pkVideoTrackFor(String userId) {
    if (userId == _uid) return _localPkVideoTrack() ?? widget.sourceVideoTrack;
    final participant = _pkRoom?.remoteParticipants[userId];
    if (participant == null) return null;
    for (final publication in participant.videoTrackPublications) {
      final candidate = publication.track;
      if (publication.subscribed && candidate is VideoTrack) return candidate;
    }
    return null;
  }

  List<Widget> _buildPkVideoTiles() {
    final tiles = <Widget>[];
    for (final participant in _participants) {
      final userId = (participant['user_id'] ?? '').toString();
      if (userId.isEmpty) continue;
      final isLocal = userId == _uid;
      final label = _displayName(userId) + (isLocal ? ' • YOU' : '');
      tiles.add(_pkVideoTile(
        userId: userId,
        label: label,
        track: _pkVideoTrackFor(userId),
        local: isLocal,
      ));
    }
    if (tiles.length < 2 && _battle?['battle_status'] == 'waiting') {
      tiles.add(Container(
        decoration: BoxDecoration(
          color: const Color(0xFF241A32),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0x88FFFFFF)),
        ),
        child: const Center(child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.hourglass_top_rounded, color: Color(0xFFFFE0A0), size: 34),
            SizedBox(height: 7),
            Text('WAITING FOR OPPONENT', textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w900)),
          ],
        )),
      ));
    }
    return tiles;
  }

  Future<void> _voteRematch() async {
    if (_battleId == null || _busy) return;
    setState(() => _busy = true);
    try {
      final result = await _db.rpc('pk_vote_rematch', params: {'p_battle_id': _battleId});
      _message(result.toString() == 'REMATCH_READY'
          ? 'All players agreed. The rematch lobby is ready.'
          : 'Your rematch vote is saved. Waiting for the other players.');
      await _load(silent: true);
    } catch (e) { _message('Rematch request failed: $e'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _cancelBattle() async {
    if (_battleId == null || _busy) return;
    setState(() => _busy = true);
    try {
      await _db.rpc('pk_cancel_battle', params: {'p_battle_id': _battleId});
      if (mounted) Navigator.of(context).maybePop();
    } catch (e) { _message('PK could not be cancelled: $e'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _finishBattle() async {
    if (_battleId == null || _finishing) return;
    _finishing = true;
    try {
      final result = await _db.rpc('pk_finish_battle', params: {'p_battle_id': _battleId});
      _message(result.toString());
      await _load(silent: true);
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
    final isParticipant = _participants.any((p) => p['user_id']?.toString() == _uid);
    final canInvite = status == 'waiting' && isParticipant && _participants.length < max;
    final canStart = status == 'waiting' && isParticipant && _participants.length >= 2 &&
        (battle['battle_type'] != 'friend' || _participants.length == 2);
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
        ],
        if (status == 'waiting' && isParticipant) ...[
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: canStart ? _startBattle : null,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(canStart ? 'START PK MATCH' : 'START AVAILABLE FROM 2 PLAYERS • ' + _participants.length.toString() + '/' + max.toString()),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8058A8), foregroundColor: Colors.white),
          )),
          const SizedBox(height: 4),
          SizedBox(width: double.infinity, child: OutlinedButton.icon(
            onPressed: _cancelBattle, icon: const Icon(Icons.close_rounded), label: const Text('CANCEL PK'),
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
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF0E8F8),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text('5 MINUTES • FIXED MATCH DURATION',
              style: TextStyle(color: Color(0xFF5A3D7C), fontWeight: FontWeight.w900)),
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
          Center(child: Text('SEARCHING FOR A RANDOM LIVE HOST…  ${(30 - DateTime.now().difference(_randomSearchStartedAt ?? DateTime.now()).inSeconds).clamp(0, 30)}s', style: const TextStyle(color: Color(0xFF8058A8), fontWeight: FontWeight.w900))),
          Center(child: TextButton(onPressed: _leaveRandomQueue, child: const Text('LEAVE QUEUE'))),
        ],
      ]),
    );
  }

  Widget _pkScoreSide(String label, int score, Color color, {bool alignRight = false}) {
    return Column(
      crossAxisAlignment: alignRight ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        if (label.isNotEmpty)
          Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: .7)),
        if (label.isNotEmpty) const SizedBox(height: 2),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text(score.toString(), style: const TextStyle(
            color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900,
          )),
          const SizedBox(width: 4),
          const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 14),
        ]),
      ],
    );
  }

  Widget _pkMovingScoreBar(int leftScore, int rightScore) {
    final total = leftScore + rightScore;
    final leftFraction = total <= 0 ? .5 : (leftScore / total).clamp(0.0, 1.0).toDouble();
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: 25,
        child: Stack(children: [
          const Positioned.fill(child: ColoredBox(color: Color(0xFF247E86))),
          Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: leftFraction,
              heightFactor: 1,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [Color(0xFFFF397F), Color(0xFFFFA15F)]),
                ),
              ),
            ),
          ),
          Align(
            alignment: leftScore == rightScore
                ? Alignment.center
                : (leftScore > rightScore ? const Alignment(.72, 0) : const Alignment(-.72, 0)),
            child: const IgnorePointer(child: Text('😢', style: TextStyle(fontSize: 16,
              shadows: [Shadow(color: Colors.black87, blurRadius: 5)]))),
          ),
          Align(
            alignment: Alignment(leftFraction * 2 - 1, 0),
            child: Container(
              width: 3,
              height: 29,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4),
                boxShadow: const [BoxShadow(color: Color(0xCCFFFFFF), blurRadius: 5)],
              ),
            ),
          ),
          Positioned.fill(child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9),
            child: Row(children: [
              Expanded(child: Row(children: [
                const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 13),
                const SizedBox(width: 3),
                Text(leftScore.toString(), style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
              ])),
              Expanded(child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                Text(rightScore.toString(), style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
                const SizedBox(width: 3),
                const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 13),
              ])),
            ]),
          )),
        ]),
      ),
    );
  }

  Widget _pkChatStrip() {
    final recent = _pkChatMessages.reversed.take(4).toList();
    if (recent.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 7),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0x5520172B),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0x447EBCD0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('LIVE CHAT • BOTH SIDES',
            style: TextStyle(color: Color(0xFFFFE0A0), fontSize: 8, fontWeight: FontWeight.w900)),
          for (final row in recent)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '${_displayName((row['sender_id'] ?? '').toString())}: ${(row['message'] ?? '').toString()}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
    );
  }

  Widget _pkSupporterSeat(int team, int rank) {
    final supporters = _pkSupportersByTeam[team] ?? const <Map<String, dynamic>>[];
    final donor = rank <= supporters.length ? supporters[rank - 1] : null;
    final userId = (donor?['user_id'] ?? '').toString();
    final profile = _profiles[userId] ?? const <String, dynamic>{};
    final avatar = (profile['avatar_url'] ?? '').toString();
    final coins = (donor?['coins'] as num?)?.toInt() ?? 0;
    final rankColor = rank == 1
        ? const Color(0xFFFFD56D)
        : rank == 2 ? const Color(0xFFB8D5FF) : const Color(0xFFD6A58A);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Stack(clipBehavior: Clip.none, children: [
            CircleAvatar(
              radius: 12,
              backgroundColor: const Color(0xFF79658C),
              backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
              child: avatar.startsWith('http') ? null
                  : const Icon(Icons.person_outline_rounded, color: Colors.white70, size: 13),
            ),
            Positioned(right: -4, top: -5, child: Container(
              width: 12, height: 12, alignment: Alignment.center,
              decoration: BoxDecoration(color: rankColor, shape: BoxShape.circle),
              child: Text(rank.toString(), style: const TextStyle(
                color: Color(0xFF30213C), fontSize: 7, fontWeight: FontWeight.w900)),
            )),
          ]),
          const SizedBox(width: 3),
          Flexible(child: Text(coins > 0 ? coins.toString() : '—',
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: rankColor, fontSize: 8, fontWeight: FontWeight.w900))),
        ]),
      ),
    );
  }

  Future<void> _showPkFansRanking() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: const Color(0xFF29262F),
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 560),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
              child: Row(children: [
                const Icon(Icons.chevron_left_rounded, color: Colors.white70),
                const Expanded(child: Text('CURRENT PK FANS RANKING',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900))),
                IconButton(onPressed: () => Navigator.pop(dialogContext),
                  icon: const Icon(Icons.close_rounded, color: Colors.white70)),
              ]),
            ),
            Row(children: [
              Expanded(child: _pkRankingTeamHeader(1)),
              const Padding(padding: EdgeInsets.symmetric(horizontal: 5),
                child: Text('VS', style: TextStyle(color: Color(0xFFFF83A8), fontSize: 24, fontWeight: FontWeight.w900))),
              Expanded(child: _pkRankingTeamHeader(2)),
            ]),
            const SizedBox(height: 8),
            Flexible(child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
              children: [
                for (var rank = 1; rank <= 5; rank++)
                  Row(children: [
                    Expanded(child: _pkRankingFanRow(1, rank)),
                    const SizedBox(width: 6),
                    Expanded(child: _pkRankingFanRow(2, rank)),
                  ]),
              ],
            )),
          ]),
        ),
      ),
    );
  }

  Widget _pkRankingTeamHeader(int team) {
    final teamRows = _participants.where((p) =>
      (p['team_number'] as num?)?.toInt() == team).toList();
    final user = teamRows.isEmpty ? null : teamRows.first;
    final uid = (user?['user_id'] ?? '').toString();
    final profile = _profiles[uid] ?? const <String, dynamic>{};
    final avatar = (profile['avatar_url'] ?? '').toString();
    final color = team == 1 ? const Color(0xFFFF83A8) : const Color(0xFF83DDE5);
    return Column(children: [
      CircleAvatar(radius: 23, backgroundColor: const Color(0xFF51465B),
        backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
        child: avatar.startsWith('http') ? null : const Icon(Icons.person, color: Colors.white70)),
      const SizedBox(height: 4),
      Text(uid.isEmpty ? 'TEAM $team' : _displayName(uid),
        maxLines: 1, overflow: TextOverflow.ellipsis,
        style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 10)),
    ]);
  }

  Widget _pkRankingFanRow(int team, int rank) {
    final fans = _pkSupportersByTeam[team] ?? const <Map<String, dynamic>>[];
    final fan = rank <= fans.length ? fans[rank - 1] : null;
    final uid = (fan?['user_id'] ?? '').toString();
    final profile = _profiles[uid] ?? const <String, dynamic>{};
    final avatar = (profile['avatar_url'] ?? '').toString();
    final name = fan == null ? 'Vacant spots' :
      (profile['display_name'] ?? profile['username'] ?? 'Supporter').toString();
    final coins = (fan?['coins'] as num?)?.toInt() ?? 0;
    return Container(
      margin: const EdgeInsets.only(top: 7),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 7),
      decoration: BoxDecoration(color: const Color(0xFF38343E),
        borderRadius: BorderRadius.circular(11)),
      child: Row(children: [
        Text(rank.toString(), style: TextStyle(
          color: rank == 1 ? const Color(0xFFFFD36A) : Colors.white70,
          fontWeight: FontWeight.w900, fontSize: 11)),
        const SizedBox(width: 5),
        CircleAvatar(radius: 15, backgroundColor: const Color(0xFF655D6C),
          backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
          child: avatar.startsWith('http') ? null : const Icon(Icons.event_seat_rounded, color: Colors.white70, size: 16)),
        const SizedBox(width: 5),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w800)),
          Text(coins == 0 ? ' ' : '$coins coins',
            style: const TextStyle(color: Color(0xFFFFD36A), fontSize: 8, fontWeight: FontWeight.w800)),
        ])),
      ]),
    );
  }

  Widget _pkSupporterTeamPanel(int team) {
    final color = team == 1 ? const Color(0xFFFF82A8) : const Color(0xFF83E5DF);
    return Expanded(child: GestureDetector(
      onTap: _showPkFansRanking,
      child: Container(
      padding: const EdgeInsets.fromLTRB(3, 4, 3, 4),
      decoration: BoxDecoration(
        color: const Color(0x7720172B),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: color.withOpacity(.5)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(team == 1 ? 'TOP SUPPORTERS' : 'TOP SUPPORTERS',
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(color: color, fontSize: 7.5, fontWeight: FontWeight.w900)),
        const SizedBox(height: 3),
        Row(children: [
          for (var rank = 1; rank <= 3; rank++)
            Expanded(child: _pkSupporterSeat(team, rank)),
        ]),
      ]),
    )));
  }

  String _teamIntroName(int team) {
    for (final row in _participants) {
      if ((row['team_number'] as num?)?.toInt() == team) {
        return _displayName((row['user_id'] ?? '').toString());
      }
    }
    return team == 1 ? 'PLAYER ONE' : 'PLAYER TWO';
  }

  String _teamIntroAvatar(int team) {
    for (final row in _participants) {
      if ((row['team_number'] as num?)?.toInt() == team) {
        final userId = (row['user_id'] ?? '').toString();
        return (_profiles[userId]?['avatar_url'] ?? '').toString();
      }
    }
    return '';
  }

  String _pkTeamName(int team) {
    for (final row in _participants) {
      if ((row['team_number'] as num?)?.toInt() == team) {
        return _displayName((row['user_id'] ?? '').toString());
      }
    }
    return 'TEAM ' + team.toString();
  }

  Widget _pkIdentityHeader() {
    final left = _participants.where((p) => (p['team_number'] as num?)?.toInt() == 1).toList();
    final right = _participants.where((p) => (p['team_number'] as num?)?.toInt() == 2).toList();
    Widget identity(Map<String, dynamic>? row, Color color) {
      final uid = (row?['user_id'] ?? '').toString();
      final profile = _profiles[uid] ?? const <String, dynamic>{};
      final avatar = (profile['avatar_url'] ?? '').toString();
      return Expanded(child: Row(children: [
        CircleAvatar(radius: 15, backgroundColor: color.withOpacity(.2),
          backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
          child: avatar.startsWith('http') ? null : const Icon(Icons.person, color: Colors.white70, size: 16)),
        const SizedBox(width: 5),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(uid.isEmpty ? 'WAITING FOR PLAYER' : _displayName(uid), maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
          Text(uid == _uid ? 'YOU' : (uid.isEmpty ? 'OPEN SLOT' : 'LIVE HOST'),
            style: TextStyle(color: color, fontSize: 8, fontWeight: FontWeight.w800)),
        ])),
      ]));
    }
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xEE291A3D), Color(0xEE153B4A)]),
        borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0x88E9D18B))),
      child: Row(children: [
        identity(left.isEmpty ? null : left.first, const Color(0xFFFF82A8)),
        Container(width: 1, height: 30, color: Colors.white24, margin: const EdgeInsets.symmetric(horizontal: 8)),
        identity(right.isEmpty ? null : right.first, const Color(0xFF83E5DF)),
        const SizedBox(width: 7),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          const Text('PK RECORD', style: TextStyle(color: Color(0xFFFFD978), fontSize: 7, fontWeight: FontWeight.w900)),
          Text('$_pkWins W • $_pkLosses L', style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w900)),
        ]),
      ]),
    );
  }

  Widget _buildEmbeddedBattleArena(List<Widget> tiles, bool active, int teamOneScore, int teamTwoScore) {
    final status = (_battle?['battle_status'] ?? '').toString();
    final waiting = status == 'waiting';
    final completed = status == 'completed';
    final isParticipant = _participants.any((p) => p['user_id']?.toString() == _uid);
    final maxParticipants = (_battle?['max_participants'] as num?)?.toInt() ?? 2;
    // Only the live-room host starts the match. Joining players never auto-start it.
    final canStart = waiting && isParticipant && widget.canCreateBattle &&
        _participants.length >= 2 &&
        (_battle?['battle_type'] != 'friend' || _participants.length == 2);
    final isLargeBattle = maxParticipants > 2 || tiles.length > 2;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LayoutBuilder(builder: (context, constraints) {
        final availableHeight = constraints.maxHeight;
        final videoTop = 72.0;
        final videoHeight = (availableHeight * (isLargeBattle ? .48 : .43))
            .clamp(isLargeBattle ? 250.0 : 230.0, isLargeBattle ? 390.0 : 350.0);
        final panelTop = videoTop + videoHeight + 8;
        return Stack(children: [
          const Positioned(left: 0, right: 0, top: 0, bottom: 82,
            child: ColoredBox(color: Color(0xFF100D18))),
          Positioned(
            top: 0, left: 0, right: 0,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(height: 32, alignment: Alignment.center,
                decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF8E49E8), Color(0xFFFF4E9B), Color(0xFF21B9C7)])),
                child: const Text('✦  ZOONL  PK  ✦', style: TextStyle(color: Colors.white, fontSize: 16,
                  fontWeight: FontWeight.w900, letterSpacing: 2, shadows: [Shadow(color: Color(0xAA24123D), blurRadius: 8, offset: Offset(0, 2))]))),
              const SizedBox(height: 5),
              _pkIdentityHeader(),
            ]),
          ),
          Positioned(
            top: videoTop, left: 8, right: 8,
            height: videoHeight,
            child: tiles.length <= 2
                ? Row(children: [
                    Expanded(child: tiles.isNotEmpty ? tiles[0] : const SizedBox.shrink()),
                    const SizedBox(width: 6),
                    Expanded(child: tiles.length > 1 ? tiles[1] : const Center(
                      child: Text('WAITING FOR OPPONENT', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                    )),
                  ])
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final team in [1, 2])
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: team == 1 ? 3 : 0, left: team == 2 ? 3 : 0),
                            child: Builder(builder: (context) {
                              final teamIndexes = <int>[
                                for (var i = 0; i < _participants.length && i < tiles.length; i++)
                                  if ((_participants[i]['team_number'] as num?)?.toInt() == team) i,
                              ];
                              Widget emptySlot(String label) => Container(
                                decoration: BoxDecoration(
                                  color: const Color(0xFF241B32),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Colors.white24),
                                ),
                                alignment: Alignment.center,
                                child: Text(label, style: const TextStyle(color: Colors.white60, fontSize: 9, fontWeight: FontWeight.w700)),
                              );
                              return Column(children: [
                                Expanded(
                                  flex: 3,
                                  child: teamIndexes.isNotEmpty
                                      ? tiles[teamIndexes[0]]
                                      : emptySlot('TEAM $team'),
                                ),
                                const SizedBox(height: 5),
                                Expanded(
                                  flex: 2,
                                  child: Row(children: [
                                    Expanded(child: teamIndexes.length > 1 ? tiles[teamIndexes[1]] : emptySlot('2')),
                                    const SizedBox(width: 5),
                                    Expanded(child: teamIndexes.length > 2 ? tiles[teamIndexes[2]] : emptySlot('3')),
                                  ]),
                                ),
                              ]);
                            }),
                          ),
                        ),
                    ],
                  ),
          ),
          Positioned(
            top: 38, right: 10,
            child: Material(
              color: const Color(0xDD21152F),
              borderRadius: BorderRadius.circular(18),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Padding(
                  padding: EdgeInsets.only(left: 10),
                  child: Text('PK LIVE', style: TextStyle(color: Color(0xFFFFD978), fontSize: 10, fontWeight: FontWeight.w900)),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded, color: Colors.white, size: 18),
                ),
              ]),
            ),
          ),
          Positioned(
            top: panelTop, left: 7, right: 7, bottom: 90,
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xEE2A1B3A), Color(0xEE18263F)]),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0x99E7C77D)),
                  boxShadow: const [BoxShadow(color: Color(0x77000000), blurRadius: 12)],
                ),
                child: active
                    ? Column(mainAxisSize: MainAxisSize.min, children: [
                        Row(children: [
                          Expanded(child: _pkScoreSide('', teamOneScore, const Color(0xFFFF82A8))),
                          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFFFC857), Color(0xFFFF6C8D), Color(0xFF8D5BEE)]),
                              borderRadius: BorderRadius.circular(12), boxShadow: const [BoxShadow(color: Color(0x88A65CE0), blurRadius: 8)]),
                            child: const Text('PK', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.5))),
                          Expanded(child: _pkScoreSide('', teamTwoScore, const Color(0xFF83E5DF), alignRight: true)),
                        ]),
                        const SizedBox(height: 4),
                        Row(children: [
                          Expanded(child: Text(_countdown, style: const TextStyle(color: Color(0xFFFFE0A0), fontSize: 13, fontWeight: FontWeight.w900))),
                          Expanded(child: _pkMovingScoreBar(teamOneScore, teamTwoScore)),
                          Expanded(child: Text('$_pkWins W / $_pkLosses L', textAlign: TextAlign.end,
                            style: const TextStyle(color: Colors.white70, fontSize: 8, fontWeight: FontWeight.w800))),
                        ]),
                        const SizedBox(height: 6),
                        Row(children: [
                          _pkSupporterTeamPanel(1),
                          const SizedBox(width: 5),
                          _pkSupporterTeamPanel(2),
                        ]),
                        _pkChatStrip(),
                      ])
                    : completed
                      ? Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(
                            teamOneScore == teamTwoScore ? '🤝 PK DRAW' :
                              (teamOneScore > teamTwoScore ? '🏆 TEAM 1 WINS' : '🏆 TEAM 2 WINS'),
                            style: const TextStyle(color: Color(0xFFFFE0A0), fontSize: 18, fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 4),
                          Row(children: [
                            Expanded(child: _pkScoreSide('', teamOneScore, const Color(0xFFFF82A8))),
                            const Expanded(child: Center(child: Text('FINAL', style: TextStyle(color: Colors.white70, fontSize: 8, fontWeight: FontWeight.w900)))),
                            Expanded(child: _pkScoreSide('', teamTwoScore, const Color(0xFF83E5DF), alignRight: true)),
                          ]),
                          const SizedBox(height: 5),
                          Text(teamOneScore == teamTwoScore ? 'Both teams finished level.' :
                            (teamOneScore > teamTwoScore ? '😢 TEAM 2 • LOSS' : '😢 TEAM 1 • LOSS'),
                            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 6),
                          Row(children: [
                            Expanded(child: FilledButton(
                              onPressed: _busy ? null : _voteRematch,
                              child: const Text('REMATCH'),
                            )),
                            const SizedBox(width: 6),
                            Expanded(child: OutlinedButton(
                              onPressed: _busy ? null : _cancelBattle,
                              style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54)),
                              child: const Text('CLOSE PK'),
                            )),
                          ]),
                        ])
                    : Column(mainAxisSize: MainAxisSize.min, children: [
                        Row(children: [
                          Expanded(child: Text(_pkTeamName(1), style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900))),
                          const Text('VS', style: TextStyle(color: Color(0xFFFFD978), fontSize: 11, fontWeight: FontWeight.w900)),
                          Expanded(child: Text(_pkTeamName(2), textAlign: TextAlign.end, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900))),
                        ]),
                        const SizedBox(height: 6),
                        Row(children: [
                          Expanded(child: OutlinedButton.icon(
                            onPressed: _cancelBattle,
                            icon: const Icon(Icons.close_rounded, size: 16),
                            label: const Text('CANCEL'),
                            style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54)),
                          )),
                          const SizedBox(width: 7),
                          Expanded(child: FilledButton.icon(
                            onPressed: canStart ? _startBattle : null,
                            icon: const Icon(Icons.play_arrow_rounded, size: 17),
                            label: Text(canStart ? 'START PK' : 'WAITING ' + _participants.length.toString() + '/' + maxParticipants.toString()),
                            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8C5BE8), foregroundColor: Colors.white),
                          )),
                        ]),
                        if (!canStart)
                          const Padding(padding: EdgeInsets.only(top: 3),
                            child: Text('Both players must join before starting.',
                              style: TextStyle(color: Colors.white70, fontSize: 8))),
                      ]),
              ),
            ),
          ),
          if (_showVersusIntro)
            Positioned.fill(child: _PkVersusIntro(
              leftName: _teamIntroName(1), rightName: _teamIntroName(2),
              leftAvatar: _teamIntroAvatar(1), rightAvatar: _teamIntroAvatar(2),
              onComplete: () { if (mounted) setState(() => _showVersusIntro = false); },
            )),
        ]);
      }),
    );
  }

  Widget _buildBattleArena() {
    final battle = _battle!;
    final status = (battle['battle_status'] ?? '').toString();
    final max = (battle['max_participants'] as num?)?.toInt() ?? 2;
    final settings = battle['settings'] is Map ? Map<String, dynamic>.from(battle['settings']) : <String, dynamic>{};
    final winningTeam = (settings['winner_team_number'] as num?)?.toInt();
    final myRows = _participants.where((p) => p['user_id']?.toString() == _uid).toList();
    final myTeam = myRows.isEmpty ? null : (myRows.first['team_number'] as num?)?.toInt();
    final isParticipant = _participants.any((p) => p['user_id']?.toString() == _uid);
    final canInvite = status == 'waiting' && isParticipant && _participants.length < max;
    final canStart = status == 'waiting' && isParticipant && _participants.length >= 2 &&
        (battle['battle_type'] != 'friend' || _participants.length == 2);
    final teamOneScore = _participants.where((p) => (p['team_number'] as num?)?.toInt() == 1)
        .fold<int>(0, (sum, p) => sum + ((p['score'] as num?)?.toInt() ?? 0));
    final teamTwoScore = _participants.where((p) => (p['team_number'] as num?)?.toInt() == 2)
        .fold<int>(0, (sum, p) => sum + ((p['score'] as num?)?.toInt() ?? 0));
    final tiles = _buildPkVideoTiles();
    final active = status == 'active';

    if (widget.embeddedInLiveRoom) {
      return _buildEmbeddedBattleArena(tiles, active, teamOneScore, teamTwoScore);
    }

    return Scaffold(
      backgroundColor: const Color(0xFF100D18),
      body: Stack(fit: StackFit.expand, children: [
        Positioned.fill(
          child: GridView.count(
            padding: EdgeInsets.fromLTRB(8, 76, 8, active ? 252 : 148),
            crossAxisCount: 2,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            // Reference PK layout: balanced portrait video frames, not extra-tall tiles.
            childAspectRatio: tiles.length <= 2 ? .67 : .88,
            children: tiles,
          ),
        ),
        Positioned(top: 0, left: 0, right: 0,
          child: SafeArea(bottom: false, child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xEE1B1428), Color(0xAA1B1428)]),
            ),
            child: Row(children: [
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
              ),
              const Expanded(child: Text('ZOONL PK MATCH',
                style: TextStyle(color: Color(0xFFFFE0A0), fontSize: 13, fontWeight: FontWeight.w900))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: active
                        ? const [Color(0xFFED4D8B), Color(0xFF6954D8)]
                        : const [Color(0xFF7D5BAA), Color(0xFF397F93)],
                  ),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(active ? 'LIVE MATCH' : status == 'completed' ? 'RESULT' : 'VIDEO READY',
                  style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900)),
              ),

            ]),
          )),
        ),
        if (active)
          Positioned(
            top: 61,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xDD1B1428),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFFFE0A0), width: 1),
                ),
                child: Text(_countdown, style: const TextStyle(
                  color: Color(0xFFFFE0A0), fontSize: 18, fontWeight: FontWeight.w900)),
              ),
            ),
          ),
        Positioned(left: 0, right: 0, bottom: 0,
          child: SafeArea(top: false, child: Container(
            padding: const EdgeInsets.fromLTRB(9, 9, 9, 8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xF62A1B3A), Color(0xF018263F), Color(0xF02C1936)],
              ),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              border: Border.all(color: const Color(0x99E7C77D)),
              boxShadow: const [BoxShadow(color: Color(0x77000000), blurRadius: 18, offset: Offset(0, -5))],
            ),
            child: active
                ? Column(mainAxisSize: MainAxisSize.min, children: [
                    Row(children: [
                      Expanded(child: _pkScoreSide(_pkTeamName(1), teamOneScore, const Color(0xFFFF82A8))),
                      const SizedBox(width: 8),
                      Expanded(child: _pkScoreSide(_pkTeamName(2), teamTwoScore,
                        const Color(0xFF83E5DF), alignRight: true)),
                    ]),
                    const SizedBox(height: 7),
                    _pkMovingScoreBar(teamOneScore, teamTwoScore),
                    const SizedBox(height: 8),
                    Row(children: [
                      _pkSupporterTeamPanel(1),
                      const SizedBox(width: 6),
                      _pkSupporterTeamPanel(2),
                    ]),
                    _pkChatStrip(),
                  ])
                : status == 'completed'
                  ? Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(
                        _battle?['winner_user_id'] == null ? 'PK RESULT • TIE' :
                          (myTeam == winningTeam ? '🏆 VICTORY!' : 'DEFEAT'),
                        style: const TextStyle(color: Color(0xFFFFE0A0), fontSize: 19, fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 5),
                      Text('RESULT WINDOW • ${_resultSecondsLeft}s',
                        style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(child: Text('TEAM 1  ${teamOneScore}', textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFFFF82A8), fontWeight: FontWeight.w900))),
                        Expanded(child: Text('TEAM 2  ${teamTwoScore}', textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFF83E5DF), fontWeight: FontWeight.w900))),
                      ]),
                      const SizedBox(height: 7),
                      Row(children: [
                        Expanded(child: FilledButton(
                          onPressed: _busy ? null : _voteRematch,
                          child: const Text('AGAIN / REMATCH'),
                        )),
                        const SizedBox(width: 7),
                        Expanded(child: OutlinedButton(
                          onPressed: _busy ? null : _cancelBattle,
                          style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54)),
                          child: const Text('FINISH / CANCEL'),
                        )),
                      ]),
                    ])
                : Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('PK LOBBY • BOTH LIVE VIDEOS CONNECTED',
                      style: TextStyle(color: Color(0xFFFFE0A0), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: .8)),
                    const SizedBox(height: 7),
                    if (canInvite) ...[
                      Row(children: [
                        Expanded(child: OutlinedButton.icon(
                          onPressed: _inviteById,
                          icon: const Icon(Icons.tag_rounded),
                          label: const Text('INVITE BY ID'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Color(0xFFBDA4E5)),
                          ),
                        )),
                        const SizedBox(width: 7),
                        Expanded(child: OutlinedButton.icon(
                          onPressed: _inviteFriends,
                          icon: const Icon(Icons.people_alt_rounded),
                          label: const Text('INVITE FRIENDS'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Color(0xFF83E5DF)),
                          ),
                        )),
                      ]),
                    ],
                    if (isParticipant) ...[
                      const SizedBox(height: 6),
                      SizedBox(width: double.infinity, child: FilledButton.icon(
                        onPressed: canStart ? _startBattle : null,
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(canStart ? 'START PK MATCH' :
                          'START AVAILABLE FROM 2 PLAYERS • ${_participants.length}/${max}'),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFE94F91),
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: const Color(0xFF665878),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      )),
                      const SizedBox(height: 4),
                      SizedBox(width: double.infinity, child: OutlinedButton.icon(
                        onPressed: _cancelBattle, icon: const Icon(Icons.close_rounded),
                        label: const Text('CANCEL PK'),
                        style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                      )),
                    ] else
                      const Text('Waiting for the host to invite you.',
                        style: TextStyle(color: Colors.white70, fontSize: 10)),
                  ]),
          )),
        ),
        if (_showVersusIntro)
          Positioned.fill(
            child: _PkVersusIntro(
              leftName: _teamIntroName(1),
              rightName: _teamIntroName(2),
              leftAvatar: _teamIntroAvatar(1),
              rightAvatar: _teamIntroAvatar(2),
              onComplete: () {
                if (mounted) setState(() => _showVersusIntro = false);
              },
            ),
          ),
        if (_pkConnecting)
          const Positioned(left: 0, right: 0, top: 88,
            child: Center(child: CircularProgressIndicator(
              strokeWidth: 2, color: Color(0xFFFFE0A0)))),
        if (_pkMediaError != null)
          Positioned(left: 12, right: 12, top: 96,
            child: IgnorePointer(child: Text('PK media: ' + _pkMediaError!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFFFB5B5), fontSize: 10)))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return Scaffold(
      backgroundColor: widget.embeddedInLiveRoom ? Colors.transparent : const Color(0xFF100D18),
      body: widget.embeddedInLiveRoom
          ? const SizedBox.shrink()
          : const Center(child: Text('ZOONL PK', style: TextStyle(
              color: Color(0xFFFFE0A0), fontWeight: FontWeight.w900, letterSpacing: 2))),
    );
    if (_battle != null && (_battle!['battle_status'] == 'waiting' || _battle!['battle_status'] == 'active' || _resultWindowOpen(_battle!))) {
      return _buildBattleArena();
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF7F2FB),
      appBar: AppBar(
        title: const Text('ZOONL PK MATCH'),
        backgroundColor: const Color(0xFFF0E8F8),
        foregroundColor: const Color(0xFF4D3868),
        actions: [IconButton(onPressed: () => _load(silent: true), icon: const Icon(Icons.refresh_rounded))],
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
