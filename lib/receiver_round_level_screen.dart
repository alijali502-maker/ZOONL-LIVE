import 'core/zoonl_brand_loader.dart';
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
    final shape = (tier['shape'] ?? 'crown').toString().toLowerCase();

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _ThreeDRewardPainter(
          shape: shape,
          from: from,
          to: to,
          rim: rim,
        ),
      ),
    );
  }

    Widget _hero() {
    final tier = _tierForLevel(_roundLevel);
    final pill = _hexColor(tier['pill_color'], fallback: _crimson);
    final nextRow = _levels.isEmpty
        ? <String, dynamic>{'required_exp': 0}
        : _levels.firstWhere((row) => (row['level'] as num?)?.toInt() == (_roundLevel + 1).clamp(1, 50), orElse: () => _levels.last);
    final currentRow = _levels.isEmpty
        ? <String, dynamic>{'required_exp': 0}
        : _levels.firstWhere((row) => (row['level'] as num?)?.toInt() == _roundLevel, orElse: () => _levels.first);
    final nextExp = _requiredExp(nextRow);
    final previousExp = _roundLevel <= 1 ? 0 : _requiredExp(currentRow);
    final progress = _roundLevel >= 50 || nextExp <= previousExp ? 1.0 : ((_roundExp - previousExp) / (nextExp - previousExp)).clamp(0.0, 1.0).toDouble();
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0), padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0xFF17131D), Color(0xFF4C1427), Color(0xFF9E1B31)]),
        borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFFFFD76A), width: 1.2),
        boxShadow: const [BoxShadow(color: Color(0x66320B18), blurRadius: 18, offset: Offset(0, 7))]),
      child: Row(children: [
        Container(padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(shape: BoxShape.circle,
            gradient: const LinearGradient(colors: [Color(0xFFFFFFFF), Color(0xFFFFD76A), Color(0xFF8B4C20)]),
            boxShadow: [BoxShadow(color: pill.withValues(alpha: .55), blurRadius: 14, spreadRadius: 1)]),
          child: _badge(tier, size: 66)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('TALENT / CROWN LEVEL', style: TextStyle(color: Color(0xFFFFE9D8), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
          const SizedBox(height: 2),
          Text('LEVEL $_roundLevel', style: const TextStyle(color: Colors.white, fontSize: 23, height: 1, fontWeight: FontWeight.w900)),
          const SizedBox(height: 3),
          Text(_tierName(tier), maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: _hexColor(tier['gradient_from'], fallback: const Color(0xFFFFD76A)), fontSize: 11, fontWeight: FontWeight.w900)),
          const SizedBox(height: 7),
          ClipRRect(borderRadius: BorderRadius.circular(12),
            child: Container(height: 7, color: Colors.black45, alignment: Alignment.centerLeft,
              child: FractionallySizedBox(widthFactor: progress,
                child: DecoratedBox(decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFFFFE59A), Color(0xFFFFA52F), Color(0xFFE0482B)]),
                  borderRadius: BorderRadius.circular(12)))))),
          const SizedBox(height: 4),
          Text(_roundExp.toString() + ' GIFT EXP  •  ' + (_roundLevel >= 50 ? 'MAX LEVEL' : (progress * 100).round().toString() + '% TO NEXT'),
            style: const TextStyle(color: Color(0xFFFFE9D8), fontSize: 8, fontWeight: FontWeight.w800)),
        ])),
      ]),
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
    final from = _hexColor(tier['gradient_from'], fallback: _crimson);
    final to = _hexColor(tier['gradient_to'], fallback: _deepCrimson);
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFFFFF), Color(0xFFFFF4F5), Color(0xFFF2E7E9)]),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: current ? const Color(0xFFFFD76A) : pill.withValues(alpha: .32), width: current ? 2.2 : 1),
        boxShadow: [
          BoxShadow(color: pill.withValues(alpha: current ? .28 : .13), blurRadius: current ? 15 : 8, offset: const Offset(0, 5)),
          const BoxShadow(color: Color(0x22FFFFFF), blurRadius: 2, offset: Offset(0, 1)),
        ]),
      child: Stack(children: [
        Positioned(top: 0, left: 0, right: 0, height: 5,
          child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [from, to, pill]), borderRadius: const BorderRadius.vertical(top: Radius.circular(15))))),
        Padding(padding: const EdgeInsets.fromLTRB(7, 10, 7, 7),
          child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(gradient: LinearGradient(colors: [from, to]), borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFFE7A0), width: .7),
                  boxShadow: [BoxShadow(color: pill.withValues(alpha: .28), blurRadius: 5, offset: const Offset(0, 2))]),
                child: Text('LV $level', style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: .5))),
              Icon(current ? Icons.verified_rounded : unlocked ? Icons.lock_open_rounded : Icons.lock_rounded,
                color: current ? const Color(0xFF15966B) : unlocked ? pill : const Color(0xFF9C8D91), size: 13),
            ]),
            const SizedBox(height: 3),
            Container(padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(shape: BoxShape.circle,
                gradient: const LinearGradient(colors: [Color(0xFFFFFFFF), Color(0xFFFFE6A2), Color(0xFF96602C)]),
                boxShadow: [BoxShadow(color: pill.withValues(alpha: .26), blurRadius: 9, offset: const Offset(0, 3))]),
              child: _badge(tier, size: 53)),
            Text(_tierName(tier), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF30232A), fontSize: 9, height: 1.05, fontWeight: FontWeight.w900)),
            Container(width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
              decoration: BoxDecoration(gradient: LinearGradient(colors: [pill.withValues(alpha: .17), pill.withValues(alpha: .06)]),
                borderRadius: BorderRadius.circular(7), border: Border.all(color: pill.withValues(alpha: .18))),
              child: Text('EXP  ' + _requiredExp(row).toString(), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: pill, fontSize: 8, fontWeight: FontWeight.w900))),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Icons.monetization_on_rounded, color: Color(0xFFB77912), size: 10),
              const SizedBox(width: 3),
              Flexible(child: Text(_requiredCoins(row).toString() + ' COINS', maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFF8A641D), fontSize: 8, fontWeight: FontWeight.w900))),
            ]),
            Container(width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(gradient: LinearGradient(colors: current
                ? const [Color(0xFF15966B), Color(0xFF0D7655)]
                : unlocked ? const [Color(0xFFE3F6EA), Color(0xFFC8EBD6)] : const [Color(0xFFECE8E9), Color(0xFFDCD6D8)]),
                borderRadius: BorderRadius.circular(7)),
              child: Text(current ? 'CURRENT' : unlocked ? 'UNLOCKED' : 'LOCKED', textAlign: TextAlign.center,
                style: TextStyle(color: current ? Colors.white : unlocked ? const Color(0xFF167342) : const Color(0xFF82777D),
                  fontSize: 7, fontWeight: FontWeight.w900, letterSpacing: .4))),
          ]),
        ),
      ]),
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
                        child: Center(child: ZoonlBrandLoader(color: Colors.white)),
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
                            childAspectRatio: .62,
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


class _ThreeDRewardPainter extends CustomPainter {
  const _ThreeDRewardPainter({
    required this.shape,
    required this.from,
    required this.to,
    required this.rim,
  });

  final String shape;
  final Color from;
  final Color to;
  final Color rim;

  Path _symbolPath(String kind) {
    if (kind == 'heart') {
      return Path()
        ..moveTo(50, 82)
        ..cubicTo(42, 75, 12, 53, 12, 31)
        ..cubicTo(12, 8, 40, 5, 50, 25)
        ..cubicTo(60, 5, 88, 8, 88, 31)
        ..cubicTo(88, 53, 58, 75, 50, 82)
        ..close();
    }
    if (kind == 'diamond') {
      return Path()
        ..moveTo(50, 5)
        ..lineTo(88, 35)
        ..lineTo(50, 91)
        ..lineTo(12, 35)
        ..close();
    }
    return Path()
      ..moveTo(9, 28)
      ..lineTo(27, 43)
      ..lineTo(39, 13)
      ..lineTo(51, 42)
      ..lineTo(68, 10)
      ..lineTo(75, 43)
      ..lineTo(92, 27)
      ..lineTo(84, 78)
      ..lineTo(17, 78)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 100;
    canvas.save();
    canvas.scale(scale, scale);

    const center = Offset(50, 50);
    canvas.drawCircle(center.translate(0, 3), 47, Paint()
      ..color = const Color(0x77000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    canvas.drawCircle(center, 46, Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFFFFF), Color(0xFFFFDFA0), Color(0xFF8A4B22)],
      ).createShader(const Rect.fromLTWH(4, 4, 92, 92)));
    canvas.drawCircle(center, 40, Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [from.withValues(alpha: .98), to, to.withValues(alpha: .88)],
      ).createShader(const Rect.fromLTWH(10, 10, 80, 80)));
    canvas.drawCircle(center, 36, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = rim.withValues(alpha: .9));

    final symbol = _symbolPath(shape);
    final matrix = Matrix4.identity()
      ..translate(12.0, 9.0)
      ..scale(.76, .76);
    final path = symbol.transform(matrix.storage);

    canvas.drawPath(path.shift(const Offset(0, 7)), Paint()
      ..color = const Color(0xFF28131D));
    canvas.drawPath(path, Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          const Color(0xFFFFFFFF),
          from.withValues(alpha: .98),
          to,
          Color.lerp(to, Colors.black, .30)!,
        ],
        stops: const [0, .24, .68, 1],
      ).createShader(path.getBounds()));
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeJoin = StrokeJoin.round
      ..color = rim);

    canvas.save();
    canvas.clipPath(path);
    final bounds = path.getBounds();
    final facet = Path()
      ..moveTo(bounds.left, bounds.top + bounds.height * .35)
      ..lineTo(bounds.center.dx, bounds.top)
      ..lineTo(bounds.center.dx - 2, bounds.center.dy)
      ..close();
    canvas.drawPath(facet, Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFFFFFFF), Color(0x22FFFFFF)],
      ).createShader(bounds));
    final lowerFacet = Path()
      ..moveTo(bounds.center.dx, bounds.center.dy)
      ..lineTo(bounds.right, bounds.top + bounds.height * .34)
      ..lineTo(bounds.center.dx, bounds.bottom)
      ..close();
    canvas.drawPath(lowerFacet, Paint()
      ..color = Colors.white.withValues(alpha: .17));
    canvas.restore();

    canvas.drawCircle(const Offset(29, 23), 3.2, Paint()
      ..color = Colors.white.withValues(alpha: .9));
    canvas.drawCircle(const Offset(34, 19), 1.3, Paint()
      ..color = Colors.white.withValues(alpha: .8));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ThreeDRewardPainter oldDelegate) =>
      shape != oldDelegate.shape ||
      from != oldDelegate.from ||
      to != oldDelegate.to ||
      rim != oldDelegate.rim;
}

