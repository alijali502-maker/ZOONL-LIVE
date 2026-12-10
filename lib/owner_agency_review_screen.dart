import 'package:flutter/material.dart';

import 'core/backend.dart';

class OwnerAgencyReviewScreen extends StatefulWidget {
  const OwnerAgencyReviewScreen({super.key});

  @override
  State<OwnerAgencyReviewScreen> createState() => _OwnerAgencyReviewScreenState();
}

class _OwnerAgencyReviewScreenState extends State<OwnerAgencyReviewScreen> {
  static const Color _panel = Color(0xFF17232E);
  static const Color _gold = Color(0xFF67D7D0);
  static const Color _sectionAccent = Color(0xFF4B2D78);
  static const Color _muted = Color(0xFFAAB5BE);

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _rows = [];
  List<Map<String, dynamic>> _agencies = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        Backend.fetchPortalRows('agency_applications'),
        Backend.client.rpc('get_owner_agency_directory'),
      ]);
      final rawDirectory = results[1];
      final directory = rawDirectory is List
          ? rawDirectory.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _rows = results[0] as List<Map<String, dynamic>>;
        _agencies = directory;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<String?> _askNote(String title, String hint) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panel,
        title: Text(title, style: const TextStyle(color: _gold)),
        content: TextField(
          controller: controller,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('CONFIRM'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _viewReceipt(Map<String, dynamic> row) async {
    final path = (row['deposit_receipt_path'] ?? '').toString().trim();
    if (path.isEmpty) {
      _message('No deposit receipt is attached to this application.');
      return;
    }
    try {
      final url = await Backend.client.storage
          .from('agency-documents-private')
          .createSignedUrl(path, 300);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          backgroundColor: _panel,
          child: SizedBox(
            width: 520,
            height: 520,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  const Text(
                    'DEPOSIT RECEIPT',
                    style: TextStyle(color: _gold, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: InteractiveViewer(
                      child: Image.network(
                        url,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => SelectableText(
                          'Receipt preview is unavailable.\n' + url,
                          style: const TextStyle(color: _muted),
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('CLOSE'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      _message('Receipt could not be opened: ' + error.toString());
    }
  }

  Future<void> _setDepositStatus(
    Map<String, dynamic> row,
    String status,
  ) async {
    final note = await _askNote(
      status == 'verified' ? 'Verify deposit receipt' : 'Reject deposit receipt',
      'Internal review note (optional)',
    );
    if (note == null) return;
    try {
      await Backend.client.rpc(
        'owner_set_agency_deposit_status',
        params: {
          'p_application_id': row['id'].toString(),
          'p_deposit_status': status,
          'p_review_note': note,
        },
      );
      if (!mounted) return;
      _message('Deposit status updated: ' + status);
      await _load();
    } catch (error) {
      _message('Deposit review failed: ' + error.toString());
    }
  }

  Future<void> _reviewApplication(
    Map<String, dynamic> row,
    String decision,
  ) async {
    if (decision == 'approved' && row['deposit_status'] != 'verified') {
      _message('The deposit receipt must be verified before approval.');
      return;
    }
    final note = await _askNote(
      decision == 'approved' ? 'Approve agency application' : 'Reject agency application',
      'Applicant review note (optional)',
    );
    if (note == null) return;
    try {
      final result = await Backend.client.rpc(
        'owner_review_agency_application',
        params: {
          'p_application_id': row['id'].toString(),
          'p_decision': decision,
          'p_review_note': note,
        },
      );
      if (!mounted) return;
      if (decision == 'approved' && result is Map) {
        final code = result['agency_code']?.toString() ?? '';
        _message(code.isEmpty
            ? 'Agency approved.'
            : 'Agency approved. Official code: ' + code);
      } else {
        _message('Agency application rejected.');
      }
      await _load();
    } catch (error) {
      _message('Agency review failed: ' + error.toString());
    }
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  Widget _status(String label, Object? value) {
    return Padding(
      padding: const EdgeInsets.only(right: 14, bottom: 5),
      child: Text(
        label + ': ' + (value ?? 'not set').toString(),
        style: const TextStyle(color: _muted, fontSize: 12),
      ),
    );
  }

  Widget _applicationCard(Map<String, dynamic> row) {
    final pending = row['application_status'] == 'pending';
    final depositVerified = row['deposit_status'] == 'verified';
    final name = (row['proposed_name'] ?? 'Agency application').toString();

    return Card(
      color: _panel,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              children: [
                _status('Type', row['agency_type']),
                _status('Application', row['application_status']),
                _status('Deposit', row['deposit_status']),
                _status('Amount', row['deposit_amount']),
              ],
            ),
            _status('Reference', row['deposit_reference']),
            if ((row['review_note'] ?? '').toString().trim().isNotEmpty)
              _status('Review note', row['review_note']),
            if (pending) ...[
              const Divider(color: Color(0xFF354653)),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _viewReceipt(row),
                    icon: const Icon(Icons.receipt_long),
                    label: const Text('VIEW RECEIPT'),
                  ),
                  if (!depositVerified)
                    OutlinedButton(
                      onPressed: () => _setDepositStatus(row, 'verified'),
                      child: const Text('VERIFY DEPOSIT'),
                    ),
                  if (row['deposit_status'] != 'rejected')
                    TextButton(
                      onPressed: () => _setDepositStatus(row, 'rejected'),
                      child: const Text('REJECT DEPOSIT'),
                    ),
                  if (depositVerified)
                    FilledButton(
                      onPressed: () => _reviewApplication(row, 'approved'),
                      child: const Text('APPROVE AGENCY'),
                    ),
                  TextButton(
                    onPressed: () => _reviewApplication(row, 'rejected'),
                    child: const Text('REJECT APPLICATION'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _agencyCard(Map<String, dynamic> row) {
    final earnings = row['earnings_by_currency'] is Map
        ? Map<String, dynamic>.from(row['earnings_by_currency'] as Map)
        : <String, dynamic>{};
    return Card(
      color: _panel,
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.verified_user_rounded, color: _gold, size: 30),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text((row['agency_name'] ?? 'Agency').toString(),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
              Text('OFFICIAL AGENCY ID: ${row['agency_code'] ?? '—'}',
                  style: const TextStyle(color: _gold, fontWeight: FontWeight.w800, fontSize: 11)),
            ])),
            Text((row['agency_status'] ?? '').toString().toUpperCase(),
                style: const TextStyle(color: Colors.greenAccent, fontSize: 10, fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 8),
          Wrap(children: [
            _status('Type', row['agency_type']),
            _status('Commission', '${row['commission_percent']}%'),
            _status('Active hosts', row['active_hosts']),
            _status('Country', row['country']),
          ]),
          for (final entry in earnings.entries)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                '${entry.key}: Gross ${entry.value['gross_earnings'] ?? 0} • Agency ${entry.value['agency_commission'] ?? 0} • Hosts ${entry.value['host_earnings'] ?? 0}',
                style: const TextStyle(color: _muted, fontSize: 11),
              ),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'AGENCY REGISTRY OVERVIEW',
                  style: TextStyle(
                    color: _sectionAccent,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .7,
                  ),
                ),
              ),
              IconButton(
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh, color: _sectionAccent),
              ),
            ],
          ),
        ),
        if (_loading) const LinearProgressIndicator(color: _gold),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Could not load agency records: ' + _error!,
              style: const TextStyle(color: Color(0xFFE47777)),
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
            children: [
              const Text('OFFICIAL AGENCY DIRECTORY',
                  style: TextStyle(color: _sectionAccent, fontWeight: FontWeight.w900, letterSpacing: .8)),
              const SizedBox(height: 8),
              if (_agencies.isEmpty && !_loading)
                const Text('No approved agencies are registered yet.', style: TextStyle(color: Color(0xFF51465F))),
              for (final agency in _agencies) _agencyCard(agency),
              const SizedBox(height: 14),
              const Text('AGENCY APPLICATION REVIEW QUEUE',
                  style: TextStyle(color: _sectionAccent, fontWeight: FontWeight.w900, letterSpacing: .8)),
              const SizedBox(height: 8),
              if (_rows.isEmpty && !_loading)
                const Text('No agency applications have reached the server yet. Ask the applicant to check the submission status and any validation message.', style: TextStyle(color: Color(0xFF51465F))),
              for (final row in _rows) _applicationCard(row),
            ],
          ),
        ),
      ],
    );
  }
}
