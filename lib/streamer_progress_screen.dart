import 'core/zoonl_brand_loader.dart';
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
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = error.toString(); _loading = false; });
    }
  }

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
          ? const Center(child: ZoonlBrandLoader())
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
