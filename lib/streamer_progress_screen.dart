import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/zoonl_theme.dart';

class StreamerProgressScreen extends StatefulWidget {
  const StreamerProgressScreen({super.key});

  @override
  State<StreamerProgressScreen> createState() => _StreamerProgressScreenState();
}

class _StreamerProgressScreenState extends State<StreamerProgressScreen> {
  final SupabaseClient _client = Supabase.instance.client;
  Map<String, dynamic> _profile = <String, dynamic>{};
  List<Map<String, dynamic>> _earnings = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _topGifters = <Map<String, dynamic>>[];
  Map<String, int> _giftTotals = <String, int>{'DAILY': 0, 'WEEKLY': 0, 'MONTHLY': 0};
  String _giftPeriod = 'DAILY';
  bool _giftHistoryLoading = true;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final user = _client.auth.currentUser;
      if (user == null) throw StateError('Sign in to view streamer progress.');
      final profile = await _client
          .from('profiles')
          .select('display_name,wealth_level,talent_level,wealth_exp,talent_exp')
          .eq('id', user.id)
          .maybeSingle();
      final rows = await _client
          .from('streamer_earnings')
          .select('source_type,gross_amount,agency_commission,streamer_amount,currency,created_at')
          .eq('streamer_id', user.id)
          .order('created_at', ascending: false)
          .limit(30);
      if (!mounted) return;
      setState(() {
        _profile = profile == null ? <String, dynamic>{} : Map<String, dynamic>.from(profile);
        _earnings = List<Map<String, dynamic>>.from(rows);
        _loading = false;
      });
      await _loadGiftHistory(user.id, _giftPeriod);
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = error.toString(); _loading = false; });
    }
  }

  Future<void> _loadGiftHistory(String userId, String period) async {
    if (mounted) setState(() => _giftHistoryLoading = true);
    try {
      final now = DateTime.now().toUtc();
      final start = period == 'DAILY'
          ? DateTime.utc(now.year, now.month, now.day)
          : period == 'WEEKLY'
              ? DateTime.utc(now.year, now.month, now.day - (now.weekday - 1))
              : DateTime.utc(now.year, now.month, 1);
      final rows = await _client
          .from('streamer_gifting_history')
          .select('sender_id,sender_name,coins_sent,sent_at')
          .eq('streamer_id', userId)
          .gte('sent_at', start.toIso8601String())
          .order('sent_at', ascending: false)
          .limit(500);
      final grouped = <String, Map<String, dynamic>>{};
      for (final raw in rows as List) {
        final row = Map<String, dynamic>.from(raw as Map);
        final senderId = row['sender_id']?.toString() ?? '';
        if (senderId.isEmpty) continue;
        final item = grouped.putIfAbsent(senderId, () => <String, dynamic>{
          'sender_id': senderId,
          'sender_name': row['sender_name'] ?? 'ZOONL User',
          'coins_sent': 0,
          'sent_at': row['sent_at'],
        });
        item['coins_sent'] = (item['coins_sent'] as int) + _number(row['coins_sent']).toInt();
        item['sent_at'] = row['sent_at'];
      }
      final ids = grouped.keys.toList();
      final profileById = <String, Map<String, dynamic>>{};
      final publicById = <String, Map<String, dynamic>>{};
      if (ids.isNotEmpty) {
        final profiles = await _client
            .from('profiles')
            .select('id,display_name,avatar_url')
            .inFilter('id', ids);
        for (final raw in profiles as List) {
          final row = Map<String, dynamic>.from(raw as Map);
          profileById[row['id'].toString()] = row;
        }
        final publicProfiles = await _client
            .from('user_public_profiles')
            .select('user_id,zoonl_id')
            .inFilter('user_id', ids);
        for (final raw in publicProfiles as List) {
          final row = Map<String, dynamic>.from(raw as Map);
          publicById[row['user_id'].toString()] = row;
        }
      }
      final top = grouped.values.map((item) {
        final id = item['sender_id'].toString();
        item['sender_name'] = profileById[id]?['display_name'] ?? item['sender_name'] ?? 'ZOONL User';
        item['avatar_url'] = profileById[id]?['avatar_url'] ?? '';
        item['zoonl_id'] = publicById[id]?['zoonl_id'] ?? '';
        return item;
      }).toList()
        ..sort((a, b) => _number(b['coins_sent']).compareTo(_number(a['coins_sent'])));
      final summary = await _client
          .from('streamer_gifting_summary')
          .select('daily_coins,weekly_coins,monthly_coins,star_rank')
          .eq('streamer_id', userId)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _topGifters = top.take(8).toList();
        _giftTotals = <String, int>{
          'DAILY': (summary?['daily_coins'] as num?)?.toInt() ?? 0,
          'WEEKLY': (summary?['weekly_coins'] as num?)?.toInt() ?? 0,
          'MONTHLY': (summary?['monthly_coins'] as num?)?.toInt() ?? 0,
        };
        _giftHistoryLoading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _topGifters = <Map<String, dynamic>>[];
          _giftHistoryLoading = false;
        });
      }
    }
  }

  int _starCountFor(int coins) => (coins ~/ 5000).clamp(0, 5).toInt();

  Color _starColor(int stars) {
    const colors = <Color>[
      Color(0xFF75849B),
      Color(0xFF38C8F4),
      Color(0xFF55D99A),
      Color(0xFFB38BFF),
      Color(0xFFFF777F),
      Color(0xFFFFD36A),
    ];
    return colors[stars.clamp(0, 5).toInt()];
  }

  Widget _starBadge(int stars) {
    final color = _starColor(stars);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withOpacity(.95), color.withOpacity(.45), const Color(0xFF20263B)],
        ),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color.withOpacity(.95), width: 1),
        boxShadow: [BoxShadow(color: color.withOpacity(.38), blurRadius: 9, offset: const Offset(0, 2))],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.stars_rounded, color: Colors.white, size: 16),
        const SizedBox(width: 4),
        Text('$stars STAR', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
      ]),
    );
  }

  Widget _giftPeriodTotal(String label, int coins) => Expanded(
    child: Container(
      margin: const EdgeInsets.symmetric(horizontal: 3),
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 5),
      decoration: BoxDecoration(
        color: ZoonlTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ZoonlTheme.champagne.withOpacity(.25)),
      ),
      child: Column(children: [
        Text(label, style: const TextStyle(fontSize: 9, color: ZoonlTheme.textSecondary, fontWeight: FontWeight.w800)),
        const SizedBox(height: 3),
        Text(coins.toString(), style: const TextStyle(fontSize: 12, color: ZoonlTheme.champagne, fontWeight: FontWeight.w900)),
      ]),
    ),
  );

  double _number(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  String _money(Map<String, dynamic> row) {
    final currency = (row['currency'] ?? '').toString();
    return '$currency ${_number(row['streamer_amount']).toStringAsFixed(2)}';
  }

  String _date(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return 'Date unavailable';
    final d = parsed.toLocal();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final userLevel = (_profile['wealth_level'] as num?)?.toInt() ?? 1;
        final talentLevel = (_profile['talent_level'] as num?)?.toInt() ?? 1;
    final totals = <String, double>{};
    for (final row in _earnings) {
      final currency = (row['currency'] ?? 'USD').toString();
      totals[currency] = (totals[currency] ?? 0) + _number(row['streamer_amount']);
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Stars & History'),
        actions: [
          IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text('Progress could not be loaded: $_error', textAlign: TextAlign.center),
                ))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card(
                        color: ZoonlTheme.surface.withOpacity(.94),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text((_profile['display_name'] ?? 'ZOONL Streamer').toString(),
                                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                              const SizedBox(height: 12),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceAround,
                                children: [
                                  _userLevelStat(userLevel),
                                  _level('Talent', talentLevel),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text('Wealth EXP: ${_profile['wealth_exp'] ?? 0}   •   Talent EXP: ${_profile['talent_exp'] ?? 0}',
                                  style: const TextStyle(color: ZoonlTheme.textSecondary, fontSize: 12)),
                              const SizedBox(height: 10),
                              Row(children: [
                                const Text('GIFT STAR', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: ZoonlTheme.textSecondary)),
                                const Spacer(),
                                _starBadge(_starCountFor(_giftTotals['DAILY'] ?? 0)),
                              ]),
                              const SizedBox(height: 10),
                              Row(children: [
                                _giftPeriodTotal('DAILY', _giftTotals['DAILY'] ?? 0),
                                _giftPeriodTotal('WEEKLY', _giftTotals['WEEKLY'] ?? 0),
                                _giftPeriodTotal('MONTHLY', _giftTotals['MONTHLY'] ?? 0),
                              ]),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text('Gift sending history • Top 8', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 6,
                        children: ['DAILY', 'WEEKLY', 'MONTHLY'].map((period) => ChoiceChip(
                          label: Text(period),
                          selected: _giftPeriod == period,
                          onSelected: _giftHistoryLoading ? null : (_) {
                            setState(() => _giftPeriod = period);
                            final userId = _client.auth.currentUser?.id;
                            if (userId != null) _loadGiftHistory(userId, period);
                          },
                        )).toList(),
                      ),
                      if (_giftHistoryLoading)
                        const Padding(
                          padding: EdgeInsets.all(14),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_topGifters.isEmpty)
                        const Card(
                          color: ZoonlTheme.surface,
                          child: Padding(
                            padding: EdgeInsets.all(14),
                            child: Text('No gifts recorded for this period.'),
                          ),
                        )
                      else
                        for (var index = 0; index < _topGifters.length; index++)
                          Card(
                            color: ZoonlTheme.surface.withOpacity(.94),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: ZoonlTheme.surface,
                                backgroundImage: (_topGifters[index]['avatar_url'] ?? '').toString().startsWith('http')
                                    ? NetworkImage(_topGifters[index]['avatar_url'].toString())
                                    : null,
                                child: (_topGifters[index]['avatar_url'] ?? '').toString().startsWith('http')
                                    ? null
                                    : Text('${index + 1}', style: const TextStyle(fontWeight: FontWeight.w900)),
                              ),
                              title: Text((_topGifters[index]['sender_name'] ?? 'ZOONL User').toString()),
                              subtitle: Text('ZOONL ID ${_topGifters[index]['zoonl_id'] ?? 'Unknown'}'),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text('${_topGifters[index]['coins_sent'] ?? 0}',
                                      style: const TextStyle(color: ZoonlTheme.champagne, fontWeight: FontWeight.w900)),
                                  const Text('COINS', style: TextStyle(fontSize: 8, color: ZoonlTheme.textSecondary)),
                                ],
                              ),
                            ),
                          ),
                      const SizedBox(height: 12),
                      Text('Streamer earnings', style: Theme.of(context).textTheme.titleMedium),
                      for (final entry in totals.entries)
                        Card(
                          color: ZoonlTheme.surface.withOpacity(.94),
                          child: ListTile(
                            leading: const Icon(Icons.account_balance_wallet_outlined, color: ZoonlTheme.champagne),
                            title: Text(entry.value.toStringAsFixed(2)),
                            subtitle: Text(entry.key),
                          ),
                        ),
                      if (_earnings.isEmpty)
                        const Card(
                          color: ZoonlTheme.surface,
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('No streamer earnings have been recorded yet.'),
                          ),
                        ),
                      const SizedBox(height: 8),
                      Text('Recent history', style: Theme.of(context).textTheme.titleMedium),
                      for (final row in _earnings)
                        Card(
                          color: ZoonlTheme.surface.withOpacity(.94),
                          child: ListTile(
                            title: Text(_money(row)),
                            subtitle: Text('${(row['source_type'] ?? 'Earning').toString()} • ${_date(row['created_at'])}'),
                            trailing: Text((row['currency'] ?? '').toString()),
                          ),
                        ),
                    ],
                  ),
                ),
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
    return _client.storage.from('zoonl-live-cosmetics')
        .getPublicUrl('User level/${files[band]}');
  }

  Widget _userLevelStat(int level) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Image.network(
        _userLevelBadgeUrl(level),
        width: 46,
        height: 46,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, __, ___) => const Icon(Icons.workspace_premium_rounded, color: ZoonlTheme.champagne, size: 28),
      ),
      const SizedBox(height: 3),
      Text('USER $level', style: const TextStyle(
        color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w900, fontSize: 11)),
    ],
  );

  Widget _level(String label, int level) => Column(
        children: [
          Text(level.toString(), style: const TextStyle(
            color: ZoonlTheme.champagne,
            fontSize: 22,
            fontWeight: FontWeight.w900,
          )),
          Text(label, style: const TextStyle(color: ZoonlTheme.textSecondary)),
        ],
      );
}
