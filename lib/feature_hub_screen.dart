import 'package:flutter/material.dart';

import 'core/backend.dart';
import 'features/live_screen.dart';
import 'role_portals_screen.dart';
import 'settings_center_screen.dart';
import 'user_search_screen.dart';

class FeatureHubScreen extends StatefulWidget {
  const FeatureHubScreen({super.key});

  @override
  State<FeatureHubScreen> createState() => _FeatureHubScreenState();
}

class _FeatureHubScreenState extends State<FeatureHubScreen> {
  static const Color _bg = Color(0xFFF7F2FF);
  static const Color _panel = Color(0xF7FFFFFF);
  static const Color _panelRaised = Color(0xFFEAF5FF);
  static const Color _gold = Color(0xFF8B5CF6);
  static const Color _teal = Color(0xFF35C6D0);
  static const Color _muted = Color(0xFFAAB5BE);

  bool _loading = true;
  bool _canHost = false;
  bool _canSeeAdminPortal = false;
  int _registrationCount = 0;
  String? _officialAdminId;
  String? _officialAdminRole;
  String? _error;
  String? _optionalNote;
  Map<String, dynamic> _profile = {};
  List<Map<String, dynamic>> _rooms = [];
  List<Map<String, dynamic>> _gifts = [];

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

  List<Map<String, dynamic>> _rows(dynamic raw) {
    if (raw is! List) return <Map<String, dynamic>>[];
    return raw.map((row) => _map(row)).toList();
  }

  Future<void> _loadDashboard() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
      _optionalNote = null;
    });
    try {
      final userId = Backend.currentUserId;
      if (userId == null) throw StateError('Login required.');

      final profileRaw = await Backend.client
          .from('profiles')
          .select('username, display_name, avatar_url, wealth_level, wealth_exp, talent_level, talent_exp, is_verified')
          .eq('id', userId)
          .maybeSingle();
      final profile = _map(profileRaw);

      final owner = await Backend.isZoonlOwner();
      var canSeeAdminPortal = owner;
      if (!owner) {
        for (final permission in const [
          'manage_users',
          'manage_topups',
          'review_hosts',
          'send_notifications',
          'view_reports',
          'manage_rooms',
        ]) {
          try {
            if (await Backend.isZoonlAdminAllowed(permission)) {
              canSeeAdminPortal = true;
              break;
            }
          } catch (_) {}
        }
      }

      var registrationCount = 0;
      if (owner) {
        try {
          final stats = await Backend.client.rpc('zoonl_country_registration_stats');
          if (stats is List) {
            for (final row in stats) {
              registrationCount += (_map(row)['user_count'] as num?)?.toInt() ?? 0;
            }
          }
        } catch (_) {}
      }

      String? officialAdminId;
      String? officialAdminRole;
      try {
        final adminRows = await Backend.client
            .from('admin_roles')
            .select('admin_role, official_admin_id')
            .eq('user_id', userId)
            .eq('is_active', true)
            .order('created_at', ascending: false)
            .limit(1);
        if (adminRows is List && adminRows.isNotEmpty) {
          final admin = _map(adminRows.first);
          officialAdminId = admin['official_admin_id']?.toString();
          officialAdminRole = admin['admin_role']?.toString();
        }
      } catch (_) {}

      final roomRows = await Backend.client
          .from('live_rooms')
          .select('id, owner_id, room_name, room_type, viewer_count, is_private, is_locked')
          .eq('is_live', true)
          .eq('is_private', false)
          .eq('is_locked', false)
          .order('created_at', ascending: false)
          .limit(30);
      final rooms = _rows(roomRows);
      final ownerIds = rooms
          .map((room) => room['owner_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();

      final hostProfiles = <String, Map<String, dynamic>>{};
      final publicIds = <String, String>{};
      if (ownerIds.isNotEmpty) {
        try {
          final rows = await Backend.client
              .from('profiles')
              .select('id, username, display_name, avatar_url')
              .inFilter('id', ownerIds);
          for (final row in _rows(rows)) {
            hostProfiles[row['id'].toString()] = row;
          }
        } catch (_) {}
        try {
          final rows = await Backend.client
              .from('user_public_profiles')
              .select('user_id, zoonl_id')
              .inFilter('user_id', ownerIds);
          for (final row in _rows(rows)) {
            publicIds[row['user_id'].toString()] = (row['zoonl_id'] ?? '').toString();
          }
        } catch (_) {}
      }
      for (final room in rooms) {
        final ownerKey = room['owner_id']?.toString() ?? '';
        final host = hostProfiles[ownerKey] ?? <String, dynamic>{};
        room['host_name'] = (host['display_name'] ?? host['username'] ?? room['room_name'] ?? 'ZOONL Host').toString();
        room['host_avatar'] = (host['avatar_url'] ?? '').toString();
        room['host_zoonl_id'] = publicIds[ownerKey] ?? (host['username'] ?? '').toString();
      }

      List<Map<String, dynamic>> gifts = <Map<String, dynamic>>[];
      try {
        gifts = _rows(await Backend.client
            .from('gifts')
            .select('id, gift_name, coin_price')
            .eq('is_active', true)
            .order('coin_price', ascending: true)
            .limit(8));
      } catch (_) {}

      String zoonlId = '';
      try {
        final publicProfile = await Backend.client
            .from('user_public_profiles')
            .select('zoonl_id')
            .eq('user_id', userId)
            .maybeSingle();
        zoonlId = (publicProfile?['zoonl_id'] ?? '').toString();
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _profile = {...profile, 'zoonl_id': zoonlId};
        _canHost = owner || profile['is_verified'] == true;
        _canSeeAdminPortal = canSeeAdminPortal;
        _registrationCount = registrationCount;
        _officialAdminId = officialAdminId;
        _officialAdminRole = officialAdminRole;
        _rooms = rooms;
        _gifts = gifts;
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

Future<void> _joinRoom(Map<String, dynamic> room) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LiveScreen(
          userName: (_profile['display_name'] ?? 'ZOONL User').toString(),
          userId: _publicId(),
          joinRoomId: room['id'].toString(),
          roomType: (room['room_type'] ?? 'video').toString(),
        ),
      ),
    );
    _loadDashboard();
  }

String _publicId() {
    final zid = (_profile['zoonl_id'] ?? '').toString();
    if (zid.isNotEmpty) return zid;
    return (_profile['username'] ?? '').toString();
  }

Widget _panelCard({required Widget child, EdgeInsets padding = const EdgeInsets.all(15)}) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF354653)),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0x1AFFFFFF), Color(0x12DCEBFF), Color(0x18F1DFFF)],
          ),
        ),
        child: RefreshIndicator(
          color: const Color(0xFF8A58D6),
          backgroundColor: Colors.white,
          onRefresh: _loadDashboard,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
            children: [
              Row(
                children: [
                  const Spacer(),
                  Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [Color(0xFF9C42F5), Color(0xFF5B2CCB)]),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: const Color(0xFFE8D4FF), width: 1.2),
                      boxShadow: const [BoxShadow(color: Color(0x668B42E8), blurRadius: 13, offset: Offset(0, 4))],
                    ),
                    child: TextButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const UserSearchScreen()),
                      ),
                      icon: const Icon(Icons.search_rounded, size: 21, color: Colors.white),
                      label: const Text('Search', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
                      style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [Color(0xFFFF4F86), Color(0xFFCE236F)]),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: const Color(0xFFFFD7E8), width: 1.2),
                      boxShadow: const [BoxShadow(color: Color(0x66E52D7A), blurRadius: 13, offset: Offset(0, 4))],
                    ),
                    child: TextButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const SettingsCenterScreen()),
                      ),
                      icon: const Icon(Icons.settings_rounded, size: 21, color: Colors.white),
                      label: const Text('Settings', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
                      style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11)),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Refresh live users',
                    onPressed: _loading ? null : _loadDashboard,
                    icon: const Icon(Icons.refresh_rounded, color: Color(0xFF7650B5)),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('LIVE NOW', style: TextStyle(
                  color: Color(0xFF57347E), fontSize: 23,
                  fontWeight: FontWeight.w900, letterSpacing: 1.1)),
              ),
              const SizedBox(height: 6),
              const Text(
                'Join a host who is broadcasting now.',
                style: TextStyle(color: Color(0xFF766A83), fontSize: 13),
              ),
              const SizedBox(height: 18),
              if (_canSeeAdminPortal) ...[
                _portalButton(
                  icon: Icons.admin_panel_settings_rounded,
                  title: 'Owner / Admin Control Portal',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const RolePortalGateScreen(),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 54),
                  child: Center(child: CircularProgressIndicator(color: Color(0xFF8A58D6))),
                )
              else if (_error != null)
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .90),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: const Color(0xFFDCCFF4)),
                    boxShadow: const [BoxShadow(color: Color(0x247D68B0), blurRadius: 20, offset: Offset(0, 8))],
                  ),
                  child: Text(
                    'Live rooms could not be loaded. Pull down to retry.',
                    style: const TextStyle(color: Color(0xFF694B79), fontSize: 13),
                  ),
                )
              else if (_rooms.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 34),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .92),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: const Color(0xFFE8DDF4)),
                    boxShadow: const [
                      BoxShadow(color: Color(0x1A7650B5), blurRadius: 22, offset: Offset(0, 8)),
                    ],
                  ),
                  child: const Column(
                    children: [
                      Icon(Icons.sensors_rounded, color: Color(0xFF9A70D4), size: 42),
                      SizedBox(height: 12),
                      Text(
                        'No one is live right now',
                        style: TextStyle(color: Color(0xFF57347E), fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                      SizedBox(height: 5),
                      Text(
                        'Live hosts will appear here with their ZOONL ID.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Color(0xFF81758B), fontSize: 12, height: 1.4),
                      ),
                    ],
                  ),
                )
              else
                ..._rooms.map((room) {
                  final audio = (room['room_type'] ?? '').toString().toLowerCase() == 'audio';
                  final avatar = (room['host_avatar'] ?? '').toString();
                  final hostName = (room['host_name'] ?? 'ZOONL Host').toString();
                  final zoonlId = (room['host_zoonl_id'] ?? '').toString();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Material(
                      color: Colors.white.withValues(alpha: .90),
                      borderRadius: BorderRadius.circular(22),
                      elevation: 5,
                      shadowColor: const Color(0x227650B5),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(22),
                        onTap: () => _joinRoom(room),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              Stack(
                                children: [
                                  CircleAvatar(
                                    radius: 29,
                                    backgroundColor: const Color(0xFFF0E6FA),
                                    backgroundImage: avatar.isNotEmpty ? NetworkImage(avatar) : null,
                                    child: avatar.isEmpty
                                        ? const Icon(Icons.person_rounded, color: Color(0xFF8A58D6), size: 28)
                                        : null,
                                  ),
                                  Positioned(
                                    right: 0,
                                    bottom: 0,
                                    child: Container(
                                      width: 13,
                                      height: 13,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEF476F),
                                        shape: BoxShape.circle,
                                        border: Border.all(color: Colors.white, width: 2),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(width: 13),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(hostName, maxLines: 1, overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Color(0xFF38264A), fontSize: 15, fontWeight: FontWeight.w800)),
                                    const SizedBox(height: 4),
                                    Text(
                                      zoonlId.isEmpty ? 'ZOONL ID unavailable' : 'ZOONL ID: $zoonlId',
                                      style: const TextStyle(color: Color(0xFF81758B), fontSize: 11, fontWeight: FontWeight.w600),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      '${audio ? 'AUDIO LIVE' : 'VIDEO LIVE'}  •  ${room['viewer_count'] ?? 0} watching',
                                      style: const TextStyle(color: Color(0xFF9A5BC4), fontSize: 10, fontWeight: FontWeight.w800),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.play_circle_fill_rounded, color: Color(0xFF55BFAF), size: 34),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
            ],
          ),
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
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 15),
          decoration: BoxDecoration(
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFFFFF), Color(0xFFF3ECFF), Color(0xFFEAF7FF)]),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFDCCFF4), width: 1.2),
            boxShadow: const [BoxShadow(color: Color(0x247D68B0), blurRadius: 18, offset: Offset(0, 7))],
          ),
          child: Row(
            children: [
              Icon(icon, color: _gold, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(title.toUpperCase(), style: const TextStyle(color: Color(0xFF40345F), fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: .7, shadows: [Shadow(color: Color(0x338B5CF6), blurRadius: 7, offset: Offset(0, 1))]))),
              const Icon(Icons.chevron_right_rounded, color: _teal, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}
