import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'core/backend.dart';

class UserLevelDesignScreen extends StatefulWidget {
  const UserLevelDesignScreen({super.key});

  @override
  State<UserLevelDesignScreen> createState() => _UserLevelDesignScreenState();
}

class _UserLevelDesignScreenState extends State<UserLevelDesignScreen> {
  Color get _gold => _hex(_row(_level)?['badge_border'], const Color(0xFFFBBF24));
  Color get _bg => Color.lerp(_hex(_row(_level)?['glow_primary'], const Color(0xFF101A3A)), Colors.black, .88)!;
  Color get _panel => Color.lerp(_hex(_row(_level)?['glow_core'], const Color(0xFF14265B)), Colors.black, .76)!;
  Color get _appBar => Color.lerp(_hex(_row(_level)?['glow_primary'], const Color(0xFF0C1530)), Colors.black, .80)!;
  static const _muted = Color(0xFFD5DBEA);

  bool _loading = true;
  String? _error;
  int _level = 1;
  int _exp = 0;
  int _range = 0;
  int _selectedChatLevel = 100;
  List<Map<String, dynamic>> _levels = [];
  List<Map<String, dynamic>> _history = [];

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
          .select('level,tier_bracket,tier_name,title,required_exp,required_coins,badge_gradient,badge_border,badge_glow,chat_ribbon_theme,chat_ribbon_bg,chat_ribbon_border,chat_ribbon_shadow,frame_name,asset_url,motif,badge_svg,is_milestone')
          .order('level');
      final rows = (raw as List).map((e) => _map(e)).toList();
      final historyRaw = await Backend.client.from('user_level_history')
          .select('progression_type,previous_level,new_level,exp_snapshot,event_type,created_at')
          .eq('user_id', id)
          .eq('progression_type', 'WEALTH')
          .order('created_at', ascending: false)
          .limit(30);
      final historyRows = (historyRaw as List).map((e) => _map(e)).toList();
      if (rows.length != 100) throw StateError('Supabase returned ' + rows.length.toString() + ' of 100 levels.');
      if (!mounted) return;
      setState(() {
        _exp = (profile?['wealth_exp'] as num?)?.toInt() ?? 0;
        _level = ((profile?['wealth_level'] as num?)?.toInt() ?? 1)
            .clamp(1, 100).toInt();
        _selectedChatLevel = _level;
        _levels = rows;
        _history = historyRows;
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

  String _prettyTier(dynamic value) {
    final raw = (value ?? '').toString().trim();
    if (raw.isEmpty) return '';
    return raw.replaceAll('_', ' ').split(RegExp(r'\s+')).map((part) =>
      part.isEmpty ? part : part[0].toUpperCase() + part.substring(1).toLowerCase()
    ).join(' ');
  }

  String _title(Map<String, dynamic> row) {
    final tier = _prettyTier(row['tier_name']);
    if (tier.isNotEmpty) return tier;
    final frame = (row['frame_name'] ?? '').toString().trim();
    if (frame.isNotEmpty) return frame;
    return (row['title'] ?? 'ZOONL Level').toString();
  }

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

  Widget _emblem(Map<String, dynamic> row, int level, {double size = 44}) {
    final colors = _colors(row['badge_gradient'], _hex(row['badge_border'], _gold));
    final accent = _hex(row['badge_border'], _gold);
    final svg = (row['badge_svg'] ?? '').toString().trim();

    // Each wealth_levels row owns its own badge artwork. Render that artwork
    // directly instead of cropping every level from the same 100-level sheet.
    if (svg.startsWith('<svg') && svg.contains('</svg>')) {
      return SizedBox(
        width: size,
        height: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ),
            border: Border.all(color: accent, width: size * .045),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: .48),
                blurRadius: size * .28,
                spreadRadius: size * .025,
                offset: Offset(0, size * .07),
              ),
              BoxShadow(
                color: Colors.white.withValues(alpha: .20),
                blurRadius: size * .08,
                offset: Offset(0, -size * .025),
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.all(size * .035),
            child: Stack(
              fit: StackFit.expand,
              children: [
                SvgPicture.string(
                  svg,
                  fit: BoxFit.contain,
                  placeholderBuilder: (_) => Icon(
                    _icon(row, level),
                    color: Colors.white,
                    size: size * .48,
                  ),
                ),
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.center,
                        colors: [
                          Colors.white.withValues(alpha: .16),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Compatibility fallback for rows that do not yet contain individual SVG art.
    final asset = (row['asset_url'] ?? '').toString().trim();
    final isRemoteAsset = asset.startsWith('https://') || asset.startsWith('http://');
    if (isRemoteAsset) {
      final index = (level - 1).clamp(0, 99);
      final col = index % 10;
      final rowIndex = index ~/ 10;
      return SizedBox(
        width: size,
        height: size,
        child: ClipRect(
          child: Align(
            widthFactor: .1,
            heightFactor: .1,
            alignment: Alignment(-1 + (2 * col / 9), -1 + (2 * rowIndex / 9)),
            child: Image.network(
              asset,
              width: size * 10,
              height: size * 10,
              fit: BoxFit.fill,
              filterQuality: FilterQuality.high,
              errorBuilder: (_, __, ___) => Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: colors),
                  border: Border.all(color: accent, width: size * .055),
                ),
                child: Icon(_icon(row, level), color: Colors.white, size: size * .48),
              ),
            ),
          ),
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
        border: Border.all(color: accent, width: size * .055),
        boxShadow: [BoxShadow(color: colors.first.withValues(alpha: .45), blurRadius: size * .22, spreadRadius: 1)],
      ),
      child: Icon(_icon(row, level), color: Colors.white, size: size * .48),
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
        Text('LIVE CHAT BADGE PREVIEW', style: TextStyle(color: _gold, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1)),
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
    final selected = level == _selectedChatLevel;
    final unlocked = level <= _level;
    final finale = level == 100;
    final expValue = _fmt(_value(row, 'required_exp'));
    final coinValue = _fmt(_value(row, 'required_coins'));
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: colors.map((c) => c.withValues(alpha: .96)).toList()),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: finale || selected ? _gold : accent.withValues(alpha: .9), width: finale || selected ? 2 : 1.2),
        boxShadow: [
          BoxShadow(color: (finale ? _gold : accent).withValues(alpha: selected || finale ? .38 : .22), blurRadius: selected || finale ? 15 : 9, offset: const Offset(0, 5)),
        ],
      ),
      child: Stack(children: [
        if (finale) Positioned(right: -3, top: -5, child: Icon(Icons.auto_awesome_rounded, color: _gold.withValues(alpha: .35), size: 58)),
        Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(gradient: LinearGradient(colors: colors), borderRadius: BorderRadius.circular(20),
                border: Border.all(color: accent.withValues(alpha: .85)),
                boxShadow: [BoxShadow(color: accent.withValues(alpha: .25), blurRadius: 7, offset: const Offset(0, 2))]),
              child: Text('LEVEL $level', style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: .5))),
            const Spacer(),
            Icon(current ? Icons.verified_rounded : unlocked ? Icons.lock_open_rounded : Icons.lock_rounded,
              color: current ? const Color(0xFF14966C) : unlocked ? accent : const Color(0xFF9A9290), size: 17),
          ]),
          const SizedBox(height: 3),
          _emblem(row, level, size: 58),
          const SizedBox(height: 3),
          Text(_title(row), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: _metricPill(icon: Icons.bolt_rounded, label: 'EXP', value: expValue, color: const Color(0xFFFFC36B))),
            const SizedBox(width: 5),
            Expanded(child: _metricPill(icon: Icons.monetization_on_rounded, label: 'COINS', value: coinValue, color: const Color(0xFFFFE08A))),
          ]),
          const SizedBox(height: 5),
          Container(width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 5),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: current ? const [Color(0xFF15966B), Color(0xFF0E7556)]
                : unlocked ? [accent.withValues(alpha: .16), accent.withValues(alpha: .08)] : const [Color(0xFFEDE9E8), Color(0xFFE2DDDC)]),
              borderRadius: BorderRadius.circular(9), border: Border.all(color: current ? const Color(0xFF70E2B7) : accent.withValues(alpha: .24))),
            child: Text(current ? 'CURRENT LEVEL' : unlocked ? 'UNLOCKED' : 'LOCKED', textAlign: TextAlign.center,
              style: TextStyle(color: current ? Colors.white : unlocked ? accent : const Color(0xFF817977), fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: .7))),
          if (finale) ...[
            const SizedBox(height: 6),
            const Text('SUPREME COSMIC FINALE', style: TextStyle(color: Color(0xFF9A5A08), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1)),
          ],
        ]),
      ]),
    );
  }

  Widget _metricPill({required IconData icon, required String label, required String value, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
      decoration: BoxDecoration(gradient: LinearGradient(colors: [Colors.black.withValues(alpha: .38), Colors.black.withValues(alpha: .2)]),
        borderRadius: BorderRadius.circular(9), border: Border.all(color: color.withValues(alpha: .65)),
        boxShadow: [BoxShadow(color: color.withValues(alpha: .08), blurRadius: 4, offset: const Offset(0, 2))]),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, color: color, size: 11), const SizedBox(width: 3),
        Flexible(child: Text('$label  $value', maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w900))),
      ]),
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
              Icon(Icons.live_tv_rounded, color: _gold, size: 17),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'LIVE ROOM CHAT PREVIEW',
                  style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900),
                ),
              ),
              Text('SELECTED LV. $level', style: TextStyle(color: _gold, fontSize: 8, fontWeight: FontWeight.w900)),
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
      body: _loading ? Center(child: CircularProgressIndicator(color: _gold))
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
                      style: TextStyle(color: _gold, fontSize: 9, fontWeight: FontWeight.w800)),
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
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: _panel,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: _gold.withValues(alpha: .45)),
                    boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4))],
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('USER LEVEL HISTORY', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: .7)),
                    const SizedBox(height: 8),
                    if (_history.isEmpty)
                      const Text('No level changes recorded yet.', style: TextStyle(color: Colors.white70, fontSize: 10))
                    else
                      ..._history.map((item) {
                        final oldLevel = item['previous_level'];
                        final newLevel = item['new_level'] ?? 1;
                        final event = (item['event_type'] ?? 'LEVEL_UP').toString();
                        final date = DateTime.tryParse((item['created_at'] ?? '').toString())?.toLocal();
                        final dateLabel = date == null ? '' : '${date.day.toString().padLeft(2,'0')}/${date.month.toString().padLeft(2,'0')}/${date.year}';
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(children: [
                            const Icon(Icons.history_rounded, color: Color(0xFF8B5CF6), size: 17),
                            const SizedBox(width: 8),
                            Expanded(child: Text(event == 'BASELINE'
                              ? 'Current starting record • Level $newLevel'
                              : 'Level ${oldLevel ?? '—'} → $newLevel',
                              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800))),
                            Text(dateLabel, style: const TextStyle(color: Colors.white60, fontSize: 9)),
                          ]),
                        );
                      }),
                  ]),
                ),
                LayoutBuilder(builder: (context, constraints) {
                  final cardWidth = (constraints.maxWidth - 8) / 2;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 9,
                    children: visible.map((row) {
                      final level = (row['level'] as num?)?.toInt() ?? 1;
                      return SizedBox(
                        width: cardWidth,
                        height: 190,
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

class _UserBadgePlatePainter extends CustomPainter {
  const _UserBadgePlatePainter({required this.accent});
  final Color accent;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final path = Path()..moveTo(w * .50, h * .025)..lineTo(w * .88, h * .18)
      ..lineTo(w * .96, h * .55)..lineTo(w * .76, h * .87)..lineTo(w * .50, h * .98)
      ..lineTo(w * .24, h * .87)..lineTo(w * .04, h * .55)..lineTo(w * .12, h * .18)..close();
    canvas.drawShadow(path, const Color(0x99000000), 5, true);
    canvas.drawPath(path, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xFFFFFFFF), Color(0xFFFFE8A4), Color(0xFF9A5B17), Color(0xFF3A241A)], stops: [0, .24, .72, 1]).createShader(Offset.zero & size));
    final inner = Path()..moveTo(w * .50, h * .09)..lineTo(w * .82, h * .22)..lineTo(w * .88, h * .54)
      ..lineTo(w * .70, h * .81)..lineTo(w * .50, h * .90)..lineTo(w * .30, h * .81)
      ..lineTo(w * .12, h * .54)..lineTo(w * .18, h * .22)..close();
    canvas.drawPath(inner, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [accent.withValues(alpha: .98), accent.withValues(alpha: .68), const Color(0xFF291A24)]).createShader(Offset.zero & size));
    canvas.drawPath(inner, Paint()..style = PaintingStyle.stroke..strokeWidth = size.width * .025..color = const Color(0xFFFFF1C2));
    final shine = Path()..moveTo(w * .16, h * .22)..lineTo(w * .50, h * .09)..lineTo(w * .82, h * .22)
      ..lineTo(w * .74, h * .30)..lineTo(w * .50, h * .20)..lineTo(w * .25, h * .31)..close();
    canvas.drawPath(shine, Paint()..color = Colors.white.withValues(alpha: .35));
  }
  @override
  bool shouldRepaint(covariant _UserBadgePlatePainter oldDelegate) => accent != oldDelegate.accent;
}
