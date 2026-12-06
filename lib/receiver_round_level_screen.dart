import 'package:flutter/material.dart';

import 'core/backend.dart';

class ReceiverRoundLevelScreen extends StatefulWidget {
  const ReceiverRoundLevelScreen({super.key});

  @override
  State<ReceiverRoundLevelScreen> createState() =>
      _ReceiverRoundLevelScreenState();
}

class _ReceiverRoundLevelScreenState extends State<ReceiverRoundLevelScreen> {
  static const Color _ink = Color(0xFF0F141B);
  static const Color _crimson = Color(0xFFC92B42);
  static const Color _deepCrimson = Color(0xFF9E1B31);
  static const Color _muted = Color(0xFF77717A);

  bool _loading = true;
  String? _error;
  int _roundExp = 0;
  int _roundLevel = 1;
  String _filter = 'All';
  List<Map<String, dynamic>> _levels = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _tiers = <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, value) => MapEntry(key.toString(), value));
    }
    return <String, dynamic>{};
  }

  List<Map<String, dynamic>> _rows(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value.map(_map).toList();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final userId = Backend.currentUserId;
      if (userId == null) throw StateError('Login required.');

      final profile = await Backend.client
          .from('profiles')
          .select('talent_exp, talent_level')
          .eq('id', userId)
          .maybeSingle();

      final levelsRaw = await Backend.client
          .from('talent_levels')
          .select('level, tier, required_exp, required_coins')
          .order('level', ascending: true);

      final tiersRaw = await Backend.client
          .from('talent_tiers')
          .select(
            'tier, min_level, max_level, name, shape, pill_color, '
            'gradient_from, gradient_to, rim_color',
          )
          .order('tier', ascending: true);

      final levels = _rows(levelsRaw);
      final tiers = _rows(tiersRaw);
      if (levels.length != 50) {
        throw StateError(
          'Supabase talent_levels must contain exactly 50 levels; found ${levels.length}.',
        );
      }
      if (tiers.length != 10) {
        throw StateError(
          'Supabase talent_tiers must contain exactly 10 tiers; found ${tiers.length}.',
        );
      }

      if (!mounted) return;
      setState(() {
        _roundExp = (profile?['talent_exp'] as num?)?.toInt() ?? 0;
        _roundLevel = (profile?['talent_level'] as num?)?.toInt() ?? 1;
        _levels = levels;
        _tiers = tiers;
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

  Color _hexColor(dynamic raw, {Color fallback = Colors.white}) {
    final value = raw?.toString().trim() ?? '';
    if (!value.startsWith('#') || (value.length != 7 && value.length != 9)) {
      return fallback;
    }
    try {
      final parsed = int.parse(value.substring(1), radix: 16);
      return Color(value.length == 9 ? parsed : 0xFF000000 | parsed);
    } catch (_) {
      return fallback;
    }
  }

  Map<String, dynamic> _tierForLevel(int level) {
    for (final tier in _tiers) {
      final min = (tier['min_level'] as num?)?.toInt() ?? 1;
      final max = (tier['max_level'] as num?)?.toInt() ?? 5;
      if (level >= min && level <= max) return tier;
    }
    return _tiers.isEmpty ? <String, dynamic>{} : _tiers.first;
  }

  IconData _shapeIcon(String shape) {
    switch (shape) {
      case 'heart':
        return Icons.favorite_rounded;
      case 'diamond':
        return Icons.diamond_rounded;
      default:
        return Icons.workspace_premium_rounded;
    }
  }

  String _tierName(Map<String, dynamic> tier) =>
      (tier['name'] ?? 'Round Badge').toString();

  int _requiredExp(Map<String, dynamic> row) =>
      (row['required_exp'] as num?)?.toInt() ?? 0;

  int _requiredCoins(Map<String, dynamic> row) =>
      (row['required_coins'] as num?)?.toInt() ?? 0;

  List<Map<String, dynamic>> get _visibleLevels {
    final rows = _levels.where((row) {
      final level = (row['level'] as num?)?.toInt() ?? 0;
      if (_filter == 'Lv 1–20') return level >= 1 && level <= 20;
      if (_filter == 'Lv 21–50') return level >= 21 && level <= 50;
      if (_filter == 'All') return true;
      return _tierName(_tierForLevel(level)) == _filter;
    }).toList();
    rows.sort((a, b) =>
        ((a['level'] as num?)?.toInt() ?? 0).compareTo(
          (b['level'] as num?)?.toInt() ?? 0,
        ));
    return rows;
  }

  Widget _badge(Map<String, dynamic> tier, {double size = 58}) {
    final from = _hexColor(tier['gradient_from'], fallback: _crimson);
    final to = _hexColor(tier['gradient_to'], fallback: _deepCrimson);
    final rim = _hexColor(tier['rim_color'], fallback: const Color(0xFFFFD76A));
    final icon = _shapeIcon((tier['shape'] ?? 'crown').toString());

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [from, to, to.withValues(alpha: .94)],
        ),
        border: Border.all(color: rim, width: 2.5),
        boxShadow: [
          BoxShadow(
            color: to.withValues(alpha: .42),
            blurRadius: 13,
            spreadRadius: 1,
            offset: const Offset(0, 5),
          ),
          const BoxShadow(
            color: Color(0x88FFFFFF),
            blurRadius: 3,
            offset: Offset(-2, -2),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: size * .12,
            left: size * .18,
            child: Container(
              width: size * .35,
              height: size * .13,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .34),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          Icon(
            icon,
            size: size * .54,
            color: Colors.white,
            shadows: const [
              Shadow(color: Color(0x99000000), blurRadius: 5, offset: Offset(1, 3)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _hero() {
    return SizedBox(
      height: 178,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFFFFB65C),
                    Color(0xFFF36B4D),
                    Color(0xFFC92B42),
                    Color(0xFF9E1B31),
                  ],
                ),
              ),
            ),
            CustomPaint(painter: _SunsetPainter()),
            Positioned(
              left: 20,
              right: 20,
              bottom: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'RECEIVER ROUND',
                    style: TextStyle(
                      color: Color(0xFFFFE7D5),
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'TALENT LEVEL',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      height: 1,
                      fontWeight: FontWeight.w900,
                      letterSpacing: .6,
                      shadows: [
                        Shadow(color: Color(0x77000000), blurRadius: 10, offset: Offset(0, 3)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '1–50  •  ${_tierName(_tierForLevel(_roundLevel))}',
                    style: const TextStyle(
                      color: Color(0xFFFFF0E9),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              top: 18,
              right: 24,
              child: _badge(_tierForLevel(_roundLevel), size: 74),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(String label) {
    final selected = _filter == label;
    final tier = _tiers.firstWhere(
      (row) => _tierName(row) == label,
      orElse: () => <String, dynamic>{},
    );
    final color = tier.isEmpty
        ? _crimson
        : _hexColor(tier['pill_color'], fallback: _crimson);

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => setState(() => _filter = label),
        selectedColor: color,
        backgroundColor: Colors.white,
        side: BorderSide(color: selected ? color : const Color(0xFFE9CDD2)),
        labelStyle: TextStyle(
          color: selected ? Colors.white : _ink,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      ),
    );
  }

  Widget _levelCard(Map<String, dynamic> row) {
    final level = (row['level'] as num?)?.toInt() ?? 1;
    final tier = _tierForLevel(level);
    final pill = _hexColor(tier['pill_color'], fallback: _crimson);
    final unlocked = _roundExp >= _requiredExp(row);
    final current = level == _roundLevel;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBFC),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: current ? pill : const Color(0xFFF0D9DE),
          width: current ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6B1B2C).withValues(alpha: current ? .17 : .07),
            blurRadius: current ? 13 : 7,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(7, 9, 7, 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: pill,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(color: pill.withValues(alpha: .3), blurRadius: 5, offset: const Offset(0, 2)),
                    ],
                  ),
                  child: Text(
                    'LEVEL $level',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: .4,
                    ),
                  ),
                ),
              ],
            ),
            _badge(tier, size: 52),
            Text(
              _tierName(tier),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF30232A),
                fontSize: 10,
                height: 1.1,
                fontWeight: FontWeight.w900,
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              decoration: BoxDecoration(
                color: pill.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'EXP  ' + _requiredExp(row).toString(),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: pill, fontSize: 8, fontWeight: FontWeight.w900),
              ),
            ),
            Text(
              'Coins  ' + _requiredCoins(row).toString(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: _muted, fontSize: 8, fontWeight: FontWeight.w700),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                color: current
                    ? const Color(0xFF198754)
                    : unlocked
                        ? const Color(0xFFE8F7EE)
                        : const Color(0xFFF0ECEE),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                current ? 'CURRENT' : unlocked ? 'UNLOCKED' : 'LOCKED',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: current
                      ? Colors.white
                      : unlocked
                          ? const Color(0xFF167342)
                          : const Color(0xFF82777D),
                  fontSize: 8,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filters = <String>[
      'All',
      'Lv 1–20',
      'Lv 21–50',
      ..._tiers.map(_tierName),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFC92B42),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Container(
              color: _ink,
              padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                  ),
                  const Icon(Icons.diamond_rounded, color: Color(0xFFFFD76A), size: 21),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'ZOONL LIVE',
                      style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900, letterSpacing: 1.1),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(() => _filter = 'All'),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 15, color: Color(0xFFFFD76A)),
                    label: const Text('3D BADGES', style: TextStyle(color: Color(0xFFFFD76A), fontSize: 9, fontWeight: FontWeight.w900)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: _crimson,
                backgroundColor: Colors.white,
                onRefresh: _load,
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    _hero(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
                      child: Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF8F9),
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: const [
                            BoxShadow(color: Color(0x553F101A), blurRadius: 10, offset: Offset(0, 4)),
                          ],
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('YOUR ROUND LEVEL', style: TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: .8)),
                                  const SizedBox(height: 3),
                                  Text('Level $_roundLevel', style: const TextStyle(color: _ink, fontSize: 20, fontWeight: FontWeight.w900)),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                const Text('RECEIVED GIFT EXP', style: TextStyle(color: _muted, fontSize: 8, fontWeight: FontWeight.w900)),
                                Text('$_roundExp', style: const TextStyle(color: _deepCrimson, fontSize: 17, fontWeight: FontWeight.w900)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.all(36),
                        child: Center(child: CircularProgressIndicator(color: Colors.white)),
                      )
                    else if (_error != null)
                      Padding(
                        padding: const EdgeInsets.all(18),
                        child: Text(
                          'Supabase Round Level data could not load: $_error',
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      )
                    else ...[
                      SizedBox(
                        height: 43,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(14, 9, 8, 0),
                          children: filters.map(_filterChip).toList(),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                        child: GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _visibleLevels.length,
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            crossAxisSpacing: 9,
                            mainAxisSpacing: 10,
                            childAspectRatio: .70,
                          ),
                          itemBuilder: (context, index) => _levelCard(_visibleLevels[index]),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SunsetPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sunPaint = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0xFFFFF3B0), Color(0x66FFE0A0), Color(0x00FFE0A0)],
      ).createShader(Rect.fromCircle(
        center: Offset(size.width * .78, size.height * .31),
        radius: size.height * .38,
      ));
    canvas.drawCircle(
      Offset(size.width * .78, size.height * .31),
      size.height * .38,
      sunPaint,
    );
    canvas.drawCircle(
      Offset(size.width * .78, size.height * .31),
      size.height * .19,
      Paint()..color = const Color(0xFFFFE7A0).withValues(alpha: .82),
    );

    final farHill = Path()
      ..moveTo(0, size.height * .68)
      ..quadraticBezierTo(size.width * .35, size.height * .42, size.width * .62, size.height * .67)
      ..quadraticBezierTo(size.width * .82, size.height * .81, size.width, size.height * .57)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(farHill, Paint()..color = const Color(0x66A92D43));

    final nearHill = Path()
      ..moveTo(0, size.height * .82)
      ..quadraticBezierTo(size.width * .28, size.height * .58, size.width * .57, size.height * .83)
      ..quadraticBezierTo(size.width * .79, size.height * .96, size.width, size.height * .75)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(nearHill, Paint()..color = const Color(0x88951D35));
  }

  @override
  bool shouldRepaint(covariant _SunsetPainter oldDelegate) => false;
}
