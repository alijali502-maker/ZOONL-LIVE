import 'package:flutter/material.dart';
import 'core/backend.dart';
import 'features/live_screen.dart';
import 'private_inbox_screen.dart';

class PublicUserProfileScreen extends StatefulWidget {
  const PublicUserProfileScreen({super.key, required this.person, required this.membership});
  final Map<String, dynamic> person;
  final String membership;

  @override
  State<PublicUserProfileScreen> createState() => _PublicUserProfileScreenState();
}

class _PublicUserProfileScreenState extends State<PublicUserProfileScreen> {
  bool _openingLive = false;
  bool _following = false;
  bool _followBusy = false;

  String get _myId => Backend.currentUserId ?? '';

  @override
  void initState() {
    super.initState();
    _loadFollowState();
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
    final live = p['is_live'] == true;
    final membership = widget.membership;
    final membershipCodes = (p['membership_codes'] is List ? (p['membership_codes'] as List).map((e) => e.toString()).toList() : <String>[membership]);
    final memberColor = membershipCodes.contains('VVIP') ? const Color(0xFF9BCBFF) : membershipCodes.contains('SVIP') ? const Color(0xFFFF3154) : const Color(0xFFE5A83D);
    return Scaffold(
      backgroundColor: const Color(0xFFF6F2FA),
      appBar: AppBar(title: const Text('User Profile'), backgroundColor: const Color(0xFFF0EAF8), foregroundColor: const Color(0xFF30264A), elevation: 0),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF332348), Color(0xFF62477E), Color(0xFF35264C)]),
            borderRadius: BorderRadius.circular(22), border: Border.all(color: const Color(0xFFCDB5EA))),
          child: Column(children: [
            CircleAvatar(radius: 48, backgroundColor: const Color(0xFFEDE5F7),
              backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
              child: avatar.startsWith('http') ? null : const Icon(Icons.person, size: 45, color: Color(0xFF8057B8))),
            const SizedBox(height: 10),
            Text(name, textAlign: TextAlign.center, style: TextStyle(color: memberColor, fontSize: 21, fontWeight: FontWeight.w900, shadows: [Shadow(color: memberColor.withOpacity(.65), blurRadius: 12), Shadow(color: memberColor.withOpacity(.25), blurRadius: 22)])),
            const SizedBox(height: 4),
            Text('ZOONL ID  ${p['zoonl_id'] ?? 'N/A'}', style: const TextStyle(color: Color(0xFFFFE4AC), fontSize: 14, fontWeight: FontWeight.w900)),
            if (membershipCodes.any((code) => code != 'NONE')) Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (membershipCodes.contains('VVIP')) Image.network('https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/1796897553566.png', width: 48, height: 48, fit: BoxFit.contain),
                if (membershipCodes.contains('SVIP')) Image.network('https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/1796898010630.png', width: 44, height: 44, fit: BoxFit.contain),
                if (membershipCodes.contains('VIP')) const Icon(Icons.workspace_premium_rounded, color: Color(0xFFE5A83D), size: 38),
                Text('${membershipCodes.where((code) => code != 'NONE').join(' + ')} MEMBER', style: TextStyle(color: memberColor, fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: 1)),
              ]),
            ),
            if (p['is_verified'] == true) const Padding(padding: EdgeInsets.only(top: 6), child: Text('VERIFIED', style: TextStyle(color: Color(0xFF8CE7D3), fontWeight: FontWeight.w900, letterSpacing: 1))),
            const SizedBox(height: 12),
            if (live) SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: _openingLive ? null : _openLive,
              icon: const Icon(Icons.live_tv_rounded),
              label: Text(_openingLive ? 'Opening Live...' : 'JOIN LIVE NOW'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE84462), foregroundColor: Colors.white))),
            if (_myId.isNotEmpty && (p['user_id'] ?? '').toString() != _myId) ...[
              const SizedBox(height: 9),
              Row(children: [
                Expanded(child: OutlinedButton.icon(
                  onPressed: _followBusy ? null : _toggleFollow,
                  icon: Icon(_following ? Icons.check_circle : Icons.person_add_alt_1),
                  label: Text(_following ? 'FOLLOWING' : 'FOLLOW'),
                  style: OutlinedButton.styleFrom(foregroundColor: memberColor, side: BorderSide(color: memberColor)),
                )),
                const SizedBox(width: 8),
                Expanded(child: FilledButton.icon(
                  onPressed: _openChat,
                  icon: const Icon(Icons.chat_bubble_rounded),
                  label: const Text('CHAT'),
                  style: FilledButton.styleFrom(backgroundColor: memberColor, foregroundColor: const Color(0xFF21152F)),
                )),
              ]),
            ],
          ]),
        ),
        const SizedBox(height: 14),
        Card(color: Colors.white, child: Padding(padding: const EdgeInsets.all(15), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('PROFILE DETAILS', style: TextStyle(color: Color(0xFF674A8E), fontWeight: FontWeight.w900, letterSpacing: 1)),
          const SizedBox(height: 12),
          _detail('Username', '@${p['username'] ?? ''}'),
          _detail('Country', (p['country'] ?? 'Not set').toString()),
          _detail('User Level', (p['user_level'] ?? 1).toString()),
          _detail('Wealth Level', (p['wealth_level'] ?? 1).toString()),
          _detail('Talent Level', (p['talent_level'] ?? 1).toString()),
          _detail('Status', live ? 'LIVE NOW' : p['is_online'] == true ? 'ONLINE' : 'OFFLINE'),
          if ((p['bio'] ?? '').toString().isNotEmpty) _detail('Bio', p['bio'].toString()),
        ]))),
        const SizedBox(height: 14),
        Card(color: Colors.white, child: Padding(padding: const EdgeInsets.symmetric(vertical: 15), child: Row(children: [
          _stat('Followers', p['follower_count']), _stat('Following', p['following_count']), _stat('Friends', p['friend_count'])]))),
        const SizedBox(height: 12),
        Card(color: Colors.white, child: Padding(padding: const EdgeInsets.symmetric(vertical: 15), child: Row(children: [
          _stat('Bags', p['bag_count']), _stat('Badges', p['badge_count'])]))),
      ]),
    );
  }

  Widget _detail(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [
      SizedBox(width: 112, child: Text(label, style: const TextStyle(color: Color(0xFF82788F), fontSize: 12))),
      Expanded(child: Text(value, style: const TextStyle(color: Color(0xFF342748), fontSize: 13, fontWeight: FontWeight.w800))),
    ]),
  );
}
