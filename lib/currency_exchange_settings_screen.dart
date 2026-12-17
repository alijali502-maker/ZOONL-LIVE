import 'package:flutter/material.dart';
import 'core/backend.dart';

class CurrencyExchangeSettingsScreen extends StatefulWidget {
  const CurrencyExchangeSettingsScreen({super.key});

  @override
  State<CurrencyExchangeSettingsScreen> createState() => _CurrencyExchangeSettingsScreenState();
}

class _CurrencyExchangeSettingsScreenState extends State<CurrencyExchangeSettingsScreen> {
  static const _defaults = <Map<String, String>>[
    {'country_code': 'PK', 'country_name': 'Pakistan', 'currency_code': 'PKR', 'currency_symbol': 'Rs'},
    {'country_code': 'IN', 'country_name': 'India', 'currency_code': 'INR', 'currency_symbol': '₹'},
  ];

  final Map<String, TextEditingController> _controllers = {};
  bool _loading = true;
  bool _saving = false;
  bool _isOwner = false;
  String? _error;
  List<Map<String, dynamic>> _rates = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      _isOwner = await Backend.isZoonlOwner();
      if (!_isOwner) throw StateError('Only the verified ZOONL LIVE Owner can change exchange rates.');
      final rows = await Backend.client
          .from('zoonl_currency_exchange_rates')
          .select('country_code,country_name,currency_code,currency_symbol,usd_rate,updated_at')
          .order('country_name');
      _rates = rows.map((row) => Map<String, dynamic>.from(row)).toList();
      for (final row in _rates) {
        final code = row['country_code'].toString();
        _controllers.putIfAbsent(code, () => TextEditingController(text: (row['usd_rate'] ?? '').toString()));
      }
    } catch (error) {
      _error = error.toString();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (!_isOwner || _saving) return;
    final updates = <Map<String, dynamic>>[];
    for (final row in _rates) {
      final code = row['country_code'].toString();
      final rate = double.tryParse((_controllers[code]?.text ?? '').trim());
      if (rate == null || rate <= 0 || !rate.isFinite) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Enter a valid USD to ${row['currency_code']} rate.')),
        );
        return;
      }
      updates.add({
        'country_code': code,
        'country_name': row['country_name'],
        'currency_code': row['currency_code'],
        'currency_symbol': row['currency_symbol'],
        'usd_rate': rate,
        'updated_by': Backend.client.auth.currentUser?.id,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    }
    setState(() => _saving = true);
    try {
      await Backend.client.from('zoonl_currency_exchange_rates')
          .upsert(updates, onConflict: 'country_code');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Local currency display rates saved.')),
      );
      await _load();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save exchange rates: $error')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFFBF7),
      appBar: AppBar(
        title: const Text('LOCAL CURRENCY RATES'),
        backgroundColor: const Color(0xFF3C315B),
        foregroundColor: Colors.white,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(_error!, textAlign: TextAlign.center),
                ))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Text(
                      'Set how much local currency equals 1 USD. Users will see both the USD package price and the estimated local amount after choosing their country.',
                      style: TextStyle(color: Color(0xFF655B70), fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    for (final row in _rates)
                      Card(
                        elevation: 2,
                        margin: const EdgeInsets.only(bottom: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: const BorderSide(color: Color(0xFFE8DDEB)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${row['country_name']} • ${row['currency_code']}',
                                style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF51465A)),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _controllers[row['country_code'].toString()],
                                enabled: !_saving,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: InputDecoration(
                                  labelText: '1 USD = ${row['currency_symbol']}',
                                  suffixText: row['currency_code'].toString(),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 6),
                    FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.save_rounded),
                      label: Text(_saving ? 'SAVING...' : 'SAVE CURRENCY RATES'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _loading || _saving ? null : _load,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('REFRESH RATES'),
                    ),
                  ],
                ),
    );
  }
}
