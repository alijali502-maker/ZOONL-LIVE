import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/zoonl_theme.dart';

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
  List<Map<String, dynamic>> plans = [];
  Map<String, dynamic> svipMembership = {};
  Map<String, dynamic> vvipMembership = {};
  int coins = 0;
  bool loading = true;
  int? buyingId;
  static const _svipImage = 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/1796898010630.png';
  static const _vvipImage = 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/1796897553566.png';

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (mounted) setState(() => loading = true);
    try {
      final uid = db.auth.currentUser?.id;
      if (uid == null) throw StateError('Please sign in again.');
      final results = await Future.wait<dynamic>([
        db.from('prime_tiers').select('id,tier_name,coin_price,duration_days,is_active,benefits')
          .inFilter('id', [4, 6, 7, 8, 9]).eq('is_active', true).order('id'),
        db.from('wallets').select('coins').eq('user_id', uid).maybeSingle(),
        db.from('user_prime_memberships').select('id,prime_tier_id,started_at,expires_at,is_active')
          .eq('user_id', uid).inFilter('prime_tier_id', [4, 6, 7, 8, 9])
          .eq('is_active', true).gt('expires_at', DateTime.now().toUtc().toIso8601String()),
      ]);
      plans = List<Map<String, dynamic>>.from(results[0] as List);
      coins = ((results[1] is Map ? results[1]['coins'] : 0) as num?)?.toInt() ?? 0;
      svipMembership = {};
      vvipMembership = {};
      for (final row in List<Map<String, dynamic>>.from(results[2] as List)) {
        final tierId = (row['prime_tier_id'] as num?)?.toInt();
        if (tierId == 4 || tierId == 6) svipMembership = row;
        if (tierId == 7 || tierId == 8 || tierId == 9) vvipMembership = row;
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Membership store could not load: $e')));
    }
    if (mounted) setState(() => loading = false);
  }

  String _date(dynamic value) {
    final d = DateTime.tryParse(value?.toString() ?? '');
    if (d == null) return 'Not active';
    final x = d.toLocal();
    return '${x.day.toString().padLeft(2,'0')}/${x.month.toString().padLeft(2,'0')}/${x.year}';
  }

  Future<void> _buy(Map<String, dynamic> plan) async {
    final id = (plan['id'] as num).toInt();
    if (buyingId != null || plan['is_active'] != true) return;
    setState(() => buyingId = id);
    try {
      final result = await db.rpc(
        id == 4 || id == 6 ? 'buy_zoonl_svip' : 'buy_zoonl_vvip',
        params: {'p_tier_id': id},
      );
      await _load();
      if (mounted) {
        final expiry = result is Map ? result['expires_at']?.toString() ?? '' : '';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('${id == 4 || id == 6 ? 'SVIP' : 'VVIP'} activated. Expiry: $expiry'),
        ));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Purchase failed: $e')));
    } finally {
      if (mounted) setState(() => buyingId = null);
    }
  }

  Widget _planCard(Map<String, dynamic> plan) {
    final id = (plan['id'] as num).toInt();
    final isSvip = id == 4 || id == 6;
    final activeMembership = isSvip ? svipMembership : vvipMembership;
    final image = isSvip ? _svipImage : _vvipImage;
    final accent = isSvip ? const Color(0xFFC9A0FF) : const Color(0xFFFF8B76);
    final price = (plan['coin_price'] as num?)?.toInt() ?? 0;
    final days = (plan['duration_days'] as num?)?.toInt() ?? 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: isSvip
          ? const [Color(0xFF292044), Color(0xFF49316B)]
          : const [Color(0xFF351D2A), Color(0xFF6A2937)]),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withOpacity(.85), width: 1.2),
        boxShadow: [BoxShadow(color: accent.withOpacity(.18), blurRadius: 14)],
      ),
      child: Row(children: [
        Image.network(image, width: 100, height: 100, fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => Icon(Icons.workspace_premium, size: 76, color: accent)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(isSvip ? 'SVIP' : 'VVIP', style: TextStyle(color: accent, fontSize: 19, fontWeight: FontWeight.w900, letterSpacing: 1)),
          Text('$days days membership', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 22),
              const SizedBox(width: 5),
              Text('$price Coins', style: const TextStyle(color: Color(0xFFFFD779), fontSize: 16, fontWeight: FontWeight.w900)),
            ],
          ),
          if (activeMembership.isNotEmpty)
            Text('ACTIVE • Expiry: ${_date(activeMembership['expires_at'])}',
              style: TextStyle(color: accent, fontSize: 10, fontWeight: FontWeight.w800)),
        ])),
        const SizedBox(width: 8),
        SizedBox(width: 78, child: FilledButton(
          onPressed: buyingId != null || coins < price ? null : () => _buy(plan),
          style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: const Color(0xFF201522)),
          child: buyingId == id ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2))
            : Text(activeMembership.isNotEmpty ? 'RENEW' : 'BUY', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11)),
        )),
      ]),
    );
  }

  Widget _benefit(IconData icon, String title, String detail, Color accent) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: accent, size: 21),
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: TextStyle(color: accent, fontWeight: FontWeight.w900, fontSize: 12)),
        Text(detail, style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.35)),
      ])),
    ]),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF191322),
    appBar: AppBar(title: const Text('SVIP & VVIP STORE'), backgroundColor: const Color(0xFF2B1C3B)),
    body: loading ? const Center(child: CircularProgressIndicator())
      : RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 28),
          const SizedBox(width: 8),
          Text('Wallet: $coins Coins', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFF292044), borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFC9A0FF))),
          child: Column(children: [
            Image.network(_svipImage, height: 148, fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Icon(Icons.diamond, color: Color(0xFFC9A0FF), size: 90)),
            const Text('SVIP • CRYSTAL PURPLE', style: TextStyle(color: Color(0xFFC9A0FF), fontSize: 17, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            _benefit(Icons.workspace_premium, 'Crystal V profile badge', 'Shown beside your name and User Level in your Profile and Live Chat while membership is active.', const Color(0xFFC9A0FF)),
            _benefit(Icons.text_fields, 'Crystal name colour', 'Glossy purple and blue name treatment while SVIP is active.', const Color(0xFFC9A0FF)),
            _benefit(Icons.chat_bubble, 'Live chat styling', 'SVIP member tag and matching crystal chat name styling.', const Color(0xFFC9A0FF)),
          ]),
        ),
        const SizedBox(height: 14),
        for (final plan in plans.where((p) => [4, 6].contains((p['id'] as num).toInt()))) _planCard(plan),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFF351D2A), borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFFF8B76))),
          child: Column(children: [
            Image.network(_vvipImage, height: 148, fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Icon(Icons.workspace_premium, color: Color(0xFFFF8B76), size: 90)),
            const Text('VVIP • DIAMOND RED', style: TextStyle(color: Color(0xFFFF8B76), fontSize: 17, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            _benefit(Icons.workspace_premium, 'Diamond V profile badge', 'Separate VVIP artwork shown beside your name and User Level in Profile and Live Chat.', const Color(0xFFFF8B76)),
            _benefit(Icons.text_fields, 'Diamond name colour', 'Glossy red and gold name treatment while VVIP is active.', const Color(0xFFFF8B76)),
            _benefit(Icons.chat_bubble, 'Live chat styling', 'VVIP member tag and matching red and gold chat name styling.', const Color(0xFFFF8B76)),
          ]),
        ),
        const SizedBox(height: 14),
        for (final plan in plans.where((p) => [7, 8, 9].contains((p['id'] as num).toInt()))) _planCard(plan),
        const SizedBox(height: 12),
        Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(
          color: const Color(0xFF24202D), borderRadius: BorderRadius.circular(12)),
          child: const Text('Membership badges and special name colours disappear automatically when their own membership expires. SVIP and VVIP are separate. Room moderation (Mute, Boot, Blacklist or removing a guest) is not included in membership and requires a separate Host appointment.',
            style: TextStyle(color: Colors.white60, fontSize: 11, height: 1.45))),
      ])),
  );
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
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(onPressed: () => _editRule(rule), icon: const Icon(Icons.edit_outlined)),
          IconButton(onPressed: () => _deleteRule(rule['id'].toString()), icon: const Icon(Icons.delete_outline, color: Colors.red)),
        ]),
      )),
    ]);
}
