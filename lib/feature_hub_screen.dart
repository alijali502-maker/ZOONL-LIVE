import 'package:flutter/material.dart';

import 'core/backend.dart';
import 'features/live_screen.dart';
import 'role_portals_screen.dart';
import 'settings_center_screen.dart';
import 'short_video_studio_screen.dart';
import 'short_video_feed_screen.dart';

class FeatureHubScreen extends StatefulWidget {
  final String? roomTypeFilter;
  const FeatureHubScreen({super.key, this.roomTypeFilter});

  @override
  State<FeatureHubScreen> createState() => _FeatureHubScreenState();
}

class _FeatureHubScreenState extends State<FeatureHubScreen> {
  static const Color _bg = Color(0xFFFFF8F2);
  static const Color _panel = Color(0xFF0D2635);
  static const Color _panelRaised = Color(0xFF12384A);
  static const Color _gold = Color(0xFF18D6C3);
  static const Color _teal = Color(0xFF18D6C3);
  static const Color _muted = Color(0xFFA9C0CB);

  bool _loading = true;
  bool _canHost = false;
  String? _error;
  Map<String, dynamic> _profile = {};
  List<Map<String, dynamic>> _rooms = [];
  List<Map<String, dynamic>> _gifts = [];
  List<Map<String, dynamic>> _guestInvites = [];
  List<Map<String, dynamic>> _privateInvites = [];
  List<Map<String, dynamic>> _shortVideos = [];
  List<Map<String, dynamic>> _members = [];

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, value) => MapEntry(key.toString(), value));
    }
    return <String, dynamic>{};
  }

  Future<void> _loadDashboard() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final userId = Backend.currentUserId;
      if (userId == null) {
        throw StateError('Login required.');
      }

      final profile = await Backend.client
          .from('profiles')
          .select('username, display_name, avatar_url, is_verified')
          .eq('id', userId)
          .maybeSingle();

      final publicProfile = await Backend.client
          .from('user_public_profiles')
          .select('zoonl_id')
          .eq('user_id', userId)
          .maybeSingle();
      final owner = await Backend.isZoonlOwner();
      final dynamic serverLevelRaw = await Backend.client.rpc('zoonl_my_level');
      if (serverLevelRaw is! num) {
        throw StateError('Supabase did not return the current wealth level.');
      }
      final serverLevel = serverLevelRaw.toInt().clamp(1, 100);
      var roomQuery = Backend.client
          .from('live_rooms')
          .select('id, owner_id, room_name, room_type, viewer_count, is_private, is_locked')
          .eq('is_live', true)
          .eq('is_private', false)
          .eq('is_locked', false);
      if (widget.roomTypeFilter != null) {
        roomQuery = roomQuery.eq('room_type', widget.roomTypeFilter!);
      }
      final roomsRaw = await roomQuery
          .order('created_at', ascending: false)
          .limit(30);

      final guestInvitesRaw = await Backend.client
          .from('room_guest_invitations')
          .select('id, room_id, inviter_id, invitee_id, seat_number, invite_status, expires_at, is_video_enabled, is_audio_enabled')
          .eq('invitee_id', userId)
          .eq('invite_status', 'pending')
          .gt('expires_at', DateTime.now().toUtc().toIso8601String())
          .order('created_at', ascending: false);

      final privateInvitesRaw = await Backend.client
          .from('private_room_invites')
          .select('id, room_id, inviter_id, invite_status, expires_at, created_at')
          .eq('invitee_id', userId)
          .eq('invite_status', 'pending')
          .gt('expires_at', DateTime.now().toUtc().toIso8601String())
          .order('created_at', ascending: false);

      final membersRaw = await Backend.client
          .from('user_public_profiles')
          .select('user_id,zoonl_id,username,avatar_url,bio')
          .order('created_at', ascending: false)
          .limit(100);

      final shortsRaw = await Backend.client
          .from('short_videos')
          .select('id,user_id,video_url,caption,duration_seconds,likes_count,created_at')
          .eq('is_public', true)
          .order('created_at', ascending: false)
          .limit(5);

      final liveByOwner = <String, Map<String, dynamic>>{};
      for (final room in (roomsRaw as List)) {
        final roomMap = _map(room);
        liveByOwner[(roomMap['owner_id'] ?? '').toString()] = roomMap;
      }
      final members = (membersRaw as List).map((row) {
        final member = _map(row);
        final liveRoom = liveByOwner[(member['user_id'] ?? '').toString()];
        return <String, dynamic>{...member, 'live_room': liveRoom};
      }).toList()
        ..sort((a, b) {
          final aLive = a['live_room'] != null;
          final bLive = b['live_room'] != null;
          if (aLive != bLive) return aLive ? -1 : 1;
          return (a['username'] ?? '').toString().toLowerCase()
              .compareTo((b['username'] ?? '').toString().toLowerCase());
        });

      final giftsRaw = await Backend.client
          .from('gifts')
          .select('id, gift_name, coin_price')
          .eq('is_active', true)
          .order('coin_price', ascending: true)
          .limit(8);

      if (!mounted) return;
      setState(() {
        _profile = <String, dynamic>{
          ..._map(profile),
          'zoonl_id': publicProfile?['zoonl_id'],
          'server_level': serverLevel,
        };
        _canHost = owner || profile?['is_verified'] == true;
        _rooms = (roomsRaw as List)
            .map((row) => _map(row))
            .toList();
        _gifts = (giftsRaw as List)
            .map((row) => _map(row))
            .toList();
        _guestInvites = (guestInvitesRaw as List)
            .map((row) => _map(row))
            .toList();
        _privateInvites = (privateInvitesRaw as List)
            .map((row) => _map(row))
            .toList();
        _shortVideos = (shortsRaw as List)
            .map((row) => _map(row))
            .toList();
        _members = members;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _startLive({required String roomType}) async {
    if (!_canHost) {
      _notice('Broadcasting is available to the Owner or an approved Host only.');
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LiveScreen(
          userName: (_profile['display_name'] ?? 'ZOONL Host').toString(),
          userId: (_profile['zoonl_id'] ?? '').toString(),
          roomType: roomType,
        ),
      ),
    );
    _loadDashboard();
  }

  Future<void> _openShortStudio() async {
    final uploaded = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const ShortVideoStudioScreen()),
    );
    if (uploaded == true) await _loadDashboard();
  }

  Future<void> _openShortFeed({bool onlyMine = false}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ShortVideoFeedScreen(onlyMine: onlyMine),
      ),
    );
    await _loadDashboard();
  }

  Future<void> _openMemberCard(Map<String, dynamic> member) async {
    final room = member['live_room'] is Map
        ? Map<String, dynamic>.from(member['live_room'] as Map)
        : null;
    final avatar = (member['avatar_url'] ?? '').toString();
    final rawName = (member['username'] ?? '').toString().trim();
    final displayName = rawName.isEmpty || rawName.startsWith('user_')
        ? 'ZOONL Member'
        : rawName;
    final zoonlId = (member['zoonl_id'] ?? '').toString();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 48,
                backgroundColor: _panelRaised,
                backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                child: avatar.startsWith('http') ? null : const Icon(Icons.person, size: 42, color: _muted),
              ),
              const SizedBox(height: 12),
              Text(displayName, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text('ZOONL ID: $zoonlId', style: const TextStyle(color: _teal, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(room != null ? '● ONLINE • LIVE NOW' : '● OFFLINE',
                style: TextStyle(color: room != null ? const Color(0xFF4DE6A2) : _muted, fontWeight: FontWeight.w800)),
              if ((member['bio'] ?? '').toString().trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(member['bio'].toString(), textAlign: TextAlign.center,
                  style: const TextStyle(color: _muted)),
              ],
              const SizedBox(height: 18),
              if (room != null)
                SizedBox(width: double.infinity, child: FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    _joinRoom(room);
                  },
                  icon: const Icon(Icons.play_circle_fill),
                  label: const Text('JOIN LIVE'),
                ))
              else
                SizedBox(width: double.infinity, child: OutlinedButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: const Text('CLOSE PROFILE'),
                )),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _respondGuestInvite(
    Map<String, dynamic> invitation,
    bool accept,
  ) async {
    try {
      final seatId = await Backend.client.rpc(
        'room_respond_guest_invitation',
        params: <String, dynamic>{
          'p_invitation_id': invitation['id'],
          'p_accept': accept,
        },
      );
      if (!mounted) return;
      if (accept) {
        if (seatId == null) {
          _notice('This guest invitation expired or the seat was taken.');
          await _loadDashboard();
          return;
        }
        final roomId = invitation['room_id'].toString();
        final room = await Backend.client
            .from('live_rooms')
            .select('id, owner_id, room_name, room_type, viewer_count, is_private, is_locked, is_live')
            .eq('id', roomId)
            .maybeSingle();
        if (room == null || room['is_live'] != true) {
          _notice('This live room has already ended.');
          await _loadDashboard();
          return;
        }
        await _joinRoom(_map(room));
      } else {
        _notice('Guest invitation declined.');
      }
      await _loadDashboard();
    } catch (error) {
      _notice('Guest invitation could not be processed: $error');
    }
  }


  Future<void> _respondPrivateInvite(Map<String, dynamic> invite, bool accept) async {
    try {
      await Backend.client.rpc('private_room_respond_invite', params: {
        'p_invite_id': invite['id'],
        'p_accept': accept,
      });
      if (!mounted) return;
      if (!accept) {
        _notice('Private room invitation declined.');
        await _loadDashboard();
        return;
      }
      final room = await Backend.client.from('live_rooms')
          .select('id, owner_id, room_name, room_type, viewer_count, is_private, is_locked, is_live')
          .eq('id', invite['room_id'].toString()).maybeSingle();
      if (room == null || room['is_live'] != true) {
        _notice('This private live has already ended.');
        await _loadDashboard();
        return;
      }
      await _joinRoom(_map(room));
      await _loadDashboard();
    } catch (error) {
      _notice('Private invitation could not be processed: $error');
    }
  }

  Future<void> _joinRoom(Map<String, dynamic> room) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LiveScreen(
          userName: (_profile['display_name'] ?? 'ZOONL User').toString(),
          userId: (_profile['zoonl_id'] ?? '').toString(),
          joinRoomId: room['id'].toString(),
          roomType: (room['room_type'] ?? 'video').toString(),
        ),
      ),
    );
    _loadDashboard();
  }

  Widget _panelCard({required Widget child, EdgeInsets padding = const EdgeInsets.all(15)}) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x55FFFFFF)),
      ),
      child: child,
    );
  }

  Widget _sectionTitle(String title, {String? trailing, VoidCallback? onTap}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 20, 2, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title.toUpperCase(),
              style: const TextStyle(
                color: _gold,
                fontSize: 12,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.1,
              ),
            ),
          ),
          if (trailing != null)
            TextButton(
              onPressed: onTap,
              child: Text(trailing, style: const TextStyle(color: _teal, fontSize: 11)),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = (_profile['display_name'] ?? 'ZOONL Member').toString();
    final publicId = (_profile['zoonl_id'] ?? '').toString();
    final level = (_profile['server_level'] as num?)?.toInt() ?? 1;

    return Scaffold(
      backgroundColor: _bg,
      body: RefreshIndicator(
        color: _gold,
        backgroundColor: _panel,
        onRefresh: _loadDashboard,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 30),
          children: [
            _sectionTitle('ZOONL MEMBERS', trailing: 'REFRESH', onTap: _loadDashboard),
            if (_loading && _members.isEmpty)
              const Center(child: Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator(color: _teal)))
            else if (_members.isEmpty)
              _panelCard(child: const Text(
                'New ZOONL accounts will appear here automatically after registration.',
                style: TextStyle(color: _muted, fontSize: 12),
              ))
            else
              ..._members.map((member) {
                final room = member['live_room'] is Map
                    ? Map<String, dynamic>.from(member['live_room'] as Map)
                    : null;
                final avatar = (member['avatar_url'] ?? '').toString();
                final rawName = (member['username'] ?? '').toString().trim();
                final displayName = rawName.isEmpty || rawName.startsWith('user_')
                    ? 'ZOONL Member'
                    : rawName;
                final zoonlId = (member['zoonl_id'] ?? '').toString();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _panelCard(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    child: ListTile(
                      onTap: () => _openMemberCard(member),
                      contentPadding: EdgeInsets.zero,
                      leading: Stack(
                        children: [
                          CircleAvatar(
                            radius: 25,
                            backgroundColor: _panelRaised,
                            backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                            child: avatar.startsWith('http') ? null : const Icon(Icons.person, color: _muted),
                          ),
                          Positioned(
                            right: 0, bottom: 0,
                            child: Container(
                              width: 13, height: 13,
                              decoration: BoxDecoration(
                                color: room != null ? const Color(0xFF20D58A) : const Color(0xFF8993A8),
                                shape: BoxShape.circle,
                                border: Border.all(color: _panel, width: 2),
                              ),
                            ),
                          ),
                        ],
                      ),
                      title: Text(displayName, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                      subtitle: Text(
                        'ZOONL ID: $zoonlId  •  ${room != null ? 'ONLINE • LIVE' : 'OFFLINE'}',
                        style: TextStyle(color: room != null ? const Color(0xFF4DE6A2) : _muted, fontSize: 11),
                      ),
                      trailing: Icon(room != null ? Icons.play_circle_fill_rounded : Icons.chevron_right,
                        color: room != null ? _teal : _muted, size: 27),
                    ),
                  ),
                );
              }),
            Row(
              children: [
                const Expanded(child: Text('SHORT VIDEOS', style: TextStyle(
                  color: _teal, fontSize: 14, fontWeight: FontWeight.w900, letterSpacing: 1.1))),
                TextButton.icon(
                  onPressed: _openShortStudio,
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  label: const Text('CREATE'),
                ),
                TextButton(onPressed: () => _openShortFeed(), child: const Text('SEE ALL')),
              ],
            ),
            _panelCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Public videos from ZOONL LIVE creators',
                    style: TextStyle(color: const Color(0xFF786E7D), fontSize: 12),
                  ),
                  if (_shortVideos.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: Text('No public Shorts yet. Videos uploaded by ZOONL members will appear here.',
                          style: TextStyle(color: _muted, fontSize: 11)),
                    )
                  else
                    ..._shortVideos.map((video) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.play_circle_fill, color: _gold, size: 30),
                      title: Text(
                        (video['caption'] ?? 'ZOONL Short').toString().isEmpty
                            ? 'ZOONL Short'
                            : (video['caption'] ?? '').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white),
                      ),
                      subtitle: Text(
                        '${video['duration_seconds']} sec • ${video['likes_count']} likes',
                        style: const TextStyle(color: _muted, fontSize: 10),
                      ),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => ShortVideoPlayerScreen(video: video),
                      )),
                    )),
                ],
              ),
            ),
            if (_privateInvites.isNotEmpty) ...[
              _sectionTitle('Private Live Invitations'),
              ..._privateInvites.map((invite) => _panelCard(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.lock_person_rounded, color: _gold, size: 28),
                  title: Text('Private Live • ${invite['room_id']}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  subtitle: const Text('Invitation expires in 10 minutes', style: TextStyle(color: _muted, fontSize: 11)),
                  trailing: Wrap(spacing: 2, children: [
                    IconButton(tooltip: 'Accept', onPressed: () => _respondPrivateInvite(invite, true),
                      icon: const Icon(Icons.check_circle, color: Colors.greenAccent)),
                    IconButton(tooltip: 'Decline', onPressed: () => _respondPrivateInvite(invite, false),
                      icon: const Icon(Icons.cancel, color: Colors.redAccent)),
                  ]),
                ),
              )),
            ],
            if (_guestInvites.isNotEmpty) ...[
              _sectionTitle('Guest Seat Invitations'),
              ..._guestInvites.map((invite) => _panelCard(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.video_call_rounded, color: _gold, size: 28),
                  title: Text('Room ${invite['room_id']} • Seat ${invite['seat_number']}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    '${invite['is_video_enabled'] == true ? 'Video' : 'Audio only'} guest invitation',
                    style: const TextStyle(color: _muted, fontSize: 11),
                  ),
                  trailing: Wrap(
                    spacing: 2,
                    children: [
                      IconButton(
                        tooltip: 'Accept',
                        onPressed: () => _respondGuestInvite(invite, true),
                        icon: const Icon(Icons.check_circle, color: Colors.greenAccent),
                      ),
                      IconButton(
                        tooltip: 'Decline',
                        onPressed: () => _respondGuestInvite(invite, false),
                        icon: const Icon(Icons.cancel, color: Colors.redAccent),
                      ),
                    ],
                  ),
                ),
              )),
            ],
            _sectionTitle('Gift Collection'),
            if (_gifts.isEmpty && !_loading)
              _panelCard(child: const Text('Gift catalog is empty or unavailable.', style: TextStyle(color: _muted, fontSize: 12)))
            else
              _panelCard(
                padding: const EdgeInsets.all(10),
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _gifts.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    childAspectRatio: 1.65,
                  ),
                  itemBuilder: (context, index) {
                    final gift = _gifts[index];
                    return Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 7),
                      decoration: BoxDecoration(
                        color: _panelRaised,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: const Color(0xFF285362)),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            (gift['gift_name'] ?? 'Gift').toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: _teal, fontSize: 10, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${gift['coin_price']} Coins',
                            maxLines: 1,
                            style: const TextStyle(color: _muted, fontSize: 9),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),

          ],
        ),
      ),
    );
  }

  Widget _portalButton({required IconData icon, required String title, required VoidCallback onTap}) {
    return Material(
      color: _panel,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 9),
          decoration: BoxDecoration(
            color: _panelRaised,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: const Color(0xFF285362)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: _teal, size: 25),
              const SizedBox(height: 7),
              Text(
                title,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
