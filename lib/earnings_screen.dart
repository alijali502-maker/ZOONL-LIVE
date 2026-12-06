import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/zoonl_theme.dart';

class EarningsScreen extends StatefulWidget {
  const EarningsScreen({super.key});

  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<EarningsScreen> {
  final SupabaseClient db = Supabase.instance.client;
  bool loading = true;
  String? error;
  int diamonds = 0;
  List<Map<String, dynamic>> transactions = <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) {
      if (mounted) setState(() { loading = false; error = 'Please sign in again.'; });
      return;
    }
    if (mounted) setState(() { loading = true; error = null; });
    try {
      final results = await Future.wait([
        db.from('wallets').select('diamonds').eq('user_id', uid).maybeSingle(),
        db.from('wallet_transactions')
            .select('id,transaction_type,currency,amount,description,created_at')
            .eq('user_id', uid)
            .order('created_at', ascending: false)
            .limit(50),
      ]);
      final wallet = results[0] as Map<String, dynamic>?;
      final rows = results[1] as List<dynamic>;
      diamonds = (wallet?['diamonds'] as num?)?.toInt() ?? 0;
      transactions = rows.map((row) => Map<String, dynamic>.from(row as Map)).toList();
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String _label(Map<String, dynamic> row) {
    final description = (row['description'] ?? '').toString().trim();
    if (description.isNotEmpty) return description;
    return (row['transaction_type'] ?? 'Wallet transaction')
        .toString().replaceAll('_', ' ').split(' ')
        .map((part) => part.isEmpty ? part : part[0].toUpperCase() + part.substring(1))
        .join(' ');
  }

  String _date(dynamic value) {
    final parsed = DateTime.tryParse((value ?? '').toString());
    if (parsed == null) return 'Date unavailable';
    final local = parsed.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year}  ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text('Earnings')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(
                  colors: [Color(0xFFB794F6), Color(0xFF35C6D0)],
                ),
                border: Border.all(color: ZoonlTheme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('DIAMONDS BALANCE',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  if (loading)
                    const CircularProgressIndicator(color: Colors.white)
                  else if (error != null)
                    Text(error!, style: const TextStyle(color: Colors.white))
                  else
                    Text(diamonds.toString(),
                        style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  const Text('Diamonds are shown separately from Coins.',
                      style: TextStyle(color: Colors.white)),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('TRANSACTION HISTORY',
                    style: TextStyle(color: Color(0xFFBFA8F2), fontWeight: FontWeight.w900)),
                IconButton(
                  tooltip: 'Refresh',
                  onPressed: loading ? null : _load,
                  icon: const Icon(Icons.refresh, color: Colors.white70),
                ),
              ],
            ),
            if (loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (error != null)
              Card(
                child: ListTile(
                  title: const Text('Could not load wallet history'),
                  subtitle: Text(error!),
                  trailing: IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
                ),
              )
            else if (transactions.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('No wallet transactions have been recorded yet.',
                      style: TextStyle(color: ZoonlTheme.textSecondary)),
                ),
              )
            else
              ...transactions.map((row) {
                final currency = (row['currency'] ?? '').toString().toUpperCase();
                final amount = (row['amount'] as num?)?.toInt() ?? 0;
                final positive = amount >= 0;
                return Card(
                  color: Colors.white.withOpacity(.92),
                  margin: const EdgeInsets.only(bottom: 9),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: positive ? const Color(0x1F22A06B) : const Color(0x1FE05A67),
                      child: Icon(
                        positive ? Icons.south_west : Icons.north_east,
                        color: positive ? const Color(0xFF168653) : const Color(0xFFD34B58),
                      ),
                    ),
                    title: Text(_label(row),
                        style: const TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w700)),
                    subtitle: Text(_date(row['created_at']),
                        style: const TextStyle(color: ZoonlTheme.textSecondary, fontSize: 12)),
                    trailing: Text(
                      '${positive ? '+' : ''}$amount $currency',
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: positive ? const Color(0xFF168653) : const Color(0xFFD34B58),
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
