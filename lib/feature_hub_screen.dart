import 'package:flutter/material.dart';

import 'core/backend.dart';
import 'features/live_screen.dart';
import 'role_portals_screen.dart';
import 'settings_center_screen.dart';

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

  // 1-50 Talent / Gift Progression Tiers (every 5 levels a new colour and shape)
  static const List<Map<String, dynamic>> _talentTiers = [
    {'tier': 1, 'min': 1, 'max': 5, 'name': 'Rose Heart', 'shape': 'heart', 'pill': Color(0xFFC81E4E), 'gradA': Color(0xFFFB7185), 'gradB': Color(0xFFE11D48), 'rim': Color(0xFFFDE047)},
    {'tier': 2, 'min': 6, 'max': 10, 'name': 'Sky Diamond', 'shape': 'diamond', 'pill': Color(0xFF0369A1), 'gradA': Color(0xFF38BDF8), 'gradB': Color(0xFF0284C7), 'rim': Color(0xFFFDE047)},
    {'tier': 3, 'min': 11, 'max': 15, 'name': 'Emerald Diamond', 'shape': 'diamond', 'pill': Color(0xFF047857), 'gradA': Color(0xFF34D399), 'gradB': Color(0xFF059669), 'rim': Color(0xFFFDE047)},
    {'tier': 4, 'min': 16, 'max': 20, 'name': 'Crimson Crown', 'shape': 'crown', 'pill': Color(0xFFB91C1C), 'gradA': Color(0xFFF87171), 'gradB': Color(0xFFDC2626), 'rim': Color(0xFFFBBF24)},
    {'tier': 5, 'min': 21, 'max': 25, 'name': 'Violet Crown', 'shape': 'crown', 'pill': Color(0xFF6D28D9), 'gradA': Color(0xFFA78BFA), 'gradB': Color(0xFF7C3AED), 'rim': Color(0xFFFBBF24)},
    {'tier': 6, 'min': 26, 'max': 30, 'name': 'Amber Gold Crown', 'shape': 'crown', 'pill': Color(0xFFB45309), 'gradA': Color(0xFFFBBF24), 'gradB': Color(0xFFB45309), 'rim': Color(0xFFFEF08A)},
    {'tier': 7, 'min': 31, 'max': 35, 'name': 'Sapphire Crown', 'shape': 'crown', 'pill': Color(0xFF1D4ED8), 'gradA': Color(0xFF60A5FA), 'gradB': Color(0xFF1D4ED8), 'rim': Color(0xFFFDE047)},
    {'tier': 8, 'min': 36, 'max': 40, 'name': 'Ruby Crown', 'shape': 'crown', 'pill': Color(0xFF9F1239), 'gradA': Color(0xFFFB7185), 'gradB': Color(0xFF9F1239), 'rim': Color(0xFFFBBF24)},
    {'tier': 9, 'min': 41, 'max': 45, 'name': 'Obsidian Crown', 'shape': 'crown', 'pill': Color(0xFF334155), 'gradA': Color(0xFF94A3B8), 'gradB': Color(0xFF1E293B), 'rim': Color(0xFFE2E8F0)},
    {'tier': 10, 'min': 46, 'max': 50, 'name': 'Celestial Crown', 'shape': 'crown', 'pill': Color(0xFF5B21B6), 'gradA': Color(0xFFC084FC), 'gradB': Color(0xFF6D28D9), 'rim': Color(0xFFFEF08A)},
  ];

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
  List<Map<String, dynamic>> _talentLevels = [];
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

  Map<String, dynamic> _tierForTalentLevel(int level) {
    final clamped = level.clamp(1, 50);
    final index = ((clamped - 1) ~/ 5).clamp(0, _talentTiers.length - 1);
    return _talentTiers[index];
  }


  IconData _shapeIcon(String shape) {
    switch (shape.toLowerCase()) {
      case 'heart':
      case 'love':
        return Icons.favorite_rounded;
      case 'diamond':
        return Icons.diamond_rounded;
      case 'star':
        return Icons.star_rounded;
      case 'shield':
        return Icons.shield_rounded;
      case 'flame':
      case 'fire':
        return Icons.local_fire_department_rounded;
      case 'flower':
        return Icons.local_florist_rounded;
      case 'bolt':
        return Icons.bolt_rounded;
      case 'moon':
        return Icons.nightlight_round;
      case 'sun':
        return Icons.wb_sunny_rounded;
      default:
        return Icons.workspace_premium_rounded;
    }
  }

  int _requiredExpForTalentLevel(int level) {
    for (final row in _talentLevels) {
      final rowLevel = (row['level'] ?? row['talent_level'] ?? row['talentLevel']) as num?;
      if (rowLevel?.toInt() == level) {
        return ((row['required_exp'] ?? row['requiredExp'] ?? row['exp_required']) as num?)?.toInt() ?? 0;
      }
    }
    return 0;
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

      List<Map<String, dynamic>> userLevels = <Map<String, dynamic>>[];
      try {
        userLevels = _rows(await Backend.client
            .from('wealth_levels')
            .select()
            .order('level', ascending: true));
      } catch (_) {}

      List<Map<String, dynamic>> talentLevels = <Map<String, dynamic>>[];
      try {
        talentLevels = _rows(await Backend.client
            .from('talent_levels')
            .select()
            .order('level', ascending: true));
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
        _userLevels = userLevels;
        _talentLevels = talentLevels;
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

  String _userLevelBadgeUrl(int level) {
    const files = <String>[
      'badge_lv_1_10_sword_bronze.jpeg.png',
      'badge_lv_11_20_sword_gold.jpeg.png',
      'badge_lv_21_30_shield_sky.jpeg.png',
      'badge_lv_31_40_shield_emerald.jpeg.png',
      'badge_lv_41_50_halberd_crimson.jpeg.png',
      'badge_lv_51_60_wings_violet.jpeg.png',
      'badge_lv_61_70_scepter_amber.jpeg.png',
      'badge_lv_71_80_eagle_sapphire.jpeg.png',
      'badge_lv_81_90_dragon_obsidian.jpeg.png',
      'badge_lv_91_100_phoenix_prism.jpeg.png',
    ];
    final band = ((level.clamp(1, 100) - 1) ~/ 10).clamp(0, 9).toInt();
    return Backend.client.storage.from('zoonl-live-cosmetics')
        .getPublicUrl('User level/${files[band]}');
  }

  String _formatUserLevelValue(int value) {
    final digits = value.toString();
    final out = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
      out.write(digits[i]);
    }
    return out.toString();
  }

  List<Color> _wealthGradient(Map<String, dynamic> row) {
    final matches = RegExp(r'#[0-9A-Fa-f]{6}').allMatches((row['badge_gradient'] ?? '').toString());
    final colors = matches.map((m) => Color(int.parse(m.group(0)!.substring(1), radix: 16) | 0xFF000000)).toList();
    if (colors.isEmpty) return const [Color(0xFF78350F), Color(0xFFB45309)];
    return colors.length > 3 ? colors.take(3).toList() : colors;
  }

  Color _wealthBorder(Map<String, dynamic> row) {
    final match = RegExp(r'#[0-9A-Fa-f]{6}').firstMatch((row['badge_border'] ?? '').toString());
    return match == null ? const Color(0xFFD97706) : Color(int.parse(match.group(0)!.substring(1), radix: 16) | 0xFF000000);
  }

  Map<String, dynamic> _wealthRow(int level) => _userLevels.firstWhere(
    (row) => (row['level'] as num?)?.toInt() == level,
    orElse: () => <String, dynamic>{},
  );

  Widget _userLevelCard({required int userLevel}) {
    final safeLvl = userLevel.clamp(1, 100);
    final row = _wealthRow(safeLvl);
    final border = _wealthBorder(row);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: _wealthGradient(row)),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border, width: 1.4),
        boxShadow: [BoxShadow(color: border.withOpacity(.35), blurRadius: 13)],
      ),
      child: Row(children: [
        Image.network(
          _userLevelBadgeUrl(safeLvl),
          width: 62, height: 62, fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) => Icon(Icons.workspace_premium_rounded, color: border, size: 40),
        ),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('USER LEVEL $safeLvl',
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900)),
          const SizedBox(height: 3),
          Text((row['title'] ?? row['tier_name'] ?? 'ZOONL Wealth Level').toString(),
            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
          const SizedBox(height: 3),
          Text((row['unlocked_perk'] ?? '').toString(),
            maxLines: 2, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w600)),
        ])),
      ]),
    );
  }

  Widget _userLevelLadder({required int userLevel}) {
    final rows = List<Map<String, dynamic>>.from(_userLevels)
      ..sort((a, b) => ((a['level'] as num?)?.toInt() ?? 0)
          .compareTo((b['level'] as num?)?.toInt() ?? 0));
    if (rows.isEmpty) {
      return _panelCard(
        child: const Text('No user level records are available from Supabase yet.',
          style: TextStyle(color: _muted, fontSize: 12)),
      );
    }
    return Column(children: List.generate(10, (groupIndex) {
      final firstLevel = groupIndex * 10 + 1;
      final lastLevel = firstLevel + 9;
      final groupRows = rows.where((row) {
        final value = (row['level'] as num?)?.toInt() ?? 0;
        return value >= firstLevel && value <= lastLevel;
      }).toList();
      if (groupRows.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: _panelCard(
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('LEVEL $firstLevel–$lastLevel',
              style: const TextStyle(color: Color(0xFF40345F), fontSize: 11, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: groupRows.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 5,
                mainAxisSpacing: 7,
                crossAxisSpacing: 5,
                childAspectRatio: .82,
              ),
              itemBuilder: (context, index) {
                final row = groupRows[index];
                final level = (row['level'] as num?)?.toInt() ?? firstLevel + index;
                final requiredExp = (row['required_exp'] as num?)?.toInt() ?? 0;
                final current = level == userLevel;
                return Container(
                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: _wealthGradient(row)),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _wealthBorder(row), width: current ? 2 : 1),
                    boxShadow: [BoxShadow(color: _wealthBorder(row).withOpacity(current ? .4 : .18), blurRadius: current ? 10 : 5)],
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Expanded(child: Image.network(
                      _userLevelBadgeUrl(level),
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.high,
                      errorBuilder: (_, __, ___) => const Icon(Icons.workspace_premium_rounded, color: Color(0xFF8A72B5), size: 25),
                    )),
                    Text('$level', style: TextStyle(
                      color: Colors.white,
                      shadows: const [Shadow(color: Colors.black54, blurRadius: 2)],
                      fontSize: 10, fontWeight: FontWeight.w900)),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('C ${_formatUserLevelValue(requiredExp)}',
                        style: const TextStyle(color: Color(0xFF766A83), fontSize: 8, fontWeight: FontWeight.w800)),
                    ),
                  ]),
                );
              },
            ),
            const SizedBox(height: 5),
            const Text('Badge artwork, colors and progression thresholds are read from Supabase.',
              style: TextStyle(color: Color(0xFF766A83), fontSize: 8, fontWeight: FontWeight.w600)),
          ]),
        ),
      );
    }));
  }

  Widget _talentProgressionSection({
    required int talentLevel,
    required int talentExp,
    required int giftSendExp,
  }) {
    final currentTier = _tierForTalentLevel(talentLevel);
    final currentFloor = _requiredExpForTalentLevel(talentLevel);
    final nextLvl = talentLevel < 50 ? talentLevel + 1 : 50;
    final nextTarget = _requiredExpForTalentLevel(nextLvl);

    double progress = 1.0;
    if (talentLevel < 50 && nextTarget > currentFloor) {
      progress = ((talentExp - currentFloor) / (nextTarget - currentFloor))
          .clamp(0.0, 1.0)
          .toDouble();
    }

    return _panelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: currentTier['pill'] as Color,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_shapeIcon(currentTier['shape'] as String), color: Colors.white, size: 15),
                    const SizedBox(width: 5),
                    Text(
                      'Lv.$talentLevel • ${currentTier['name']}',
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                'EXP: $talentExp',
                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Sent EXP: $giftSendExp  •  Next Lv.$nextLvl: $nextTarget EXP',
            style: const TextStyle(color: _muted, fontSize: 10),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              backgroundColor: _panelRaised,
              valueColor: AlwaysStoppedAnimation<Color>(currentTier['pill'] as Color),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 92,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: 50,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, idx) {
                final lvl = idx + 1;
                final t = _tierForTalentLevel(lvl);
                final req = _requiredExpForTalentLevel(lvl);
                final unlocked = talentExp >= req;

                return Container(
                  width: 86,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _panelRaised,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: lvl == talentLevel
                          ? (t['pill'] as Color)
                          : const Color(0xFF354653),
                      width: lvl == talentLevel ? 1.8 : 1.0,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: t['pill'] as Color,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(_shapeIcon(t['shape'] as String), color: Colors.white, size: 11),
                            const SizedBox(width: 3),
                            Text(
                              'Lv.$lvl',
                              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        unlocked ? 'Unlocked' : 'Locked',
                        style: TextStyle(
                          color: unlocked ? _teal : _muted,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Exp:$req',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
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
                  const Expanded(
                    child: Text(
                      'LIVE NOW',
                      style: TextStyle(
                        color: Color(0xFF57347E),
                        fontSize: 23,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh live users',
                    onPressed: _loading ? null : _loadDashboard,
                    icon: const Icon(Icons.refresh_rounded, color: Color(0xFF7650B5)),
                  ),
                ],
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
