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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final uid = db.auth.currentUser?.id;
      if (uid == null) throw Exception('Please sign in again.');
      final row = await db.from('wallets').select('diamonds')
          .eq('user_id', uid).maybeSingle();
      diamonds = (row?['diamonds'] as num?)?.toInt() ?? 0;
      error = null;
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => loading = false);
    }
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
                  const Text('DIAMONDS EARNED',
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
                  const Text('Streamer earnings are kept separate from Coins and Top Up.',
                      style: TextStyle(color: Colors.white)),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Card(
              color: Colors.white,
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Earnings history and time-based reports will appear here when that section is added. Your Diamonds balance is read directly from the existing wallet.',
                  style: TextStyle(color: ZoonlTheme.textSecondary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
