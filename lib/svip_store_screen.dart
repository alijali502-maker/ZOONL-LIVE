import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const Color _svipRed = Color(0xFFFF173D);
const Color _svipGold = Color(0xFFFFD47A);
const Color _svipPurple = Color(0xFF6B35A8);
const Color _svipInk = Color(0xFF24152F);

class SvipStoreScreen extends StatefulWidget {
  const SvipStoreScreen({super.key});
  @override
  State<SvipStoreScreen> createState() => _SvipStoreScreenState();
}

class _SvipStoreScreenState extends State<SvipStoreScreen> {
  final db = Supabase.instance.client;
  Map<String, dynamic> plan = {};
  Map<String, dynamic> membership = {};
  int coins = 0;
  bool loading = true;
  bool buying = false;
  String? error;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    try {
      final uid = db.auth.currentUser?.id;
      if (uid == null) throw StateError('Please sign in again.');
      final results = await Future.wait<dynamic>([
        db.from('prime_tiers').select('id,tier_name,coin_price,duration_days,is_active,benefits').eq('id', 4).maybeSingle(),
        db.from('wallets').select('coins').eq('user_id', uid).maybeSingle(),
        db.from('user_prime_memberships').select('id,started_at,expires_at,is_active')
          .eq('user_id', uid).eq('prime_tier_id', 4).eq('is_active', true)
          .order('expires_at', ascending: false).limit(1),
      ]);
      plan = results[0] is Map ? Map<String, dynamic>.from(results[0]) : {};
      coins = ((results[1] is Map ? results[1]['coins'] : 0) as num?)?.toInt() ?? 0;
      final rows = results[2] is List ? results[2] as List : const [];
      final candidate = rows.isNotEmpty && rows.first is Map ? Map<String, dynamic>.from(rows.first as Map) : <String, dynamic>{};
      final expiry = DateTime.tryParse(candidate['expires_at']?.toString() ?? '');
      membership = expiry == null || expiry.isAfter(DateTime.now().toUtc()) ? candidate : {};
      if (plan.isEmpty) throw StateError('SVIP plan is not configured yet.');
    } catch (e) { error = e.toString(); }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _purchase() async {
    if (buying || plan['is_active'] != true) return;
    setState(() => buying = true);
    try {
      final result = await db.rpc('buy_zoonl_svip');
      await _load();
      if (mounted) {
        final expiry = (result is Map ? result['expires_at'] : null)?.toString() ?? '';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('SVIP activated. Expiry: $expiry')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('SVIP purchase failed: $e')));
    } finally { if (mounted) setState(() => buying = false); }
  }

  String _date(dynamic value) {
    final d = DateTime.tryParse(value?.toString() ?? '');
    if (d == null) return 'Not active';
    final x = d.toLocal();
    return '${x.day.toString().padLeft(2, '0')}/${x.month.toString().padLeft(2, '0')}/${x.year}';
  }

  Widget _privilege(IconData icon, String label, {bool locked = false}) => Column(
    children: [
      Container(width: 58, height: 58, decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(colors: [Color(0xFF9B64C5), Color(0xFF43245E)]),
        border: Border.all(color: const Color(0xFFCE9AFF), width: 1.2),
        boxShadow: const [BoxShadow(color: Color(0x665E2C91), blurRadius: 12)],
      ), child: Icon(icon, color: locked ? Colors.white38 : Colors.white, size: 27)),
      const SizedBox(height: 7),
      Text(label, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFE9DDF5), fontSize: 11, fontWeight: FontWeight.w600)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final active = membership.isNotEmpty;
    final price = (plan['coin_price'] as num?)?.toInt() ?? 0;
    final days = (plan['duration_days'] as num?)?.toInt() ?? 30;
    return Scaffold(
      backgroundColor: _svipInk,
      appBar: AppBar(
        title: const Text('SVIP STORE', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1)),
        backgroundColor: const Color(0xFF39204F), foregroundColor: Colors.white,
      ),
      body: loading ? const Center(child: CircularProgressIndicator(color: _svipGold))
        : error != null ? Center(child: Padding(padding: const EdgeInsets.all(22), child: Text(error!, style: const TextStyle(color: Colors.white))))
        : ListView(padding: const EdgeInsets.fromLTRB(16, 18, 16, 28), children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                colors: [Color(0xFFFFE6F0), Color(0xFFD6B4FF), Color(0xFF8D55C9)]),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: const Color(0xFFFFE7FA), width: 1.5),
              boxShadow: const [BoxShadow(color: Color(0x995F258A), blurRadius: 24, offset: Offset(0, 10))],
            ),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('SVIP', style: TextStyle(color: Color(0xFF4A0D9D), fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
                const SizedBox(height: 8),
                Text(active ? 'Expiry: ${_date(membership['expires_at'])}' : 'Unlock the SVIP privileges',
                  style: const TextStyle(color: Color(0xFF512A70), fontSize: 13, fontWeight: FontWeight.w700)),
                const SizedBox(height: 5),
                Text('ZOONL PREMIUM MEMBERSHIP', style: TextStyle(color: Color(0xFF593A75), fontSize: 9, letterSpacing: 1.1)),
              ])),
              const SizedBox(width: 10),
              const Icon(Icons.diamond_rounded, size: 92, color: Color(0xFFFBF3FF)),
            ]),
          ),
          const SizedBox(height: 22),
          const Center(child: Text('EXCLUSIVE PRIVILEGES', style: TextStyle(color: Color(0xFFE8D8F8), fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: .7))),
          const SizedBox(height: 20),
          GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 3,
            mainAxisSpacing: 22, crossAxisSpacing: 10, childAspectRatio: 1.08, children: [
              _privilege(Icons.emoji_emotions_rounded, 'Premium Stickers'),
              _privilege(Icons.text_fields_rounded, 'Special Name'),
              _privilege(Icons.shield_rounded, 'Room Authority*'),
              _privilege(Icons.forum_rounded, 'Chat Access'),
              _privilege(Icons.volume_off_rounded, 'Mute Ability*'),
              _privilege(Icons.workspace_premium_rounded, 'Member Tag'),
              _privilege(Icons.leaderboard_rounded, 'Top List'),
              _privilege(Icons.edit_rounded, 'Profile Edit'),
              _privilege(Icons.card_giftcard_rounded, 'SVIP Gift Perks'),
            ]),
          const Padding(padding: EdgeInsets.only(top: 10), child: Text('* Room moderation is available only after the Host appoints you in that room. SVIP alone does not grant room admin rights.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white60, fontSize: 11, height: 1.4))),
          const SizedBox(height: 22),
          Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(
            color: const Color(0xFF3B2451), borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0xFF8F63B3))),
            child: Column(children: [
              Text(active ? 'SVIP ACTIVE' : 'SVIP MEMBERSHIP', style: const TextStyle(color: _svipGold, fontWeight: FontWeight.w900, letterSpacing: 1)),
              const SizedBox(height: 7),
              Text('$days days  •  $price Coins', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
              Text('Your wallet: $coins Coins', style: const TextStyle(color: Colors.white70, fontSize: 12)),
              const SizedBox(height: 13),
              SizedBox(width: double.infinity, height: 52, child: FilledButton(
                onPressed: buying || plan['is_active'] != true || coins < price ? null : _purchase,
                style: FilledButton.styleFrom(
                  backgroundColor: _svipRed, foregroundColor: Colors.white,
                  disabledBackgroundColor: Colors.white24,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                ),
                child: buying ? const CircularProgressIndicator(color: Colors.white)
                  : Text(active ? 'RENEW SVIP' : 'ACTIVATE SVIP', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              )),
              if (coins < price) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Not enough coins. Top up your wallet first.', style: TextStyle(color: Color(0xFFFFB7C2), fontSize: 11))),
            ]),
          ),
        ]),
    );
  }
}

class SvipOwnerControlScreen extends StatefulWidget {
  const SvipOwnerControlScreen({super.key});
  @override
  State<SvipOwnerControlScreen> createState() => _SvipOwnerControlScreenState();
}

class _SvipOwnerControlScreenState extends State<SvipOwnerControlScreen> {
  final db = Supabase.instance.client;
  final price = TextEditingController();
  final days = TextEditingController();
  List<Map<String, dynamic>> rules = [];
  Map<String, dynamic> plan = {};
  bool loading = true;
  bool saving = false;
  bool enabled = true;

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { price.dispose(); days.dispose(); super.dispose(); }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      if (await db.rpc('is_zoonl_owner') != true) throw StateError('Owner only.');
      final results = await Future.wait<dynamic>([
        db.from('prime_tiers').select().eq('id', 4).maybeSingle(),
        db.from('svip_topup_reward_rules').select().order('min_coins'),
      ]);
      plan = results[0] is Map ? Map<String, dynamic>.from(results[0]) : {};
      rules = results[1] is List ? List<Map<String, dynamic>>.from(results[1]) : [];
      price.text = (plan['coin_price'] ?? 0).toString();
      days.text = (plan['duration_days'] ?? 30).toString();
      enabled = plan['is_active'] == true;
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('SVIP settings failed: $e')));
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _savePlan() async {
    final p = int.tryParse(price.text.trim());
    final d = int.tryParse(days.text.trim());
    if (p == null || d == null || p < 0 || d < 1 || d > 3650) return;
    setState(() => saving = true);
    try {
      await db.rpc('owner_set_prime_tier_price', params: {'p_tier_id': 4, 'p_coin_price': p, 'p_duration_days': d});
      await db.from('prime_tiers').update({'is_active': enabled}).eq('id', 4);
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('SVIP plan updated.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Save failed: $e')));
    } finally { if (mounted) setState(() => saving = false); }
  }

  Future<void> _editRule([Map<String, dynamic>? existing]) async {
    final threshold = TextEditingController(text: (existing?['min_coins'] ?? 500000).toString());
    final duration = TextEditingController(text: (existing?['duration_days'] ?? 7).toString());
    var active = existing?['is_active'] != false;
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialog) => AlertDialog(
        title: Text(existing == null ? 'Add top-up SVIP reward' : 'Edit SVIP reward'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: threshold, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Minimum top-up coins')),
          TextField(controller: duration, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'SVIP days to grant')),
          SwitchListTile(value: active, onChanged: (v) => setDialog(() => active = v), title: const Text('Reward enabled')),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save'))],
      ),
    ));
    if (ok == true) {
      try {
        final min = int.parse(threshold.text.trim());
        final days = int.parse(duration.text.trim());
        await db.rpc('owner_upsert_svip_topup_reward', params: {
          'p_id': existing?['id'], 'p_min_coins': min, 'p_duration_days': days, 'p_is_active': active,
        });
        await _load();
      } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Reward save failed: $e'))); }
    }
    threshold.dispose(); duration.dispose();
  }

  Future<void> _deleteRule(String id) async {
    try { await db.rpc('owner_delete_svip_topup_reward', params: {'p_id': id}); await _load(); }
    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Delete failed: $e'))); }
  }

  @override
  Widget build(BuildContext context) => loading
    ? const Center(child: CircularProgressIndicator())
    : ListView(padding: const EdgeInsets.all(16), children: [
      const Text('SVIP STORE CONTROL', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 19)),
      const SizedBox(height: 8),
      const Text('Owner controls the SVIP coin price, membership duration and top-up reward rules.'),
      const SizedBox(height: 12),
      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
        TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'SVIP price (coins)')),
        TextField(controller: days, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'SVIP duration (days)')),
        SwitchListTile(value: enabled, onChanged: (v) => setState(() => enabled = v), title: const Text('SVIP Store active')),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: saving ? null : _savePlan, child: Text(saving ? 'Saving…' : 'Save SVIP Plan'))),
      ]))),
      const SizedBox(height: 12),
      Row(children: [const Expanded(child: Text('TOP-UP SVIP REWARDS', style: TextStyle(fontWeight: FontWeight.w900))),
        IconButton(onPressed: () => _editRule(), icon: const Icon(Icons.add_circle, color: _svipRed))]),
      const Text('Example: when a top-up of 500,000 coins is approved, grant 7 SVIP days. Rewards are applied only after top-up approval.'),
      for (final rule in rules) Card(child: ListTile(
        leading: const Icon(Icons.workspace_premium, color: _svipRed),
        title: Text('${rule['min_coins']} coins top-up'),
        subtitle: Text('${rule['duration_days']} SVIP days • ${rule['is_active'] == true ? 'Enabled' : 'Disabled'}'),
        trailing: Wrap(mainAxisSize: MainAxisSize.min, children: [
          IconButton(onPressed: () => _editRule(rule), icon: const Icon(Icons.edit_outlined)),
          IconButton(onPressed: () => _deleteRule(rule['id'].toString()), icon: const Icon(Icons.delete_outline, color: Colors.red)),
        ]),
      )),
    ]);
}
