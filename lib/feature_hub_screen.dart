import 'package:flutter/material.dart';

import 'core/backend.dart';
import 'features/live_screen.dart';
import 'role_portals_screen.dart';
import 'settings_center_screen.dart';
import 'receiver_round_level_screen.dart';
import 'user_level_design_screen.dart';

class FeatureHubScreen extends StatefulWidget {
  const FeatureHubScreen({super.key});

  @override
  State<FeatureHubScreen> createState() => _FeatureHubScreenState();
}

class _FeatureHubScreenState extends State<FeatureHubScreen> {
  static const Color _bg = Color(0xFF080D14);
  static const Color _panel = Color(0xFF17232E);
  static const Color _panelRaised = Color(0xFF1D2B37);
  static const Color _gold = Color(0xFFD6B46A);
  static const Color _teal = Color(0xFF4BC2B0);
  static const Color _muted = Color(0xFFAAB5BE);

  // Receiver Round tier colours and ranges are loaded from Supabase.
  List<Map<String, dynamic>> _talentTiers = <Map<String, dynamic>>[];

  // 1-100 User Level colours (colour changes every 5 levels)
  static const List<Color> _userLevelColors = [
    Color(0xFFD6B46A),
    Color(0xFF4BC2B0),
    Color(0xFF38BDF8),
    Color(0xFFA78BFA),
    Color(0xFFFB7185),
    Color(0xFFFBBF24),
    Color(0xFF34D399),
    Color(0xFFF97316),
    Color(0xFF60A5FA),
    Color(0xFFE879F9),
  ];

  bool _loading = true;
  bool _canHost = false;
  bool _canSeeAgencyPortal = false;
  bool _canSeeAdminPortal = false;
  int _registrationCount = 0;
  String? _officialAdminId;
  String? _officialAdminRole;
  String? _error;
  String? _optionalNote;
  Map<String, dynamic> _profile = {};
  List<Map<String, dynamic>> _rooms = [];
  List<Map<String, dynamic>> _gifts = [];

  List<Map<String, dynamic>> _userLevels = [];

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

  Color _colorFromHex(dynamic raw, Color fallback) {
    final value = raw?.toString().trim() ?? '';
    if (!value.startsWith('#') || value.length != 7) return fallback;
    try {
      return Color(0xFF000000 | int.parse(value.substring(1), radix: 16));
    } catch (_) {
      return fallback;
    }
  }

  Map<String, dynamic> _tierForTalentLevel(int level) {
    final clamped = level.clamp(1, 50);
    for (final row in _talentTiers) {
      final min = (row['min_level'] as num?)?.toInt() ?? 1;
      final max = (row['max_level'] as num?)?.toInt() ?? 5;
      if (clamped >= min && clamped <= max) {
        return <String, dynamic>{
          'tier': row['tier'],
          'min': min,
          'max': max,
          'name': row['name'] ?? 'Round Badge',
          'shape': row['shape'] ?? 'crown',
          'pill': _colorFromHex(row['pill_color'], _gold),
          'gradA': _colorFromHex(row['gradient_from'], _gold),
          'gradB': _colorFromHex(row['gradient_to'], _gold),
          'rim': _colorFromHex(row['rim_color'], _gold),
        };
      }
    }
    return <String, dynamic>{
      'tier': 1,
      'min': 1,
      'max': 5,
      'name': 'Rose Heart',
      'shape': 'heart',
      'pill': const Color(0xFFC81E4E),
      'gradA': const Color(0xFFFB7185),
      'gradB': const Color(0xFFE11D48),
      'rim': const Color(0xFFFDE047),
    };
  }

  Color _colorForUserLevel(int level) {
    final clamped = level.clamp(1, 100);
    final idx = ((clamped - 1) ~/ 5) % _userLevelColors.length;
    return _userLevelColors[idx];
  }

  IconData _shapeIcon(String shape) {
    if (shape == 'heart') return Icons.favorite;
    if (shape == 'diamond') return Icons.diamond;
    return Icons.workspace_premium;
  }

  Map<String, dynamic>? _userLevelRow(int level) {
    final clamped = level.clamp(1, 100);
    for (final row in _userLevels) {
      final lvl = (row['level'] as num?)?.toInt() ?? 0;
      if (lvl == clamped) return row;
    }
    return null;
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
      if (userId == null) {
        throw StateError('Login required.');
      }

      // ---- Core data: if this fails the dashboard cannot work ----
      final profile = await Backend.client
          .from('profiles')
          .select('username, display_name, avatar_url, user_level, is_verified')
          .eq('id', userId)
          .maybeSingle();

      final owner = await Backend.isZoonlOwner();

      // Agency portal entry requires an active server-side agency assignment.
      var canSeeAgencyPortal = false;
      if (!owner) {
        try {
          final access = await Backend.client
              .from('owner_agency_access')
              .select('id')
              .eq('agency_owner_id', userId)
              .eq('is_active', true)
              .limit(1);
          canSeeAgencyPortal = access is List && access.isNotEmpty;
        } catch (_) {}
        if (!canSeeAgencyPortal) {
          try {
            final memberships = await Backend.client
                .from('agency_members')
                .select('id')
                .eq('user_id', userId)
                .eq('member_status', 'active')
                .limit(1);
            canSeeAgencyPortal = memberships is List && memberships.isNotEmpty;
          } catch (_) {}
        }
      }
      var registrationCount = 0;
      if (owner) {
        try {
          final stats = await Backend.client.rpc('zoonl_country_registration_stats');
          if (stats is List) {
            for (final row in stats) {
              final item = _map(row);
              registrationCount += (item['user_count'] as num?)?.toInt() ?? 0;
            }
          }
        } catch (_) {
          // Registration totals are owner-only optional dashboard data.
        }
      }
      var canSeeAdminPortal = owner;
      String? officialAdminId;
      String? officialAdminRole;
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
            }
          } catch (_) {}
        }
      }
      try {
        final adminRows = await Backend.client
            .from('admin_roles')
            .select('admin_role, official_admin_id')
            .eq('user_id', userId)
            .eq('is_active', true)
            .order('created_at', ascending: false)
            .limit(1);
        if (adminRows is List && adminRows.isNotEmpty) {
          final adminRow = _map(adminRows.first);
          officialAdminRole = adminRow['admin_role']?.toString();
          officialAdminId = adminRow['official_admin_id']?.toString();
        }
      } catch (_) {}

      final roomsRaw = await Backend.client
          .from('live_rooms')
          .select('id, owner_id, room_name, room_type, viewer_count, is_private, is_locked')
          .eq('is_live', true)
          .eq('is_private', false)
          .eq('is_locked', false)
          .order('created_at', ascending: false)
          .limit(30);

      final giftsRaw = await Backend.client
          .from('gifts')
          .select('id, gift_name, coin_price')
          .eq('is_active', true)
          .order('coin_price', ascending: true)
          .limit(8);

      // ---- Optional data: a failure here must not blank the dashboard ----
      final notes = <String>[];

      Map<String, dynamic> extra = <String, dynamic>{};
      try {
        final e = await Backend.client
            .from('profiles')
            .select('talent_exp, talent_level')
            .eq('id', userId)
            .maybeSingle();
        extra = _map(e);
      } catch (_) {
        notes.add('talent columns');
      }

      String zoonlId = '';
      try {
        final z = await Backend.client
            .from('user_public_profiles')
            .select('zoonl_id')
            .eq('user_id', userId)
            .maybeSingle();
        zoonlId = (z?['zoonl_id'] ?? '').toString();
      } catch (_) {}

      List<Map<String, dynamic>> talentTiers = <Map<String, dynamic>>[];
      try {
        final tiersRaw = await Backend.client
            .from('talent_tiers')
            .select('tier, min_level, max_level, name, shape, pill_color, gradient_from, gradient_to, rim_color')
            .order('tier', ascending: true);
        talentTiers = _rows(tiersRaw);
        if (talentTiers.length != 10) notes.add('talent_tiers');
      } catch (_) {
        notes.add('talent_tiers');
      }

      List<Map<String, dynamic>> userLevels = <Map<String, dynamic>>[];
      try {
        final userLvlRaw = await Backend.client
            .from('wealth_levels')
            .select()
            .order('level', ascending: true);
        userLevels = _rows(userLvlRaw);
      } catch (_) {
        notes.add('wealth_levels');
      }

      if (!mounted) return;
      setState(() {
        _profile = {
          ..._map(profile),
          ...extra,
          'zoonl_id': zoonlId,
        };
        _canHost = owner || profile?['is_verified'] == true;
        _canSeeAgencyPortal = canSeeAgencyPortal;
        _canSeeAdminPortal = canSeeAdminPortal;
        _registrationCount = registrationCount;
        _officialAdminId = officialAdminId;
        _officialAdminRole = officialAdminRole;
        _rooms = _rows(roomsRaw);
        _gifts = _rows(giftsRaw);
        _talentTiers = talentTiers;
        _userLevels = userLevels;
        _optionalNote = notes.isEmpty
            ? null
            : 'Some level data is not available yet: ${notes.join(', ')}';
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

  // Gifts are sent only inside a live room, through the server function
  // send_live_gift. The home page never changes coins or EXP by itself.
  void _giftInfo(Map<String, dynamic> gift) {
    _notice(
      '${gift['gift_name']} (${gift['coin_price']} Coins): '
      'gift भेजने के लिए किसी live room में जाइए।',
    );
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
          userId: _publicId(),
          roomType: roomType,
        ),
      ),
    );
    _loadDashboard();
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

  // The public ZOONL ID: prefer the protected zoonl_id, fall back to username.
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

  Widget _avatarWithTalentFrame({
    required String? avatarUrl,
    required int talentLevel,
  }) {
    final tier = _tierForTalentLevel(talentLevel);
    final Color pillColor = tier['pill'] as Color;
    final Color gradA = tier['gradA'] as Color;
    final Color gradB = tier['gradB'] as Color;
    final Color rimColor = tier['rim'] as Color;
    final String shape = tier['shape'] as String;

    return SizedBox(
      width: 74,
      height: 74,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: [gradA, gradB]),
              border: Border.all(color: rimColor, width: 2.2),
              boxShadow: [
                BoxShadow(
                  color: pillColor.withValues(alpha: 0.45),
                  blurRadius: 12,
                  spreadRadius: 1,
                ),
              ],
            ),
          ),
          CircleAvatar(
            radius: 28,
            backgroundColor: _panelRaised,
            backgroundImage: (avatarUrl != null && avatarUrl.isNotEmpty)
                ? NetworkImage(avatarUrl)
                : null,
            child: (avatarUrl == null || avatarUrl.isEmpty)
                ? const Icon(Icons.person, color: Colors.white, size: 28)
                : null,
          ),
          Positioned(
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: pillColor,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white, width: 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_shapeIcon(shape), color: Colors.white, size: 11),
                  const SizedBox(width: 3),
                  Text(
                    'Lv.$talentLevel',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _roundLevelCard({
    required int roundLevel,
    required int roundExp,
  }) {
    final tier = _tierForTalentLevel(roundLevel);
    final badgeColor = tier['pill'] as Color;
    return _panelCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          await Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => const ReceiverRoundLevelScreen(),
            ),
          );
          if (mounted) await _loadDashboard();
        },
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [tier['gradA'] as Color, tier['gradB'] as Color],
                ),
                border: Border.all(color: tier['rim'] as Color, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: badgeColor.withValues(alpha: .38),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Icon(
                _shapeIcon(tier['shape'] as String),
                color: Colors.white,
                size: 25,
                shadows: const [
                  Shadow(color: Color(0x88000000), blurRadius: 4, offset: Offset(1, 2)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'RECEIVER ROUND LEVEL',
                    style: TextStyle(
                      color: _muted,
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: .8,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Round Lv.$roundLevel  •  ${tier['name']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: badgeColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Received Gift EXP: $roundExp  •  Levels 1–50',
                    style: const TextStyle(color: _muted, fontSize: 10),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: _teal, size: 24),
          ],
        ),
      ),
    );
  }

  void _openUserLevelDesign() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const UserLevelDesignScreen(),
      ),
    );
  }

  String _userLevelBadgeUrl(int level) {
    final groupStart = (((level.clamp(1, 100) - 1) ~/ 10) * 10) + 1;
    const files = <int, String>{
      1: 'badge_lv_1_10_sword_bronze.jpeg.png',
      11: 'badge_lv_11_20_sword_gold.jpeg.png',
      21: 'badge_lv_21_30_shield_sky.jpeg.png',
      31: 'badge_lv_31_40_shield_emerald.jpeg.png',
      41: 'badge_lv_41_50_halberd_crimson.jpeg.png',
      51: 'badge_lv_51_60_wings_violet.jpeg.png',
      61: 'badge_lv_61_70_scepter_amber.jpeg.png',
      71: 'badge_lv_71_80_eagle_sapphire.jpeg.png',
      81: 'badge_lv_81_90_dragon_obsidian.jpeg.png',
      91: 'badge_lv_91_100_phoenix_prism.jpeg.png',
    };
    final file = files[groupStart];
    if (file == null) return '';
    return 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/User%20level/$file';
  }

  List<Color> _userLevelGradientColors(dynamic raw, Color fallback) {
    final matches = RegExp(r'#[0-9a-fA-F]{6}').allMatches(raw?.toString() ?? '');
    final colors = matches
        .map((match) => _colorFromHex(match.group(0), fallback))
        .toList();
    if (colors.length >= 3) return [colors.first, colors[1], colors.last];
    if (colors.length == 2) return colors;
    return [fallback.withValues(alpha: .9), fallback.withValues(alpha: .35)];
  }

  Widget _userLevelCard({required int userLevel}) {
    final safeLvl = userLevel.clamp(1, 100);
    final dbRow = _userLevelRow(safeLvl);
    final badgeColor = _colorFromHex(dbRow?['badge_border'], _colorForUserLevel(safeLvl));
    final badgeColors = _userLevelGradientColors(dbRow?['badge_gradient'], badgeColor);
    final badgeUrl = _userLevelBadgeUrl(safeLvl);
    final title = dbRow == null
        ? 'Supabase User Level 1–100'
        : (dbRow['title'] ?? dbRow['tier_name'] ?? 'Supabase User Level 1–100').toString();

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: _openUserLevelDesign,
        child: _panelCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 58,
                height: 58,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: badgeColors,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: badgeColor, width: 1.4),
                  boxShadow: [
                    BoxShadow(
                      color: badgeColor.withValues(alpha: .35),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: badgeUrl.isEmpty
                      ? const Icon(Icons.broken_image_outlined, color: Colors.white)
                      : Image.network(
                          badgeUrl,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.broken_image_outlined,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 3),
                    const Text('Open 3D level badges and live chat design',
                      style: TextStyle(color: _muted, fontSize: 10)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: _teal, size: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _userLevelLadder({required int userLevel}) {
    return _panelCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _openUserLevelDesign,
        child: const Row(
          children: [
            Icon(Icons.auto_awesome_rounded, color: _gold, size: 25),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('OPEN USER LEVEL GALLERY',
                    style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
                  SizedBox(height: 3),
                  Text('100 Supabase levels • 3D badge styling • chat ribbon preview',
                    style: TextStyle(color: _muted, fontSize: 9)),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios_rounded, color: _teal, size: 16),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = (_profile['display_name'] ?? 'ZOONL Member').toString();
    final publicId = _publicId();
    final avatarUrl = _profile['avatar_url']?.toString();
    final userLevel = (_profile['user_level'] as num?)?.toInt() ?? 1;
    final talentExp = (_profile['talent_exp'] as num?)?.toInt() ?? 0;
    final talentLevel = (_profile['talent_level'] as num?)?.toInt() ?? 1;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        color: _gold,
        backgroundColor: _panel,
        onRefresh: _loadDashboard,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 30),
          children: [
            _panelCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.diamond_outlined, color: _gold, size: 27),
                      const SizedBox(width: 9),
                      const Expanded(
                        child: Text(
                          'ZOONL LIVE',
                          style: TextStyle(
                            color: _gold,
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.4,
                          ),
                        ),
                      ),
                      if (_canSeeAdminPortal)
                        IconButton(
                          tooltip: 'Owner / Admin Portal',
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const RolePortalGateScreen(),
                            ),
                          ),
                          icon: const Icon(
                            Icons.admin_panel_settings_rounded,
                            color: _gold,
                          ),
                        ),
                      IconButton(
                        onPressed: _loading ? null : _loadDashboard,
                        icon: const Icon(Icons.refresh_rounded, color: _teal),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _avatarWithTalentFrame(
                        avatarUrl: avatarUrl,
                        talentLevel: talentLevel,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Welcome, $name',
                              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
                            ),
                            if (_officialAdminId != null && _officialAdminId!.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: _gold.withOpacity(.14),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: _gold.withOpacity(.65)),
                                ),
                                child: Text(
                                  '${_officialAdminRole == 'super_admin' ? 'SUPER ADMIN' : 'OFFICIAL ADMIN'}  •  $_officialAdminId',
                                  style: const TextStyle(color: _gold, fontSize: 9, fontWeight: FontWeight.w900),
                                ),
                              ),
                            ],
                            const SizedBox(height: 4),
                            Text(
                              'User ID: ${publicId.isEmpty ? 'Not assigned' : publicId}  •  User Lv.$userLevel  •  Round Lv.$talentLevel',
                              style: const TextStyle(color: _muted, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_canSeeAdminPortal) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: _panelRaised,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _gold.withValues(alpha: .55)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.groups_rounded, color: _gold, size: 22),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'TOTAL REGISTERED USERS',
                              style: TextStyle(color: _muted, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: .7),
                            ),
                          ),
                          Text(
                            _registrationCount.toString(),
                            style: const TextStyle(color: _gold, fontSize: 20, fontWeight: FontWeight.w900),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 15),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _canHost ? () => _startLive(roomType: 'video') : null,
                          icon: const Icon(Icons.videocam_rounded),
                          label: const Text('VIDEO LIVE'),
                          style: FilledButton.styleFrom(backgroundColor: _teal, foregroundColor: const Color(0xFF071713)),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _canHost ? () => _startLive(roomType: 'audio') : null,
                          icon: const Icon(Icons.mic_rounded),
                          label: const Text('AUDIO LIVE'),
                        ),
                      ),
                    ],
                  ),
                  if (!_canHost)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Live publishing unlocks after Host approval. Owner accounts can broadcast.',
                        style: TextStyle(color: _muted, fontSize: 10),
                      ),
                    ),
                ],
              ),
            ),
            if (_optionalNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  _optionalNote!,
                  style: const TextStyle(color: _muted, fontSize: 10),
                ),
              ),
            _sectionTitle('User Level (1–100)'),
            _userLevelCard(userLevel: userLevel),
            if (_userLevels.isNotEmpty)
              _userLevelLadder(userLevel: userLevel)
            else
              _panelCard(
                child: const Text(
                  'Supabase wealth_levels data is unavailable.',
                  style: TextStyle(color: _muted, fontSize: 11),
                ),
              ),
            _sectionTitle('Receiver Round Level (1–50)'),
            _roundLevelCard(
              roundLevel: talentLevel,
              roundExp: talentExp,
            ),
            _sectionTitle('Live Now', trailing: 'REFRESH', onTap: _loadDashboard),
            if (_loading)
              const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: _gold)))
            else if (_error != null)
              _panelCard(
                child: Text('Dashboard data could not load: $_error', style: const TextStyle(color: Colors.orangeAccent, fontSize: 12)),
              )
            else if (_rooms.isEmpty)
              _panelCard(
                child: const Row(
                  children: [
                    Icon(Icons.live_tv_outlined, color: _muted, size: 28),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'No public rooms are live right now. Approved Hosts can start a broadcast from this page.',
                        style: TextStyle(color: _muted, fontSize: 12, height: 1.4),
                      ),
                    ),
                  ],
                ),
              )
            else
              ..._rooms.map((room) {
                final audio = (room['room_type'] ?? '').toString().toLowerCase() == 'audio';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: _panelCard(
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: _panelRaised,
                        child: Icon(audio ? Icons.graphic_eq : Icons.videocam_rounded, color: _gold),
                      ),
                      title: Text((room['room_name'] ?? 'ZOONL LIVE Room').toString(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      subtitle: Text('${audio ? 'Audio' : 'Video'}  •  ${room['viewer_count'] ?? 0} viewers', style: const TextStyle(color: _muted, fontSize: 11)),
                      trailing: const Icon(Icons.play_circle_fill_rounded, color: _teal, size: 30),
                      onTap: () => _joinRoom(room),
                    ),
                  ),
                );
              }),
            _sectionTitle('Gift Collection'),
            if (_gifts.isEmpty && !_loading)
              _panelCard(child: const Text('Gift catalog is empty or unavailable.', style: TextStyle(color: _muted, fontSize: 12)))
            else
              _panelCard(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _gifts.map((gift) {
                    return ActionChip(
                      backgroundColor: _panelRaised,
                      side: const BorderSide(color: Color(0xFF354653)),
                      onPressed: () => _giftInfo(gift),
                      label: Text(
                        '${gift['gift_name']}  •  ${gift['coin_price']} Coins',
                        style: const TextStyle(color: _gold, fontSize: 10),
                      ),
                    );
                  }).toList(),
                ),
              ),
            if (_canSeeAgencyPortal || _canSeeAdminPortal) ...[
              _sectionTitle('Official Portals'),
              Row(
                children: [
                  if (_canSeeAgencyPortal)
                    Expanded(
                      child: _portalButton(
                        icon: Icons.business_center_rounded,
                        title: 'AGENCY',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const AgencyPortalScreen(),
                          ),
                        ),
                      ),
                    ),
                  if (_canSeeAgencyPortal && _canSeeAdminPortal)
                    const SizedBox(width: 9),
                  if (_canSeeAdminPortal)
                    Expanded(
                      child: _portalButton(
                        icon: Icons.admin_panel_settings_rounded,
                        title: 'OWNER / ADMIN',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const RolePortalGateScreen(),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 9),
            ],
            _portalButton(
              icon: Icons.settings_rounded,
              title: 'SETTINGS CENTER',
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsCenterScreen())),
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
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 15),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: const Color(0xFF354653)),
          ),
          child: Row(
            children: [
              Icon(icon, color: _gold, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800))),
              const Icon(Icons.chevron_right_rounded, color: _teal, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}
