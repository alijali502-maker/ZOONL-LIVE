import 'package:flutter/material.dart';

import 'core/backend.dart';

class UserLevelDesignScreen extends StatefulWidget {
  const UserLevelDesignScreen({super.key});

  @override
  State<UserLevelDesignScreen> createState() => _UserLevelDesignScreenState();
}

class _UserLevelDesignScreenState extends State<UserLevelDesignScreen> {
  static const _bg = Color(0xFF07111E);
  static const _panel = Color(0xFF101F31);
  static const _muted = Color(0xFFB7C6D8);
  static const _gold = Color(0xFFFFD778);

  bool _loading = true;
  String? _error;
  int _level = 1;
  int _exp = 0;
  String _range = 'all';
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
          .select('wealth_exp,wealth_level,user_level').eq('id', id).maybeSingle();
      final raw = await Backend.client.from('wealth_levels')
          .select('level,tier_bracket,tier_name,title,required_exp,required_coins,badge_gradient,badge_border,badge_glow,chat_ribbon_theme,chat_ribbon_bg,chat_ribbon_border,chat_ribbon_shadow,frame_name,asset_url,motif,is_milestone')
          .order('level');
      final rows = (raw as List).map((e) => _map(e)).toList();
      if (rows.length != 100) throw StateError('Supabase returned ' + rows.length.toString() + ' of 100 levels.');
      if (!mounted) return;
      setState(() {
        _exp = (profile?['wealth_exp'] as num?)?.toInt() ?? 0;
        _level = ((profile?['wealth_level'] as num?)?.toInt() ??
            (profile?['user_level'] as num?)?.toInt() ?? 1).clamp(1, 100).toInt();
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
    return ((_exp - _startExp) / span).clamp(0.0, 1.0).toDouble();
  }

  IconData _emblemIcon(int level) {
    if (level >= 91) return Icons.auto_awesome;
    if (level >= 81) return Icons.diamond_rounded;
    if (level >= 71) return Icons.public_rounded;
    if (level >= 61) return Icons.workspace_premium_rounded;
    if (level >= 51) return Icons.flare_rounded;
    if (level >= 41) return Icons.stars_rounded;
    if (level >= 31) return Icons.brightness_7_rounded;
    if (level >= 21) return Icons.hexagon_rounded;
    if (level >= 11) return Icons.star_rounded;
    return Icons.circle_rounded;
  }

  Widget _emblem(Map<String, dynamic> row, int level, {double size = 72}) {
    final rim = _hex(row['badge_border'], _gold);
    final colors = _colors(row['badge_gradient'], rim);
    final iconSize = size * .48;
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: const Alignment(-.35, -.45),
            radius: .95,
            colors: [Colors.white.withValues(alpha: .42), colors.first, colors.last],
            stops: const [0, .24, 1],
          ),
          border: Border.all(color: rim, width: size * .045),
          boxShadow: [
            BoxShadow(color: rim.withValues(alpha: .48), blurRadius: size * .24, spreadRadius: 1),
            const BoxShadow(color: Colors.black54, blurRadius: 7, offset: Offset(0, 4)),
          ],
        ),
        child: Padding(
          padding: EdgeInsets.all(size * .09),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [colors.last, colors.first, colors.length > 2 ? colors[1] : colors.last],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: .72), width: 1.1),
            ),
            child: Center(
              child: Icon(_emblemIcon(level), size: iconSize, color: Colors.white,
                shadows: [Shadow(color: rim, blurRadius: 9), const Shadow(color: Colors.black54, blurRadius: 3, offset: Offset(0, 2))]),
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
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(23),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0xFF19314D), Color(0xFF0A1728), Color(0xFF281B3A)]),
        border: Border.all(color: accent.withValues(alpha: .8), width: 1.3),
        boxShadow: [BoxShadow(color: accent.withValues(alpha: .24), blurRadius: 22, offset: const Offset(0, 7))],
      ),
      child: Column(children: [
        Row(children: [
          _emblem(row, _level, size: 82),
          const SizedBox(width: 13),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('YOUR USER LEVEL', style: TextStyle(color: _muted, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.4)),
            Text('LEVEL ' + _level.toString(), style: TextStyle(color: accent, fontSize: 24, fontWeight: FontWeight.w900)),
            Text(_title(row), maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800)),
            Text('Total EXP: ' + _fmt(_exp), style: const TextStyle(color: _muted, fontSize: 10)),
          ])),
        ]),
        const SizedBox(height: 17),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('NEXT LEVEL PROGRESS', style: TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1)),
          Text(_level == 100 ? 'MAX LEVEL' : (_progress * 100).round().toString() + '%',
            style: TextStyle(color: accent, fontSize: 11, fontWeight: FontWeight.w900)),
        ]),
        const SizedBox(height: 8),
        ClipRRect(borderRadius: BorderRadius.circular(20),
          child: Container(height: 12, color: Colors.black45, alignment: Alignment.centerLeft,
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
      decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(19),
        border: Border.all(color: accent.withValues(alpha: .55))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('LIVE CHAT BADGE PREVIEW', style: TextStyle(color: _gold, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1)),
        const SizedBox(height: 10),
        Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(gradient: LinearGradient(colors: colors),
            borderRadius: const BorderRadius.only(topLeft: Radius.circular(13), topRight: Radius.circular(13), bottomRight: Radius.circular(13)),
            border: Border.all(color: accent), boxShadow: [BoxShadow(color: accent.withValues(alpha: .3), blurRadius: 13)]),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            _emblem(row, _selectedChatLevel, size: 34),
            const SizedBox(width: 6),
            Text('LV.' + _selectedChatLevel.toString(), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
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
    return InkWell(
      onTap: () => setState(() => _selectedChatLevel = level),
      borderRadius: BorderRadius.circular(18),
      child: Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: current ? [colors.first.withValues(alpha: .55), _panel, colors.last.withValues(alpha: .3)]
            : [const Color(0xFF1B2A3D), const Color(0xFF0B1625)]),
        border: Border.all(color: current ? accent : accent.withValues(alpha: .42), width: current ? 1.8 : 1),
        boxShadow: [BoxShadow(color: accent.withValues(alpha: current ? .25 : .1), blurRadius: current ? 17 : 8, offset: const Offset(0, 5)),
          const BoxShadow(color: Colors.black45, blurRadius: 7, offset: Offset(0, 4))],
      ),
      child: Column(children: [
        Row(children: [
          Text('LEVEL ' + level.toString(), style: TextStyle(color: accent, fontSize: 10, fontWeight: FontWeight.w900)),
          const Spacer(),
          Icon(current ? Icons.check_circle : unlocked ? Icons.check_circle_outline : Icons.lock_rounded,
            color: current || unlocked ? const Color(0xFF4DE1BC) : _muted, size: 16),
        ]),
        const SizedBox(height: 7),
        _emblem(row, level, size: 72),
        const SizedBox(height: 7),
        Text(_title(row), maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
          style: TextStyle(color: current ? accent : Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
        const SizedBox(height: 5),
        Text('EXP ' + _fmt(_value(row, 'required_exp')),
          style: const TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w600)),
        if (level == 100) const Padding(padding: EdgeInsets.only(top: 5),
          child: Text('COSMIC FINALE', style: TextStyle(color: _gold, fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: 1))),
      ]),
      ),
    );  }

  @override
  Widget build(BuildContext context) {
    final current = _row(_level);
    final visible = _levels.where((r) {
      final level = (r['level'] as num?)?.toInt() ?? 0;
      if (_range == 'all') return true;
      if (_range == '1-25') return level >= 1 && level <= 25;
      if (_range == '26-50') return level >= 26 && level <= 50;
      if (_range == '51-75') return level >= 51 && level <= 75;
      if (_range == '76-100') return level >= 76 && level <= 100;
      final tierIndex = int.tryParse(_range) ?? -1;
      return tierIndex >= 0 && level >= tierIndex * 5 + 1 && level <= (tierIndex + 1) * 5;
    }).toList();
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(backgroundColor: _bg, foregroundColor: Colors.white,
        title: const Text('USER LEVEL 1–100', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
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
            child: ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 28), children: [
              _hero(current ?? {'level': _level}),
              const SizedBox(height: 14),
              _chatPreview(_row(_selectedChatLevel) ?? current ?? {'level': _level}),
              const SizedBox(height: 18),
              const Text('LEVEL COLLECTION', style: TextStyle(color: _gold, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.3)),
              const SizedBox(height: 9),
              SingleChildScrollView(scrollDirection: Axis.horizontal,
                child: Row(children: [
                  ...[
                    const ['all', 'All'], const ['1-25', '1–25'],
                    const ['26-50', '26–50'], const ['51-75', '51–75'],
                    const ['76-100', '76–100'],
                  ].map((item) => Padding(
                    padding: const EdgeInsets.only(right: 7),
                    child: ChoiceChip(label: Text(item[1]), selected: _range == item[0],
                      onSelected: (_) => setState(() => _range = item[0]),
                      selectedColor: const Color(0xFF72532B), backgroundColor: _panel,
                      labelStyle: TextStyle(color: _range == item[0] ? Colors.white : _muted,
                        fontSize: 10, fontWeight: FontWeight.w800),
                      side: BorderSide(color: _range == item[0] ? _gold : const Color(0xFF34465C))),
                  )),
                  ...List.generate(20, (i) {
                    final value = i.toString();
                    final label = (i * 5 + 1).toString() + '–' + ((i + 1) * 5).toString();
                    return Padding(padding: const EdgeInsets.only(right: 7),
                      child: ChoiceChip(label: Text(label), selected: _range == value,
                        onSelected: (_) => setState(() => _range = value),
                        selectedColor: const Color(0xFF72532B), backgroundColor: _panel,
                        labelStyle: TextStyle(color: _range == value ? Colors.white : _muted,
                          fontSize: 10, fontWeight: FontWeight.w800),
                        side: BorderSide(color: _range == value ? _gold : const Color(0xFF34465C))));
                  }),
                ])),
              const SizedBox(height: 10),
              GridView.builder(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
                itemCount: visible.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: .79),
                itemBuilder: (_, i) => _card(visible[i])),
            ])),
    );
  }
}
