import 'package:flutter/material.dart';

import 'core/backend.dart';

class OwnerAgencyReviewScreen extends StatefulWidget {
  const OwnerAgencyReviewScreen({super.key});

  @override
  State<OwnerAgencyReviewScreen> createState() => _OwnerAgencyReviewScreenState();
}

class _OwnerAgencyReviewScreenState extends State<OwnerAgencyReviewScreen> {
  static const Color _panel = Color(0xFF17232E);
  static const Color _gold = Color(0xFFD6B46A);
  static const Color _muted = Color(0xFFAAB5BE);

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _rows = [];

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
      final rows = await Backend.fetchPortalRows('agency_applications');
      if (!mounted) return;
      setState(() {
        _rows = rows;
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
                  'AGENCY APPLICATION REVIEWS',
                  style: TextStyle(
                    color: _gold,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .7,
                  ),
                ),
              ),
              IconButton(
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh, color: _gold),
              ),
            ],
          ),
        ),
        if (_loading) const LinearProgressIndicator(color: _gold),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Could not load agency applications: ' + _error!,
              style: const TextStyle(color: Color(0xFFE47777)),
            ),
          ),
        Expanded(
          child: _rows.isEmpty && !_loading
              ? const Center(
                  child: Text(
                    'No agency applications found.',
                    style: TextStyle(color: _muted),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                  itemCount: _rows.length,
                  itemBuilder: (_, index) => _applicationCard(_rows[index]),
                ),
        ),
      ],
    );
  }
}
