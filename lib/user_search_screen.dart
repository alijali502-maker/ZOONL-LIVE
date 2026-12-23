import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'core/backend.dart';
import 'public_user_profile_screen.dart';
import 'widgets/zoonl_presence_indicator.dart';

class UserSearchScreen extends StatefulWidget {
  const UserSearchScreen({super.key});

  @override
  State<UserSearchScreen> createState() => _UserSearchScreenState();
}

class _UserSearchScreenState extends State<UserSearchScreen> {
  final TextEditingController _query = TextEditingController();
  Timer? _presenceTimer;
  List<Map<String, dynamic>> _results = [];
  bool _loading = false;
  String? _error;
  final Set<String> _busy = {};
  final Map<String, List<String>> _membershipCodesByUser = <String, List<String>>{};
  final Map<String, String> _officialIdsByUser = <String, String>{};

  @override
  void initState() {
    super.initState();
    _presenceTimer = Timer.periodic(const Duration(seconds: 20), (_) => _refreshSearchPresence());
  }

  Future<void> _refreshSearchPresence() async {
    final ids = _results.map((p) => (p['user_id'] ?? '').toString()).where((id) => id.isNotEmpty).toList();
    if (ids.isEmpty) return;
    try {
      final profiles = await Backend.client.from('user_public_profiles')
          .select('user_id,last_seen_at').inFilter('user_id', ids);
      final seenById = <String, String?>{};
      for (final row in List<Map<String, dynamic>>.from(profiles)) { seenById[row['user_id'].toString()] = row['last_seen_at']?.toString(); }
      final rooms = await Backend.client.from('live_rooms').select('owner_id')
          .inFilter('owner_id', ids).eq('is_live', true).eq('is_private', false).eq('is_locked', false);
      final liveIds = List<Map<String, dynamic>>.from(rooms).map((r) => r['owner_id'].toString()).toSet();
      if (!mounted) return;
      setState(() {
        for (final person in _results) {
          final id = person['user_id']?.toString() ?? '';
          final seen = seenById[id];
          person['last_seen_at'] = seen;
          final d = DateTime.tryParse(seen ?? '');
          person['is_online'] = d != null && DateTime.now().toUtc().difference(d.toUtc()) <= const Duration(seconds: 100);
          person['is_live'] = liveIds.contains(id);
        }
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _presenceTimer?.cancel();
    _query.dispose();
    super.dispose();
  }

  Map<String, dynamic> _map(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  String _presenceAge(dynamic raw) {
    final date = DateTime.tryParse(raw?.toString() ?? '');
    if (date == null) return 'time unavailable';
    final age = DateTime.now().toUtc().difference(date.toUtc());
    if (age.inDays > 0) return '${age.inDays}d';
    if (age.inHours > 0) return '${age.inHours}h';
    if (age.inMinutes > 0) return '${age.inMinutes}m';
    return '${age.inSeconds}s';
  }

  Future<void> _search() async {
    final value = _query.text.trim();
    if (value.isEmpty) {
      setState(() { _results = []; _error = null; });
      return;
    }
    setState(() { _loading = true; _error = null; });
    try {
      final raw = await Backend.client.rpc(
        'search_zoonl_users',
        params: <String, dynamic>{'p_query': value},
      );
      final rows = raw is List ? raw.map(_map).toList() : <Map<String, dynamic>>[];
      final ids = rows.map((p) => (p['user_id'] ?? '').toString()).where((id) => id.isNotEmpty).toList();
      if (ids.isNotEmpty) {
        final presenceRows = await Backend.client.from('user_public_profiles')
            .select('user_id,created_at,last_seen_at,user_level,wealth_level,talent_level')
            .inFilter('user_id', ids);
        final presenceById = <String, Map<String, dynamic>>{};
        for (final row in List<Map<String, dynamic>>.from(presenceRows)) { presenceById[row['user_id'].toString()] = row; }
        final liveRows = await Backend.client.from('live_rooms').select('owner_id')
            .inFilter('owner_id', ids).eq('is_live', true).eq('is_private', false).eq('is_locked', false);
        final liveIds = List<Map<String, dynamic>>.from(liveRows).map((r) => r['owner_id'].toString()).toSet();
        for (final person in rows) {
          final p = presenceById[person['user_id']?.toString()];
          if (p != null) {
            person['registered_at'] = p['created_at'];
            person['last_seen_at'] = p['last_seen_at'];
            person['user_level'] = p['user_level'];
            person['wealth_level'] = p['wealth_level'];
            person['talent_level'] = p['talent_level'];
          }
          final seen = DateTime.tryParse(person['last_seen_at']?.toString() ?? '');
          person['is_online'] = seen != null && DateTime.now().toUtc().difference(seen.toUtc()) <= const Duration(seconds: 100);
          person['is_live'] = liveIds.contains(person['user_id']?.toString());
        }
      }
      final officialRows = ids.isEmpty ? const [] : await Backend.client.rpc(
        'get_public_profile_search_ids', params: <String, dynamic>{'p_user_ids': ids});
      final officialIdsByUser = <String, String>{};
      if (officialRows is List) {
        for (final row in officialRows) {
          if (row is Map && (row['public_id'] ?? '').toString().isNotEmpty) {
            officialIdsByUser[row['user_id'].toString()] = row['public_id'].toString();
          }
        }
      }
      final badgeRows = ids.isEmpty ? const [] : await Backend.client.rpc(
        'get_public_membership_badges', params: <String, dynamic>{'p_user_ids': ids});
      final membershipCodesByUser = <String, List<String>>{};
      if (badgeRows is List) {
        for (final row in badgeRows) {
          if (row is Map) {
            final code = (row['badge_code'] ?? '').toString().toUpperCase();
            if (code == 'VIP' || code == 'SVIP' || code == 'VVIP') {
              final list = membershipCodesByUser.putIfAbsent(row['user_id'].toString(), () => <String>[]);
              if (!list.contains(code)) list.add(code);
            }
          }
        }
      }
      for (final list in membershipCodesByUser.values) {
        list.sort((a, b) => const {'VVIP': 3, 'SVIP': 2, 'VIP': 1}[b]!.compareTo(const {'VVIP': 3, 'SVIP': 2, 'VIP': 1}[a]!));
      }
      if (!mounted) return;
      setState(() {
        _results = rows;
        _membershipCodesByUser
          ..clear()
          ..addAll(membershipCodesByUser);
        _officialIdsByUser
          ..clear()
          ..addAll(officialIdsByUser);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = 'Search could not load: $e'; });
    }
  }

  Future<void> _openUserProfile(Map<String, dynamic> person, String membership) async {
    await openZoonlPublicProfile(
      context,
      person: <String, dynamic>{
        ...person,
        'membership_codes': _membershipCodesByUser[(person['user_id'] ?? '').toString()] ?? <String>[membership],
      },
      membership: membership,
    );
  }

  Future<void> _toggleFollow(Map<String, dynamic> person) async {
    final target = (person['user_id'] ?? '').toString();
    final me = Backend.currentUserId;
    if (target.isEmpty || me == null || target == me || _busy.contains(target)) return;
    setState(() => _busy.add(target));
    try {
      final following = person['is_following'] == true;
      if (following) {
        await Backend.client.from('user_follows')
            .delete().eq('follower_id', me).eq('following_id', target);
      } else {
        await Backend.client.from('user_follows').insert({
          'follower_id': me,
          'following_id': target,
        });
      }
      await _search();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Follow update failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy.remove(target));
    }
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const ui.Color(0xFFF5F2FA),
      appBar: AppBar(
        title: const Text('Search ZOONL Users'),
        backgroundColor: const ui.Color(0xFFF0EAF8),
        foregroundColor: const ui.Color(0xFF30264A),
        elevation: 0,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(children: [
              Expanded(child: TextField(
                controller: _query,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: 'Search by username or official ID',
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: const BorderSide(color: ui.Color(0xFFE2D9EF)),
                  ),
                ),
              )),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _loading ? null : _search,
                icon: const Icon(Icons.search),
                style: IconButton.styleFrom(backgroundColor: const ui.Color(0xFF8057B8)),
              ),
            ]),
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null) Padding(
            padding: const EdgeInsets.all(16),
            child: Text(_error!, style: const TextStyle(color: Colors.red)),
          ),
          Expanded(
            child: _results.isEmpty
              ? Center(child: Text(
                  _query.text.trim().isEmpty ? 'Search by username or official ID.' : 'No matching users found.',
                  style: const TextStyle(color: ui.Color(0xFF788194)),
                ))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
                  itemCount: _results.length,
                  itemBuilder: (context, index) {
                    final p = _results[index];
                    final uid = (p['user_id'] ?? '').toString();
                    final avatar = (p['avatar_url'] ?? '').toString();
                    final name = (p['display_name'] ?? p['username'] ?? 'ZOONL User').toString();
                    final online = p['is_online'] == true;
                    final live = p['is_live'] == true;
                                        final membershipCodes = _membershipCodesByUser[uid] ?? const <String>[];
                    final membership = membershipCodes.contains('VVIP') ? 'VVIP' : membershipCodes.contains('SVIP') ? 'SVIP' : membershipCodes.contains('VIP') ? 'VIP' : 'NONE';
                    final membershipColor = membership == 'VVIP' ? const ui.Color(0xFF9BCBFF) : membership == 'SVIP' ? const ui.Color(0xFFFF3154) : const ui.Color(0xFFE5A83D);
                    return Card(
                      color: Colors.white,
                      elevation: 1,
                      margin: const EdgeInsets.only(bottom: 9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: const BorderSide(color: ui.Color(0xFFE7DFF0)),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _openUserProfile(p, membership),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                          child: Row(children: [
                            ZoonlPresenceAvatar(avatarUrl: avatar, radius: 29, isLive: live, isOnline: online),
                            const SizedBox(width: 13),
                            Expanded(child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: membership == 'NONE' ? const ui.Color(0xFF35264D) : membershipColor,
                                    fontSize: 16, fontWeight: FontWeight.w900)),
                                const SizedBox(height: 4),
                                Text('@${p['username'] ?? ''} • ID: ${_officialIdsByUser[uid] ?? p['zoonl_id'] ?? '—'}',
                                  maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: ui.Color(0xFF65449A), fontSize: 13, fontWeight: FontWeight.w800)),
                                const SizedBox(height: 3),
                                Text(live ? 'LIVE NOW' : online ? 'ONLINE' : 'OFFLINE • ${p['last_seen_at'] == null ? 'time unavailable' : _presenceAge(p['last_seen_at']) + ' ago'}',
                                  style: TextStyle(color: live ? const ui.Color(0xFFE9234F) : online ? const ui.Color(0xFF159C70) : const ui.Color(0xFF8992A0), fontSize: 10, fontWeight: FontWeight.w900)),
                              ],
                            )),
                            const Icon(Icons.chevron_right_rounded, color: ui.Color(0xFF8057B8), size: 26),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
          ),
        ],
      ),
    );
  }
}
