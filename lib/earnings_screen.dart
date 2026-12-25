import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/zoonl_theme.dart';
import 'host_verification_screen.dart';
import 'agency_host_portals_screen.dart';
import 'cashout_screen.dart';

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
  DateTime selectedMonth = DateTime(DateTime.now().year, DateTime.now().month);
  List<Map<String, dynamic>> earnings = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> transactions = <Map<String, dynamic>>[];
  Map<String, dynamic> dashboard = <String, dynamic>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  DateTime get _nextMonth => DateTime(selectedMonth.year, selectedMonth.month + 1);

  Future<void> _load() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) {
      if (mounted) setState(() { loading = false; error = 'Please sign in again.'; });
      return;
    }
    if (mounted) setState(() { loading = true; error = null; });
    try {
      final start = selectedMonth.toUtc().toIso8601String();
      final end = _nextMonth.toUtc().toIso8601String();
      final results = await Future.wait([
        db.from('wallets').select('diamonds').eq('user_id', uid).maybeSingle(),
        db.from('streamer_earnings')
            .select('id,source_type,gross_amount,agency_commission,streamer_amount,currency,created_at')
            .eq('streamer_id', uid)
            .gte('created_at', start)
            .lt('created_at', end)
            .order('created_at', ascending: false)
            .limit(500),
        db.from('wallet_transactions')
            .select('id,transaction_type,currency,amount,description,created_at')
            .eq('user_id', uid)
            .gte('created_at', start)
            .lt('created_at', end)
            .order('created_at', ascending: false)
            .limit(100),
        db.rpc('get_my_earning_dashboard', params: {
          'p_month_start': selectedMonth.toIso8601String().split('T').first,
        }),
      ]);
      final wallet = results[0] as Map<String, dynamic>?;
      dashboard = results[3] is Map
          ? Map<String, dynamic>.from(results[3] as Map)
          : <String, dynamic>{};
      diamonds = (dashboard['diamonds_balance'] as num?)?.toInt()
          ?? (wallet?['diamonds'] as num?)?.toInt()
          ?? 0;
      earnings = (results[1] as List<dynamic>)
          .map((row) => Map<String, dynamic>.from(row as Map)).toList();
      transactions = (results[2] as List<dynamic>)
          .map((row) => Map<String, dynamic>.from(row as Map)).toList();
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  num _amount(Map<String, dynamic> row, String key) => (row[key] as num?) ?? 0;

  String _money(num value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toStringAsFixed(2);

  String _durationLabel(int minutes) {
    final hours = minutes ~/ 60;
    final remaining = minutes % 60;
    return hours > 0 ? '${hours}h ${remaining}m' : '${remaining}m';
  }

  String _monthLabel() {
    const months = ['January','February','March','April','May','June','July','August','September','October','November','December'];
    return '${months[selectedMonth.month - 1]} ${selectedMonth.year}';
  }

  String _date(dynamic value) {
    final parsed = DateTime.tryParse((value ?? '').toString());
    if (parsed == null) return 'Date unavailable';
    final local = parsed.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year}  ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  String _title(String value) => value.replaceAll('_', ' ').split(' ')
      .map((part) => part.isEmpty ? part : part[0].toUpperCase() + part.substring(1)).join(' ');

  Map<String, List<Map<String, dynamic>>> get _byCategory {
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final row in earnings) {
      final key = (row['source_type'] ?? 'earning').toString();
      grouped.putIfAbsent(key, () => <Map<String, dynamic>>[]).add(row);
    }
    return grouped;
  }

  Map<String, Map<String, num>> get _walletDeductionTotals {
    final result = <String, Map<String, num>>{};
    for (final tx in transactions) {
      final type = (tx['transaction_type'] ?? '').toString().toLowerCase();
      final currency = (tx['currency'] ?? 'UNKNOWN').toString().toUpperCase();
      final amount = _amount(tx, 'amount').abs();
      String? label;
      if (type.contains('cashout_conversion') || type.contains('exchange')) {
        label = 'EXCHANGED';
      } else if (type.contains('refund') && (type.contains('gem') || type.contains('diamond'))) {
        label = 'GEMS REFUNDING';
      } else if (type == 'other' || type == 'others') {
        label = 'OTHERS';
      }
      if (label == null) continue;
      final bucket = result.putIfAbsent(label, () => <String, num>{});
      bucket[currency] = (bucket[currency] ?? 0) + amount;
    }
    return result;
  }

  Map<String, num> get _monthlyNetTotals {
    final totals = <String, num>{};
    final buckets = <String, Map<String, num>>{};
    for (final row in earnings) {
      final currency = (row['currency'] ?? 'UNKNOWN').toString().toUpperCase();
      final type = (row['source_type'] ?? 'other').toString().toLowerCase();
      final amount = _amount(row, 'streamer_amount').abs();
      final bucket = buckets.putIfAbsent(currency, () => <String, num>{});
      String category;
      if (['gift', 'gift_earning', 'gift_earning_legacy', 'actual_earning'].contains(type)) {
        category = 'actual';
      } else if (['basic_salary', 'salary'].contains(type)) {
        category = 'salary';
      } else if (['bonus', 'daily_sending_bonus'].contains(type)) {
        category = 'bonus';
      } else if (['exchange', 'exchanged'].contains(type)) {
        category = 'exchanged';
      } else if (['gem_refund', 'gems_refund', 'gem_refunding', 'gems_refunding'].contains(type)) {
        category = 'refund';
      } else {
        category = 'others';
      }
      bucket[category] = (bucket[category] ?? 0) + amount;
    }
    for (final tx in transactions) {
      final currency = (tx['currency'] ?? 'UNKNOWN').toString().toUpperCase();
      final type = (tx['transaction_type'] ?? '').toString().toLowerCase();
      final amount = _amount(tx, 'amount').abs();
      final bucket = buckets.putIfAbsent(currency, () => <String, num>{});
      if (type.contains('cashout_conversion') || type.contains('exchange')) {
        bucket['exchanged'] = (bucket['exchanged'] ?? 0) + amount;
      } else if (type.contains('refund') && (type.contains('gem') || type.contains('diamond'))) {
        bucket['refund'] = (bucket['refund'] ?? 0) + amount;
      } else if (type == 'other' || type == 'others') {
        bucket['others'] = (bucket['others'] ?? 0) + amount;
      }
    }
    for (final entry in buckets.entries) {
      final values = entry.value;
      totals[entry.key] = (values['actual'] ?? 0) +
          (values['salary'] ?? 0) +
          (values['bonus'] ?? 0) -
          (values['exchanged'] ?? 0) -
          (values['refund'] ?? 0) -
          (values['others'] ?? 0);
    }
    return totals;
  }

  @override
  Widget build(BuildContext context) {
    final categories = _byCategory;
    final netTotals = _monthlyNetTotals;
    final liveMinutes = (dashboard['live_duration_minutes'] as num?)?.toInt() ?? 0;
    final validDays = (dashboard['valid_days'] as num?)?.toInt() ?? 0;
    final validDaysRequired = (dashboard['valid_days_required'] as num?)?.toInt() ?? 15;
    final minimumLiveMinutes = (dashboard['minimum_continuous_live_minutes'] as num?)?.toInt() ?? 60;
    final graceActive = dashboard['grace_period_active'] == true;
    final rulesEnforced = dashboard['rules_enforced'] == true;
    final actualDiamonds = (dashboard['actual_earning_diamonds'] as num?)?.toInt() ?? 0;
    final salaryTarget = (dashboard['basic_salary_target_diamonds'] as num?)?.toInt() ?? 500000;
    final salaryAmount = (dashboard['basic_salary_amount'] as num?) ?? 0;
    final salaryCurrency = (dashboard['basic_salary_currency'] ?? 'USD').toString();
    final salaryPaid = (dashboard['basic_salary_paid'] as num?) ?? 0;
    final salaryPaidCurrency = (dashboard['basic_salary_paid_currency'] ?? salaryCurrency).toString();
    final salaryLabel = salaryPaid > 0
        ? 'Paid: ${_money(salaryPaid)} $salaryPaidCurrency • Target: $salaryTarget Diamonds'
        : salaryAmount > 0
            ? 'Configured: ${_money(salaryAmount)} $salaryCurrency • Target: $salaryTarget Diamonds'
            : 'Target: $salaryTarget Diamonds • Salary amount awaits Owner setup';
    final ledgerRows = (dashboard['earnings'] as List?)
        ?.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList() ?? <Map<String, dynamic>>[];
    num ledgerTotal(String key) {
      num total = 0;
      for (final row in ledgerRows) {
        final metadata = row['metadata'] is Map
            ? Map<String, dynamic>.from(row['metadata'] as Map)
            : <String, dynamic>{};
        total += (metadata[key] as num?) ?? 0;
      }
      return total;
    }
    final splitGrossCoins = ledgerTotal('creator_remuneration_coins');
    final splitHostCoins = ledgerTotal('streamer_coins');
    final splitAgencyCoins = ledgerTotal('agency_commission_coins');
    final splitPlatformCoins = ledgerTotal('platform_retained_coins');
    final splitGrossUsd = ledgerTotal('gross_usd');
    final splitHostUsd = ledgerTotal('streamer_usd');
    final splitAgencyUsd = ledgerTotal('agency_commission_usd');
    final splitPlatformUsd = ledgerTotal('platform_retained_usd');
    final splitHostPercent = splitGrossCoins <= 0 ? 0.0 : splitHostCoins / splitGrossCoins * 100;
    final splitAgencyPercent = splitGrossCoins <= 0 ? 0.0 : splitAgencyCoins / splitGrossCoins * 100;
    final splitPlatformPercent = splitGrossCoins <= 0 ? 0.0 : splitPlatformCoins / splitGrossCoins * 100;
    final dailyLive = (dashboard['daily_live'] as List?)
        ?.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList() ?? <Map<String, dynamic>>[];
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text('Earnings')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                gradient: const LinearGradient(colors: [Color(0xFF7651A8), Color(0xFF35AFA7)]),
                border: Border.all(color: ZoonlTheme.border),
              ),
              child: Row(children: [
                Image.network(
                  'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/1796822950882.png',
                  width: 58, height: 58, fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(Icons.diamond, color: Colors.white, size: 42),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('DIAMOND BALANCE', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: .8)),
                  const SizedBox(height: 4),
                  if (loading) const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  else Text(diamonds.toString(), style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
                  const Text('Available Diamonds', style: TextStyle(color: Colors.white70, fontSize: 11)),
                ])),
              ]),
            ),
            const SizedBox(height: 12),
            Card(
              color: Colors.white.withOpacity(.94),
              child: ListTile(
                leading: const Icon(Icons.person_pin_circle_rounded, color: Color(0xFF8B5CF6), size: 30),
                title: const Text('Official Host Portal',
                    style: TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w800)),
                subtitle: const Text('Direct or Agency registration, application status and official Agency ID',
                    style: TextStyle(color: ZoonlTheme.textSecondary, fontSize: 11)),
                trailing: const Icon(Icons.chevron_right, color: Color(0xFF8B5CF6)),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const OfficialHostPortalScreen(),
                )),
              ),
            ),
            const SizedBox(height: 8),
            Card(
              color: Colors.white.withOpacity(.94),
              child: ListTile(
                leading: const Icon(Icons.business_center_rounded, color: Color(0xFF8B5CF6), size: 30),
                title: const Text('Official Agency Portal',
                    style: TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w800)),
                subtitle: const Text('Agency application, official Agency ID card, host directory and separate control popup',
                    style: TextStyle(color: ZoonlTheme.textSecondary, fontSize: 11)),
                trailing: const Icon(Icons.chevron_right, color: Color(0xFF8B5CF6)),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const OfficialAgencyPortalScreen(),
                )),
              ),
            ),
            const SizedBox(height: 8),
            Card(
              color: Colors.white.withOpacity(.94),
              child: ListTile(
                leading: const Icon(Icons.verified_user_rounded, color: Color(0xFF8B5CF6), size: 30),
                title: const Text('Verify Your ID',
                    style: TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w800)),
                subtitle: const Text('Submit front ID, back ID and selfie with ID for adult verification',
                    style: TextStyle(color: ZoonlTheme.textSecondary, fontSize: 11)),
                trailing: const Icon(Icons.chevron_right, color: Color(0xFF8B5CF6)),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const HostVerificationScreen(),
                )),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: Colors.white.withOpacity(.92), borderRadius: BorderRadius.circular(15)),
              child: Row(children: [
                IconButton(
                  onPressed: loading ? null : () {
                    setState(() => selectedMonth = DateTime(selectedMonth.year, selectedMonth.month - 1));
                    _load();
                  },
                  icon: const Icon(Icons.chevron_left, color: ZoonlTheme.textPrimary),
                ),
                Expanded(child: Text(_monthLabel(), textAlign: TextAlign.center,
                  style: const TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w900))),
                IconButton(
                  onPressed: loading || !_nextMonth.isAfter(DateTime.now()) ? null : () {
                    setState(() => selectedMonth = DateTime(selectedMonth.year, selectedMonth.month + 1));
                    _load();
                  },
                  icon: const Icon(Icons.chevron_right, color: ZoonlTheme.textPrimary),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            if (error != null)
              Card(child: ListTile(
                title: const Text('Earnings could not be loaded'),
                subtitle: Text(error!),
                trailing: IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
              )),
            _sectionTitle('MONTHLY SUMMARY'),
            _summaryCard(
              'Actual Earning',
              loading ? 'Loading…' : '${actualDiamonds} Diamonds',
              Icons.trending_up_rounded,
            ),
            if (!loading && splitGrossCoins > 0)
              Card(
                color: Colors.white.withOpacity(.96),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('AUTOMATIC EARNING SPLIT', style: TextStyle(fontWeight: FontWeight.w900, color: ZoonlTheme.textPrimary)),
                    const SizedBox(height: 6),
                    Text('Total gross: ${_money(splitGrossCoins)} Coins • ${splitGrossUsd.toStringAsFixed(2)} USD'),
                    const Divider(height: 18),
                    ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text('Your Host share • ${splitHostPercent.toStringAsFixed(1)}%'), trailing: Text('${_money(splitHostCoins)} Coins • ${splitHostUsd.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w900))),
                    ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text('Agency share • ${splitAgencyPercent.toStringAsFixed(1)}%'), trailing: Text('${_money(splitAgencyCoins)} Coins • ${splitAgencyUsd.toStringAsFixed(2)}')),
                    ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text('Owner / Platform share • ${splitPlatformPercent.toStringAsFixed(1)}%'), trailing: Text('${_money(splitPlatformCoins)} Coins • ${splitPlatformUsd.toStringAsFixed(2)}')),
                    const Text('The split is recorded automatically when each eligible gift transaction completes. USD values use the configured Coins/USD rate.', style: TextStyle(fontSize: 10, color: ZoonlTheme.textSecondary)),
                  ]),
                ),
              ),
            const SizedBox(height: 9),
            Row(children: [
              Expanded(child: _metricCard(
                'Live Duration',
                loading ? 'Loading…' : _durationLabel(liveMinutes),
                Icons.timer_outlined,
              )),
              const SizedBox(width: 9),
              Expanded(child: _metricCard(
                'Valid Days',
                loading ? 'Loading…' : rulesEnforced
                    ? '${validDays} / ${validDaysRequired}'
                    : graceActive ? '${validDays} recorded • Grace period' : '${validDays} recorded',
                Icons.calendar_month_outlined,
              )),
            ]),
            const SizedBox(height: 9),
            _summaryCard('Estimated Basic Salary', salaryLabel, Icons.workspace_premium_outlined),
            _summaryCard(
              'Expected Earnings Target',
              '${salaryTarget} Diamonds',
              Icons.flag_outlined,
            ),
            Card(
              color: Colors.white.withOpacity(.95),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('BASIC SALARY PROGRESS', style: TextStyle(fontWeight: FontWeight.w900, color: ZoonlTheme.textPrimary)),
                  const SizedBox(height: 12),
                  _progressRow('Actual earning • Diamonds', actualDiamonds, salaryTarget),
                  _progressRow('Live duration • Minutes', liveMinutes, validDaysRequired * minimumLiveMinutes),
                  _progressRow('Valid live days', validDays, validDaysRequired),
                ]),
              ),
            ),
            _summaryCard(
              'Monthly Net Earnings',
              netTotals.isEmpty
                  ? 'No monthly settlement records yet.'
                  : netTotals.entries.map((e) => '${_money(e.value)} ${e.key}').join('  •  '),
              Icons.account_balance_wallet_rounded,
            ),
            const Text(
              'Formula: Actual Earning + Basic Salary + Bonuses − Exchanged − Gems Refunding − Others',
              style: TextStyle(fontSize: 10, color: ZoonlTheme.textSecondary),
            ),
            Card(
              color: Colors.white.withOpacity(.95),
              child: ListTile(
                leading: const Icon(Icons.account_balance_wallet_outlined, color: Color(0xFF8B5CF6), size: 30),
                title: const Text('Cash Out & Withdrawal', style: TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w900)),
                subtitle: const Text('Convert Diamonds to your currency wallet, then submit a private withdrawal request.', style: TextStyle(color: ZoonlTheme.textSecondary, fontSize: 11)),
                trailing: const Icon(Icons.chevron_right, color: Color(0xFF8B5CF6)),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const CashOutScreen(),
                )),
              ),
            ),
            if (graceActive)
              _summaryCard(
                'Grace Period',
                'Your individual grace period is active. Earnings and Gifts are recorded while Valid Day rules are not used to block Cash Out.',
                Icons.hourglass_bottom_rounded,
              )
            else if (rulesEnforced)
              _summaryCard(
                'Monthly Earning Rules',
                '${validDaysRequired} Valid Days are required. Each Valid Day needs one continuous ${dashboard['minimum_continuous_live_minutes'] ?? 60}-minute Live session.',
                Icons.rule_rounded,
              ),
            const SizedBox(height: 18),
            _sectionTitle('EARNING BREAKDOWN'),
            if (loading)
              const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
            else if (categories.isEmpty)
              _emptyCard('No earning records for this month yet.')
            else
              ...categories.entries.map((entry) {
                final currencyTotals = <String, num>{};
                for (final row in entry.value) {
                  final currency = (row['currency'] ?? 'UNKNOWN').toString().toUpperCase();
                  currencyTotals[currency] = (currencyTotals[currency] ?? 0) + _amount(row, 'streamer_amount');
                }
                return _summaryCard(
                  _title(entry.key),
                  currencyTotals.entries.map((e) => '${_money(e.value)} ${e.key}').join('  •  '),
                  Icons.receipt_long_rounded,
                );
              }),
            for (final entry in _walletDeductionTotals.entries)
              _summaryCard(
                entry.key,
                entry.value.entries.map((e) => '${_money(e.value)} ${e.key}').join('  •  '),
                Icons.remove_circle_outline,
              ),
            const SizedBox(height: 18),
            _sectionTitle('DAILY EARNING RECORDS'),
            if (!loading && earnings.isEmpty)
              _emptyCard('Daily earning records will appear here when the earning ledger records them.')
            else
              ...earnings.map((row) => Card(
                color: Colors.white.withOpacity(.93),
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const Icon(Icons.diamond_outlined, color: Color(0xFF8B5CF6)),
                  title: Text(_title((row['source_type'] ?? 'earning').toString()),
                    style: const TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w800)),
                  subtitle: Text(_date(row['created_at']), style: const TextStyle(color: ZoonlTheme.textSecondary, fontSize: 11)),
                  trailing: Text('${_money(_amount(row, 'streamer_amount'))} ${(row['currency'] ?? '').toString().toUpperCase()}',
                    style: const TextStyle(color: Color(0xFF168653), fontWeight: FontWeight.w900)),
                ),
              )),
            const SizedBox(height: 18),
            _sectionTitle('LIVE TIME & VALID DAYS'),
            if (!loading && dailyLive.isEmpty)
              _emptyCard('Live session duration will appear here after a session is recorded.')
            else
              ...dailyLive.map((row) => _summaryCard(
                (row['date'] ?? 'Live day').toString(),
                '${row['total_minutes'] ?? 0} minutes total • ${row['longest_continuous_minutes'] ?? 0} minutes continuous • ${row['valid_day'] == true ? 'Valid Day' : 'Not a Valid Day'}',
                Icons.timer_outlined,
              )),
            const SizedBox(height: 18),
            _sectionTitle('WALLET ACTIVITY'),
            if (!loading && transactions.isEmpty)
              _emptyCard('No wallet activity recorded for this month.')
            else
              ...transactions.map((row) {
                final amount = _amount(row, 'amount');
                final positive = amount >= 0;
                final description = (row['description'] ?? _title((row['transaction_type'] ?? 'Wallet transaction').toString())).toString();
                return Card(
                  color: Colors.white.withOpacity(.93),
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: Icon(positive ? Icons.south_west : Icons.north_east,
                      color: positive ? const Color(0xFF168653) : const Color(0xFFD34B58)),
                    title: Text(description, style: const TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w700)),
                    subtitle: Text(_date(row['created_at']), style: const TextStyle(color: ZoonlTheme.textSecondary, fontSize: 11)),
                    trailing: Text('${positive ? '+' : ''}${_money(amount)} ${(row['currency'] ?? '').toString().toUpperCase()}',
                      style: TextStyle(color: positive ? const Color(0xFF168653) : const Color(0xFFD34B58), fontWeight: FontWeight.w900)),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String value) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Text(value, style: const TextStyle(color: Color(0xFFBFA8F2), fontWeight: FontWeight.w900, letterSpacing: .6)),
  );

  Widget _progressRow(String label, int value, int target) {
    final progress = target <= 0 ? 0.0 : (value / target).clamp(0.0, 1.0).toDouble();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 11, color: ZoonlTheme.textSecondary))),
          Text('$value / $target', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: ZoonlTheme.textPrimary)),
        ]),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: LinearProgressIndicator(value: progress, minHeight: 7, backgroundColor: const Color(0xFFEAE3F3)),
        ),
      ]),
    );
  }

  Widget _summaryCard(String title, String value, IconData icon) => Card(
    color: Colors.white.withOpacity(.94),
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      leading: Icon(icon, color: const Color(0xFF8B5CF6)),
      title: Text(title, style: const TextStyle(color: ZoonlTheme.textSecondary, fontSize: 11, fontWeight: FontWeight.w700)),
      subtitle: Text(value, style: const TextStyle(color: ZoonlTheme.textPrimary, fontSize: 16, fontWeight: FontWeight.w900)),
    ),
  );

  Widget _metricCard(String title, String value, IconData icon) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(color: Colors.white.withOpacity(.94), borderRadius: BorderRadius.circular(15)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: const Color(0xFF8B5CF6)),
      const SizedBox(height: 8),
      Text(title, style: const TextStyle(color: ZoonlTheme.textSecondary, fontSize: 11, fontWeight: FontWeight.w700)),
      const SizedBox(height: 3),
      Text(value, style: const TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w900)),
    ]),
  );

  Widget _emptyCard(String value) => Card(
    color: Colors.white.withOpacity(.90),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Text(value, style: const TextStyle(color: ZoonlTheme.textSecondary)),
    ),
  );
}
