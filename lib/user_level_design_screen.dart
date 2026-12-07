import 'package:flutter/material.dart';

import 'core/backend.dart';

class UserLevelDesignScreen extends StatefulWidget {
  const UserLevelDesignScreen({super.key});

  @override
  State<UserLevelDesignScreen> createState() => _UserLevelDesignScreenState();
}

class _UserLevelDesignScreenState extends State<UserLevelDesignScreen> {
  static const _bg = Color(0xFF0B1020);
  static const _panel = Color(0xFF151D33);
  static const _appBar = Color(0xFF0F141B);
  static const _muted = Color(0xFFD5DBEA);
  static const _gold = Color(0xFFFBBF24);

  bool _loading = true;
  String? _error;
  int _level = 1;
  int _exp = 0;
  int _range = 0;
  int _selectedChatLevel = 100;
  List<Map<String, dynamic>> _levels = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return value.map((k, v) => MapEntry(k.toString(), v));
    return {};
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final id = Backend.currentUserId;
      if (id == null) throw StateError('Login required.');
      final profile = await Backend.client.from('profiles')
          .select('wealth_exp,wealth_level').eq('id', id).maybeSingle();
      final raw = await Backend.client.from('wealth_levels')
          .select('level,tier_bracket,tier_name,title,required_exp,required_coins,badge_gradient,badge_border,badge_glow,chat_ribbon_theme,chat_ribbon_bg,chat_ribbon_border,chat_ribbon_shadow,frame_name,asset_url,motif,is_milestone')
          .order('level');
      final rows = (raw as List).map((e) => _map(e)).toList();
      if (rows.length != 100) throw StateError('Supabase returned ' + rows.length.toString() + ' of 100 levels.');
      if (!mounted) return;
      setState(() {
        _exp = (profile?['wealth_exp'] as num?)?.toInt() ?? 0;
        _level = ((profile?['wealth_level'] as num?)?.toInt() ?? 1)
            .clamp(1, 100).toInt();
        _selectedChatLevel = _level;
        _levels = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Map<String, dynamic>? _row(int level) {
    for (final row in _levels) {
      if ((row['level'] as num?)?.toInt() == level) return row;
    }
    return null;
  }

  int _value(Map<String, dynamic>? row, String key) =>
      (row?[key] as num?)?.toInt() ?? 0;

  Color _hex(dynamic raw, Color fallback) {
    final s = raw?.toString() ?? '';
    if (!RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(s)) return fallback;
    try { return Color(0xFF000000 | int.parse(s.substring(1), radix: 16)); }
    catch (_) { return fallback; }
  }

  List<Color> _colors(dynamic raw, Color fallback) {
    final matches = RegExp(r'#[0-9a-fA-F]{6}').allMatches(raw?.toString() ?? '');
    final found = matches.map((m) => _hex(m.group(0), fallback)).toList();
    if (found.isEmpty) return [fallback, fallback.withValues(alpha: .7)];
    if (found.length == 1) return [found.first, found.first.withValues(alpha: .7)];
    return [found.first, found[found.length ~/ 2], found.last];
  }

  String _title(Map<String, dynamic> row) =>
      (row['title'] ?? row['tier_name'] ?? row['frame_name'] ?? 'ZOONL Level').toString();

  String _fmt(int n) {
    final s = n.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  int get _nextExp => _level >= 100 ? _value(_row(100), 'required_exp') : _value(_row(_level + 1), 'required_exp');
  int get _startExp => _level <= 1 ? 0 : _value(_row(_level), 'required_exp');
  int get _remaining => (_nextExp - _exp).clamp(0, 1 << 62).toInt();
  double get _progress {
    if (_level >= 100) return 1;
    final span = _nextExp - _startExp;
    if (span <= 0) return 0;
    return ((_exp - _startExp) / span).clamp(0.0, 1.0);
  }

  IconData _icon(Map<String, dynamic> row, int level) {
    final hint = ((row['frame_name'] ?? '') + ' ' + (row['motif'] ?? '')).toString().toLowerCase();
    if (hint.contains('dragon')) return Icons.whatshot_rounded;
    if (hint.contains('wing') || hint.contains('angel')) return Icons.air_rounded;
    if (hint.contains('lion') || hint.contains('tiger') || hint.contains('paw')) return Icons.pets_rounded;
    if (hint.contains('rose') || hint.contains('floral') || hint.contains('lotus')) return Icons.local_florist_rounded;
    if (level == 100) return Icons.diamond_rounded;
    return Icons.workspace_premium_rounded;
  }

  String _badgeImageUrl(int level) {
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

  Widget _emblem(Map<String, dynamic> row, int level, {double size = 44}) {
    final accent = _hex(row['badge_border'], _gold);
    final url = _badgeImageUrl(level);
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, accent, const Color(0xFF26304A)],
        ),
        boxShadow: [
          BoxShadow(color: accent.withValues(alpha: .42), blurRadius: 9, spreadRadius: 1),
        ],
      ),
      child: ClipOval(
        child: Container(
          color: const Color(0xFFF8F7F2),
          padding: EdgeInsets.all(size * .08),
          child: url.isEmpty
              ? Icon(Icons.workspace_premium_rounded, color: accent, size: size * .62)
              : Image.network(
                  url,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                  errorBuilder: (_, __, ___) => Icon(
                    Icons.workspace_premium_rounded,
                    color: accent,
                    size: size * .62,
                  ),
                ),
        ),
      ),
    );
  }

    Widget _hero(Map<String, dynamic> row) {
    final accent = _hex(row['badge_border'], _gold);
    final colors = _colors(row['badge_gradient'], accent);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: colors.map((color) => color.withValues(alpha: .94)).toList()),
        border: Border.all(color: accent.withValues(alpha: .8), width: 1.3),
        boxShadow: [BoxShadow(color: accent.withValues(alpha: .24), blurRadius: 22, offset: const Offset(0, 7))],
      ),
      child: Column(children: [
        Row(children: [
          _emblem(row, _level, size: 66),
          const SizedBox(width: 13),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('YOUR USER LEVEL', style: TextStyle(color: _muted, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.4)),
            Text('LEVEL ' + _level.toString(), style: TextStyle(color: accent, fontSize: 24, fontWeight: FontWeight.w900)),
            Text(_title(row), maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800)),
            Text('Total EXP: ' + _fmt(_exp), style: const TextStyle(color: _muted, fontSize: 10)),
          ])),
        ]),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('NEXT LEVEL PROGRESS', style: TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1)),
          Text(_level == 100 ? 'MAX LEVEL' : (_progress * 100).round().toString() + '%',
            style: TextStyle(color: accent, fontSize: 11, fontWeight: FontWeight.w900)),
        ]),
        const SizedBox(height: 8),
        ClipRRect(borderRadius: BorderRadius.circular(20),
          child: Container(height: 8, color: Colors.black45, alignment: Alignment.centerLeft,
            child: FractionallySizedBox(widthFactor: _progress,
              child: DecoratedBox(decoration: BoxDecoration(
                gradient: LinearGradient(colors: colors), borderRadius: BorderRadius.circular(20),
                boxShadow: [BoxShadow(color: accent.withValues(alpha: .8), blurRadius: 8)]))))),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(_level == 100 ? 'Highest level reached' : _fmt(_remaining) + ' EXP remaining',
            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
          Text(_level == 100 ? '100 / 100' : 'Level ' + (_level + 1).toString(),
            style: TextStyle(color: accent, fontSize: 10, fontWeight: FontWeight.w900)),
        ]),
      ]),
    );
  }

  Widget _chatPreview(Map<String, dynamic> row) {
    final accent = _hex(row['chat_ribbon_border'], _gold);
    final colors = _colors(row['chat_ribbon_bg'], accent);
    final theme = (row['chat_ribbon_theme'] ?? 'ZOONL LIVE').toString();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: .55))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('LIVE CHAT BADGE PREVIEW', style: TextStyle(color: _gold, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1)),
        const SizedBox(height: 10),
        Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(gradient: LinearGradient(colors: colors),
            borderRadius: const BorderRadius.only(topLeft: Radius.circular(13), topRight: Radius.circular(13), bottomRight: Radius.circular(13)),
            border: Border.all(color: accent), boxShadow: [BoxShadow(color: accent.withValues(alpha: .3), blurRadius: 13)]),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            _emblem(row, _level, size: 34),
            const SizedBox(width: 6),
            Text('LV.' + _level.toString(), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
            const SizedBox(width: 8),
            Flexible(child: Text(theme, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700))),
          ])),
        const SizedBox(height: 8),
        const Text('Welcome to my live room!', style: TextStyle(color: Colors.white, fontSize: 12)),
      ]),
    );
  }

  Widget _card(Map<String, dynamic> row) {
    final level = (row['level'] as num?)?.toInt() ?? 1;
    final accent = _hex(row['badge_border'], _gold);
    final colors = _colors(row['badge_gradient'], accent);
    final current = level == _level;
    final unlocked = level <= _level;
    final finale = level == 100;
    final chatLevel = 'Chat: Lv ' + level.toString();
    final coinValue = row['required_coins'] == null ? '—' : _fmt(_value(row, 'required_coins'));

    return Container(
      padding: const EdgeInsets.fromLTRB(9, 8, 9, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors.map((color) => color.withValues(alpha: .96)).toList(),
        ),
        border: Border.all(
          color: finale ? _gold : current ? Colors.white : accent.withValues(alpha: .85),
          width: finale ? 2 : current ? 1.8 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: (finale ? _gold : accent).withValues(alpha: current ? .28 : .16),
            blurRadius: current || finale ? 13 : 7,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Text('LEVEL ' + level.toString(),
              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
            const Spacer(),
            Icon(
              current ? Icons.check_circle : unlocked ? Icons.check_circle_outline : Icons.lock_outline,
              color: current || unlocked ? const Color(0xFF64E6C3) : Colors.white70,
              size: 14,
            ),
          ]),
          const SizedBox(height: 5),
          _emblem(row, level, size: finale ? 52 : 43),
          const SizedBox(height: 5),
          Text(
            _title(row),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w900,
              shadows: [Shadow(color: Colors.black87, blurRadius: 3)],
            ),
          ),
          const SizedBox(height: 5),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: .58),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: Colors.white.withValues(alpha: .16)),
            ),
            child: Text(chatLevel, textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 3),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: .72),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: accent.withValues(alpha: .75)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.monetization_on_rounded, color: _gold, size: 11),
                const SizedBox(width: 4),
                Text('Coins: ' + coinValue,
                  style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          if (finale)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('SUPREME COSMIC FINALE',
                style: TextStyle(color: _gold, fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: .7)),
            ),
        ],
      ),
    );
  }

  Widget _liveRoomShowcase() {
    final row = _row(_selectedChatLevel) ?? _row(_level) ?? <String, dynamic>{'level': _level};
    final level = (row['level'] as num?)?.toInt() ?? _level;
    final accent = _hex(row['chat_ribbon_border'] ?? row['badge_border'], _gold);
    final colors = _colors(row['chat_ribbon_bg'] ?? row['badge_gradient'], accent);
    final theme = (row['chat_ribbon_theme'] ?? 'ZOONL LIVE').toString();
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: _appBar,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _gold.withValues(alpha: .75)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.live_tv_rounded, color: _gold, size: 17),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'LIVE ROOM CHAT PREVIEW',
                  style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900),
                ),
              ),
              Text('SELECTED LV. $level', style: const TextStyle(color: _gold, fontSize: 8, fontWeight: FontWeight.w900)),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: colors,
              ),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: accent, width: level == 100 ? 2 : 1),
              boxShadow: [
                BoxShadow(color: accent.withValues(alpha: .24), blurRadius: 10, offset: const Offset(0, 3)),
              ],
            ),
            child: Row(
              children: [
                _emblem(row, level, size: 34),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(theme, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white70, fontSize: 8, fontWeight: FontWeight.w800)),
                      Text(_title(row), maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: .35),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: accent.withValues(alpha: .9)),
                  ),
                  child: Text('LV $level', style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          const Text('Tap any level card below to preview its live chat badge and ribbon.',
            style: TextStyle(color: Colors.white60, fontSize: 8)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = _row(_level);
    final visible = _levels.where((r) {
      final l = (r['level'] as num?)?.toInt() ?? 0;
      if (_range == 0) return true;
      if (_range <= 4) { final low = (_range - 1) * 25 + 1; return l >= low && l <= low + 24; }
      final low = (_range - 5) * 5 + 1; return l >= low && l <= low + 4;
    }).toList();
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(backgroundColor: _appBar, foregroundColor: Colors.white,
        title: const Text('USER LEVEL 1–100', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Colors.white)),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))]),
      body: _loading ? const Center(child: CircularProgressIndicator(color: _gold))
        : _error != null ? Center(child: Padding(padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.cloud_off_rounded, color: Colors.orangeAccent, size: 34),
              const SizedBox(height: 10),
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Retry')),
            ])))
        : RefreshIndicator(color: _gold, onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 22),
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: _appBar,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _gold.withValues(alpha: .65)),
                  ),
                  child: Row(children: [
                    _emblem(current ?? {'level': _level}, _level, size: 30),
                    const SizedBox(width: 8),
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('USER LEVEL  $_level', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
                        Text(current == null ? 'ZOONL LIVE' : _title(current), maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w600)),
                      ],
                    )),
                    Text(_level == 100 ? 'MAX' : _fmt(_remaining) + ' EXP',
                      style: const TextStyle(color: _gold, fontSize: 9, fontWeight: FontWeight.w800)),
                  ]),
                ),
                const SizedBox(height: 10),
                const Text('USER LEVEL 1–100',
                  style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: .8)),
                const SizedBox(height: 7),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: List.generate(25, (i) {
                    final label = i == 0 ? 'All 1–100' : i <= 4
                      ? 'Lv ${(i - 1) * 25 + 1}–${i * 25}'
                      : 'Lv ${(i - 5) * 5 + 1}–${(i - 5) * 5 + 5}';
                    return Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: ChoiceChip(
                        label: Text(label),
                        selected: _range == i,
                        onSelected: (_) => setState(() => _range = i),
                        selectedColor: _gold,
                        backgroundColor: _panel,
                        labelStyle: TextStyle(
                          color: _range == i ? _appBar : Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                        ),
                        side: BorderSide(color: _range == i ? _gold : Colors.white24),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    );
                  })),
                ),
                const SizedBox(height: 9),
                _liveRoomShowcase(),
                const SizedBox(height: 9),
                LayoutBuilder(builder: (context, constraints) {
                  final cardWidth = (constraints.maxWidth - 8) / 2;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 9,
                    children: visible.map((row) {
                      final level = (row['level'] as num?)?.toInt() ?? 1;
                      return SizedBox(
                        width: level == 100 ? constraints.maxWidth : cardWidth,
                        height: level == 100 ? 164 : 158,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _selectedChatLevel = level),
                          child: _card(row),
                        ),
                      );
                    }).toList(),
                  );
                }),
              ],
            ),
          ),
    );
  }
}
