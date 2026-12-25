import 'core/zoonl_brand_loader.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/backend.dart';
import 'features/live_screen.dart';
import 'widgets/zoonl_official_role_badge.dart';
import 'role_portals_screen.dart';
import 'profile_social_wallet_screen.dart' show ProfileSocialWalletScreen;
import 'widgets/zoonl_topup_offer_banner.dart';
import 'svga_effects_test_lab_screen.dart';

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
  Timer? _dailyStarResetTimer;
  RealtimeChannel? _dailyStarChannel;

  @override
  void initState() {
    super.initState();
    _loadDashboard();
    _scheduleDailyStarReset();
    _dailyStarChannel = Backend.client
        .channel('home-daily-star-${DateTime.now().microsecondsSinceEpoch}')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'broadcaster_daily_stars',
          callback: (_) => unawaited(_refreshDailyStarRows()),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'broadcaster_daily_stars',
          callback: (_) => unawaited(_refreshDailyStarRows()),
        )
        .subscribe();
  }

  void _scheduleDailyStarReset() {
    _dailyStarResetTimer?.cancel();
    final now = DateTime.now().toUtc();
    final nextMidnight = DateTime.utc(now.year, now.month, now.day + 1);
    _dailyStarResetTimer = Timer(nextMidnight.difference(now) + const Duration(seconds: 1), () async {
      if (!mounted) return;
      await _refreshDailyStarRows();
      _scheduleDailyStarReset();
    });
  }

  Future<void> _refreshDailyStarRows() async {
    final ownerIds = _rooms
        .map((room) => room['owner_id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (ownerIds.isEmpty) return;
    try {
      final todayUtc = DateTime.now().toUtc().toIso8601String().substring(0, 10);
      final rows = await Backend.client
          .from('broadcaster_daily_stars')
          .select('broadcaster_id,total_coins,current_star')
          .eq('day_utc', todayUtc)
          .inFilter('broadcaster_id', ownerIds);
      final byHost = <String, Map<String, dynamic>>{};
      for (final row in _rows(rows)) {
        byHost[row['broadcaster_id'].toString()] = row;
      }
      if (!mounted) return;
      setState(() {
        for (final room in _rooms) {
          final star = byHost[room['owner_id']?.toString()] ?? <String, dynamic>{};
          room['daily_star'] = (star['current_star'] as num?)?.toInt() ?? 0;
          room['daily_star_coins'] = (star['total_coins'] as num?)?.toInt() ?? 0;
        }
      });
    } catch (_) {
      // Home discovery remains usable if the daily rollover read is unavailable.
    }
  }

  @override
  void dispose() {
    _dailyStarResetTimer?.cancel();
    final channel = _dailyStarChannel;
    if (channel != null) unawaited(Backend.client.removeChannel(channel).then<void>((_) {}));
    super.dispose();
  }

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, value) => MapEntry(key.toString(), value));
    }
    return <String, dynamic>{};
  }

  // Supplied small Star badges shared with the live-room Star system.
  String _dailyStarBadgeFile(int star) => switch (star.clamp(1, 5).toInt()) {
    1 => 'Room star/1796936987508.png',
    2 => 'Room star/1796936991702.png',
    3 => 'Room star/1796936999923.png',
    4 => 'Room star/1796937232074.png',
    _ => 'Room star/1796937003763.png',
  };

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

      // A room is discoverable only while its server heartbeat is fresh.
      // This prevents an old is_live=true row from keeping a closed room online.
      final heartbeatCutoff = DateTime.now().toUtc()
          .subtract(const Duration(seconds: 90)).toIso8601String();
      final sessionRows = await Backend.client
          .from('room_live_sessions')
          .select('room_id')
          .eq('session_status', 'live')
          .gte('last_heartbeat_at', heartbeatCutoff);
      final activeRoomIds = _rows(sessionRows)
          .map((row) => row['room_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();
      final roomRows = activeRoomIds.isEmpty
          ? <dynamic>[]
          : await Backend.client
              .from('live_rooms')
              .select('id, owner_id, room_name, room_type, viewer_count, is_private, is_locked')
              .eq('is_live', true)
              .eq('is_private', false)
              .eq('is_locked', false)
              .inFilter('id', activeRoomIds)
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
      final ownerFlags = <String, bool>{};
      final dailyStarsByHost = <String, Map<String, dynamic>>{};
      if (ownerIds.isNotEmpty) {
        final ownerChecks = await Future.wait<MapEntry<String, bool>>(
          ownerIds.map((id) async {
            try {
              final trusted = await Backend.client.rpc(
                'is_zoonl_owner_user',
                params: <String, dynamic>{'p_user_id': id},
              ) == true;
              return MapEntry<String, bool>(id, trusted);
            } catch (_) {
              return MapEntry<String, bool>(id, false);
            }
          }),
        );
        for (final entry in ownerChecks) {
          ownerFlags[entry.key] = entry.value;
        }
        try {
          final todayUtc = DateTime.now().toUtc().toIso8601String().substring(0, 10);
          final starRows = await Backend.client
              .from('broadcaster_daily_stars')
              .select('broadcaster_id,total_coins,current_star')
              .eq('day_utc', todayUtc)
              .inFilter('broadcaster_id', ownerIds);
          for (final row in _rows(starRows)) {
            dailyStarsByHost[row['broadcaster_id'].toString()] = row;
          }
        } catch (_) {
          // Home live discovery stays available if daily star data is unavailable.
        }
      }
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
        room['host_is_owner'] = ownerFlags[ownerKey] == true;
        final star = dailyStarsByHost[ownerKey] ?? <String, dynamic>{};
        room['daily_star'] = (star['current_star'] as num?)?.toInt() ?? 0;
        room['daily_star_coins'] = (star['total_coins'] as num?)?.toInt() ?? 0;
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
    final roomId = room['id']?.toString() ?? '';
    if (roomId.isEmpty) return;
    final cutoff = DateTime.now().toUtc()
        .subtract(const Duration(seconds: 90)).toIso8601String();
    try {
      final session = await Backend.client
          .from('room_live_sessions')
          .select('id')
          .eq('room_id', roomId)
          .eq('session_status', 'live')
          .gte('last_heartbeat_at', cutoff)
          .limit(1);
      final currentRoom = await Backend.client
          .from('live_rooms')
          .select('id')
          .eq('id', roomId)
          .eq('is_live', true)
          .maybeSingle();
      if (session is! List || session.isEmpty || currentRoom == null) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This live room has ended.')),
        );
        await _loadDashboard();
        return;
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Live status could not be verified. Try again.')),
      );
      return;
    }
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
              const SizedBox(height: 8),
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
              const SizedBox(height: 12),
              ZoonlTopupOfferBanner(
                home: true,
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const ProfileSocialWalletScreen(openTopupOnStart: true),
                )),
              ),
              const SizedBox(height: 6),
              _portalButton(
                icon: Icons.auto_awesome_rounded,
                title: 'SVGA Animation Test Lab',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ZoonlSvgaTestLabScreen(),
                  ),
                ),
              ),
              const SizedBox(height: 14),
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
                  child: Center(child: ZoonlBrandLoader(color: Color(0xFF8A58D6))),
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
                  final dailyStar = ((room['daily_star'] as num?)?.toInt() ?? 0).clamp(0, 5).toInt();
                  final dailyStarCoins = (room['daily_star_coins'] as num?)?.toInt() ?? 0;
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
                                    if (room['host_is_owner'] == true)
                                      ZoonlOfficialRoleBadge(label: 'PLATFORM OWNER', publicId: zoonlId),
                                    const SizedBox(height: 4),
                                    Text(
                                      zoonlId.isEmpty ? 'ZOONL ID unavailable' : 'ZOONL ID: $zoonlId',
                                      style: const TextStyle(color: Color(0xFF81758B), fontSize: 11, fontWeight: FontWeight.w600),
                                    ),
                                    if (dailyStar > 0) ...[
                                      const SizedBox(height: 4),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Image.network(
                                            Backend.client.storage.from('zoonl-live-cosmetics').getPublicUrl(_dailyStarBadgeFile(dailyStar)),
                                            width: 86,
                                            height: 34,
                                            fit: BoxFit.contain,
                                            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                          ),
                                          const SizedBox(width: 5),
                                          Flexible(
                                            child: Text('$dailyStar Star • $dailyStarCoins coins today',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(color: Color(0xFF8B6B2E), fontSize: 9, fontWeight: FontWeight.w800)),
                                          ),
                                        ],
                                      ),
                                    ],
                                    const SizedBox(height: 5),
                                    Text(
                                      'LIVE  •  ${room['viewer_count'] ?? 0} watching',
                                      style: const TextStyle(color: Color(0xFF9A5BC4), fontSize: 10, fontWeight: FontWeight.w800),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                 padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                                 decoration: BoxDecoration(
                                   color: const Color(0xFFFFE9EF),
                                   borderRadius: BorderRadius.circular(20),
                                   border: Border.all(color: const Color(0xFFF3A1B6)),
                                 ),
                                 child: const Row(
                                   mainAxisSize: MainAxisSize.min,
                                   children: [
                                     Icon(Icons.circle, color: Color(0xFFEF476F), size: 9),
                                     SizedBox(width: 5),
                                     Text('LIVE', style: TextStyle(color: Color(0xFFD52E58), fontSize: 11, fontWeight: FontWeight.w900)),
                                   ],
                                 ),
                               ),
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
