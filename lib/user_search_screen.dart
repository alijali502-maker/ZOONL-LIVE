import 'package:flutter/material.dart';
import 'core/backend.dart';
import 'features/live_screen.dart';
import 'public_user_profile_screen.dart';

class UserSearchScreen extends StatefulWidget {
  const UserSearchScreen({super.key});

  @override
  State<UserSearchScreen> createState() => _UserSearchScreenState();
}

class _UserSearchScreenState extends State<UserSearchScreen> {
  final TextEditingController _query = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  bool _loading = false;
  String? _error;
  final Set<String> _busy = {};
  final Map<String, String> _membershipByUser = <String, String>{};

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Map<String, dynamic> _map(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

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
      final badgeRows = ids.isEmpty ? const [] : await Backend.client.rpc(
        'get_public_chat_badges', params: <String, dynamic>{'p_user_ids': ids});
      final membershipByUser = <String, String>{};
      if (badgeRows is List) {
        for (final row in badgeRows) {
          if (row is Map) {
            final code = (row['badge_code'] ?? '').toString().toUpperCase();
            if (code == 'VIP' || code == 'SVIP' || code == 'VVIP') {
              membershipByUser[row['user_id'].toString()] = code;
            }
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _results = rows;
        _membershipByUser
          ..clear()
          ..addAll(membershipByUser);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = 'Search could not load: $e'; });
    }
  }

  Future<void> _openUserProfile(Map<String, dynamic> person, String membership) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PublicUserProfileScreen(person: person, membership: membership),
      ),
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

  Widget _count(String label, dynamic value) => Column(
    children: [
      Text('${value ?? 0}', style: const TextStyle(
        color: Color(0xFF35264D), fontWeight: FontWeight.w800, fontSize: 15,
      )),
      Text(label, style: const TextStyle(color: Color(0xFF788194), fontSize: 10)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F2FA),
      appBar: AppBar(
        title: const Text('Search ZOONL Users'),
        backgroundColor: const Color(0xFFF0EAF8),
        foregroundColor: const Color(0xFF30264A),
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
                  hintText: 'Enter ZOONL ID or username',
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: const BorderSide(color: Color(0xFFE2D9EF)),
                  ),
                ),
              )),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _loading ? null : _search,
                icon: const Icon(Icons.search),
                style: IconButton.styleFrom(backgroundColor: const Color(0xFF8057B8)),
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
                  _query.text.trim().isEmpty ? 'Search by ZOONL ID or username.' : 'No matching users found.',
                  style: const TextStyle(color: Color(0xFF788194)),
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
                    final following = p['is_following'] == true;
                    final mutual = p['is_friend'] == true;
                    final membership = _membershipByUser[uid] ?? 'NONE';
                    final membershipColor = membership == 'VVIP' ? const Color(0xFFFF8B76) : membership == 'SVIP' ? const Color(0xFFC9A0FF) : const Color(0xFFE9B9E5);
                    return Card(
                      color: Colors.white,
                      elevation: 1,
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(17),
                        side: const BorderSide(color: Color(0xFFE7DFF0)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(13),
                        child: Column(children: [
                          Row(children: [
                            Stack(children: [
                              CircleAvatar(
                                radius: 27,
                                backgroundColor: const Color(0xFFEDE5F7),
                                backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                                child: avatar.startsWith('http') ? null : const Icon(Icons.person, color: Color(0xFF8057B8)),
                              ),
                              Positioned(right: 0, bottom: 0, child: Container(
                                width: 12, height: 12,
                                decoration: BoxDecoration(
                                  color: live ? const Color(0xFFE84462) : online ? const Color(0xFF26B879) : const Color(0xFF9AA2AF),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 2),
                                ),
                              )),
                            ]),
                            const SizedBox(width: 11),
                            Expanded(child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: membership == 'NONE' ? const Color(0xFF35264D) : membershipColor, fontWeight: FontWeight.w900,
                                    shadows: membership == 'NONE' ? null : [Shadow(color: membershipColor.withOpacity(.35), blurRadius: 7)])),
                                if (membership != 'NONE') Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                                    if (membership == 'SVIP')
                                      Image.network('https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/file_000000008bcc8211be76c4ed05e8cf0c.png',
                                        width: 25, height: 25, fit: BoxFit.contain),
                                    if (membership == 'VVIP')
                                      Image.network('https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/svip_3d_diamond_v_emblem.jpeg.png',
                                        width: 29, height: 29, fit: BoxFit.contain),
                                    Text(' $membership MEMBER', style: TextStyle(color: membershipColor, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: .8)),
                                  ]),
                                ),
                                TextButton(
                                  onPressed: () => _openUserProfile(p, membership),
                                  style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap, alignment: Alignment.centerLeft),
                                  child: Text('@${p['username'] ?? ''}  •  ID ${p['zoonl_id'] ?? 'N/A'}  ›',
                                    style: const TextStyle(color: Color(0xFF65449A), fontSize: 12, fontWeight: FontWeight.w900)),
                                ),
                                Text('${p['country'] ?? 'Country unavailable'}  •  User Level ${p['user_level'] ?? 1}  •  Wealth ${p['wealth_level'] ?? 1}  •  Talent ${p['talent_level'] ?? 1}  •  ${live ? 'LIVE' : online ? 'ONLINE' : 'OFFLINE'}',
                                  style: TextStyle(color: live ? const Color(0xFFE84462) : const Color(0xFF788194), fontSize: 11, fontWeight: FontWeight.w700)),
                              ],
                            )),
                            if (mutual) const Icon(Icons.people_alt_rounded, color: Color(0xFF25A77B), size: 22),
                          ]),
                          const Divider(height: 18),
                          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                            _count('Followers', p['follower_count']),
                            _count('Following', p['following_count']),
                            _count('Friends', p['friend_count']),
                            _count('Bags', p['bag_count']),
                            _count('Badges', p['badge_count']),
                          ]),
                          const SizedBox(height: 10),
                          Row(children: [
                            Expanded(child: OutlinedButton.icon(
                              onPressed: _busy.contains(uid) ? null : () => _toggleFollow(p),
                              icon: Icon(following ? Icons.check : Icons.person_add_alt_1),
                              label: Text(following ? 'Following' : 'Follow'),
                            )),
                            const SizedBox(width: 8),
                            Expanded(child: FilledButton.icon(
                              onPressed: () => _openUserProfile(p, membership),
                              icon: const Icon(Icons.person_search_rounded),
                              label: const Text('View Profile'),
                              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8057B8)),
                            )),
                          ]),
                        ]),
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
