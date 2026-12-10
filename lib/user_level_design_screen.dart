import 'package:flutter/material.dart';
import 'widgets/zoonl_user_level_sticker.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'core/backend.dart';

class UserLevelDesignScreen extends StatefulWidget {
  const UserLevelDesignScreen({super.key});

  @override
  State<UserLevelDesignScreen> createState() => _UserLevelDesignScreenState();
}

class _UserLevelDesignScreenState extends State<UserLevelDesignScreen> {
  Color get _gold => _hex(_row(_level)?['rim_hex'], const Color(0xFFFBBF24));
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
          .select('user_coins,user_level,last_notified_user_level').eq('id', id).maybeSingle();
      final raw = await Backend.client.from('user_levels')
          .select('level,tier_name,coins_required,c1_hex,c2_hex,c3_hex,rim_hex,shape_variant,badge_file,chat_label,badge_svg,badge_gradient,badge_border,badge_glow,chat_ribbon_bg,chat_ribbon_border,chat_ribbon_shadow,frame_name,motif,glow_primary,glow_core,glow_accent')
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
      final currentLevel = ((profile?['user_level'] as num?)?.toInt() ?? 1)
          .clamp(1, 100).toInt();
      final lastNotifiedLevel = (profile?['last_notified_user_level'] as num?)?.toInt();
      setState(() {
        _exp = (profile?['user_coins'] as num?)?.toInt() ?? 0;
        _level = currentLevel;
        _selectedChatLevel = _level;
        _levels = rows;
        _history = historyRows;
        _loading = false;
      });
      await _acknowledgeAndShowLevelUp(
        userId: id,
        currentLevel: currentLevel,
        previousLevel: lastNotifiedLevel,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _acknowledgeAndShowLevelUp({
    required String userId,
    required int currentLevel,
    required int? previousLevel,
  }) async {
    if (previousLevel == null) {
      try {
        await Backend.client.from('profiles')
            .update({'last_notified_user_level': currentLevel})
            .eq('id', userId);
      } catch (_) {}
      return;
    }
    if (currentLevel <= previousLevel) {
      if (currentLevel < previousLevel) {
        try {
          await Backend.client.from('profiles')
              .update({'last_notified_user_level': currentLevel})
              .eq('id', userId);
        } catch (_) {}
      }
      return;
    }
    try {
      await Backend.client.from('profiles')
          .update({'last_notified_user_level': currentLevel})
          .eq('id', userId);
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;
    final row = _row(currentLevel) ?? <String, dynamic>{'level': currentLevel};
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF293A70), Color(0xFF151B35), Color(0xFF3A235B)],
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFFFFD36A), width: 1.5),
            boxShadow: const [
              BoxShadow(color: Color(0x99D69B35), blurRadius: 28, spreadRadius: 2),
              BoxShadow(color: Color(0xAA000000), blurRadius: 22, offset: Offset(0, 12)),
            ],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: .2, end: 1),
              duration: const Duration(milliseconds: 850),
              curve: Curves.elasticOut,
              builder: (context, value, child) => Opacity(
                opacity: value.clamp(0.0, 1.0).toDouble(),
                child: Transform.rotate(
                  angle: (1 - value) * .18,
                  child: Transform.scale(scale: value, child: child),
                ),
              ),
              child: _emblem(row, currentLevel, size: 104),
            ),
            const SizedBox(height: 12),
            const Text('LEVEL UP!',
              style: TextStyle(color: Color(0xFFFFD36A), fontSize: 24,
                fontWeight: FontWeight.w900, letterSpacing: 1.3)),
            const SizedBox(height: 5),
            Text('LEVEL $currentLevel UNLOCKED',
              style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(_title(row),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('CONTINUE'),
              ),
            ),
          ]),
        ),
      ),
    );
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

  List<Color> _levelColors(Map<String, dynamic> row, Color fallback) {
    return ['c1_hex','c2_hex','c3_hex'].map((key) => _hex(row[key], fallback)).toList();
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
    final frame = (row['shape_variant'] ?? '').toString().trim();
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

  int get _nextExp => _level >= 100 ? _value(_row(100), 'coins_required') : _value(_row(_level + 1), 'coins_required');
  int get _startExp => _level <= 1 ? 0 : _value(_row(_level), 'coins_required');
  int get _remaining => (_nextExp - _exp).clamp(0, 1 << 62).toInt();
  double get _progress {
    if (_level >= 100) return 1;
    final span = _nextExp - _startExp;
    if (span <= 0) return 0;
    return ((_exp - _startExp) / span).clamp(0.0, 1.0);
  }

  IconData _icon(Map<String, dynamic> row, int level) {
    final hint = (row['shape_variant'] ?? '').toString().toLowerCase();
    if (hint.contains('dragon')) return Icons.whatshot_rounded;
    if (hint.contains('wing') || hint.contains('angel')) return Icons.air_rounded;
    if (hint.contains('lion') || hint.contains('tiger') || hint.contains('paw')) return Icons.pets_rounded;
    if (hint.contains('rose') || hint.contains('floral') || hint.contains('lotus')) return Icons.local_florist_rounded;
    if (level == 100) return Icons.diamond_rounded;
    return Icons.workspace_premium_rounded;
  }

  Widget _emblem(Map<String, dynamic> row, int level, {double size = 44}) {
    return ZoonlUserLevelSticker(level: level, row: row, compact: size < 42);
  }

  Widget _hero(Map<String, dynamic> row) {
    final accent = _hex(row['rim_hex'], _gold);
    final colors = _levelColors(row, accent);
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
            Text('Total Coins: ' + _fmt(_exp), style: const TextStyle(color: _muted, fontSize: 10)),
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
          Text(_level == 100 ? 'Highest level reached' : _fmt(_remaining) + ' Coins remaining',
            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
          Text(_level == 100 ? '100 / 100' : 'Level ' + (_level + 1).toString(),
            style: TextStyle(color: accent, fontSize: 10, fontWeight: FontWeight.w900)),
        ]),
      ]),
    );
  }


  Widget _chatPreview(Map<String, dynamic> row) {
    final spec = UserLevelSpec.fromRow(row);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: spec.rimColor.withValues(alpha: .55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('LIVE CHAT BUBBLE PREVIEW',
              style: TextStyle(color: _gold, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1)),
          const SizedBox(height: 10),
          LiveRoomChatBubble(
            spec: spec,
            username: 'ZOONL LIVE',
            message: 'Welcome to my live room!',
          ),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> row) {
    final spec = UserLevelSpec.fromRow(row);
    return ZoonlUserLevelCard(spec: spec);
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
    final row = _row(_selectedChatLevel) ?? _row(_level);
    if (row == null) return const SizedBox.shrink();
    final spec = UserLevelSpec.fromRow(row);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: _appBar,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: spec.rimColor.withValues(alpha: .75)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.live_tv_rounded, color: spec.rimColor, size: 17),
            const SizedBox(width: 6),
            const Expanded(child: Text(
              'LIVE ROOM CHAT PREVIEW',
              style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900),
            )),
            Text('SELECTED LV. ${spec.level}',
                style: TextStyle(color: spec.rimColor, fontSize: 8, fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 8),
          LiveRoomChatBubble(
            spec: spec,
            username: 'ZOONL LIVE',
            message: 'Welcome to my live room!',
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = _row(_level);
    // Show each level exactly once in ascending five-level groups.
    final rangeStart = _range * 5 + 1;
    final rangeEnd = rangeStart + 4;
    final visible = _levels.where((r) {
      final l = (r['level'] as num?)?.toInt() ?? 0;
      return l >= rangeStart && l <= rangeEnd;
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
              const SizedBox(height: 12),              FilledButton(onPressed: _load, child: const Text('Retry')),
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
                    Text(_level == 100 ? 'MAX' : _fmt(_remaining) + ' Coins',
                      style: TextStyle(color: _gold, fontSize: 9, fontWeight: FontWeight.w800)),
                  ]),
                ),
                const SizedBox(height: 10),
                const Text('USER LEVEL 1–100',
                  style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: .8)),
                const SizedBox(height: 7),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: List.generate(20, (i) {
                    final first = i * 5 + 1;
                    final last = first + 4;
                    final label = 'Lv $first–$last';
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
                        final newLevel = (item['new_level'] as num?)?.toInt() ?? 1;
                        final historyBadge = _row(newLevel);
                        final event = (item['event_type'] ?? 'LEVEL_UP').toString();
                        final date = DateTime.tryParse((item['created_at'] ?? '').toString())?.toLocal();
                        final dateLabel = date == null ? '' : '${date.day.toString().padLeft(2,'0')}/${date.month.toString().padLeft(2,'0')}/${date.year}';
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(children: [
                            _emblem(historyBadge ?? {'level': newLevel}, newLevel, size: 34),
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