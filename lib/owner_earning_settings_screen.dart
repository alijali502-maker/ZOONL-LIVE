import 'package:flutter/material.dart';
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
    'basic_salary_target_diamonds': TextEditingController(text: '500000'),
    'basic_salary_amount': TextEditingController(text: '0'),
    'basic_salary_currency': TextEditingController(text: 'USD'),
  };

  bool _loading = true;
  bool _saving = false;
  bool _rulesEnabled = true;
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Earning rules and salary settings saved.')),
      );
      await _load();
    } on FormatException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Settings were not saved: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(String key, String label, {bool decimal = false, bool numeric = true, String? helper}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: _fields[key],
        keyboardType: numeric ? TextInputType.numberWithOptions(decimal: decimal) : TextInputType.text,
        inputFormatters: numeric
            ? [FilteringTextInputFormatter.allow(decimal ? RegExp(r'[0-9.]') : RegExp(r'[0-9]'))]
            : [],
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          filled: true,
          fillColor: Colors.white,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Owner Earning Controls'),
        actions: [
          IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Card(child: ListTile(
                    title: const Text('Settings could not be loaded'),
                    subtitle: Text(_error!),
                  )),
                Card(
                  child: SwitchListTile(
                    value: _rulesEnabled,
                    onChanged: (value) => setState(() => _rulesEnabled = value),
                    title: const Text('Enable monthly earning rules', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: const Text('When disabled, Valid Days and grace-period rules do not block earning access. All earning records continue.'),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('HOST ELIGIBILITY', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .8)),
                const SizedBox(height: 8),
                _field('grace_period_months', 'Individual grace period (months)', helper: 'Starts from each host registration date.'),
                _field('valid_days_required', 'Valid Days required per month'),
                _field('minimum_continuous_live_minutes', 'Minimum continuous Live minutes per Valid Day', helper: 'An interrupted session does not count as a Valid Day.'),
                const SizedBox(height: 8),
                const Text('DAILY SENDING BONUS', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .8)),
                const SizedBox(height: 8),
                _field('daily_sending_threshold_coins', 'Daily received sending threshold (Coins)'),
                _field('daily_sending_bonus_diamonds', 'Daily bonus (Diamonds)'),
                const SizedBox(height: 8),
                const Text('EARNING SHARES', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .8)),
                const SizedBox(height: 8),
                _field('direct_host_share_percent', 'Direct / Main Branch host share (%)', decimal: true),
                const Text('Agency host commission is controlled separately for each approved agency in the Agency Registry.', style: TextStyle(fontSize: 11, color: Colors.black54)),
                const SizedBox(height: 16),
                const Text('CASH OUT AND CONVERSION', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .8)),
                const SizedBox(height: 8),
                _field('cashout_minimum_usd', 'Minimum Cash Out (USD)', decimal: true),
                _field('diamonds_per_usd', 'Diamonds per USD', decimal: true, helper: 'Used for the USD equivalent. Other payout currencies need their own verified rates before activation.'),
                const SizedBox(height: 8),
                const Text('BASIC SALARY', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .8)),
                const SizedBox(height: 8),
                _field('basic_salary_target_diamonds', 'Basic Salary earning target (Diamonds)'),
                _field('basic_salary_amount', 'Basic Salary amount', decimal: true, helper: 'Keep 0 until the actual salary amount is approved.'),
                _field('basic_salary_currency', 'Basic Salary currency', numeric: false),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Saving…' : 'Save Owner Settings'),
                ),
              ],
            ),
    );
  }
}
