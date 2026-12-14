import 'package:flutter/material.dart' as material;
import 'package:flutter/services.dart';

import 'core/backend.dart';

class OwnerEarningSettingsScreen extends StatefulWidget {
  const OwnerEarningSettingsScreen({super.key});

  @override
  State<OwnerEarningSettingsScreen> createState() => _OwnerEarningSettingsScreenState();
}

class _OwnerEarningSettingsScreenState extends State<OwnerEarningSettingsScreen> {
  final Map<String, TextEditingController> _fields = {
    'grace_period_months': TextEditingController(text: '2'),
    'valid_days_required': TextEditingController(text: '15'),
    'minimum_continuous_live_minutes': TextEditingController(text: '60'),
    'daily_sending_threshold_coins': TextEditingController(text: '2000000'),
    'daily_sending_bonus_diamonds': TextEditingController(text: '50000'),
    'direct_host_share_percent': TextEditingController(text: '70'),
    'cashout_minimum_usd': TextEditingController(text: '50'),
    'diamonds_per_usd': TextEditingController(text: '100'),
    'coins_per_usd': TextEditingController(text: '4500'),
    'basic_salary_target_diamonds': TextEditingController(text: '500000'),
    'basic_salary_amount': TextEditingController(text: '0'),
    'basic_salary_currency': TextEditingController(text: 'USD'),
  };

  bool _loading = true;
  bool _saving = false;
  bool _rulesEnabled = true;
  bool _rateEnabled = true;
  static const Map<String, String> _countryCurrencies = {
    'United Arab Emirates': 'AED', 'Pakistan': 'PKR', 'Saudi Arabia': 'SAR',
    'United States': 'USD', 'India': 'INR', 'United Kingdom': 'GBP',
    'Eurozone': 'EUR', 'Qatar': 'QAR', 'Kuwait': 'KWD', 'Bahrain': 'BHD',
    'Oman': 'OMR', 'Bangladesh': 'BDT', 'Nepal': 'NPR', 'Sri Lanka': 'LKR',
    'Philippines': 'PHP', 'Malaysia': 'MYR', 'Singapore': 'SGD', 'Turkey': 'TRY',
    'Egypt': 'EGP', 'South Africa': 'ZAR', 'Indonesia': 'IDR', 'Thailand': 'THB',
    'Japan': 'JPY', 'China': 'CNY', 'Canada': 'CAD', 'Australia': 'AUD',
    'Switzerland': 'CHF', 'New Zealand': 'NZD'
  };
  String _selectedCurrencyCountry = 'United Arab Emirates';
  final TextEditingController _currencyCode = TextEditingController(text: 'AED');
  final TextEditingController _usdPerUnit = TextEditingController();
  List<Map<String, dynamic>> _currencyRates = [];
  List<Map<String, dynamic>> _resetRequests = [];
  Map<String, dynamic> _ownerReport = <String, dynamic>{};
  Map<String, dynamic> _cashoutAudit = <String, dynamic>{};
  DateTime _reportMonth = DateTime.now();
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    _currencyCode.dispose();
    _usdPerUnit.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await Backend.client.rpc('get_zoonl_earning_settings');
      if (raw is! Map) throw StateError('Owner settings response is invalid.');
      final data = Map<String, dynamic>.from(raw);
      _rulesEnabled = data['earning_rules_enabled'] == true;
      final rates = data['payout_currency_rates'];
      _currencyRates = rates is List
          ? rates.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
          : <Map<String, dynamic>>[];
      final resetsRaw = await Backend.client.rpc('get_owner_cashout_password_reset_requests');
      _resetRequests = resetsRaw is List
          ? resetsRaw.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
          : <Map<String, dynamic>>[];
      final monthStart = DateTime(_reportMonth.year, _reportMonth.month).toIso8601String().split('T').first;
      final reportRaw = await Backend.client.rpc('get_owner_zoonl_earning_report', params: {
        'p_month_start': monthStart,
      });
      _ownerReport = reportRaw is Map
          ? Map<String, dynamic>.from(reportRaw)
          : <String, dynamic>{};
      final auditRaw = await Backend.client.rpc('get_owner_cashout_audit_report', params: {'p_limit': 50});
      _cashoutAudit = auditRaw is Map
          ? Map<String, dynamic>.from(auditRaw)
          : <String, dynamic>{};
      for (final entry in _fields.entries) {
        final value = data[entry.key];
        if (value != null) entry.value.text = value.toString();
      }
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveRate() async {
    final code = _currencyCode.text.trim().toUpperCase();
    final rate = double.tryParse(_usdPerUnit.text.trim());
    final validCode = code.length == 3 && code.codeUnits.every((value) => value >= 65 && value <= 90);
    if (!validCode || rate == null || rate <= 0) {
      material.ScaffoldMessenger.of(context).showSnackBar(
        const material.SnackBar(content: material.Text('Enter a valid 3-letter currency code and USD-per-unit rate.')),
      );
      return;
    }
    try {
      await Backend.client.rpc('owner_upsert_zoonl_payout_currency_rate', params: {
        'p_currency_code': code,
        'p_usd_per_unit': rate,
        'p_enabled': _rateEnabled,
      });
      _currencyCode.clear();
      _usdPerUnit.clear();
      await _load();
      if (mounted) material.ScaffoldMessenger.of(context).showSnackBar(material.SnackBar(content: material.Text(code + ' payout rate saved.')));
    } catch (e) {
      if (mounted) material.ScaffoldMessenger.of(context).showSnackBar(material.SnackBar(content: material.Text('Rate was not saved: ' + e.toString())));
    }
  }

  Future<void> _clearPassword(Map<String, dynamic> request) async {
    final userId = request['user_id']?.toString();
    if (userId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => material.AlertDialog(
        title: const material.Text('Clear Cash Out Password?'),
        content: const material.Text('Only continue after verifying this account holder. The user will then create a new Cash Out password.'),
        actions: [
          material.TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const material.Text('Cancel')),
          material.FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const material.Text('Clear Password')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await Backend.client.rpc('owner_clear_zoonl_cashout_password', params: {'p_user_id': userId});
      await _load();
      if (mounted) material.ScaffoldMessenger.of(context).showSnackBar(const material.SnackBar(content: material.Text('Old Cash Out password cleared.')));
    } catch (e) {
      if (mounted) material.ScaffoldMessenger.of(context).showSnackBar(material.SnackBar(content: material.Text('Password reset failed: ' + e.toString())));
    }
  }

  Future<void> _shiftReportMonth(int amount) async {
    final next = DateTime(_reportMonth.year, _reportMonth.month + amount);
    final current = DateTime.now();
    if (next.year > current.year || (next.year == current.year && next.month > current.month)) return;
    setState(() => _reportMonth = next);
    await _load();
  }

  Future<void> _showHostDailyReport(Map<String, dynamic> host) async {
    final raw = host['daily_records'];
    final records = raw is List
        ? raw.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
        : <Map<String, dynamic>>[];
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => material.AlertDialog(
        title: material.Text((host['display_name'] ?? 'ZOONL Host').toString() + ' • Daily Ledger'),
        content: material.SizedBox(
          width: 460,
          child: records.isEmpty
              ? const material.Text('No daily earning records for this month.')
              : material.SingleChildScrollView(
                  child: material.Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final row in records)
                        material.ListTile(
                          title: material.Text((row['date'] ?? '').toString()),
                          subtitle: material.Text('Gross: ' + (row['gross_diamonds'] ?? 0).toString() +
                              ' • Agency: ' + (row['agency_commission_diamonds'] ?? 0).toString()),
                          trailing: material.Text((row['host_earning_diamonds'] ?? 0).toString() + ' Diamonds'),
                        ),
                    ],
                  ),
                ),
        ),
        actions: [material.TextButton(onPressed: () => Navigator.pop(dialogContext), child: const material.Text('CLOSE'))],
      ),
    );
  }

  Future<void> _processSalary() async {
    final monthStart = DateTime(_reportMonth.year, _reportMonth.month).toIso8601String().split('T').first;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => material.AlertDialog(
        title: const material.Text('Process Basic Salary?'),
        content: material.Text('Run the idempotent Basic Salary settlement for ' + monthStart + '. Eligible approved adult hosts will be credited once.'),
        actions: [
          material.TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const material.Text('Cancel')),
          material.FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const material.Text('Process Month')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _saving = true);
    try {
      final raw = await Backend.client.rpc('process_zoonl_monthly_basic_salary', params: {'p_month_start': monthStart});
      final result = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      if (mounted) {
        final message = result['reason'] != null
            ? result['reason'].toString().replaceAll('_', ' ')
            : 'Processed: ' + (result['processed'] ?? 0).toString() + ' • Skipped: ' + (result['skipped'] ?? 0).toString();
        material.ScaffoldMessenger.of(context).showSnackBar(material.SnackBar(content: material.Text(message)));
      }
      await _load();
    } catch (e) {
      if (mounted) material.ScaffoldMessenger.of(context).showSnackBar(material.SnackBar(content: material.Text('Salary settlement failed: ' + e.toString())));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
  int _int(String key) => int.parse(_fields[key]!.text.trim());
  double _double(String key) => double.parse(_fields[key]!.text.trim());
  Future<void> _save() async {
    if (_saving) return;
    try {
      final settings = <String, dynamic>{
        'earning_rules_enabled': _rulesEnabled,
        'grace_period_months': _int('grace_period_months'),
        'valid_days_required': _int('valid_days_required'),
        'minimum_continuous_live_minutes': _int('minimum_continuous_live_minutes'),
        'daily_sending_threshold_coins': _int('daily_sending_threshold_coins'),
        'daily_sending_bonus_diamonds': _int('daily_sending_bonus_diamonds'),
        'direct_host_share_percent': _double('direct_host_share_percent'),
        'cashout_minimum_usd': _double('cashout_minimum_usd'),
        'diamonds_per_usd': _double('diamonds_per_usd'),
        'coins_per_usd': _double('coins_per_usd'),
        'basic_salary_target_diamonds': _int('basic_salary_target_diamonds'),
        'basic_salary_amount': _double('basic_salary_amount'),
        'basic_salary_currency': _fields['basic_salary_currency']!.text.trim().toUpperCase(),
      };
      if (_int('grace_period_months') < 0 || _int('grace_period_months') > 12 ||
          _int('valid_days_required') < 0 || _int('valid_days_required') > 31 ||
          _int('minimum_continuous_live_minutes') < 1 ||
          _int('daily_sending_threshold_coins') <= 0 ||
          _int('daily_sending_bonus_diamonds') < 0 ||
          _double('direct_host_share_percent') < 0 ||
          _double('direct_host_share_percent') > 100 ||
          _double('cashout_minimum_usd') < 0 ||
          _double('diamonds_per_usd') <= 0 ||
          _double('coins_per_usd') <= 0 ||
          _int('basic_salary_target_diamonds') < 0 ||
          _double('basic_salary_amount') < 0 ||
          settings['basic_salary_currency'] == '') {
        throw const FormatException('One or more settings are outside the allowed range.');
      }
      setState(() => _saving = true);
      await Backend.client.rpc('owner_update_zoonl_earning_settings', params: {
        'p_settings': settings,
      });
      if (!mounted) return;
      material.ScaffoldMessenger.of(context).showSnackBar(
        const material.SnackBar(content: material.Text('Earning rules and salary settings saved.')),
      );
      await _load();
    } on FormatException catch (e) {
      if (mounted) {
        material.ScaffoldMessenger.of(context).showSnackBar(
          material.SnackBar(content: material.Text(e.message)),
        );
      }
    } catch (e) {
      if (mounted) {
        material.ScaffoldMessenger.of(context).showSnackBar(
          material.SnackBar(content: material.Text('Settings were not saved: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(String key, String label, {bool decimal = false, bool numeric = true, String? helper}) {
    return material.Padding(
      padding: const material.EdgeInsets.only(bottom: 12),
      child: material.TextField(
        controller: _fields[key],
        keyboardType: numeric ? TextInputType.numberWithOptions(decimal: decimal) : TextInputType.text,
        inputFormatters: numeric
            ? [FilteringTextInputFormatter.allow(decimal ? RegExp(r'[0-9.]') : RegExp(r'[0-9]'))]
            : [],
        decoration: material.InputDecoration(
          labelText: label,
          helperText: helper,
          border: material.OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          filled: true,
          fillColor: material.Colors.white,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isCurrentReportMonth = _reportMonth.year == now.year && _reportMonth.month == now.month;
    return material.Scaffold(
      appBar: material.AppBar(
        title: const material.Text('Owner Earning Controls'),
        actions: [
          material.IconButton(onPressed: _loading ? null : _load, icon: const material.Icon(material.Icons.refresh)),
        ],
      ),
      body: _loading
          ? const material.Center(child: material.CircularProgressIndicator())
          : material.ListView(
              padding: const material.EdgeInsets.all(16),
              children: [
                if (_error != null)
                  material.Card(child: material.ListTile(
                    title: const material.Text('Settings could not be loaded'),
                    subtitle: material.Text(_error!),
                  )),
                material.Card(
                  child: material.SwitchListTile(
                    value: _rulesEnabled,
                    onChanged: (value) => setState(() => _rulesEnabled = value),
                    title: const material.Text('Enable monthly earning rules', style: material.TextStyle(fontWeight: material.FontWeight.w800)),
                    subtitle: const material.Text('When disabled, Valid Days and grace-period rules do not block earning access. All earning records continue.'),
                  ),
                ),
                const material.SizedBox(height: 12),
                const material.Text('HOST ELIGIBILITY', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.SizedBox(height: 8),
                _field('grace_period_months', 'Individual grace period (months)', helper: 'Starts from each host registration date.'),
                _field('valid_days_required', 'Valid Days required per month'),
                _field('minimum_continuous_live_minutes', 'Minimum continuous Live minutes per Valid Day', helper: 'An interrupted session does not count as a Valid Day.'),
                const material.SizedBox(height: 8),
                const material.Text('DAILY SENDING BONUS', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.SizedBox(height: 8),
                _field('daily_sending_threshold_coins', 'Daily received sending threshold (Coins)'),
                _field('daily_sending_bonus_diamonds', 'Daily bonus (Diamonds)'),
                const material.SizedBox(height: 8),
                const material.Text('EARNING SHARES', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.SizedBox(height: 8),
                _field('direct_host_share_percent', 'Direct / Main Branch host share (%)', decimal: true),
                const material.Text('Agency host commission is controlled separately for each approved agency in the Agency Registry.', style: material.TextStyle(fontSize: 11, color: material.Colors.black54)),
                const material.SizedBox(height: 16),
                const material.Text('COIN PURCHASE RATE', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.SizedBox(height: 8),
                _field('coins_per_usd', 'Coins per USD', decimal: true, helper: 'Global owner-controlled rate for all new top-ups. Initial rate: USD 100 = 450,000 Coins. Existing completed receipts keep their saved rate.'),
                const material.SizedBox(height: 12),
                const material.Text('CASH OUT AND CONVERSION', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.SizedBox(height: 8),
                _field('cashout_minimum_usd', 'Minimum Cash Out (USD)', decimal: true),
                _field('diamonds_per_usd', 'Diamonds per USD', decimal: true, helper: 'Used for the USD equivalent. Other payout currencies need their own verified rates before activation.'),
                const material.SizedBox(height: 8),
                const material.Text('BASIC SALARY', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.SizedBox(height: 8),
                _field('basic_salary_target_diamonds', 'Basic Salary earning target (Diamonds)'),
                _field('basic_salary_amount', 'Basic Salary amount', decimal: true, helper: 'Keep 0 until the actual salary amount is approved.'),
                _field('basic_salary_currency', 'Basic Salary currency', numeric: false),
                const material.SizedBox(height: 8),
                const material.Text('Monthly Basic Salary is settled automatically on the first day of each month. Owner can safely run a completed month again; duplicate credits are blocked.', style: material.TextStyle(fontSize: 11, color: material.Colors.black54)),
                material.OutlinedButton.icon(
                  onPressed: _saving || isCurrentReportMonth ? null : _processSalary,
                  icon: const material.Icon(material.Icons.payments_outlined),
                  label: const material.Text('Process Selected Month Basic Salary'),
                ),
                const material.SizedBox(height: 18),
                const material.Text('OWNER MONTHLY HOST & AGENCY REPORT', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                material.Row(children: [
                  material.IconButton(onPressed: () => _shiftReportMonth(-1), icon: const material.Icon(material.Icons.chevron_left)),
                  material.Expanded(child: material.Center(child: material.Text(_reportMonth.year.toString() + '-' + _reportMonth.month.toString().padLeft(2, '0'), style: const material.TextStyle(fontWeight: material.FontWeight.w900)))),
                  material.IconButton(onPressed: (_reportMonth.year == DateTime.now().year && _reportMonth.month == DateTime.now().month) ? null : () => _shiftReportMonth(1), icon: const material.Icon(material.Icons.chevron_right)),
                ]),
                if (_ownerReport['totals'] is Map) ...[
                  material.Card(child: material.ListTile(title: const material.Text('Gross Diamonds'), trailing: material.Text(((_ownerReport['totals'] as Map)['gross_diamonds'] ?? 0).toString()))),
                  material.Card(child: material.ListTile(title: const material.Text('Agency Commission Diamonds'), trailing: material.Text(((_ownerReport['totals'] as Map)['agency_commission_diamonds'] ?? 0).toString()))),
                  material.Card(child: material.ListTile(title: const material.Text('Host Earnings Diamonds'), trailing: material.Text(((_ownerReport['totals'] as Map)['host_earning_diamonds'] ?? 0).toString()))),
                  material.Card(child: material.ListTile(title: const material.Text('Owner / Platform Share Diamonds'), trailing: material.Text(((_ownerReport['totals'] as Map)['platform_retained_diamonds'] ?? 0).toString()))),
                  material.Card(child: material.ListTile(title: const material.Text('Owner / Platform Share USD'), trailing: material.Text('USD ' + (((_ownerReport['totals'] as Map)['platform_retained_usd'] ?? 0) as num).toStringAsFixed(2), style: const material.TextStyle(fontWeight: material.FontWeight.w900, color: material.Colors.teal)))),
                ],
                if (((_ownerReport['salary_payments'] as List?) ?? const <dynamic>[]).isNotEmpty) ...[
                  const material.Text('BASIC SALARY PAID', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                  for (final salary in ((_ownerReport['salary_payments'] as List?) ?? const <dynamic>[]).whereType<Map>())
                    material.Card(child: material.ListTile(title: material.Text((salary['currency'] ?? '').toString()), trailing: material.Text((salary['amount'] ?? 0).toString()))),
                ],
                const material.Text('BRANCH TOTALS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final branch in ((_ownerReport['branches'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((branch['branch_name'] ?? 'Main Branch').toString()),
                    subtitle: material.Text('ID: ' + (branch['branch_code'] ?? 'DIRECT').toString() + ' • Hosts: ' + (branch['host_count'] ?? 0).toString() + ' • Agency commission: ' + (branch['agency_commission_diamonds'] ?? 0).toString()),
                    trailing: material.Text((branch['host_earning_diamonds'] ?? 0).toString() + ' Diamonds'),
                  )),
                const material.Text('HOST-BY-HOST MONTHLY RECORDS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final host in ((_ownerReport['hosts'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((host['display_name'] ?? 'ZOONL Host').toString()),
                    subtitle: material.Text('ZOONL ID: ' + (host['zoonl_id'] ?? '—').toString() + ' • ' + (host['agency_name'] ?? 'Main Branch').toString() + ' • Today: ' + (host['daily_diamonds'] ?? 0).toString() + ' Diamonds\nMonth gross: ' + (host['monthly_gross_diamonds'] ?? 0).toString() + ' • Agency: ' + (host['monthly_agency_commission_diamonds'] ?? 0).toString()),
                    trailing: material.Text((host['monthly_host_earning_diamonds'] ?? 0).toString() + '\nDiamonds', textAlign: material.TextAlign.end),
                    onTap: () => _showHostDailyReport(Map<String, dynamic>.from(host)),
                  )),
                const material.SizedBox(height: 16),
                const material.SizedBox(height: 18),
                const material.Text('OWNER CASH OUT & SALARY AUDIT', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.Text('Owner-only ledger view. Payout destination details remain in the protected Withdrawal Review screen.', style: material.TextStyle(fontSize: 11, color: material.Colors.black54)),
                const material.Text('DIAMOND CONVERSIONS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final row in ((_cashoutAudit['conversions'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((row['display_name'] ?? 'ZOONL User').toString() + ' • ' + (row['currency_code'] ?? '').toString()),
                    subtitle: material.Text('ZOONL ID: ' + (row['zoonl_id'] ?? '—').toString() + ' • ' + (row['diamonds_spent'] ?? 0).toString() + ' Diamonds • Rate: ' + (row['usd_per_unit'] ?? 0).toString() + ' USD/unit • ' + (row['created_at'] ?? '').toString().split('T').first),
                    trailing: material.Text((row['currency_amount'] ?? 0).toString()),
                  )),
                const material.Text('CURRENCY WALLET TRANSACTIONS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final row in ((_cashoutAudit['currency_transactions'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((row['display_name'] ?? 'ZOONL User').toString() + ' • ' + (row['transaction_type'] ?? '').toString().replaceAll('_', ' ')),
                    subtitle: material.Text('ZOONL ID: ' + (row['zoonl_id'] ?? '—').toString() + ' • Balance after: ' + (row['balance_after'] ?? 0).toString() + ' ' + (row['currency_code'] ?? '').toString()),
                    trailing: material.Text((row['amount'] ?? 0).toString() + ' ' + (row['currency_code'] ?? '').toString()),
                  )),
                const material.Text('BASIC SALARY SETTLEMENTS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final row in ((_cashoutAudit['salary_settlements'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((row['display_name'] ?? 'ZOONL User').toString() + ' • ' + (row['salary_currency'] ?? '').toString()),
                    subtitle: material.Text('ZOONL ID: ' + (row['zoonl_id'] ?? '—').toString() + ' • ' + (row['month_start'] ?? '').toString() + ' • Target actual: ' + (row['actual_earning_diamonds'] ?? 0).toString() + ' • Valid days: ' + (row['valid_days'] ?? 0).toString() + ' • Live min: ' + (row['live_minutes'] ?? 0).toString()),
                    trailing: material.Text((row['salary_amount'] ?? 0).toString()),
                  )),
                const material.SizedBox(height: 18),
                const material.Text('PAYOUT CURRENCY RATES', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.SizedBox(height: 6),
                const material.Text('Only currencies with an Owner-entered verified rate can be selected for Cash Out. 1 currency unit = the USD value entered here.', style: material.TextStyle(fontSize: 11, color: material.Colors.black54)),
                const material.SizedBox(height: 8),
                for (final rate in _currencyRates)
                  material.Card(child: material.ListTile(
                    title: material.Text((rate['currency_code'] ?? '').toString()),
                    subtitle: material.Text('1 ${(rate['currency_code'] ?? '').toString()} = ${(rate['usd_per_unit'] ?? 0)} USD'),
                    trailing: material.Text(rate['enabled'] == true ? 'ENABLED' : 'DISABLED', style: material.TextStyle(fontWeight: material.FontWeight.w800, color: rate['enabled'] == true ? material.Colors.green : material.Colors.grey)),
                    onTap: () {
                      _currencyCode.text = (rate['currency_code'] ?? '').toString();
                      _usdPerUnit.text = (rate['usd_per_unit'] ?? '').toString();
                      setState(() => _rateEnabled = rate['enabled'] == true);
                    },
                  )),
                material.DropdownButtonFormField<String>(
                  value: _countryCurrencies.containsValue(_currencyCode.text)
                      ? _selectedCurrencyCountry
                      : 'United Arab Emirates',
                  isExpanded: true,
                  decoration: const material.InputDecoration(
                    labelText: 'Payout country',
                    helperText: 'Choose a country. The currency code is filled automatically.',
                  ),
                  items: _countryCurrencies.entries.map((entry) =>
                    material.DropdownMenuItem<String>(
                      value: entry.key,
                      child: material.Text('${entry.key} (${entry.value})'),
                    )).toList(),
                  onChanged: (country) {
                    if (country == null) return;
                    setState(() {
                      _selectedCurrencyCountry = country;
                      _currencyCode.text = _countryCurrencies[country]!;
                    });
                  },
                ),
                const material.SizedBox(height: 8),
                material.InputDecorator(
                  decoration: const material.InputDecoration(
                    labelText: 'Selected currency code',
                    border: material.OutlineInputBorder(),
                  ),
                  child: material.Text(_currencyCode.text, style: const material.TextStyle(fontWeight: material.FontWeight.w800)),
                ),
                material.TextField(
                  controller: _usdPerUnit,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: const material.InputDecoration(labelText: 'USD value of 1 currency unit', helperText: 'Owner enters the verified rate. This value is used for conversions.'),
                ),
                material.SwitchListTile(
                  value: _rateEnabled,
                  onChanged: (value) => setState(() => _rateEnabled = value),
                  title: const material.Text('Enable this payout currency'),
                  contentPadding: material.EdgeInsets.zero,
                ),
                material.OutlinedButton.icon(
                  onPressed: _saving ? null : _saveRate,
                  icon: const material.Icon(material.Icons.currency_exchange),
                  label: const material.Text('Add / Update Currency Rate'),
                ),
                const material.SizedBox(height: 16),
                const material.Text('CASH OUT PASSWORD RESET REQUESTS', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.Text('Verify the account holder before clearing an old password.', style: material.TextStyle(fontSize: 11, color: material.Colors.black54)),
                ...(_resetRequests.isEmpty
                    ? <material.Widget>[
                        const material.ListTile(
                          title: material.Text('No password reset requests.'),
                        ),
                      ]
                    : _resetRequests
                        .map<material.Widget>(
                          (request) => material.Card(
                            child: material.ListTile(
                              title: material.Text(
                                (request['display_name'] ?? 'ZOONL User').toString(),
                              ),
                              subtitle: material.Text(
                                'ZOONL ID: ${request['zoonl_id'] ?? '—'} • ${(request['reset_requested_at'] ?? '').toString()}',
                              ),
                              trailing: material.TextButton(
                                onPressed: () => _clearPassword(request),
                                child: const material.Text('Clear after verification'),
                              ),
                            ),
                          ),
                        )
                        .toList()),
                const material.SizedBox(height: 8),
                material.FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const material.Icon(material.Icons.save_outlined),
                  label: material.Text(_saving ? 'Saving…' : 'Save Owner Settings'),
                ),
              ],
            ),
    );
  }
}
 + (((_ownerReport['totals'] as Map)['platform_retained_usd'] ?? 0) as num).toStringAsFixed(2), style: const material.TextStyle(fontWeight: material.FontWeight.w900, color: material.Colors.teal)))),
                ],
                if (((_ownerReport['salary_payments'] as List?) ?? const <dynamic>[]).isNotEmpty) ...[
                  const material.Text('BASIC SALARY PAID', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                  for (final salary in ((_ownerReport['salary_payments'] as List?) ?? const <dynamic>[]).whereType<Map>())
                    material.Card(child: material.ListTile(title: material.Text((salary['currency'] ?? '').toString()), trailing: material.Text((salary['amount'] ?? 0).toString()))),
                ],
                const material.Text('BRANCH TOTALS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final branch in ((_ownerReport['branches'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((branch['branch_name'] ?? 'Main Branch').toString()),
                    subtitle: material.Text('ID: ' + (branch['branch_code'] ?? 'DIRECT').toString() + ' • Hosts: ' + (branch['host_count'] ?? 0).toString() + ' • Agency commission: ' + (branch['agency_commission_diamonds'] ?? 0).toString()),
                    trailing: material.Text((branch['host_earning_diamonds'] ?? 0).toString() + ' Diamonds'),
                  )),
                const material.Text('HOST-BY-HOST MONTHLY RECORDS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final host in ((_ownerReport['hosts'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((host['display_name'] ?? 'ZOONL Host').toString()),
                    subtitle: material.Text('ZOONL ID: ' + (host['zoonl_id'] ?? '—').toString() + ' • ' + (host['agency_name'] ?? 'Main Branch').toString() + ' • Today: ' + (host['daily_diamonds'] ?? 0).toString() + ' Diamonds\nMonth gross: ' + (host['monthly_gross_diamonds'] ?? 0).toString() + ' • Agency: ' + (host['monthly_agency_commission_diamonds'] ?? 0).toString()),
                    trailing: material.Text((host['monthly_host_earning_diamonds'] ?? 0).toString() + '\nDiamonds', textAlign: material.TextAlign.end),
                    onTap: () => _showHostDailyReport(Map<String, dynamic>.from(host)),
                  )),
                const material.SizedBox(height: 16),
                const material.SizedBox(height: 18),
                const material.Text('OWNER CASH OUT & SALARY AUDIT', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.Text('Owner-only ledger view. Payout destination details remain in the protected Withdrawal Review screen.', style: material.TextStyle(fontSize: 11, color: material.Colors.black54)),
                const material.Text('DIAMOND CONVERSIONS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final row in ((_cashoutAudit['conversions'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((row['display_name'] ?? 'ZOONL User').toString() + ' • ' + (row['currency_code'] ?? '').toString()),
                    subtitle: material.Text('ZOONL ID: ' + (row['zoonl_id'] ?? '—').toString() + ' • ' + (row['diamonds_spent'] ?? 0).toString() + ' Diamonds • Rate: ' + (row['usd_per_unit'] ?? 0).toString() + ' USD/unit • ' + (row['created_at'] ?? '').toString().split('T').first),
                    trailing: material.Text((row['currency_amount'] ?? 0).toString()),
                  )),
                const material.Text('CURRENCY WALLET TRANSACTIONS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final row in ((_cashoutAudit['currency_transactions'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((row['display_name'] ?? 'ZOONL User').toString() + ' • ' + (row['transaction_type'] ?? '').toString().replaceAll('_', ' ')),
                    subtitle: material.Text('ZOONL ID: ' + (row['zoonl_id'] ?? '—').toString() + ' • Balance after: ' + (row['balance_after'] ?? 0).toString() + ' ' + (row['currency_code'] ?? '').toString()),
                    trailing: material.Text((row['amount'] ?? 0).toString() + ' ' + (row['currency_code'] ?? '').toString()),
                  )),
                const material.Text('BASIC SALARY SETTLEMENTS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final row in ((_cashoutAudit['salary_settlements'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((row['display_name'] ?? 'ZOONL User').toString() + ' • ' + (row['salary_currency'] ?? '').toString()),
                    subtitle: material.Text('ZOONL ID: ' + (row['zoonl_id'] ?? '—').toString() + ' • ' + (row['month_start'] ?? '').toString() + ' • Target actual: ' + (row['actual_earning_diamonds'] ?? 0).toString() + ' • Valid days: ' + (row['valid_days'] ?? 0).toString() + ' • Live min: ' + (row['live_minutes'] ?? 0).toString()),
                    trailing: material.Text((row['salary_amount'] ?? 0).toString()),
                  )),
                const material.SizedBox(height: 18),
                const material.Text('PAYOUT CURRENCY RATES', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.SizedBox(height: 6),
                const material.Text('Only currencies with an Owner-entered verified rate can be selected for Cash Out. 1 currency unit = the USD value entered here.', style: material.TextStyle(fontSize: 11, color: material.Colors.black54)),
                const material.SizedBox(height: 8),
                for (final rate in _currencyRates)
                  material.Card(child: material.ListTile(
                    title: material.Text((rate['currency_code'] ?? '').toString()),
                    subtitle: material.Text('1 ${(rate['currency_code'] ?? '').toString()} = ${(rate['usd_per_unit'] ?? 0)} USD'),
                    trailing: material.Text(rate['enabled'] == true ? 'ENABLED' : 'DISABLED', style: material.TextStyle(fontWeight: material.FontWeight.w800, color: rate['enabled'] == true ? material.Colors.green : material.Colors.grey)),
                    onTap: () {
                      _currencyCode.text = (rate['currency_code'] ?? '').toString();
                      _usdPerUnit.text = (rate['usd_per_unit'] ?? '').toString();
                      setState(() => _rateEnabled = rate['enabled'] == true);
                    },
                  )),
                material.DropdownButtonFormField<String>(
                  value: _countryCurrencies.containsValue(_currencyCode.text)
                      ? _selectedCurrencyCountry
                      : 'United Arab Emirates',
                  isExpanded: true,
                  decoration: const material.InputDecoration(
                    labelText: 'Payout country',
                    helperText: 'Choose a country. The currency code is filled automatically.',
                  ),
                  items: _countryCurrencies.entries.map((entry) =>
                    material.DropdownMenuItem<String>(
                      value: entry.key,
                      child: material.Text('${entry.key} (${entry.value})'),
                    )).toList(),
                  onChanged: (country) {
                    if (country == null) return;
                    setState(() {
                      _selectedCurrencyCountry = country;
                      _currencyCode.text = _countryCurrencies[country]!;
                    });
                  },
                ),
                const material.SizedBox(height: 8),
                material.InputDecorator(
                  decoration: const material.InputDecoration(
                    labelText: 'Selected currency code',
                    border: material.OutlineInputBorder(),
                  ),
                  child: material.Text(_currencyCode.text, style: const material.TextStyle(fontWeight: material.FontWeight.w800)),
                ),
                material.TextField(
                  controller: _usdPerUnit,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: const material.InputDecoration(labelText: 'USD value of 1 currency unit', helperText: 'Owner enters the verified rate. This value is used for conversions.'),
                ),
                material.SwitchListTile(
                  value: _rateEnabled,
                  onChanged: (value) => setState(() => _rateEnabled = value),
                  title: const material.Text('Enable this payout currency'),
                  contentPadding: material.EdgeInsets.zero,
                ),
                material.OutlinedButton.icon(
                  onPressed: _saving ? null : _saveRate,
                  icon: const material.Icon(material.Icons.currency_exchange),
                  label: const material.Text('Add / Update Currency Rate'),
                ),
                const material.SizedBox(height: 16),
                const material.Text('CASH OUT PASSWORD RESET REQUESTS', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.Text('Verify the account holder before clearing an old password.', style: material.TextStyle(fontSize: 11, color: material.Colors.black54)),
                if (_resetRequests.isEmpty)
                  const material.ListTile(title: material.Text('No password reset requests.'))
                else
                  for (final request in _resetRequests)
                    material.Card(child: material.ListTile(
                      title: material.Text((request['display_name'] ?? 'ZOONL User').toString()),
                      subtitle: material.Text('ZOONL ID: ${(request['zoonl_id'] ?? '—')} • ${(request['reset_requested_at'] ?? '').toString()}'),
                      trailing: material.TextButton(
                        onPressed: () => _clearPassword(request),
                        child: const material.Text('Clear after verification'),
                      ),
                    )),
                const material.SizedBox(height: 8),
                material.FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const material.Icon(material.Icons.save_outlined),
                  label: material.Text(_saving ? 'Saving…' : 'Save Owner Settings'),
                ),
              ],
            ),
    );
  }
}
 + (((_ownerReport['totals'] as Map)['platform_retained_usd'] ?? 0) as num).toStringAsFixed(2), style: const material.TextStyle(fontWeight: material.FontWeight.w900, color: material.Colors.teal)))),
                ],
                if (((_ownerReport['salary_payments'] as List?) ?? const <dynamic>[]).isNotEmpty) ...[
                  const material.Text('BASIC SALARY PAID', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                  for (final salary in ((_ownerReport['salary_payments'] as List?) ?? const <dynamic>[]).whereType<Map>())
                    material.Card(child: material.ListTile(title: material.Text((salary['currency'] ?? '').toString()), trailing: material.Text((salary['amount'] ?? 0).toString()))),
                ],
                const material.Text('BRANCH TOTALS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final branch in ((_ownerReport['branches'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((branch['branch_name'] ?? 'Main Branch').toString()),
                    subtitle: material.Text('ID: ' + (branch['branch_code'] ?? 'DIRECT').toString() + ' • Hosts: ' + (branch['host_count'] ?? 0).toString() + ' • Agency commission: ' + (branch['agency_commission_diamonds'] ?? 0).toString()),
                    trailing: material.Text((branch['host_earning_diamonds'] ?? 0).toString() + ' Diamonds'),
                  )),
                const material.Text('HOST-BY-HOST MONTHLY RECORDS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final host in ((_ownerReport['hosts'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((host['display_name'] ?? 'ZOONL Host').toString()),
                    subtitle: material.Text('ZOONL ID: ' + (host['zoonl_id'] ?? '—').toString() + ' • ' + (host['agency_name'] ?? 'Main Branch').toString() + ' • Today: ' + (host['daily_diamonds'] ?? 0).toString() + ' Diamonds\nMonth gross: ' + (host['monthly_gross_diamonds'] ?? 0).toString() + ' • Agency: ' + (host['monthly_agency_commission_diamonds'] ?? 0).toString()),
                    trailing: material.Text((host['monthly_host_earning_diamonds'] ?? 0).toString() + '\nDiamonds', textAlign: material.TextAlign.end),
                    onTap: () => _showHostDailyReport(Map<String, dynamic>.from(host)),
                  )),
                const material.SizedBox(height: 16),
                const material.SizedBox(height: 18),
                const material.Text('OWNER CASH OUT & SALARY AUDIT', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.Text('Owner-only ledger view. Payout destination details remain in the protected Withdrawal Review screen.', style: material.TextStyle(fontSize: 11, color: material.Colors.black54)),
                const material.Text('DIAMOND CONVERSIONS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final row in ((_cashoutAudit['conversions'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((row['display_name'] ?? 'ZOONL User').toString() + ' • ' + (row['currency_code'] ?? '').toString()),
                    subtitle: material.Text('ZOONL ID: ' + (row['zoonl_id'] ?? '—').toString() + ' • ' + (row['diamonds_spent'] ?? 0).toString() + ' Diamonds • Rate: ' + (row['usd_per_unit'] ?? 0).toString() + ' USD/unit • ' + (row['created_at'] ?? '').toString().split('T').first),
                    trailing: material.Text((row['currency_amount'] ?? 0).toString()),
                  )),
                const material.Text('CURRENCY WALLET TRANSACTIONS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final row in ((_cashoutAudit['currency_transactions'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((row['display_name'] ?? 'ZOONL User').toString() + ' • ' + (row['transaction_type'] ?? '').toString().replaceAll('_', ' ')),
                    subtitle: material.Text('ZOONL ID: ' + (row['zoonl_id'] ?? '—').toString() + ' • Balance after: ' + (row['balance_after'] ?? 0).toString() + ' ' + (row['currency_code'] ?? '').toString()),
                    trailing: material.Text((row['amount'] ?? 0).toString() + ' ' + (row['currency_code'] ?? '').toString()),
                  )),
                const material.Text('BASIC SALARY SETTLEMENTS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final row in ((_cashoutAudit['salary_settlements'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((row['display_name'] ?? 'ZOONL User').toString() + ' • ' + (row['salary_currency'] ?? '').toString()),
                    subtitle: material.Text('ZOONL ID: ' + (row['zoonl_id'] ?? '—').toString() + ' • ' + (row['month_start'] ?? '').toString() + ' • Target actual: ' + (row['actual_earning_diamonds'] ?? 0).toString() + ' • Valid days: ' + (row['valid_days'] ?? 0).toString() + ' • Live min: ' + (row['live_minutes'] ?? 0).toString()),
                    trailing: material.Text((row['salary_amount'] ?? 0).toString()),
                  )),
                const material.SizedBox(height: 18),
                const material.Text('PAYOUT CURRENCY RATES', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.SizedBox(height: 6),
                const material.Text('Only currencies with an Owner-entered verified rate can be selected for Cash Out. 1 currency unit = the USD value entered here.', style: material.TextStyle(fontSize: 11, color: material.Colors.black54)),
                const material.SizedBox(height: 8),
                for (final rate in _currencyRates)
                  material.Card(child: material.ListTile(
                    title: material.Text((rate['currency_code'] ?? '').toString()),
                    subtitle: material.Text('1 ${(rate['currency_code'] ?? '').toString()} = ${(rate['usd_per_unit'] ?? 0)} USD'),
                    trailing: material.Text(rate['enabled'] == true ? 'ENABLED' : 'DISABLED', style: material.TextStyle(fontWeight: material.FontWeight.w800, color: rate['enabled'] == true ? material.Colors.green : material.Colors.grey)),
                    onTap: () {
                      _currencyCode.text = (rate['currency_code'] ?? '').toString();
                      _usdPerUnit.text = (rate['usd_per_unit'] ?? '').toString();
                      setState(() => _rateEnabled = rate['enabled'] == true);
                    },
                  )),
                material.DropdownButtonFormField<String>(
                  value: _countryCurrencies.containsValue(_currencyCode.text)
                      ? _selectedCurrencyCountry
                      : 'United Arab Emirates',
                  isExpanded: true,
                  decoration: const material.InputDecoration(
                    labelText: 'Payout country',
                    helperText: 'Choose a country. The currency code is filled automatically.',
                  ),
                  items: _countryCurrencies.entries.map((entry) =>
                    material.DropdownMenuItem<String>(
                      value: entry.key,
                      child: material.Text('${entry.key} (${entry.value})'),
                    )).toList(),
                  onChanged: (country) {
                    if (country == null) return;
                    setState(() {
                      _selectedCurrencyCountry = country;
                      _currencyCode.text = _countryCurrencies[country]!;
                    });
                  },
                ),
                const material.SizedBox(height: 8),
                material.InputDecorator(
                  decoration: const material.InputDecoration(
                    labelText: 'Selected currency code',
                    border: material.OutlineInputBorder(),
                  ),
                  child: material.Text(_currencyCode.text, style: const material.TextStyle(fontWeight: material.FontWeight.w800)),
                ),
                material.TextField(
                  controller: _usdPerUnit,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: const material.InputDecoration(labelText: 'USD value of 1 currency unit', helperText: 'Owner enters the verified rate. This value is used for conversions.'),
                ),
                material.SwitchListTile(
                  value: _rateEnabled,
                  onChanged: (value) => setState(() => _rateEnabled = value),
                  title: const material.Text('Enable this payout currency'),
                  contentPadding: material.EdgeInsets.zero,
                ),
                material.OutlinedButton.icon(
                  onPressed: _saving ? null : _saveRate,
                  icon: const material.Icon(material.Icons.currency_exchange),
                  label: const material.Text('Add / Update Currency Rate'),
                ),
                const material.SizedBox(height: 16),
                const material.Text('CASH OUT PASSWORD RESET REQUESTS', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.Text('Verify the account holder before clearing an old password.', style: material.TextStyle(fontSize: 11, color: material.Colors.black54)),
                if (_resetRequests.isEmpty)
                  const material.ListTile(title: material.Text('No password reset requests.'))
                else
                  for (final request in _resetRequests)
                    material.Card(child: material.ListTile(
                      title: material.Text((request['display_name'] ?? 'ZOONL User').toString()),
                      subtitle: material.Text('ZOONL ID: ${(request['zoonl_id'] ?? '—')} • ${(request['reset_requested_at'] ?? '').toString()}'),
                      trailing: material.TextButton(
                        onPressed: () => _clearPassword(request),
                        child: const material.Text('Clear after verification'),
                      ),
                    )),
                const material.SizedBox(height: 8),
                material.FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const material.Icon(material.Icons.save_outlined),
                  label: material.Text(_saving ? 'Saving…' : 'Save Owner Settings'),
                ),
              ],
            ),
    );
  }
}
 + (((_ownerReport['totals'] as Map)['platform_retained_usd'] ?? 0) as num).toStringAsFixed(2), style: const material.TextStyle(fontWeight: material.FontWeight.w900, color: material.Colors.teal)))),
                ],
                if (((_ownerReport['salary_payments'] as List?) ?? const <dynamic>[]).isNotEmpty) ...[
                  const material.Text('BASIC SALARY PAID', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                  for (final salary in ((_ownerReport['salary_payments'] as List?) ?? const <dynamic>[]).whereType<Map>())
                    material.Card(child: material.ListTile(title: material.Text((salary['currency'] ?? '').toString()), trailing: material.Text((salary['amount'] ?? 0).toString()))),
                ],
                const material.Text('BRANCH TOTALS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final branch in ((_ownerReport['branches'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((branch['branch_name'] ?? 'Main Branch').toString()),
                    subtitle: material.Text('ID: ' + (branch['branch_code'] ?? 'DIRECT').toString() + ' • Hosts: ' + (branch['host_count'] ?? 0).toString() + ' • Agency commission: ' + (branch['agency_commission_diamonds'] ?? 0).toString()),
                    trailing: material.Text((branch['host_earning_diamonds'] ?? 0).toString() + ' Diamonds'),
                  )),
                const material.Text('HOST-BY-HOST MONTHLY RECORDS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final host in ((_ownerReport['hosts'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((host['display_name'] ?? 'ZOONL Host').toString()),
                    subtitle: material.Text('ZOONL ID: ' + (host['zoonl_id'] ?? '—').toString() + ' • ' + (host['agency_name'] ?? 'Main Branch').toString() + ' • Today: ' + (host['daily_diamonds'] ?? 0).toString() + ' Diamonds\nMonth gross: ' + (host['monthly_gross_diamonds'] ?? 0).toString() + ' • Agency: ' + (host['monthly_agency_commission_diamonds'] ?? 0).toString()),
                    trailing: material.Text((host['monthly_host_earning_diamonds'] ?? 0).toString() + '\nDiamonds', textAlign: material.TextAlign.end),
                    onTap: () => _showHostDailyReport(Map<String, dynamic>.from(host)),
                  )),
                const material.SizedBox(height: 16),
                const material.SizedBox(height: 18),
                const material.Text('OWNER CASH OUT & SALARY AUDIT', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.Text('Owner-only ledger view. Payout destination details remain in the protected Withdrawal Review screen.', style: material.TextStyle(fontSize: 11, color: material.Colors.black54)),
                const material.Text('DIAMOND CONVERSIONS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final row in ((_cashoutAudit['conversions'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((row['display_name'] ?? 'ZOONL User').toString() + ' • ' + (row['currency_code'] ?? '').toString()),
                    subtitle: material.Text('ZOONL ID: ' + (row['zoonl_id'] ?? '—').toString() + ' • ' + (row['diamonds_spent'] ?? 0).toString() + ' Diamonds • Rate: ' + (row['usd_per_unit'] ?? 0).toString() + ' USD/unit • ' + (row['created_at'] ?? '').toString().split('T').first),
                    trailing: material.Text((row['currency_amount'] ?? 0).toString()),
                  )),
                const material.Text('CURRENCY WALLET TRANSACTIONS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final row in ((_cashoutAudit['currency_transactions'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((row['display_name'] ?? 'ZOONL User').toString() + ' • ' + (row['transaction_type'] ?? '').toString().replaceAll('_', ' ')),
                    subtitle: material.Text('ZOONL ID: ' + (row['zoonl_id'] ?? '—').toString() + ' • Balance after: ' + (row['balance_after'] ?? 0).toString() + ' ' + (row['currency_code'] ?? '').toString()),
                    trailing: material.Text((row['amount'] ?? 0).toString() + ' ' + (row['currency_code'] ?? '').toString()),
                  )),
                const material.Text('BASIC SALARY SETTLEMENTS', style: material.TextStyle(fontWeight: material.FontWeight.w800, fontSize: 12)),
                for (final row in ((_cashoutAudit['salary_settlements'] as List?) ?? const <dynamic>[]).whereType<Map>())
                  material.Card(child: material.ListTile(
                    title: material.Text((row['display_name'] ?? 'ZOONL User').toString() + ' • ' + (row['salary_currency'] ?? '').toString()),
                    subtitle: material.Text('ZOONL ID: ' + (row['zoonl_id'] ?? '—').toString() + ' • ' + (row['month_start'] ?? '').toString() + ' • Target actual: ' + (row['actual_earning_diamonds'] ?? 0).toString() + ' • Valid days: ' + (row['valid_days'] ?? 0).toString() + ' • Live min: ' + (row['live_minutes'] ?? 0).toString()),
                    trailing: material.Text((row['salary_amount'] ?? 0).toString()),
                  )),
                const material.SizedBox(height: 18),
                const material.Text('PAYOUT CURRENCY RATES', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.SizedBox(height: 6),
                const material.Text('Only currencies with an Owner-entered verified rate can be selected for Cash Out. 1 currency unit = the USD value entered here.', style: material.TextStyle(fontSize: 11, color: material.Colors.black54)),
                const material.SizedBox(height: 8),
                for (final rate in _currencyRates)
                  material.Card(child: material.ListTile(
                    title: material.Text((rate['currency_code'] ?? '').toString()),
                    subtitle: material.Text('1 ${(rate['currency_code'] ?? '').toString()} = ${(rate['usd_per_unit'] ?? 0)} USD'),
                    trailing: material.Text(rate['enabled'] == true ? 'ENABLED' : 'DISABLED', style: material.TextStyle(fontWeight: material.FontWeight.w800, color: rate['enabled'] == true ? material.Colors.green : material.Colors.grey)),
                    onTap: () {
                      _currencyCode.text = (rate['currency_code'] ?? '').toString();
                      _usdPerUnit.text = (rate['usd_per_unit'] ?? '').toString();
                      setState(() => _rateEnabled = rate['enabled'] == true);
                    },
                  )),
                material.DropdownButtonFormField<String>(
                  value: _countryCurrencies.containsValue(_currencyCode.text)
                      ? _selectedCurrencyCountry
                      : 'United Arab Emirates',
                  isExpanded: true,
                  decoration: const material.InputDecoration(
                    labelText: 'Payout country',
                    helperText: 'Choose a country. The currency code is filled automatically.',
                  ),
                  items: _countryCurrencies.entries.map((entry) =>
                    material.DropdownMenuItem<String>(
                      value: entry.key,
                      child: material.Text('${entry.key} (${entry.value})'),
                    )).toList(),
                  onChanged: (country) {
                    if (country == null) return;
                    setState(() {
                      _selectedCurrencyCountry = country;
                      _currencyCode.text = _countryCurrencies[country]!;
                    });
                  },
                ),
                const material.SizedBox(height: 8),
                material.InputDecorator(
                  decoration: const material.InputDecoration(
                    labelText: 'Selected currency code',
                    border: material.OutlineInputBorder(),
                  ),
                  child: material.Text(_currencyCode.text, style: const material.TextStyle(fontWeight: material.FontWeight.w800)),
                ),
                material.TextField(
                  controller: _usdPerUnit,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: const material.InputDecoration(labelText: 'USD value of 1 currency unit', helperText: 'Owner enters the verified rate. This value is used for conversions.'),
                ),
                material.SwitchListTile(
                  value: _rateEnabled,
                  onChanged: (value) => setState(() => _rateEnabled = value),
                  title: const material.Text('Enable this payout currency'),
                  contentPadding: material.EdgeInsets.zero,
                ),
                material.OutlinedButton.icon(
                  onPressed: _saving ? null : _saveRate,
                  icon: const material.Icon(material.Icons.currency_exchange),
                  label: const material.Text('Add / Update Currency Rate'),
                ),
                const material.SizedBox(height: 16),
                const material.Text('CASH OUT PASSWORD RESET REQUESTS', style: material.TextStyle(fontWeight: material.FontWeight.w900, letterSpacing: .8)),
                const material.Text('Verify the account holder before clearing an old password.', style: material.TextStyle(fontSize: 11, color: material.Colors.black54)),
                if (_resetRequests.isEmpty)
                  const material.ListTile(title: material.Text('No password reset requests.'))
                else
                  for (final request in _resetRequests)
                    material.Card(child: material.ListTile(
                      title: material.Text((request['display_name'] ?? 'ZOONL User').toString()),
                      subtitle: material.Text('ZOONL ID: ${(request['zoonl_id'] ?? '—')} • ${(request['reset_requested_at'] ?? '').toString()}'),
                      trailing: material.TextButton(
                        onPressed: () => _clearPassword(request),
                        child: const material.Text('Clear after verification'),
                      ),
                    )),
                const material.SizedBox(height: 8),
                material.FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const material.Icon(material.Icons.save_outlined),
                  label: material.Text(_saving ? 'Saving…' : 'Save Owner Settings'),
                ),
              ],
            ),
    );
  }
}
