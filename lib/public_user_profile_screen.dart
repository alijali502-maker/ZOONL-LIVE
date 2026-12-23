import 'dart:async';
import 'package:flutter/material.dart';
import 'core/backend.dart';
import 'features/live_screen.dart';
import 'features/short_video_screen.dart' as short_video;
import 'private_inbox_screen.dart';
import 'widgets/zoonl_official_role_badge.dart';
import 'widgets/zoonl_presence_indicator.dart';
import 'widgets/zoonl_user_level_sticker.dart';

/// Single navigation entry point for every public profile surface.
Future<void> openZoonlPublicProfile(
  BuildContext context, {
  required Map<String, dynamic> person,
  String membership = 'NONE',
}) async {
  final userId = (person['user_id'] ?? '').toString().trim();
  if (userId.isEmpty) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => PublicUserProfileScreen(
        person: Map<String, dynamic>.from(person),
        membership: membership,
      ),
    ),
  );
}

class PublicUserProfileScreen extends StatefulWidget {
  const PublicUserProfileScreen({super.key, required this.person, required this.membership});
  final Map<String, dynamic> person;
  final String membership;

  @override
  State<PublicUserProfileScreen> createState() => _PublicUserProfileScreenState();
}

class _PublicUserProfileScreenState extends State<PublicUserProfileScreen> {
  bool _openingLive = false;
  bool _isOwner = false;
  bool _targetRestricted = false;
  bool _following = false;
  bool _followBusy = false;
  bool _liveNow = false;
  bool _livePulse = true;
  int _profileVisitCount = 0;
  Timer? _liveRefreshTimer;
  String? _lastLiveEndedAt;
  String _profileFrameUrl = '';
  Map<String, dynamic> _userLevelRow = <String, dynamic>{};
  Map<String, dynamic> _talentLevelRow = <String, dynamic>{};
  Map<String, dynamic> _talentTierRow = <String, dynamic>{};
  Map<String, dynamic>? _topupBadge;
  Map<String, dynamic> _officialRoleBadges = <String, dynamic>{};
  bool _followListsPrivate = false;
  bool _bagPrivate = false;
  bool _sectionsLoading = true;
  List<Map<String, dynamic>> _followers = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _followingUsers = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _friendsUsers = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _bagItems = <Map<String, dynamic>>[];
  int _followersCount = 0;
  int _followingCount = 0;
  int _friendsCount = 0;

  String get _myId => Backend.currentUserId ?? '';

  @override
  void initState() {
    super.initState();
    _loadCanonicalPublicProfile();
    _recordProfileVisit();
    _loadFollowState();
    _loadTopupAgentBadge();
    _loadOfficialRoleBadges();
    _loadPublicSections();
    _loadOwnerModerationAccess();
    _refreshLiveStatus();
    _liveRefreshTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      _refreshLiveStatus();
      if (mounted) setState(() => _livePulse = !_livePulse);
    });
  }

  // Every entry point (Search, Followers, Following and Short Video) resolves
  // the same canonical public profile row before rendering profile details.
  Future<void> _loadCanonicalPublicProfile() async {
    final target = (widget.person['user_id'] ?? '').toString();
    if (target.isEmpty) return;
    try {
      final row = await Backend.client.from('user_public_profiles')
          .select('*').eq('user_id', target).maybeSingle();
      if (!mounted || row == null) return;
      var frameUrl = '';
      try {
        final visuals = await Backend.client
            .from('user_profile_visuals')
            .select('effect:profile_visual_effect_catalog(media_url,effect_type)')
            .eq('user_id', target)
            .eq('is_enabled', true);
        for (final visual in List<Map<String, dynamic>>.from(visuals)) {
          final effect = visual['effect'];
          if (effect is Map &&
              (effect['effect_type'] ?? '').toString() == 'PROFILE_THEME_FRAME') {
            final candidate = (effect['media_url'] ?? '').toString().trim();
            if (candidate.startsWith('http')) {
              frameUrl = candidate;
              break;
            }
          }
        }
      } catch (error) {
        debugPrint('ZOONL_PUBLIC_PROFILE_FRAME_LOAD: $error');
      }
      final userLevel = (row['user_level'] as num?)?.toInt() ?? 1;
      final talentLevel = (row['talent_level'] as num?)?.toInt() ?? 1;
      Map<String, dynamic> userLevelRow = <String, dynamic>{};
      Map<String, dynamic> talentLevelRow = <String, dynamic>{};
      Map<String, dynamic> talentTierRow = <String, dynamic>{};
      try {
        final level = await Backend.client.from('user_levels').select().eq('level', userLevel).maybeSingle();
        if (level != null) userLevelRow = Map<String, dynamic>.from(level);
      } catch (error) { debugPrint('ZOONL_PUBLIC_USER_LEVEL_DESIGN: $error'); }
      try {
        final talent = await Backend.client.from('talent_levels').select('level,tier,required_exp,required_coins').eq('level', talentLevel).maybeSingle();
        if (talent != null) {
          talentLevelRow = Map<String, dynamic>.from(talent);
          final tier = await Backend.client.from('talent_tiers').select().eq('tier', talent['tier'] ?? 1).maybeSingle();
          if (tier != null) talentTierRow = Map<String, dynamic>.from(tier);
        }
      } catch (error) { debugPrint('ZOONL_PUBLIC_TALENT_DESIGN: $error'); }
      if (!mounted) return;
      setState(() {
        widget.person.addAll(Map<String, dynamic>.from(row));
        _profileFrameUrl = frameUrl;
        _userLevelRow = userLevelRow;
        _talentLevelRow = talentLevelRow;
        _talentTierRow = talentTierRow;
      });
    } catch (error) {
      debugPrint('ZOONL_PUBLIC_PROFILE_LOAD: $error');
    }
  }

  Future<void> _recordProfileVisit() async {
    final target = (widget.person['user_id'] ?? '').toString();
    if (target.isEmpty || _myId.isEmpty) return;
    try {
      final result = await Backend.client.rpc('record_profile_visit', params: {'p_profile_id': target});
      if (mounted) setState(() => _profileVisitCount = (result as num?)?.toInt() ?? 0);
    } catch (_) {
      try {
        final result = await Backend.client.rpc('get_profile_visit_count', params: {'p_profile_id': target});
        if (mounted) setState(() => _profileVisitCount = (result as num?)?.toInt() ?? 0);
      } catch (_) {}
    }
  }

  Future<void> _refreshLiveStatus() async {
    final target = (widget.person['user_id'] ?? '').toString();
    if (target.isEmpty) return;
    try {
      final results = await Future.wait<dynamic>([
        Backend.client.from('user_public_profiles').select('created_at,last_seen_at')
            .eq('user_id', target).maybeSingle(),
        Backend.client.from('live_rooms').select('id')
            .eq('owner_id', target).eq('is_live', true)
            .order('created_at', ascending: false).limit(1),
        Backend.client.from('live_rooms').select('id')
            .eq('owner_id', target).order('created_at', ascending: false).limit(12),
      ]);
      final profile = results[0] as Map<String, dynamic>?;
      final activeRoomRows = results[1] as List;
      final roomRows = results[2] as List;
      // A room row alone can be stale after a killed app or interrupted broadcast.
      // Only show LIVE while its session heartbeat is still fresh.
      var activeRooms = <dynamic>[];
      if (activeRoomRows.isNotEmpty) {
        final activeIds = activeRoomRows.map((r) => (r as Map)['id'].toString()).toList();
        final heartbeatCutoff = DateTime.now().toUtc().subtract(const Duration(seconds: 100)).toIso8601String();
        final sessions = await Backend.client.from('room_live_sessions')
            .select('room_id,last_heartbeat_at')
            .inFilter('room_id', activeIds)
            .eq('session_status', 'live')
            .gte('last_heartbeat_at', heartbeatCutoff)
            .limit(10);
        if (sessions is List && sessions.isNotEmpty) {
          final validIds = sessions.map((s) => (s as Map)['room_id'].toString()).toSet();
          activeRooms = activeRoomRows.where((r) => validIds.contains((r as Map)['id'].toString())).toList();
        }
      }
      String? endedAt = _lastLiveEndedAt;
      if (activeRooms.isEmpty && roomRows.isNotEmpty) {
        final roomIds = roomRows.map((r) => (r as Map)['id'].toString()).toList();
        final sessions = await Backend.client.from('room_live_sessions').select('ended_at')
            .inFilter('room_id', roomIds).not('ended_at', 'is', null)
            .order('ended_at', ascending: false).limit(1);
        if (sessions is List && sessions.isNotEmpty) endedAt = sessions.first['ended_at']?.toString();
      }
      final lastSeen = DateTime.tryParse(profile?['last_seen_at']?.toString() ?? '');
      final online = lastSeen != null && DateTime.now().toUtc().difference(lastSeen.toUtc()) <= const Duration(seconds: 100);
      if (mounted) setState(() {
        _liveNow = activeRooms.isNotEmpty;
        widget.person['is_online'] = online || activeRooms.isNotEmpty;
        widget.person['last_seen_at'] = profile?['last_seen_at'];
        widget.person['registered_at'] = profile?['created_at'];
        _lastLiveEndedAt = endedAt;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _liveRefreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadTopupAgentBadge() async {
    final target = (widget.person['user_id'] ?? '').toString();
    if (target.isEmpty) return;
    try {
      final result = await Backend.client.rpc('get_public_topup_agent_badge', params: {
        'p_user_id': target,
      });
      if (!mounted) return;
      setState(() {
        _topupBadge = result is Map ? Map<String, dynamic>.from(result) : null;
      });
    } catch (_) {}
  }

  Future<void> _loadOfficialRoleBadges() async {
    final target = (widget.person['user_id'] ?? '').toString();
    if (target.isEmpty) return;
    try {
      final result = await Backend.client.rpc('get_public_profile_official_badges', params: {
        'p_user_id': target,
      });
      if (!mounted) return;
      setState(() => _officialRoleBadges = result is Map
          ? Map<String, dynamic>.from(result)
          : <String, dynamic>{});
    } catch (_) {}
  }


  Future<void> _loadPublicSections() async {
    final target = (widget.person['user_id'] ?? '').toString();
    if (target.isEmpty) return;
    try {
      final privacy = await Backend.client.from('user_public_profiles')
          .select('follow_lists_private,bag_is_private').eq('user_id', target).maybeSingle();
      final listsPrivate = privacy?['follow_lists_private'] == true;
      final bagPrivate = privacy?['bag_is_private'] == true;

      // Counts are always calculated from relationship rows, even when list visibility is private.
      final edges = await Backend.client.from('user_follows')
          .select('follower_id,following_id')
          .or('follower_id.eq.$target,following_id.eq.$target');
      final rows = edges is List ? edges.map((e) => Map<String, dynamic>.from(e as Map)).toList() : <Map<String, dynamic>>[];
      final followerIds = rows.where((e) => e['following_id']?.toString() == target)
          .map((e) => e['follower_id'].toString()).toSet().toList();
      final followingIds = rows.where((e) => e['follower_id']?.toString() == target)
          .map((e) => e['following_id'].toString()).toSet().toList();
      final mutual = followerIds.toSet().intersection(followingIds.toSet());

      List<Map<String, dynamic>> followers = <Map<String, dynamic>>[];
      List<Map<String, dynamic>> followingUsers = <Map<String, dynamic>>[];
      List<Map<String, dynamic>> friendsUsers = <Map<String, dynamic>>[];
      if (!listsPrivate) {
        final ids = {...followerIds, ...followingIds}.toList();
        final rawProfiles = ids.isEmpty ? <dynamic>[] : await Backend.client.from('user_public_profiles')
            .select('user_id,zoonl_id,username,display_name,avatar_url,country,bio,user_level,wealth_level,talent_level,is_verified')
            .inFilter('user_id', ids);
        final byId = <String, Map<String, dynamic>>{};
        if (rawProfiles is List) {
          for (final row in rawProfiles) {
            final person = Map<String, dynamic>.from(row as Map);
            byId[person['user_id'].toString()] = person;
          }
        }
        followers = followerIds.map((id) => byId[id]).whereType<Map<String, dynamic>>().toList();
        followingUsers = followingIds.map((id) => byId[id]).whereType<Map<String, dynamic>>().toList();
        friendsUsers = mutual.map((id) => byId[id]).whereType<Map<String, dynamic>>().toList();
      }

      List<Map<String, dynamic>> bagItems = <Map<String, dynamic>>[];
      if (!bagPrivate) {
        try {
          final rawBag = await Backend.client.rpc('get_public_user_bag', params: {'p_user_id': target});
          if (rawBag is List) bagItems = rawBag.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _followListsPrivate = listsPrivate;
        _bagPrivate = bagPrivate;
        _followers = followers;
        _followingUsers = followingUsers;
        _friendsUsers = friendsUsers;
        _bagItems = bagItems;
        _followersCount = followerIds.length;
        _followingCount = followingIds.length;
        _friendsCount = mutual.length;
        _sectionsLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _sectionsLoading = false);
    }
  }

  Future<void> _setProfilePrivacy(String field, bool value) async {
    if (_myId.isEmpty || (widget.person['user_id'] ?? '').toString() != _myId) return;
    try {
      await Backend.client.from('user_public_profiles').update({field: value}).eq('user_id', _myId);
      await _loadPublicSections();
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Privacy setting could not be saved: $e'))); }
  }

  void _openListedProfile(Map<String, dynamic> person) {
    openZoonlPublicProfile(context, person: person, membership: 'NONE');
  }

  Widget _peopleSection(String title, List<Map<String, dynamic>> people, bool isPrivate) {
    return Card(
      color: const Color(0xFF152338),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFF34465E))),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          iconColor: const Color(0xFFD88BFF),
          collapsedIconColor: const Color(0xFFD88BFF),
          title: Text(title, style: const TextStyle(color: Color(0xFFFFD98B), fontWeight: FontWeight.w900)),
          children: [
            if (isPrivate)
              const ListTile(leading: Icon(Icons.lock_outline, color: Color(0xFFFFD98B)),
                title: Text('This list is private', style: TextStyle(color: Colors.white70))),
            if (!isPrivate && people.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: 10),
                child: Text('No users to show yet', style: TextStyle(color: Color(0xFFB9C6D8)))),
            if (!isPrivate) ...people.map((person) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundImage: (person['avatar_url'] ?? '').toString().startsWith('http')
                  ? NetworkImage(person['avatar_url'].toString()) : null,
                child: (person['avatar_url'] ?? '').toString().startsWith('http')
                  ? null : const Icon(Icons.person)),
              title: Text((person['display_name'] ?? person['username'] ?? 'ZOONL User').toString(),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              subtitle: Text('@' + (person['username'] ?? '').toString(),
                style: const TextStyle(color: Color(0xFFB9C6D8))),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _openListedProfile(person),
            )),
          ],
        ),
      ),
    );
  }

  Widget _bagSection() {
    return Card(
      color: const Color(0xFF152338),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Color(0xFF34465E)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.inventory_2_rounded, color: Color(0xFFD88BFF), size: 24),
            const SizedBox(width: 9),
            const Expanded(child: Text('3D BAG • ITEMS',
              style: TextStyle(color: Color(0xFFFFD98B), fontWeight: FontWeight.w900, letterSpacing: .5))),
            Text('${_bagPrivate ? 'PRIVATE' : _bagItems.length}',
              style: const TextStyle(color: Color(0xFFFFD98B), fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 12),
          if (_bagPrivate)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: Text('This bag is private', style: TextStyle(color: Color(0xFFB9C6D8)))),
            )
          else if (_bagItems.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: Text('No bag items to show', style: TextStyle(color: Color(0xFFB9C6D8)))),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _bagItems.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2, crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: .78,
              ),
              itemBuilder: (context, index) {
                final item = _bagItems[index];
                final media = (item['media_url'] ?? '').toString();
                final expiry = DateTime.tryParse((item['expires_at'] ?? '').toString());
                final expired = expiry != null && expiry.isBefore(DateTime.now());
                final title = (item['item_name'] ?? item['zoonl_item_name'] ?? item['zoonl_item_code'] ?? 'ZOONL Item').toString();
                return Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: const Color(0xFF192B43),
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: const Color(0xFF425875)),
                  ),
                  child: Column(children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(11),
                        child: Container(
                          width: double.infinity,
                          color: const Color(0xFF213650),
                          child: media.startsWith('http')
                            ? Image.network(media, fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const Icon(Icons.card_giftcard_rounded, color: Color(0xFFD88BFF), size: 40))
                            : const Icon(Icons.card_giftcard_rounded, color: Color(0xFFD88BFF), size: 40),
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text(expired ? 'EXPIRED' : (item['is_equipped'] == true ? 'EQUIPPED' : 'IN BAG'),
                      style: TextStyle(color: expired ? const Color(0xFFFF9B72) : const Color(0xFFFFD98B),
                        fontSize: 9, fontWeight: FontWeight.w900)),
                  ]),
                );
              },
            ),
        ]),
      ),
    );
  }

  Future<void> _loadOwnerModerationAccess() async {
    final target = (widget.person['user_id'] ?? '').toString();
    if (target.isEmpty || target == _myId) return;
    try {
      final owner = await Backend.client.rpc('is_zoonl_owner');
      if (owner != true) return;
      final row = await Backend.client
          .from('zoonl_user_restrictions')
          .select('is_active')
          .eq('user_id', target)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _isOwner = true;
        _targetRestricted = row?['is_active'] == true;
      });
    } catch (_) {}
  }

  Future<void> _setOwnerRestriction(bool blocked) async {
    final zoonlId = (widget.person['zoonl_id'] ?? '').toString();
    if (!_isOwner || zoonlId.isEmpty || zoonlId == '10001') return;
    final reason = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(blocked ? 'Permanently restrict account' : 'Lift account restriction'),
        content: blocked
            ? TextField(
                controller: reason,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Reason (shown to the user)'),
              )
            : const Text('Restore this user account access?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(blocked ? 'RESTRICT ACCOUNT' : 'LIFT RESTRICTION'),
          ),
        ],
      ),
    );
    try {
      if (confirmed != true) return;
      final raw = await Backend.client.rpc('owner_set_user_restriction', params: {
        'p_zoonl_id': zoonlId,
        'p_blocked': blocked,
        'p_reason': blocked ? reason.text.trim() : null,
      });
      if (raw is Map && raw['success'] != true) {
        throw StateError('The server did not confirm the moderation change.');
      }
      if (mounted) {
        setState(() => _targetRestricted = blocked);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(blocked ? 'Account restricted.' : 'Account restriction lifted.'),
        ));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Moderation change failed: $error')),
        );
      }
    } finally {
      reason.dispose();
    }
  }

  Future<void> _loadFollowState() async {
    final target = (widget.person['user_id'] ?? '').toString();
    if (_myId.isEmpty || target.isEmpty || target == _myId) return;
    try {
      final row = await Backend.client.from('user_follows').select('id')
          .eq('follower_id', _myId).eq('following_id', target).maybeSingle();
      if (mounted) setState(() => _following = row != null);
    } catch (_) {}
  }

  Future<void> _toggleFollow() async {
    final target = (widget.person['user_id'] ?? '').toString();
    if (_myId.isEmpty || target.isEmpty || target == _myId || _followBusy) return;
    setState(() => _followBusy = true);
    try {
      if (_following) {
        await Backend.client.from('user_follows').delete()
            .eq('follower_id', _myId).eq('following_id', target);
      } else {
        await Backend.client.from('user_follows').insert({'follower_id': _myId, 'following_id': target});
      }
      if (mounted) setState(() => _following = !_following);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Follow update failed: $e')));
    } finally {
      if (mounted) setState(() => _followBusy = false);
    }
  }

  void _openChat() {
    final target = (widget.person['user_id'] ?? '').toString();
    if (target.isEmpty || target == _myId) return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PrivateChatScreen(
      peerId: target,
      peerName: (widget.person['display_name'] ?? widget.person['username'] ?? 'ZOONL User').toString(),
      peerAvatar: widget.person['avatar_url']?.toString(),
      peerZoonlId: (widget.person['zoonl_id'] ?? 'ID').toString(),
    )));
  }

  Future<void> _openLive() async {
    if (_openingLive) return;
    setState(() => _openingLive = true);
    try {
      final uid = (widget.person['user_id'] ?? '').toString();
      final rooms = await Backend.client.from('live_rooms')
          .select('id,room_type')
          .eq('owner_id', uid).eq('is_live', true)
          .eq('is_private', false).eq('is_locked', false)
          .order('created_at', ascending: false).limit(1);
      if (rooms is! List || rooms.isEmpty) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This user is not live right now.')));
        return;
      }
      final room = Map<String, dynamic>.from(rooms.first as Map);
      if (!mounted) return;
      await Navigator.of(context).push<void>(MaterialPageRoute<void>(
        builder: (_) => LiveScreen(
          userName: (widget.person['display_name'] ?? widget.person['username'] ?? 'ZOONL Host').toString(),
          userId: (widget.person['zoonl_id'] ?? '').toString(),
          joinRoomId: room['id'].toString(),
          roomType: (room['room_type'] ?? 'video').toString(),
        ),
      ));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open live room: $e')));
    } finally {
      if (mounted) setState(() => _openingLive = false);
    }
  }

  Widget _stat(String label, dynamic value) => Expanded(child: Column(children: [
    Text('${value ?? 0}', style: const TextStyle(color: Color(0xFF38264F), fontSize: 17, fontWeight: FontWeight.w900)),
    Text(label, style: const TextStyle(color: Color(0xFF7C718B), fontSize: 10)),
  ]));

  @override
  Widget build(BuildContext context) {
    final p = widget.person;
    final name = (p['display_name'] ?? p['username'] ?? 'ZOONL User').toString();
    final avatar = (p['avatar_url'] ?? '').toString();
    final profileBackground = (p['profile_background_url'] ?? '').toString().trim();
    final hasProfileBackground = profileBackground.startsWith('http');
    final live = _liveNow;
    final membership = widget.membership;
    final membershipCodes = (p['membership_codes'] is List
        ? (p['membership_codes'] as List).map((e) => e.toString()).toList()
        : <String>[membership]);
    final memberColor = membershipCodes.contains('VVIP')
        ? const Color(0xFFBCEBFF)
        : membershipCodes.contains('SVIP')
            ? const Color(0xFFFFA8B8)
            : const Color(0xFFFFE1A2);
    final userLevel = (p['user_level'] as num?)?.toInt() ?? 1;
    final wealthLevel = (p['wealth_level'] as num?)?.toInt() ?? 1;
    final talentLevel = (p['talent_level'] as num?)?.toInt() ?? 1;
    final accountCreated = DateTime.tryParse(
      (p['registered_at'] ?? p['created_at'] ?? '').toString(),
    )?.toLocal().toString().split(' ').first ?? 'Date unavailable';
    final publicId = (p['official_topup_id'] ?? p['official_admin_id'] ??
        p['official_agency_id'] ?? p['zoonl_id'] ?? '').toString();
    return Scaffold(
      backgroundColor: const Color(0xFF091321),
      appBar: AppBar(
        title: const Text('ZOONL PROFILE', style: TextStyle(
          color: Color(0xFFFFE1A2), fontWeight: FontWeight.w900,
          letterSpacing: 1.2,
        )),
        backgroundColor: const Color(0xFF101B2D),
        foregroundColor: const Color(0xFFFFE1A2),
        elevation: 0,
        actions: _isOwner &&
                (p['zoonl_id'] ?? '').toString() != '10001' &&
                (p['user_id'] ?? '').toString() != _myId
            ? [
                PopupMenuButton<String>(
                  tooltip: 'Owner moderation',
                  onSelected: (_) => _setOwnerRestriction(!_targetRestricted),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'toggle',
                      child: Text(_targetRestricted
                          ? 'Lift account restriction'
                          : 'Permanently restrict account'),
                    ),
                  ],
                ),
              ]
            : const [],
      ),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF07111F), Color(0xFF10243A), Color(0xFF17152B)],
          ),
        ),
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              image: hasProfileBackground
                  ? DecorationImage(
                      image: NetworkImage(profileBackground),
                      fit: BoxFit.cover,
                      colorFilter: ColorFilter.mode(
                        Colors.black.withOpacity(.34),
                        BlendMode.darken,
                      ),
                    )
                  : null,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: hasProfileBackground
                    ? [
                        const Color(0xFF1B3554).withOpacity(.62),
                        const Color(0xFF18263F).withOpacity(.68),
                        const Color(0xFF101B2D).withOpacity(.72),
                      ]
                    : const [
                        Color(0xFF1B3554),
                        Color(0xFF18263F),
                        Color(0xFF101B2D),
                      ],
              ),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: const Color(0xFF526783), width: 1.2),
              boxShadow: const [BoxShadow(color: Color(0x332A4A72), blurRadius: 18, offset: Offset(0, 7))],
            ),
            child: Column(children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  ZoonlPresenceAvatar(
                    avatarUrl: avatar, radius: 58, isLive: live,
                    isOnline: !live && p['is_online'] == true,
                  ),
                  if (_profileFrameUrl.isNotEmpty)
                    IgnorePointer(
                      child: Image.network(
                        _profileFrameUrl,
                        width: 148,
                        height: 148,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(name, textAlign: TextAlign.center, style: TextStyle(
                color: memberColor, fontSize: 25, fontWeight: FontWeight.w900,
                shadows: [Shadow(color: memberColor.withOpacity(.55), blurRadius: 13)],
              )),
              const SizedBox(height: 7),
              Builder(builder: (context) {
                final admin = _officialRoleBadges['admin'] is Map
                    ? Map<String, dynamic>.from(_officialRoleBadges['admin']) : <String, dynamic>{};
                final agency = _officialRoleBadges['agency'] is Map
                    ? Map<String, dynamic>.from(_officialRoleBadges['agency']) : <String, dynamic>{};
                final rolePublicId = _topupBadge?['official_topup_id']?.toString()
                    ?? admin['public_id']?.toString()
                    ?? agency['public_id']?.toString();
                final roleLabel = _topupBadge != null
                    ? 'ZOONL LIVE • OFFICIAL TOP-UP AGENT'
                    : admin.isNotEmpty ? (admin['label'] ?? 'ZOONL LIVE • OFFICIAL ADMIN').toString()
                    : agency.isNotEmpty ? 'ZOONL LIVE • ${agency['agency_name'] ?? 'OFFICIAL AGENCY'}'
                    : '';
                return Column(children: [
                  Text(
                    rolePublicId != null && rolePublicId.trim().isNotEmpty
                        ? 'ID: $rolePublicId  •  ${p['country'] ?? 'Country not set'}'
                        : '@${p['username'] ?? ''}  •  ${p['country'] ?? 'Country not set'}',
                    style: const TextStyle(color: Color(0xFFF4EFFA), fontWeight: FontWeight.w800),
                    textAlign: TextAlign.center,
                  ),
                  if (roleLabel.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: ZoonlOfficialRoleBadge(label: roleLabel, publicId: rolePublicId),
                    ),
                ]);
              }),
              if (membershipCodes.any((code) => code != 'NONE'))
                Padding(
                  padding: const EdgeInsets.only(top: 9),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (membershipCodes.contains('VVIP'))
                      Image.network('https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/1796897553566.png', width: 48, height: 48, fit: BoxFit.contain)
                    else if (membershipCodes.contains('SVIP'))
                      Image.network('https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/1796898010630.png', width: 44, height: 44, fit: BoxFit.contain)
                    else if (membershipCodes.contains('VIP'))
                      const Icon(Icons.workspace_premium_rounded, color: Color(0xFFFFD98B), size: 38),
                    Text('${membershipCodes.where((code) => code != 'NONE').join(' + ')} MEMBER',
                      style: TextStyle(color: memberColor, fontSize: 12, fontWeight: FontWeight.w900)),
                  ]),
                ),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.center, spacing: 8, runSpacing: 8,
                children: [
                  ZoonlUserLevelSticker(level: userLevel, row: _userLevelRow, compact: true),
                  _levelPill('WEALTH', wealthLevel),
                  _talentLevelBadge(talentLevel),
                  if ((p['vip_tier'] ?? '').toString().isNotEmpty)
                    _levelPill('VIP', p['vip_tier']),
                  if (p['is_verified'] == true)
                    const Icon(Icons.verified_rounded, color: Color(0xFF55D8C1), size: 28),
                ],
              ),
              const SizedBox(height: 10),
              if (live)
                SizedBox(width: double.infinity, child: FilledButton.icon(
                  onPressed: _openingLive ? null : _openLive,
                  icon: const Icon(Icons.live_tv_rounded),
                  label: Text(_openingLive ? 'Opening Live...' : 'JOIN LIVE NOW'),
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE84462), foregroundColor: Colors.white),
                )),
              if (_myId.isNotEmpty && (p['user_id'] ?? '').toString() != _myId) ...[
                const SizedBox(height: 9),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    onPressed: _followBusy ? null : _toggleFollow,
                    icon: Icon(_following ? Icons.check_circle : Icons.person_add_alt_1),
                    label: Text(_following ? 'FOLLOWING' : 'FOLLOW'),
                    style: OutlinedButton.styleFrom(foregroundColor: memberColor, side: BorderSide(color: memberColor)),
                  )),
                  const SizedBox(width: 9),
                  Expanded(child: FilledButton.icon(
                    onPressed: _openChat,
                    icon: const Icon(Icons.chat_bubble_rounded),
                    label: const Text('CHAT'),
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFFC05C), foregroundColor: const Color(0xFF24172D)),
                  )),
                ]),
              ],
              const SizedBox(height: 17),
              Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                _profileStat('Friends', _friendsCount),
                _profileStat('Followers', _followersCount),
                _profileStat('Following', _followingCount),
                _profileStat('Likes', (p['short_likes_count'] ?? p['total_short_likes'] ?? 0)),
              ]),
            ]),
          ),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerRight, child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.fingerprint_rounded, color: Color(0xFFD88BFF), size: 18),
            const SizedBox(width: 5),
            Text('$_profileVisitCount profile visits', style: const TextStyle(color: Color(0xFFD6C8E8), fontSize: 11, fontWeight: FontWeight.w800)),
          ])),
          const SizedBox(height: 6),
          Card(
            color: const Color(0xFF152338),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: Color(0xFF34465E))),
            child: Padding(padding: const EdgeInsets.all(17), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('PROFILE DETAILS', style: TextStyle(color: Color(0xFFFFD98B), fontWeight: FontWeight.w900, letterSpacing: 1)),
              const SizedBox(height: 12),
              _detail('Username', '@${p['username'] ?? ''}'),
              _detail('Country', (p['country'] ?? 'Not set').toString()),
              _detail('User Level', userLevel.toString()),
              _detail('Wealth Level', wealthLevel.toString()),
              _detail('Talent Level', talentLevel.toString()),
              _detail('Account created', accountCreated),
              ZoonlPresencePulse(isLive: live, isOnline: p['is_online'] == true,
                lastSeenAt: p['last_seen_at']?.toString(), liveEndedAt: _lastLiveEndedAt),
              if ((p['bio'] ?? '').toString().isNotEmpty) _detail('Bio', p['bio'].toString()),
            ])),
          ),
          const SizedBox(height: 14),
          if (_myId == (p['user_id'] ?? '').toString()) Card(color: const Color(0xFF152338), child: Column(children: [
            SwitchListTile(secondary: const Icon(Icons.lock_outline, color: Color(0xFFFFD98B)), title: const Text('Make Followers and Following private', style: TextStyle(color: Colors.white)), subtitle: const Text('Only you can change this setting', style: TextStyle(color: Colors.white60)), value: _followListsPrivate, onChanged: (v) => _setProfilePrivacy('follow_lists_private', v)),
            SwitchListTile(secondary: const Icon(Icons.inventory_2_outlined, color: Color(0xFFFFD98B)), title: const Text('Make my Bag private', style: TextStyle(color: Colors.white)), value: _bagPrivate, onChanged: (v) => _setProfilePrivacy('bag_is_private', v)),
          ])),
          if (_sectionsLoading) const Center(child: CircularProgressIndicator()),
          _peopleSection('FOLLOWERS ($_followersCount)', _followers, _followListsPrivate),
          _peopleSection('FOLLOWING ($_followingCount)', _followingUsers, _followListsPrivate),
          _peopleSection('FRIENDS ($_friendsCount)', _friendsUsers, _followListsPrivate),
          _bagSection(),
          const SizedBox(height: 16),
          const Align(alignment: Alignment.centerLeft, child: Text('SHORT VIDEOS', style: TextStyle(color: Color(0xFFFFD98B), fontWeight: FontWeight.w900, letterSpacing: 1))),
          short_video.ShortVideoProfileGrid(creatorUserId: (p['user_id'] ?? '').toString(), publicOnly: true),
        ]),
      ),
    );
  }

  Widget _profileStat(String label, dynamic value) => Expanded(child: Column(children: [
    Text('${value ?? 0}', style: const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900)),
    const SizedBox(height: 4),
    Text(label, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFB9C6D8), fontSize: 11)),
  ]));

  Widget _levelPill(String label, dynamic level) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF6F4B18), Color(0xFFE6B957), Color(0xFF8B6425)],
      ),
      borderRadius: BorderRadius.circular(11),
      border: Border.all(color: const Color(0xFFFFE7A6), width: 1.25),
      boxShadow: const [
        BoxShadow(color: Color(0x668E6424), blurRadius: 8, spreadRadius: 1),
        BoxShadow(color: Color(0x55FFFFFF), blurRadius: 2, offset: Offset(0, -1)),
      ],
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.diamond_rounded, color: Color(0xFFFFF0C2), size: 13),
      const SizedBox(width: 4),
      Text(label + ' LV ' + (level ?? 1).toString(),
        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900,
          shadows: [Shadow(color: Color(0x99000000), blurRadius: 2)])),
    ]),
  );

  Widget _talentLevelBadge(int level) {
    final tierName = (_talentTierRow['name'] ?? 'TALENT').toString();
    final from = _talentTierRow['gradient_from']?.toString() ?? '#7251A5';
    final to = _talentTierRow['gradient_to']?.toString() ?? '#287E91';
    Color color(String value, Color fallback) {
      final hex = value.replaceFirst('#', '');
      if (hex.length != 6 || int.tryParse(hex, radix: 16) == null) return fallback;
      return Color(0xFF000000 | int.parse(hex, radix: 16));
    }
    final a = color(from, const Color(0xFF7251A5));
    final b = color(to, const Color(0xFF287E91));
    final rim = color(_talentTierRow['rim_color']?.toString() ?? '', const Color(0xFFD5B56E));
    return Tooltip(
      message: 'Talent Level $level • $tierName',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [a, b]),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: rim, width: 1.2),
          boxShadow: [BoxShadow(color: a.withOpacity(0.28), blurRadius: 7)],
        ),
        child: Text('TALENT LV $level', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
      ),
    );
  }
  Widget _detail(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [
      SizedBox(width: 112, child: Text(label, style: const TextStyle(color: Color(0xFFB9C6D8), fontSize: 12))),
      Expanded(child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800))),
    ]),
  );
}
).hasMatch(hex)) return fallback;
      return Color(0xFF000000 | int.parse(hex, radix: 16));
    }
    final a = color(from, const Color(0xFF7251A5));
    final b = color(to, const Color(0xFF287E91));
    return Tooltip(message: 'Talent Level $level • $tierName', child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(gradient: LinearGradient(colors: [a, b]), borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color(_talentTierRow['rim_color']?.toString() ?? '', const Color(0xFFD5B56E)), width: 1.2),
        boxShadow: [BoxShadow(color: a.withOpacity(.28), blurRadius: 7)]),
      child: Text('TALENT LV $level', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
    ));
  }

  Widget _detail(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [
      SizedBox(width: 112, child: Text(label, style: const TextStyle(color: Color(0xFFB9C6D8), fontSize: 12))),
      Expanded(child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800))),
    ]),
  );
}
