import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';
import 'core/zoonl_theme.dart';
import 'public_user_profile_screen.dart';
import 'widgets/zoonl_user_level_sticker.dart';
import 'widgets/zoonl_official_role_badge.dart';
import 'features/short_video_screen.dart' as short_video;
import 'widgets/zoonl_presence_indicator.dart';

class UserSearchScreen extends StatefulWidget {
  const UserSearchScreen({super.key});
  @override
  State<UserSearchScreen> createState() => _UserSearchScreenState();
}
class _UserSearchScreenState extends State<UserSearchScreen> {
  final db = Supabase.instance.client;
  final query = TextEditingController();
  bool loading = false;
  String? error;
  List<Map<String, dynamic>> results = [];
  @override
  void dispose() { query.dispose(); super.dispose(); }

  Future<void> search([String? value]) async {
    final term = (value ?? query.text).trim();
    if (term.isEmpty) { setState(() { results = []; error = null; }); return; }
    setState(() { loading = true; error = null; });
    try {
      final raw = await db.rpc('search_zoonl_users', params: {'p_query': term});
      final rows = raw is List ? raw.map((e) => Map<String, dynamic>.from(e as Map)).toList() : <Map<String, dynamic>>[];
      final ids = rows.map((r) => r['user_id']?.toString() ?? '').where((id) => id.isNotEmpty).toList();
      if (ids.isNotEmpty) {
        final profiles = await db.from('user_public_profiles')
            .select('user_id,created_at,last_seen_at,user_level,wealth_level,talent_level')
            .inFilter('user_id', ids);
        final byId = <String, Map<String, dynamic>>{};
        for (final p in List<Map<String, dynamic>>.from(profiles)) { byId[p['user_id'].toString()] = p; }
        final rooms = await db.from('live_rooms').select('owner_id')
            .inFilter('owner_id', ids).eq('is_live', true).eq('is_private', false).eq('is_locked', false);
        final liveIds = List<Map<String, dynamic>>.from(rooms).map((r) => r['owner_id'].toString()).toSet();
        for (final row in rows) {
          final p = byId[row['user_id']?.toString()];
          if (p != null) {
            row['registered_at'] = p['created_at'];
            row['last_seen_at'] = p['last_seen_at'];
            row['user_level'] = p['user_level'];
            row['wealth_level'] = p['wealth_level'];
            row['talent_level'] = p['talent_level'];
          }
          final seen = DateTime.tryParse(row['last_seen_at']?.toString() ?? '');
          row['is_online'] = seen != null && DateTime.now().toUtc().difference(seen.toUtc()) <= const Duration(seconds: 100);
          row['is_live'] = liveIds.contains(row['user_id']?.toString());
        }
      }
      if (mounted) setState(() => results = rows);
    } catch (e) { if (mounted) setState(() => error = 'Search failed: $e'); }
    finally { if (mounted) setState(() => loading = false); }
  }

  String presence(Map<String, dynamic> row) {
    if (row['is_live'] == true) return 'LIVE';
    if (row['is_online'] == true) return 'ONLINE';
    final d = DateTime.tryParse(row['last_seen_at']?.toString() ?? '');
    if (d == null) return 'OFFLINE';
    final elapsed = DateTime.now().toUtc().difference(d.toUtc());
    if (elapsed.inDays > 0) return 'OFFLINE • ${elapsed.inDays}d ago';
    if (elapsed.inHours > 0) return 'OFFLINE • ${elapsed.inHours}h ago';
    if (elapsed.inMinutes > 0) return 'OFFLINE • ${elapsed.inMinutes}m ago';
    return 'OFFLINE • just now';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ZoonlTheme.background,
    appBar: AppBar(title: const Text('Find ZOONL Users')),
    body: Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: TextField(
          controller: query, textInputAction: TextInputAction.search,
          onSubmitted: search,
          style: const TextStyle(color: ZoonlTheme.textPrimary),
          decoration: InputDecoration(
            hintText: 'Search ZOONL ID or username',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(onPressed: loading ? null : () => search(), icon: const Icon(Icons.arrow_forward)),
            filled: true, fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
          ),
        ),
      ),
      if (loading) const LinearProgressIndicator(),
      if (error != null) Padding(padding: const EdgeInsets.all(12), child: Text(error!, style: const TextStyle(color: Colors.redAccent))),
      Expanded(child: results.isEmpty
        ? Center(child: Text(loading ? 'Searching…' : 'Search by ZOONL ID or username', style: const TextStyle(color: ZoonlTheme.textSecondary)))
        : ListView.separated(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
          itemCount: results.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, i) {
            final row = results[i];
            final avatar = (row['avatar_url'] ?? '').toString();
            return Material(
              color: Colors.white, borderRadius: BorderRadius.circular(16),
              child: ListTile(
                leading: ZoonlPresenceAvatar(
                  avatarUrl: avatar, radius: 25,
                  isLive: row['is_live'] == true, isOnline: row['is_online'] == true,
                ),
                title: Text((row['display_name'] ?? row['username'] ?? 'ZOONL User').toString(),
                  style: const TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w800)),
                subtitle: Text('@' + (row['username'] ?? 'user').toString() + ' • ' + presence(row),
                  style: TextStyle(color: row['is_live'] == true ? const ui.Color(0xFFE9234F) : row['is_online'] == true ? const ui.Color(0xFF159C70) : ZoonlTheme.textSecondary, fontWeight: FontWeight.w700)),
                trailing: const Icon(Icons.chevron_right, color: ZoonlTheme.champagne),
                onTap: () => openZoonlPublicProfile(context, person: row),
              ),
            );
          },
        )),
    ]),
  );
}

class PublicUserProfileScreen extends StatefulWidget {
  final Map<String, dynamic> initialUser;
  const PublicUserProfileScreen({super.key, required this.initialUser});
  @override
  State<PublicUserProfileScreen> createState() => _PublicUserProfileScreenState();
}
class _PublicUserProfileScreenState extends State<PublicUserProfileScreen> {
  final db = Supabase.instance.client;
  Map<String, dynamic> user = {};
  Map<String, dynamic> levelRow = {};
  Map<String, dynamic> officialRoleBadges = <String, dynamic>{};
  Map<String, dynamic> topupBadge = <String, dynamic>{};
  bool isSvip = false;
  bool isPlatformOwner = false;
  Timer? _svipRefreshTimer;
  Timer? _presenceRefreshTimer;
  String? _lastLiveEndedAt;
  bool loading = true, busy = false;
  bool followListsPrivate = false, bagPrivate = false;
  List<Map<String, dynamic>> publicBag = <Map<String, dynamic>>[];
  int totalShortLikes = 0;
  String get uid => db.auth.currentUser?.id ?? '';
  String get target => (user['user_id'] ?? widget.initialUser['user_id']).toString();

  @override
  void initState() { super.initState(); user = Map<String, dynamic>.from(widget.initialUser); load(); _svipRefreshTimer = Timer.periodic(const Duration(minutes: 1), (_) => _refreshSvipStatus()); _presenceRefreshTimer = Timer.periodic(const Duration(seconds: 15), (_) => _refreshPresence()); }

  Future<void> _refreshSvipStatus() async {
    try {
      final rows = await db.rpc('get_public_chat_badges', params: {'p_user_ids': <String>[target]});
      final active = rows is List && rows.any((row) => row is Map && row['badge_code'] == 'SVIP');
      if (mounted && active != isSvip) setState(() => isSvip = active);
    } catch (_) {}
  }

  @override
  void dispose() { _svipRefreshTimer?.cancel(); _presenceRefreshTimer?.cancel(); super.dispose(); }

  Future<void> _refreshPresence() async {
    if (target.isEmpty) return;
    try {
      final profile = await db.from('user_public_profiles').select('created_at,last_seen_at')
          .eq('user_id', target).maybeSingle();
      final rooms = await db.from('live_rooms').select('id,created_at')
          .eq('owner_id', target).eq('is_live', true).eq('is_private', false).eq('is_locked', false)
          .order('created_at', ascending: false).limit(1);
      String? endedAt = _lastLiveEndedAt;
      if (rooms is List && rooms.isNotEmpty) {
        final active = true;
        if (mounted) setState(() { user['is_live'] = active; user['is_online'] = true; if (profile != null) { user['registered_at'] = profile['created_at']; user['last_seen_at'] = profile['last_seen_at']; } });
        return;
      }
      final recentRooms = await db.from('live_rooms').select('id')
          .eq('owner_id', target).order('created_at', ascending: false).limit(12);
      final roomIds = List<Map<String, dynamic>>.from(recentRooms).map((r) => r['id'].toString()).toList();
      if (roomIds.isNotEmpty) {
        final sessions = await db.from('room_live_sessions').select('ended_at')
            .inFilter('room_id', roomIds).not('ended_at', 'is', null)
            .order('ended_at', ascending: false).limit(1);
        if (sessions is List && sessions.isNotEmpty) endedAt = sessions.first['ended_at']?.toString();
      }
      final seen = DateTime.tryParse(profile?['last_seen_at']?.toString() ?? '');
      final online = seen != null && DateTime.now().toUtc().difference(seen.toUtc()) <= const Duration(seconds: 100);
      if (mounted) setState(() {
        user['is_live'] = false; user['is_online'] = online;
        if (profile != null) { user['registered_at'] = profile['created_at']; user['last_seen_at'] = profile['last_seen_at']; }
        _lastLiveEndedAt = endedAt;
      });
    } catch (e) { debugPrint('Presence refresh failed: $e'); }
  }

  Future<void> load() async {
    try {
      final raw = await db.rpc('search_zoonl_users', params: {'p_query': (user['zoonl_id'] ?? widget.initialUser['zoonl_id']).toString()});
      final rows = raw is List ? raw.map((e) => Map<String, dynamic>.from(e as Map)).toList() : <Map<String, dynamic>>[];
      final found = rows.where((r) => r['user_id'].toString() == target);
      if (found.isNotEmpty) user = found.first;
      final profilePresence = await db.from('user_public_profiles').select('created_at,last_seen_at')
          .eq('user_id', target).maybeSingle();
      if (profilePresence != null) {
        user['registered_at'] = profilePresence['created_at'];
        user['last_seen_at'] = profilePresence['last_seen_at'];
        final seen = DateTime.tryParse(profilePresence['last_seen_at']?.toString() ?? '');
        user['is_online'] = seen != null && DateTime.now().toUtc().difference(seen.toUtc()) <= const Duration(seconds: 100);
      }
      await _refreshPresence();
      final lv = (user['user_level'] as num?)?.toInt() ?? 1;
      final results = await Future.wait<dynamic>([
        db.from('user_levels').select().eq('level', lv).maybeSingle(),
        db.rpc('get_public_chat_badges', params: {'p_user_ids': <String>[target]}),
        db.rpc('is_zoonl_owner_user', params: {'p_user_id': target}),
        db.rpc('get_public_profile_official_badges', params: {'p_user_id': target}),
        db.rpc('get_public_topup_agent_badge', params: {'p_user_id': target}),
      ]);
      final badgeRows = results[1] is List ? results[1] as List : const [];
      final svip = badgeRows.any((row) => row is Map && row['badge_code'] == 'SVIP');
      if (mounted) setState(() {
        levelRow = Map<String, dynamic>.from(results[0] ?? {});
        isSvip = svip;
        isPlatformOwner = results[2] == true;
        officialRoleBadges = results[3] is Map ? Map<String, dynamic>.from(results[3]) : <String, dynamic>{};
        topupBadge = results[4] is Map ? Map<String, dynamic>.from(results[4]) : <String, dynamic>{};
        loading = false;
      });
      await loadPublicSections();
    } catch (_) { if (mounted) setState(() => loading = false); }
  }

  Future<void> loadPublicSections() async {
    if (target.isEmpty) return;
    try {
      final privacy = await db.from('user_public_profiles')
          .select('follow_lists_private,bag_is_private').eq('user_id', target).maybeSingle();
      final connections = await db.rpc('get_public_user_connections', params: {'p_user_id': target});
      final bag = await db.rpc('get_public_user_bag', params: {'p_user_id': target});
      var likes = 0;
      try {
        final videos = await db.from('short_videos').select('likes_count')
            .eq('user_id', target).eq('visibility', 'public');
        for (final row in List<Map<String, dynamic>>.from(videos)) {
          likes += (row['likes_count'] as num?)?.toInt() ?? 0;
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        followListsPrivate = target != uid && privacy?['follow_lists_private'] == true;
        bagPrivate = target != uid && privacy?['bag_is_private'] == true;
        final rows = connections is List ? connections : const [];
        if (!followListsPrivate) {
          user['follower_count'] = rows.where((r) => r is Map && r['relation_type'] == 'Followers').length;
          user['following_count'] = rows.where((r) => r is Map && r['relation_type'] == 'Following').length;
          user['friend_count'] = rows.where((r) => r is Map && r['relation_type'] == 'Friends').length;
        }
        publicBag = bag is List ? bag.map((e) => Map<String, dynamic>.from(e as Map)).toList() : <Map<String, dynamic>>[];
        user['bag_count'] = publicBag.length;
        totalShortLikes = likes;
      });
    } catch (e) { debugPrint('Public profile sections failed to load: $e'); }
  }

  void notice(String value) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value))); }

  Future<void> toggleFollow() async {
    if (busy || uid.isEmpty || target == uid) return;
    setState(() => busy = true);
    try {
      if (user['is_following'] == true) {
        await db.from('user_follows').delete().eq('follower_id', uid).eq('following_id', target);
      } else {
        await db.from('user_follows').insert({'follower_id': uid, 'following_id': target});
      }
      await load();
      notice(user['is_friend'] == true ? 'You are now friends.' : 'Follow updated.');
    } catch (e) { notice('Follow could not be updated: $e'); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> openChat() async {
    try {
      final allowed = await db.rpc('can_message_user', params: {'target_user': target});
      if (allowed != true) { notice('Chat is available to friends or if this user allows messages from everyone.'); return; }
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PrivateChatScreen(
        peerId: target, peerName: (user['display_name'] ?? user['username'] ?? 'ZOONL User').toString(),
        peerAvatar: (user['avatar_url'] ?? '').toString())));
    } catch (e) { notice('Chat could not be opened: $e'); }
  }

  Future<void> openOfflineGiftPanel() async {
    try {
      final raw = await db.from('zoonl_live_gifts')
          .select('zoonl_gift_code,zoonl_gift_name,coin_price')
          .eq('project_name', 'ZOONL LIVE')
          .eq('is_active', true)
          .order('sort_order');
      final gifts = List<Map<String, dynamic>>.from(raw);
      if (gifts.isEmpty) { notice('No active gifts are available.'); return; }
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: const ui.Color(0xFF172234),
        isScrollControlled: true,
        builder: (sheetContext) => SafeArea(
          child: SizedBox(
            height: MediaQuery.of(sheetContext).size.height * .62,
            child: Column(children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Send an offline gift', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
              ),
              Expanded(child: ListView.builder(
                itemCount: gifts.length,
                itemBuilder: (_, i) {
                  final gift = gifts[i];
                  return ListTile(
                    leading: const CircleAvatar(backgroundColor: ui.Color(0xFF34234D), child: Icon(Icons.card_giftcard, color: ui.Color(0xFFFFD978))),
                    title: Text((gift['zoonl_gift_name'] ?? 'Gift').toString(), style: const TextStyle(color: Colors.white)),
                    trailing: Text((gift['coin_price'] ?? 0).toString() + ' coins', style: const TextStyle(color: ui.Color(0xFFFFD978), fontWeight: FontWeight.w800)),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      sendOfflineGift(gift);
                    },
                  );
                },
              )),
            ]),
          ),
        ),
      );
    } catch (e) { notice('Could not load gifts: $e'); }
  }

  Future<void> sendOfflineGift(Map<String, dynamic> gift) async {
    final giftName = (gift['zoonl_gift_name'] ?? 'Gift').toString();
    final price = (gift['coin_price'] ?? 0).toString();
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm gift'),
        content: Text('Send ' + giftName + ' for ' + price + ' coins?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Send gift')),
        ],
      ),
    );
    if (yes != true) return;
    try {
      final response = await db.rpc('zoonl_send_live_gift', params: {
        'p_sender_id': uid,
        'p_receiver_id': target,
        'p_zoonl_gift_code': gift['zoonl_gift_code'],
      });
      final result = response is Map ? Map<String, dynamic>.from(response) : <String, dynamic>{};
      if (result['success'] == true) {
        notice('Gift sent successfully.');
      } else {
        notice((result['message'] ?? 'Gift could not be sent.').toString());
      }
    } catch (e) { notice('Gift could not be sent: $e'); }
  }

  Future<void> blockUser() async {
    final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Block this user?'),
      content: const Text('Messaging between these accounts will be disabled.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Block')),
      ]));
    if (yes != true) return;
    try { await db.from('user_blocks').insert({'blocker_id': uid, 'blocked_id': target}); notice('User blocked.'); if (mounted) Navigator.pop(context); }
    catch (e) { notice('Could not block user: $e'); }
  }

  Future<void> reportUser() async {
    final c = TextEditingController();
    final reason = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Report user'),
      content: TextField(controller: c, minLines: 2, maxLines: 4, decoration: const InputDecoration(hintText: 'Describe the concern')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Submit')),
      ]));
    if (reason == null || reason.isEmpty) { c.dispose(); return; }
    try { await db.from('user_reports').insert({'reporter_id': uid, 'reported_user_id': target, 'report_type': 'profile', 'description': reason}); notice('Report sent.'); }
    catch (e) { notice('Report failed: $e'); }
    finally { c.dispose(); }
  }

  String elapsed(dynamic raw) {
    final date = DateTime.tryParse(raw?.toString() ?? '');
    if (date == null) return 'not available';
    final d = DateTime.now().toUtc().difference(date.toUtc());
    if (d.inDays > 0) return d.inDays.toString() + 'd';
    if (d.inHours > 0) return d.inHours.toString() + 'h';
    if (d.inMinutes > 0) return d.inMinutes.toString() + 'm';
    return d.inSeconds.toString() + 's';
  }

  Widget count(String label, dynamic value, VoidCallback onTap) => Expanded(
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(children: [
        Text((value ?? 0).toString(), style: const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w700)),
        const SizedBox(height: 3), Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ]),
    ),
  );

  Widget _friendInfoPill(String label, ui.Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    decoration: BoxDecoration(
      color: color.withOpacity(.18),
      borderRadius: BorderRadius.circular(7),
      border: Border.all(color: color.withOpacity(.7), width: .7),
    ),
    child: Text(label, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w900)),
  );

  Future<void> showConnections(String title) async {
    if (followListsPrivate) { notice('This user has made their follow lists private.'); return; }
    try {
      final raw = await db.rpc('get_public_user_connections', params: {'p_user_id': target});
      final rows = raw is List ? raw.map((e) => Map<String, dynamic>.from(e as Map)).toList() : <Map<String, dynamic>>[];
      final people = rows.where((r) => r['relation_type'] == title).toList();
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context, backgroundColor: const ui.Color(0xFF172234), isScrollControlled: true,
        builder: (sheetContext) => SafeArea(child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * .58,
          child: Column(children: [
            Padding(padding: const EdgeInsets.all(16), child: Text(title, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800))),
            Expanded(child: people.isEmpty
              ? const Center(child: Text('No users in this list yet.', style: TextStyle(color: Colors.white70)))
              : ListView.builder(itemCount: people.length, itemBuilder: (_, i) {
                  final person = people[i], image = (person['avatar_url'] ?? '').toString();
                  return ListTile(
                    leading: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        CircleAvatar(backgroundImage: image.startsWith('http') ? NetworkImage(image) : null,
                          child: image.startsWith('http') ? null : const Icon(Icons.person)),
                        if (title == 'Friends')
                          Positioned(right: -3, bottom: -3, child: _friendStatusMark(size: 21)),
                      ],
                    ),
                    title: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(child: Text((person['display_name'] ?? person['username'] ?? 'ZOONL User').toString(),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white))),
                      if (title == 'Friends') ...[const SizedBox(width: 6), _friendStatusMark(size: 16)],
                    ]),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('ID: ' + (person['zoonl_id'] ?? '').toString(),
                          style: const TextStyle(color: Colors.white60)),
                        const SizedBox(height: 5),
                        Wrap(spacing: 5, runSpacing: 4, children: [
                          _friendInfoPill('Lv ${person['user_level'] ?? 1}', const ui.Color(0xFF18BFA9)),
                          _friendInfoPill('W ${person['wealth_level'] ?? 1}', const ui.Color(0xFF8A5CE6)),
                          _friendInfoPill('T ${person['talent_level'] ?? 1}', const ui.Color(0xFFE59A28)),
                        ]),
                      ],
                    ),
                    onTap: () { Navigator.pop(sheetContext); openZoonlPublicProfile(context, person: person); },
                  );
                })),
          ]),
        )),
      );
    } catch (e) { notice('Could not load this list: $e'); }
  }

  Widget publicBagSection() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: const ui.Color(0xFF101C2D), borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const ui.Color(0xFF30425A))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.inventory_2_rounded, color: ui.Color(0xFFE0A0EF)),
          const SizedBox(width: 8),
          const Expanded(child: Text('3D BAG • ITEMS', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900))),
          Text(bagPrivate ? 'PRIVATE' : publicBag.length.toString(), style: const TextStyle(color: ui.Color(0xFFFFD978), fontWeight: FontWeight.w900)),
        ]),
        const SizedBox(height: 12),
        if (bagPrivate) const ListTile(leading: Icon(Icons.lock_outline, color: Colors.white70),
          title: Text('This bag is private', style: TextStyle(color: Colors.white70))),
        if (!bagPrivate && publicBag.isEmpty) const Text('No bag items yet.', style: TextStyle(color: Colors.white60)),
        if (!bagPrivate && publicBag.isNotEmpty) Wrap(spacing: 10, runSpacing: 10, children: publicBag.map((item) {
          final media = (item['media_url'] ?? '').toString();
          final title = (item['item_name'] ?? item['zoonl_item_code'] ?? 'ZOONL Item').toString();
          final expiredAt = DateTime.tryParse(item['expires_at']?.toString() ?? '');
          final expired = expiredAt != null && expiredAt.isBefore(DateTime.now());
          final isVideo = media.toLowerCase().split('?').first.endsWith('.mp4');
          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => showDialog<void>(context: context, builder: (_) => _PublicBagMediaDialog(
              title: title, mediaUrl: media, itemType: (item['item_type'] ?? 'Item').toString(),
              equipped: item['is_equipped'] == true, expired: expired)),
            child: Container(width: 104, padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(color: const ui.Color(0xFF1B2A40), borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const ui.Color(0xFF40536D))),
              child: Column(children: [
                SizedBox(height: 76, width: 90, child: isVideo
                  ? const Icon(Icons.play_circle_fill_rounded, color: ui.Color(0xFFE0A0EF), size: 42)
                  : media.startsWith('http')
                    ? Image.network(media, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.card_giftcard, color: ui.Color(0xFFE0A0EF), size: 34))
                    : const Icon(Icons.card_giftcard, color: ui.Color(0xFFE0A0EF), size: 34)),
                const SizedBox(height: 5),
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
                if (expired) const Text('EXPIRED', style: TextStyle(color: ui.Color(0xFFFFA56B), fontSize: 9, fontWeight: FontWeight.w900))
                else if (item['is_equipped'] == true) const Text('EQUIPPED', style: TextStyle(color: ui.Color(0xFFFFD978), fontSize: 9, fontWeight: FontWeight.w900)),
              ]),
            ),
          );
        }).toList()),
      ]),
    );
  }

  Widget preview(IconData icon, String label, dynamic value) => Container(
    padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 12),
    decoration: BoxDecoration(color: const ui.Color(0xFF182235), borderRadius: BorderRadius.circular(15), border: Border.all(color: const ui.Color(0xFF2C3B52))),
    child: Row(children: [
      Icon(icon, color: const ui.Color(0xFFDA8CEB), size: 23), const SizedBox(width: 8),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
        Text((value ?? 0).toString(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18)),
      ])),
    ]),
  );

  @override
  Widget build(BuildContext context) {
    final avatar = (user['avatar_url'] ?? '').toString();
    final bg = (user['profile_background_url'] ?? '').toString();
    final name = (user['display_name'] ?? user['username'] ?? 'ZOONL User').toString();
    final own = target == uid, live = user['is_live'] == true, online = user['is_online'] == true;
    final friend = user['is_friend'] == true, following = user['is_following'] == true;
    return Scaffold(
      backgroundColor: const ui.Color(0xFF07111E),
      appBar: AppBar(
        backgroundColor: const ui.Color(0xFF101A2C), title: const Text('ZOONL PROFILE'),
        actions: [
          if (!own && !live)
            IconButton(
              tooltip: 'Send offline gift',
              onPressed: openOfflineGiftPanel,
              icon: const Icon(Icons.card_giftcard, color: ui.Color(0xFFFFD978)),
            ),
          if (!own) PopupMenuButton<String>(
            onSelected: (v) { if (v == 'block') blockUser(); if (v == 'report') reportUser(); },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'block', child: Text('Block user')),
              PopupMenuItem(value: 'report', child: Text('Report user')),
            ]),
        ],
      ),
      body: loading ? const Center(child: CircularProgressIndicator()) : RefreshIndicator(
        onRefresh: load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 26), children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 24, 18, 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26), border: Border.all(color: const ui.Color(0xFF2B4963)),
              image: bg.startsWith('http') ? DecorationImage(image: NetworkImage(bg), fit: BoxFit.cover) : null,
              gradient: bg.startsWith('http') ? null : const LinearGradient(colors: [ui.Color(0xFF1B3760), ui.Color(0xFF101A2B), ui.Color(0xFF111B31)]),
            ),
            child: Column(children: [
              ZoonlPresenceAvatar(avatarUrl: avatar, radius: 66, isLive: live, isOnline: online),
              const SizedBox(height: 12),
              Text(name, textAlign: TextAlign.center, style: TextStyle(color: isSvip ? const ui.Color(0xFFFF1744) : Colors.white, fontSize: 25, fontWeight: FontWeight.w900, shadows: isSvip ? const [Shadow(color: ui.Color(0xFFFF1744), blurRadius: 12)] : null)),
              Builder(builder: (_) {
                final admin = officialRoleBadges['admin'] is Map ? Map<String, dynamic>.from(officialRoleBadges['admin']) : <String, dynamic>{};
                final agency = officialRoleBadges['agency'] is Map ? Map<String, dynamic>.from(officialRoleBadges['agency']) : <String, dynamic>{};
                final publicId = topupBadge['official_topup_id']?.toString() ?? admin['public_id']?.toString() ?? agency['public_id']?.toString();
                final label = topupBadge.isNotEmpty ? 'ZOONL LIVE • OFFICIAL TOP-UP AGENT'
                    : admin.isNotEmpty ? (admin['label'] ?? 'ZOONL LIVE • OFFICIAL ADMIN').toString()
                    : agency.isNotEmpty ? 'ZOONL LIVE • ${agency['agency_name'] ?? 'OFFICIAL AGENCY'}'
                    : isPlatformOwner ? 'ZOONL LIVE • PLATFORM OWNER' : '';
                return label.isEmpty ? const SizedBox.shrink()
                    : ZoonlOfficialRoleBadge(label: label, publicId: publicId ?? (user['zoonl_id'] ?? '').toString());
              }),
              const SizedBox(height: 4),
              Text('ID: ' + (user['zoonl_id'] ?? '—').toString() + '  |  ' + (user['country'] ?? 'Country not set').toString(), style: const TextStyle(color: Colors.white70)),
              if ((user['bio'] ?? '').toString().trim().isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 7), child: Text(user['bio'].toString(), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70))),
              const SizedBox(height: 8),
              Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
                ZoonlUserLevelSticker(level: (user['user_level'] as num?)?.toInt() ?? 1, row: levelRow, compact: true),
                if (isSvip) Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(gradient: const LinearGradient(colors: [ui.Color(0xFFFF365D), ui.Color(0xFFB90E3D), ui.Color(0xFFFFD17B)]), borderRadius: BorderRadius.circular(6), border: Border.all(color: const ui.Color(0xFFFFE0A3)), boxShadow: const [BoxShadow(color: ui.Color(0x99FF1744), blurRadius: 9)]), child: const Text('SVIP', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900))),
                if (user['is_verified'] == true) const Icon(Icons.verified, color: ui.Color(0xFF31C5E8), size: 22),
              ]),
              const SizedBox(height: 10),
              GestureDetector(
                onTap: (!live && !online && !own) ? openOfflineGiftPanel : null,
                child: ZoonlPresencePulse(isLive: live, isOnline: online,
                  lastSeenAt: user['last_seen_at']?.toString(), liveEndedAt: _lastLiveEndedAt, dark: true),
              ),
              if (!live && !own)
                const Text('Tap offline status to send a gift', style: TextStyle(color: Colors.white38, fontSize: 10)),
              Text('Account created • ' + (DateTime.tryParse(user['registered_at']?.toString() ?? '')?.toLocal().toString().split(' ').first ?? 'Date unavailable'),
                style: const TextStyle(color: Colors.white54, fontSize: 11)),
              const SizedBox(height: 18),
              Row(children: [
            count('Friends', user['friend_count'], () => showConnections('Friends')),
            count('Followers', user['follower_count'], () => showConnections('Followers')),
            count('Following', user['following_count'], () => showConnections('Following')),
            count('Likes', totalShortLikes, () => notice('Public short videos have $totalShortLikes likes.')),
          ]),
            ]),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: preview(Icons.inventory_2_outlined, 'Baggage', user['bag_count'])),
            const SizedBox(width: 10),
            Expanded(child: preview(Icons.workspace_premium_outlined, 'Badges', user['badge_count'])),
          ]),
          const SizedBox(height: 10),
          publicBagSection(),
          const SizedBox(height: 18),
          if (!own) Row(children: [
            Expanded(child: FilledButton.icon(
              onPressed: busy ? null : toggleFollow,
              icon: friend
                  ? _friendStatusMark(size: 20, compact: true)
                  : Icon(following ? Icons.check : Icons.add, color: Colors.white),
              label: friend
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      const Text('Friend'),
                      const SizedBox(width: 6),
                      _friendStatusMark(size: 16, compact: true),
                    ])
                  : Text(following ? 'Following' : (user['is_followed_by'] == true ? 'Follow back' : 'Follow')),
              style: FilledButton.styleFrom(backgroundColor: friend ? const ui.Color(0xFF243746) : const ui.Color(0xFFE83E83), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)),
            )),
            const SizedBox(width: 10),
            Expanded(child: OutlinedButton.icon(onPressed: openChat, icon: const Icon(Icons.chat_bubble_outline), label: const Text('Chat'),
              style: OutlinedButton.styleFrom(foregroundColor: const ui.Color(0xFF75D9E7), side: const BorderSide(color: ui.Color(0xFF75D9E7)), padding: const EdgeInsets.symmetric(vertical: 14)))),
          ]),
          const SizedBox(height: 22),
          const Text('SHORT VIDEOS', style: TextStyle(color: ui.Color(0xFFBFA8F2), fontSize: 15, fontWeight: FontWeight.w900)),
          short_video.ShortVideoProfileGrid(creatorUserId: target, publicOnly: true),
        ]),
      ),
    );
  }
}


Widget _friendStatusMark({double size = 18, bool compact = false}) {
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [ui.Color(0xFFB8F4FF), ui.Color(0xFF36B9D2), ui.Color(0xFF3477B9)],
      ),
      border: Border.all(color: const ui.Color(0xFFE9FBFF), width: compact ? 0.8 : 1.2),
      boxShadow: compact ? const [] : const [
        BoxShadow(color: ui.Color(0x6636B9D2), blurRadius: 5, spreadRadius: 0.5),
      ],
    ),
    child: Icon(Icons.people_alt_rounded, size: size * 0.62, color: const ui.Color(0xFF08243B)),
  );
}

class _PublicBagMediaDialog extends StatefulWidget {
  const _PublicBagMediaDialog({required this.title, required this.mediaUrl, required this.itemType, required this.equipped, required this.expired});
  final String title, mediaUrl, itemType;
  final bool equipped, expired;
  @override
  State<_PublicBagMediaDialog> createState() => _PublicBagMediaDialogState();
}
class _PublicBagMediaDialogState extends State<_PublicBagMediaDialog> {
  VideoPlayerController? _video;
  bool _videoFailed = false;
  @override
  void initState() {
    super.initState();
    final uri = Uri.tryParse(widget.mediaUrl);
    if (uri != null && uri.path.toLowerCase().endsWith('.mp4')) {
      final controller = VideoPlayerController.networkUrl(uri);
      _video = controller;
      controller.initialize().then((_) {
        controller.setLooping(true);
        controller.setVolume(0);
        if (mounted) setState(() {});
      }).catchError((_) { if (mounted) setState(() => _videoFailed = true); });
    }
  }
  @override
  void dispose() { _video?.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final video = _video;
    return AlertDialog(
      backgroundColor: const ui.Color(0xFF172234),
      title: Text(widget.title, style: const TextStyle(color: Colors.white)),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        if (video != null && video.value.isInitialized)
          AspectRatio(aspectRatio: video.value.aspectRatio, child: VideoPlayer(video))
        else if (widget.mediaUrl.toLowerCase().split('?').first.endsWith('.mp4'))
          SizedBox(height: 180, child: Center(child: _videoFailed
            ? const Text('Video preview unavailable', style: TextStyle(color: Colors.white70))
            : const CircularProgressIndicator()))
        else if (widget.mediaUrl.startsWith('http'))
          Image.network(widget.mediaUrl, height: 190, fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Icon(Icons.card_giftcard, color: Colors.white, size: 60))
        else const Icon(Icons.card_giftcard, color: Colors.white, size: 60),
        if (video != null && video.value.isInitialized)
          IconButton(onPressed: () => setState(() => video.value.isPlaying ? video.pause() : video.play()),
            icon: Icon(video.value.isPlaying ? Icons.pause_circle : Icons.play_circle, color: Colors.white, size: 34)),
        const SizedBox(height: 8),
        Text(widget.itemType, style: const TextStyle(color: Colors.white70)),
        if (widget.equipped) const Text('EQUIPPED', style: TextStyle(color: ui.Color(0xFFFFD978))),
        if (widget.expired) const Text('EXPIRED', style: TextStyle(color: ui.Color(0xFFFFA56B))),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('CLOSE'))],
    );
  }
}

class PrivateChatScreen extends StatefulWidget {
  final String peerId, peerName, peerAvatar;
  const PrivateChatScreen({super.key, required this.peerId, required this.peerName, this.peerAvatar = ''});
  @override
  State<PrivateChatScreen> createState() => _PrivateChatScreenState();
}
class _PrivateChatScreenState extends State<PrivateChatScreen> {
  final db = Supabase.instance.client;
  final message = TextEditingController();
  List<Map<String, dynamic>> messages = [];
  bool loading = true, sending = false;
  bool peerSvip = false, mySvip = false;
  Timer? _svipStatusTimer;
  dynamic _channel;
  String get uid => db.auth.currentUser?.id ?? '';

  @override
  void initState() {
    super.initState();
    load();
    _loadSvipStatuses();
    _svipStatusTimer = Timer.periodic(const Duration(minutes: 1), (_) => _loadSvipStatuses());
    _channel = db.channel('private_chat_' + uid + '_' + widget.peerId)
      .onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'private_messages',
        callback: (payload) {
          final row = payload.newRecord;
          final sender = row['sender_id']?.toString() ?? '';
          final receiver = row['receiver_id']?.toString() ?? '';
          if ((sender == uid && receiver == widget.peerId) ||
              (sender == widget.peerId && receiver == uid)) {
            load();
          }
        },
      ).subscribe();
  }

  Future<void> _loadSvipStatuses() async {
    try {
      final raw = await db.rpc('get_public_chat_badges', params: {'p_user_ids': <String>[uid, widget.peerId]});
      final rows = raw is List ? raw : const [];
      final active = <String>{};
      for (final row in rows) {
        if (row is Map && row['badge_code'] == 'SVIP') active.add(row['user_id'].toString());
      }
      if (mounted) setState(() {
        peerSvip = active.contains(widget.peerId);
        mySvip = active.contains(uid);
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _svipStatusTimer?.cancel();
    _channel?.unsubscribe();
    message.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final filter = 'and(sender_id.eq.' + uid + ',receiver_id.eq.' + widget.peerId + '),and(sender_id.eq.' + widget.peerId + ',receiver_id.eq.' + uid + ')';
    try {
      final raw = await db.from('private_messages').select('id,sender_id,receiver_id,message,message_type,created_at').or(filter).order('created_at');
      if (mounted) setState(() { messages = List<Map<String, dynamic>>.from(raw); loading = false; });
    } catch (e) {
      if (mounted) { setState(() => loading = false); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not load chat: $e'))); }
    }
  }

  Future<void> send() async {
    final text = message.text.trim();
    if (text.isEmpty || sending) return;
    setState(() => sending = true);
    try {
      final allowed = await db.rpc('can_message_user', params: {'target_user': widget.peerId});
      if (allowed != true) throw StateError('Messaging is not allowed by this user’s privacy settings.');
      await db.from('private_messages').insert({'sender_id': uid, 'receiver_id': widget.peerId, 'message': text});
      message.clear(); await load();
    } catch (e) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Message not sent: $e'))); }
    finally { if (mounted) setState(() => sending = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ZoonlTheme.background,
    appBar: AppBar(title: Row(children: [
      CircleAvatar(radius: 16, backgroundImage: widget.peerAvatar.startsWith('http') ? NetworkImage(widget.peerAvatar) : null,
        child: widget.peerAvatar.startsWith('http') ? null : const Icon(Icons.person, size: 17)),
      const SizedBox(width: 9), Expanded(child: Text(widget.peerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: peerSvip ? const ui.Color(0xFFFF1744) : null, fontWeight: peerSvip ? FontWeight.w900 : null, shadows: peerSvip ? const [Shadow(color: ui.Color(0x66FF1744), blurRadius: 8)] : null))),
      if (peerSvip) Container(margin: const EdgeInsets.only(left: 5), padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(gradient: const LinearGradient(colors: [ui.Color(0xFFFF365D), ui.Color(0xFFB90E3D), ui.Color(0xFFFFD17B)]), borderRadius: BorderRadius.circular(5), border: Border.all(color: const ui.Color(0xFFFFE0A3))), child: const Text('SVIP', style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w900))),
    ]), actions: [IconButton(onPressed: load, icon: const Icon(Icons.refresh))]),
    body: Column(children: [
      Expanded(child: loading ? const Center(child: CircularProgressIndicator()) :
        messages.isEmpty ? const Center(child: Text('No messages yet.')) :
        ListView.builder(padding: const EdgeInsets.all(12), itemCount: messages.length, itemBuilder: (context, i) {
          final row = messages[i];
          final mine = row['sender_id'] == uid;
          final isTopup = row['message_type'] == 'topup';
          return Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .82),
              margin: const EdgeInsets.symmetric(vertical: 4),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              decoration: BoxDecoration(
                color: isTopup ? null : (mine ? const ui.Color(0xFFDCCBFA) : Colors.white),
                gradient: isTopup ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [ui.Color(0xFFFFF2C9), ui.Color(0xFFECE2FF), ui.Color(0xFFDDF5F0)],
                ) : null,
                border: isTopup ? Border.all(color: const ui.Color(0xFFD3B46D), width: 1.2) : null,
                borderRadius: BorderRadius.circular(15),
                boxShadow: isTopup ? const [BoxShadow(color: ui.Color(0x227A5C9A), blurRadius: 10, offset: Offset(0, 3))] : null,
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                if (isTopup)
                  const Row(children: [
                    Icon(Icons.toll_rounded, color: ui.Color(0xFF8B681E), size: 18),
                    SizedBox(width: 6),
                    Expanded(child: Text('ZOONL LIVE • OFFICIAL TOP-UP',
                      style: TextStyle(color: ui.Color(0xFF72521B), fontSize: 10, fontWeight: FontWeight.w900))),
                    Icon(Icons.verified_rounded, color: ui.Color(0xFF2B957D), size: 17),
                  ])
                else
                  Text(mine ? 'You' : widget.peerName, style: TextStyle(
                    color: (mine ? mySvip : peerSvip) ? const ui.Color(0xFFFF1744) : const ui.Color(0xFF65566F),
                    fontSize: 10, fontWeight: FontWeight.w900,
                    shadows: (mine ? mySvip : peerSvip) ? const [Shadow(color: ui.Color(0x66FF1744), blurRadius: 7)] : null,
                  )),
                const SizedBox(height: 5),
                Text(row['message']?.toString() ?? '',
                  style: const TextStyle(color: ui.Color(0xFF21182B), fontSize: 12, height: 1.35)),
              ]),
            ));
        })),
      SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 12), child: Row(children: [
        Expanded(child: TextField(controller: message, minLines: 1, maxLines: 4, maxLength: 2000,
          decoration: const InputDecoration(hintText: 'Message', filled: true, fillColor: Colors.white))),
        const SizedBox(width: 8),
        IconButton.filled(onPressed: sending ? null : send, icon: sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send)),
      ]))),
    ]),
  );
}
