import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CashOutScreen extends StatefulWidget {
  const CashOutScreen({super.key});

  @override
  State<CashOutScreen> createState() => _CashOutScreenState();
}

class _CashOutScreenState extends State<CashOutScreen> {
  final SupabaseClient _db = Supabase.instance.client;
  final TextEditingController _newPassword = TextEditingController();
  final TextEditingController _confirmPassword = TextEditingController();
  final TextEditingController _diamonds = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _withdrawAmount = TextEditingController();
  final TextEditingController _accountHolder = TextEditingController();
  final TextEditingController _accountNumber = TextEditingController();
  final TextEditingController _provider = TextEditingController();
  final TextEditingController _country = TextEditingController();
  final TextEditingController _phone = TextEditingController();

  bool _loading = true;
  bool _busy = false;
  String? _error;
  String _convertCurrency = 'USD';
  String _withdrawCurrency = 'USD';
  String _payoutMethod = 'Bank Transfer';
  String _selectedPayoutCountry = 'United Arab Emirates';
  static const List<String> _payoutCountries = [
    'Afghanistan','Australia','Bahrain','Bangladesh','Canada','China','Egypt','France','Germany','India','Indonesia','Iraq','Italy','Japan','Jordan','Kenya','Kuwait','Malaysia','Nepal','Netherlands','New Zealand','Nigeria','Oman','Pakistan','Philippines','Qatar','Saudi Arabia','Singapore','South Africa','Sri Lanka','Switzerland','Thailand','Turkey','United Arab Emirates','United Kingdom','United States'
  ];
  Map<String, dynamic> _dashboard = {};
  List<Map<String, dynamic>> _rates = [];
  List<Map<String, dynamic>> _wallets = [];
  List<Map<String, dynamic>> _history = [];
  List<Map<String, dynamic>> _currencyTransactions = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _newPassword.dispose();
    _confirmPassword.dispose();
    _diamonds.dispose();
    _password.dispose();
    _withdrawAmount.dispose();
    _accountHolder.dispose();
    _accountNumber.dispose();
    _provider.dispose();
    _country.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final raw = await _db.rpc('get_my_cashout_dashboard');
      if (raw is! Map) throw StateError('Cash Out dashboard response is invalid.');
      final data = Map<String, dynamic>.from(raw);
      final verifiedRows = await _db.from('host_verification_submissions')
          .select('country')
          .eq('user_id', _db.auth.currentUser!.id)
          .eq('verification_status', 'approved')
          .order('reviewed_at', ascending: false)
          .limit(1);
      final verifiedCountry = verifiedRows.isEmpty ? null : verifiedRows.first['country']?.toString();
      final ratesRaw = data['currency_rates'];
      final walletsRaw = data['currency_wallets'];
      final historyRaw = data['withdrawal_history'];
      final currencyTxRaw = data['currency_transactions'];
      final rates = ratesRaw is List
          ? ratesRaw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      final wallets = walletsRaw is List
          ? walletsRaw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      final history = historyRaw is List
          ? historyRaw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      final currencyTx = currencyTxRaw is List
          ? currencyTxRaw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _dashboard = data;
        if (verifiedCountry != null && _payoutCountries.contains(verifiedCountry)) {
          _selectedPayoutCountry = verifiedCountry;
          _country.text = verifiedCountry;
        }
        _rates = rates;
        _wallets = wallets;
        _history = history;
        _currencyTransactions = currencyTx;
        if (_rates.isNotEmpty && !_rates.any((r) => r['currency_code'] == _convertCurrency)) {
          _convertCurrency = (_rates.first['currency_code'] ?? 'USD').toString();
        }
        if (_wallets.isNotEmpty && !_wallets.any((w) => w['currency_code'] == _withdrawCurrency)) {
          _withdrawCurrency = (_wallets.first['currency_code'] ?? 'USD').toString();
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  String _processingTarget(dynamic value) {
    final due = DateTime.tryParse((value ?? '').toString());
    if (due == null) return 'Processing target: within 24 hours';
    final local = due.toLocal();
    return '24-hour target: ${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  String _errorMessage(String code) {
    switch (code) {
      case 'PASSWORD_NOT_SET': return 'Create your Cash Out password first.';
      case 'PASSWORD_ALREADY_SET': return 'A Cash Out password already exists.';
      case 'PASSWORD_LENGTH': return 'Use a password between 8 and 64 characters.';
      case 'PASSWORD_LOCKED': return 'Password entry is temporarily locked. Try again later.';
      case 'INVALID_PASSWORD': return 'Cash Out password is incorrect.';
      case 'APPROVED_ADULT_HOST_REQUIRED': return 'Approved 18+ ID verification and Owner-approved Host registration or Host Agency ownership are required.';
      case 'VALID_DAYS_REQUIREMENT_NOT_MET': return 'Your monthly Valid Days requirement is not complete yet.';
      case 'MINIMUM_CASHOUT_NOT_MET': return 'The minimum Cash Out is USD 50 equivalent.';
      case 'INSUFFICIENT_DIAMONDS': return 'Your Diamond balance is not enough for this conversion.';
      case 'CURRENCY_NOT_ENABLED': return 'This payout currency is not enabled by the Owner.';
      case 'INSUFFICIENT_CURRENCY_WALLET': return 'Your selected currency wallet does not have enough balance.';
      case 'INVALID_WITHDRAWAL_DETAILS': return 'Complete the payout details and amount correctly.';
      default: return code.replaceAll('_', ' ');
    }
  }

  Future<void> _createPassword() async {
    if (_newPassword.text != _confirmPassword.text) {
      _message('The two passwords do not match.');
      return;
    }
    if (_newPassword.text.length < 8) {
      _message('Use at least 8 characters.');
      return;
    }
    setState(() => _busy = true);
    try {
      final raw = await _db.rpc('set_zoonl_cashout_password', params: {
        'p_password': _newPassword.text,
      });
      final result = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      if (result['success'] != true) {
        _message(_errorMessage((result['code'] ?? 'PASSWORD_SETUP_FAILED').toString()));
      } else {
        _newPassword.clear();
        _confirmPassword.clear();
        _message('Cash Out password created.');
        await _load();
      }
    } catch (e) {
      _message('Password was not created: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _convert() async {
    final amount = int.tryParse(_diamonds.text.trim());
    if (amount == null || amount <= 0 || _password.text.isEmpty) {
      _message('Enter the Diamond amount and Cash Out password.');
      return;
    }
    setState(() => _busy = true);
    try {
      final raw = await _db.rpc('convert_zoonl_diamonds_to_wallet', params: {
        'p_diamonds': amount,
        'p_currency_code': _convertCurrency,
        'p_password': _password.text,
      });
      final result = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      if (result['success'] != true) {
        _message(_errorMessage((result['code'] ?? 'CONVERSION_FAILED').toString()));
      } else {
        _diamonds.clear();
        _password.clear();
        _message('Converted ${result['diamonds_spent']} Diamonds into ${result['currency_amount']} ${result['currency_code']} wallet balance.');
        await _load();
      }
    } catch (e) {
      _message('Conversion was not completed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestWithdrawal() async {
    final amount = double.tryParse(_withdrawAmount.text.trim());
    if (amount == null || amount <= 0 || _password.text.isEmpty ||
        _accountHolder.text.trim().isEmpty || _accountNumber.text.trim().isEmpty ||
        _provider.text.trim().isEmpty || _country.text.trim().isEmpty) {
      _message('Complete the amount, password, account holder, account or wallet number, provider and country.');
      return;
    }
    setState(() => _busy = true);
    try {
      final raw = await _db.rpc('request_zoonl_withdrawal', params: {
        'p_currency_code': _withdrawCurrency,
        'p_amount': amount,
        'p_payout_method': _payoutMethod,
        'p_password': _password.text,
        'p_payout_details': {
          'account_holder': _accountHolder.text.trim(),
          'account_number_or_wallet_id': _accountNumber.text.trim(),
          'bank_or_wallet_provider': _provider.text.trim(),
          'country': _country.text.trim(),
          'contact_phone': _phone.text.trim(),
        },
      });
      final result = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      if (result['success'] != true) {
        _message(_errorMessage((result['code'] ?? 'WITHDRAWAL_FAILED').toString()));
      } else {
        _withdrawAmount.clear();
        _password.clear();
        _accountHolder.clear();
        _accountNumber.clear();
        _provider.clear();
        _country.clear();
        _phone.clear();
        _message('Request submitted. 1% fee: ${result['fee_amount'] ?? 0} $_withdrawCurrency • Net payout: ${result['net_amount'] ?? 0} $_withdrawCurrency. Pending Owner review.');
        await _load();
      }
    } catch (e) {
      _message('Withdrawal request was not submitted: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestPasswordReset() async {
    setState(() => _busy = true);
    try {
      final raw = await _db.rpc('request_zoonl_cashout_password_reset');
      final result = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      _message((result['message'] ?? 'Reset request submitted to Owner Support.').toString());
      await _load();
    } catch (e) {
      _message('Reset request failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(title, style: const TextStyle(color: Color(0xFFBFA8F2), fontWeight: FontWeight.w900, letterSpacing: .7)),
  );

  Widget _field(TextEditingController controller, String label, {bool secret = false, TextInputType? keyboard, ValueChanged<String>? onChanged}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: controller,
          obscureText: secret,
          keyboardType: keyboard,
          onChanged: onChanged,
          decoration: InputDecoration(
            labelText: label,
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      );

  Widget _currencySelector({
    required String value,
    required List<Map<String, dynamic>> options,
    required ValueChanged<String?> onChanged,
    required String label,
  }) {
    return DropdownButtonFormField<String>(
      value: options.any((r) => r['currency_code'] == value) ? value : null,
      decoration: InputDecoration(labelText: label, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
      items: options.map((r) {
        final code = (r['currency_code'] ?? '').toString();
        return DropdownMenuItem(value: code, child: Text(code));
      }).toList(),
      onChanged: _busy ? null : onChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cashoutEligible = _dashboard['cashout_eligible'] == true;
    final hostConversionAllowed = _dashboard['host_conversion_allowed'] == true;
    final hasPassword = _dashboard['has_password'] == true;
    final diamonds = (_dashboard['diamonds_balance'] as num?)?.toInt() ?? 0;
    final minDiamonds = (_dashboard['minimum_cashout_diamonds'] as num?)?.toInt() ?? 0;
    final minUsd = (_dashboard['cashout_minimum_usd'] as num?) ?? 50;
    final diamondsPerUsd = (_dashboard['diamonds_per_usd'] as num?)?.toDouble() ?? 100;
    final selectedRate = _rates.where((r) => r['currency_code'] == _convertCurrency).toList();
    final usdPerUnit = selectedRate.isEmpty ? 1.0 : (selectedRate.first['usd_per_unit'] as num?)?.toDouble() ?? 1.0;
    final previewDiamonds = int.tryParse(_diamonds.text.trim()) ?? 0;
    final previewUsd = previewDiamonds / diamondsPerUsd;
    final previewCurrency = usdPerUnit <= 0 ? 0.0 : previewUsd / usdPerUnit;
    final withdrawalGross = double.tryParse(_withdrawAmount.text.trim()) ?? 0.0;
    final withdrawalFee = (withdrawalGross * 0.01 * 100).round() / 100;
    final withdrawalNet = (withdrawalGross - withdrawalFee).clamp(0.0, double.infinity);
    final agency = _dashboard['agency'] is Map ? Map<String, dynamic>.from(_dashboard['agency'] as Map) : null;
    final walletUsdValue = _wallets.fold<double>(0, (sum, wallet) {
      final code = (wallet['currency_code'] ?? '').toString();
      final rateRows = _rates.where((rate) => rate['currency_code'] == code).toList();
      final usdPerUnit = rateRows.isEmpty
          ? 0.0
          : (rateRows.first['usd_per_unit'] as num?)?.toDouble() ?? 0.0;
      final balance = (wallet['balance'] as num?)?.toDouble() ?? 0.0;
      return sum + balance * usdPerUnit;
    });
    return Scaffold(
      appBar: AppBar(
        title: const Text('Wallet & Cash Out'),
        actions: [IconButton(onPressed: _loading || _busy ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    color: Colors.white.withOpacity(.95),
                    child: ListTile(
                      leading: const Icon(Icons.diamond, color: Color(0xFF8B5CF6), size: 34),
                      title: const Text('Available Diamonds', style: TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text('$minUsd minimum • $minDiamonds Diamonds required\nEstimated value: \$${(diamonds / (diamondsPerUsd <= 0 ? 100 : diamondsPerUsd)).toStringAsFixed(2)} USD'),
                      trailing: Text('$diamonds', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 19, color: Color(0xFF8B5CF6))),
                    ),
                  ),
                  Card(
                    color: Colors.white.withOpacity(.96),
                    child: ListTile(
                      leading: const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF168A79), size: 32),
                      title: const Text('AVAILABLE WALLET BALANCE', style: TextStyle(fontWeight: FontWeight.w900)),
                      subtitle: Text('Combined USD value of your enabled currency wallets'),
                      trailing: Text('\$${walletUsdValue.toStringAsFixed(2)}',
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: Color(0xFF168A79))),
                    ),
                  ),
                  Card(
                    color: Colors.white.withOpacity(.95),
                    child: ListTile(
                      leading: const Icon(Icons.account_balance, color: Color(0xFF8B5CF6)),
                      title: Text(agency == null ? 'Main Branch / Direct Host' : (agency['agency_name'] ?? 'Agency Host').toString()),
                      subtitle: Text(agency == null ? 'Direct Host earnings are tracked under Main Branch.' : 'Official Agency ID: ${agency['agency_code'] ?? '—'} • Commission: ${agency['commission_percent'] ?? 0}%'),
                    ),
                  ),
                  if (_error != null)
                    Card(child: ListTile(title: const Text('Cash Out data could not load'), subtitle: Text(_error!))),
                  if (!cashoutEligible) ...[
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.lock_outline, color: Colors.orange),
                        title: const Text('Adult Host Verification Required'),
                        subtitle: const Text('Cash Out requires approved 18+ ID verification and either Owner-approved Host registration or approved Host Agency ownership.'),
                      ),
                    ),
                  ] else if (!hasPassword) ...[
                    _section('CREATE CASH OUT PASSWORD'),
                    const Text('Create this password once. You will need it for every Cash Out conversion and withdrawal request.', style: TextStyle(fontSize: 12, color: Colors.black54)),
                    const SizedBox(height: 10),
                    _field(_newPassword, 'New Cash Out password', secret: true),
                    _field(_confirmPassword, 'Confirm Cash Out password', secret: true),
                    FilledButton.icon(
                      onPressed: _busy ? null : _createPassword,
                      icon: const Icon(Icons.lock_outline),
                      label: Text(_busy ? 'Please wait…' : 'Create Cash Out Password'),
                    ),
                  ] else ...[
                    if (hostConversionAllowed) ...[
                    _section('CONVERT DIAMONDS TO CURRENCY WALLET'),
                    const Text('The conversion moves Diamonds into your selected currency wallet. It does not send money to a bank or payment provider.', style: TextStyle(fontSize: 12, color: Colors.black54)),
                    const SizedBox(height: 8),
                    _field(
                      _diamonds,
                      'Diamonds to convert',
                      keyboard: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                    ),
                    _currencySelector(value: _convertCurrency, options: _rates, onChanged: (v) => setState(() => _convertCurrency = v ?? _convertCurrency), label: 'Receive currency'),
                    Card(
                      color: Colors.white.withOpacity(.92),
                      child: ListTile(
                        leading: const Icon(Icons.currency_exchange, color: Color(0xFF8B5CF6)),
                        title: const Text('Conversion Preview'),
                        subtitle: Text('${previewUsd.toStringAsFixed(2)} USD equivalent'),
                        trailing: Text(
                          '${previewCurrency.toStringAsFixed(2)} $_convertCurrency',
                          style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF8B5CF6)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _field(_password, 'Cash Out password', secret: true),
                    FilledButton.icon(
                      onPressed: _busy ? null : _convert,
                      icon: const Icon(Icons.currency_exchange),
                      label: Text(_busy ? 'Processing…' : 'Convert Diamonds'),
                    ),
                    TextButton.icon(
                      onPressed: _busy ? null : _requestPasswordReset,
                      icon: const Icon(Icons.lock_reset),
                      label: Text(_dashboard['password_reset_requested_at'] == null ? 'Forgot Cash Out password?' : 'Password reset request sent'),
                    ),
                    ],
                    if (!hostConversionAllowed)
                      const Card(child: ListTile(
                        leading: Icon(Icons.verified_user_outlined, color: Color(0xFF168A79)),
                        title: Text('Agency commission wallet'),
                        subtitle: Text('Approved agency commission is credited directly to this currency wallet. You can request withdrawal from the balance below.'),
                      )),
                    _section('CURRENCY WALLETS'),
                    if (_wallets.isEmpty)
                      const Card(child: ListTile(title: Text('No converted currency balance yet.')))
                    else
                      for (final wallet in _wallets)
                        Card(child: ListTile(
                          leading: const Icon(Icons.account_balance_wallet_outlined, color: Color(0xFF8B5CF6)),
                          title: Text((wallet['currency_code'] ?? '').toString()),
                          trailing: Text((wallet['balance'] ?? 0).toString(), style: const TextStyle(fontWeight: FontWeight.w900)),
                        )),
                    _section('CURRENCY WALLET TRANSACTION HISTORY'),
                    if (_currencyTransactions.isEmpty)
                      const Card(child: ListTile(title: Text('No currency wallet transactions yet.')))
                    else
                      for (final tx in _currencyTransactions)
                        Card(child: ListTile(
                          leading: const Icon(Icons.receipt_long_outlined, color: Color(0xFF8B5CF6)),
                          title: Text((tx['transaction_type'] ?? '').toString().replaceAll('_', ' ').toUpperCase()),
                          subtitle: Text((tx['currency_code'] ?? '').toString() + ' • Balance after: ' + (tx['balance_after'] ?? 0).toString() + ' • ' + (tx['created_at'] ?? '').toString().split('T').first),
                          trailing: Text((tx['amount'] ?? 0).toString(), style: const TextStyle(fontWeight: FontWeight.w900)),
                        )),
                    _section('REQUEST FINAL WITHDRAWAL'),
                    const Text('Submit a withdrawal request any time. The processing target is within 24 hours. The amount is reserved while the Owner reviews the request; it is not marked paid until the real payout is completed.', style: TextStyle(fontSize: 12, color: Colors.black54)),
                    const SizedBox(height: 8),
                    _currencySelector(value: _withdrawCurrency, options: _wallets, onChanged: (v) => setState(() => _withdrawCurrency = v ?? _withdrawCurrency), label: 'Currency wallet'),
                    _field(_withdrawAmount, 'Withdrawal amount', keyboard: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {})),
                    Card(
                      color: Colors.white.withOpacity(.96),
                      child: Column(children: [
                        ListTile(title: const Text('Withdrawal amount'), trailing: Text('${withdrawalGross.toStringAsFixed(2)} $_withdrawCurrency')),
                        ListTile(title: const Text('Withdrawal fee (1%)'), trailing: Text('-${withdrawalFee.toStringAsFixed(2)} $_withdrawCurrency', style: const TextStyle(color: Colors.redAccent))),
                        const Divider(height: 1),
                        ListTile(title: const Text('Estimated net payout', style: TextStyle(fontWeight: FontWeight.w900)), trailing: Text('${withdrawalNet.toStringAsFixed(2)} $_withdrawCurrency', style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF168A79)))),
                      ]),
                    ),
                    DropdownButtonFormField<String>(
                      value: _payoutMethod,
                      decoration: InputDecoration(labelText: 'Payout method', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                      items: const [
                        DropdownMenuItem(value: 'Bank Transfer', child: Text('Bank Transfer')),
                        DropdownMenuItem(value: 'Mobile Wallet', child: Text('Mobile Wallet')),
                        DropdownMenuItem(value: 'E-Wallet', child: Text('E-Wallet')),
                      ],
                      onChanged: _busy ? null : (v) => setState(() => _payoutMethod = v ?? _payoutMethod),
                    ),
                    const SizedBox(height: 10),
                    _field(_accountHolder, 'Account holder name'),
                    _field(_accountNumber, 'Account number / wallet ID'),
                    _field(_provider, 'Bank / wallet provider'),
                    DropdownButtonFormField<String>(
                      value: _payoutCountries.contains(_selectedPayoutCountry) ? _selectedPayoutCountry : null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Payout country',
                        helperText: 'Preselected from your approved ID country. You may choose another supported country.',
                        border: OutlineInputBorder(),
                        filled: true,
                        fillColor: Colors.white,
                      ),
                      items: _payoutCountries.map((country) => DropdownMenuItem(value: country, child: Text(country))).toList(),
                      onChanged: _busy ? null : (value) {
                        if (value == null) return;
                        setState(() {
                          _selectedPayoutCountry = value;
                          _country.text = value;
                        });
                      },
                    ),
                    _field(_phone, 'Contact phone (optional)', keyboard: TextInputType.phone),
                    if (!hostConversionAllowed) _field(_password, 'Cash Out password', secret: true),
                    FilledButton.icon(
                      onPressed: _busy || _wallets.isEmpty ? null : _requestWithdrawal,
                      icon: const Icon(Icons.send),
                      label: Text(_busy ? 'Submitting…' : 'Submit Withdrawal Request'),
                    ),
                  ],
                  _section('WITHDRAWAL HISTORY'),
                  if (_history.isEmpty)
                    const Card(child: ListTile(title: Text('No withdrawal requests yet.')))
                  else
                    for (final row in _history)
                      Card(child: ListTile(
                        leading: const Icon(Icons.receipt_long_outlined, color: Color(0xFF8B5CF6)),
                        title: Text('${row['amount'] ?? 0} ${row['currency'] ?? ''} • ${(row['request_status'] ?? 'pending').toString().toUpperCase()}'),
                        subtitle: Text('Fee: ${row['fee_amount'] ?? 0} ${row['currency'] ?? ''} (${row['fee_percent'] ?? 1}%) • Net: ${row['net_amount'] ?? row['amount'] ?? 0} ${row['currency'] ?? ''}\n${row['payout_method'] ?? ''} • ${(row['created_at'] ?? '').toString().split('T').first}\n${_processingTarget(row['processing_due_at'])}'),
                        trailing: row['provider_reference'] == null ? null : const Icon(Icons.verified, color: Colors.green),
                      )),
                  const SizedBox(height: 14),
                  const Text('A request is not a completed payment. Only the Owner can approve it and mark it paid after the real payout is processed.', style: TextStyle(fontSize: 11, color: Colors.black54)),
                ],
              ),
            ),
    );
  }
}
