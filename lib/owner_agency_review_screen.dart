import 'core/zoonl_brand_loader.dart';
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
  final TextEditingController _searchController = TextEditingController();
  String _statusFilter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matchesSearch(Map<String, dynamic> row) {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return true;
    return [
      row['agency_name'], row['agency_code'], row['agency_type'], row['country'],
      row['application_status'], row['proposed_name'],
    ].any((value) => (value ?? '').toString().toLowerCase().contains(query));
  }

  Widget _summaryCard(String label, String value, IconData icon) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xFF263644),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFF3C4D5A)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: _gold, size: 19),
        const SizedBox(height: 6),
        Text(value, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
        Text(label, maxLines: 2, style: const TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w800)),
      ]),
    ),
  );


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

  Future<void> _replyToInquiry(Map<String, dynamic> row) async {
    final message = TextEditingController();
    final amount = TextEditingController(text: (row['negotiated_deposit_amount'] ?? 300).toString());
    bool requestUploads = true;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, setDialogState) => AlertDialog(
        backgroundColor: _panel,
        title: const Text('Reply to Agency Request', style: TextStyle(color: _gold)),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Applicant: ${row['proposed_name'] ?? 'Agency'} • Type: ${row['agency_type'] ?? '—'}'),
          TextField(controller: message, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'Message to applicant')),
          TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Agreed deposit amount (USD, max 300)')),
          SwitchListTile(
            value: requestUploads,
            onChanged: (v) => setDialogState(() => requestUploads = v),
            title: const Text('Request ID, bank and deposit documents now'),
          ),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
          FilledButton(onPressed: () {
            final parsed = double.tryParse(amount.text.trim());
            if (message.text.trim().isEmpty || parsed == null || parsed < 0 || parsed > 300) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a message and a valid discount amount from 0 to 300 USD.')));
              return;
            }
            Navigator.pop(dialogContext, true);
          }, child: const Text('SEND REPLY')),
        ],
      )),
    );
    if (result != true) { message.dispose(); amount.dispose(); return; }
    try {
      await Backend.client.rpc('owner_reply_agency_inquiry', params: {
        'p_application_id': row['id'].toString(),
        'p_message': message.text.trim(),
        'p_request_uploads': requestUploads,
        'p_discounted_amount': double.parse(amount.text.trim()),
      });
      _message(requestUploads ? 'Reply sent. Applicant can now upload documents.' : 'Reply sent to applicant.');
      await _load();
    } catch (error) {
      _message('Could not send agency reply: $error');
    } finally {
      message.dispose(); amount.dispose();
    }
  }

  Future<void> _viewPrivateAgencyFile(String? rawPath, String title) async {
    final path = (rawPath ?? '').trim();
    if (path.isEmpty) { _message('No $title uploaded yet.'); return; }
    try {
      final url = await Backend.client.storage.from('agency-documents-private').createSignedUrl(path, 180);
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (ctx) => Dialog(
        backgroundColor: _panel,
        child: SizedBox(width: 520,height: 520,child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            Text(title.toUpperCase(),style: const TextStyle(color:_gold,fontWeight:FontWeight.w900)),
            const SizedBox(height: 12),
            Expanded(child: InteractiveViewer(child: Image.network(url,fit:BoxFit.contain,errorBuilder:(_,__,___)=>const Center(child:Text('Private file preview unavailable.'))))),
            TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('CLOSE')),
          ]),
        )),
      ));
    } catch (e) { _message('$title could not be opened: $e'); }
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
    final status = (row['application_status'] ?? '').toString();
    final pendingDocs = status == 'documents_submitted';
    final canReply = status == 'inquiry' || status == 'upload_requested';
    final pending = canReply || pendingDocs || status == 'pending';
    final depositVerified = row['deposit_status'] == 'verified';
    final name = (row['proposed_name'] ?? 'Agency application').toString();
    final messages = Backend.client.from('agency_application_messages')
      .select('sender_role,message,message_type,created_at')
      .eq('application_id', row['id'].toString())
      .order('created_at');
    return Card(
      color: _panel, margin: const EdgeInsets.only(bottom: 12),
      child: Padding(padding: const EdgeInsets.all(14), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, style: const TextStyle(color: Colors.white,fontSize:16,fontWeight:FontWeight.w800)),
          const SizedBox(height: 8),
          Wrap(children: [
            _status('Type',row['agency_type']),_status('Application',status),
            _status('Country',(row['contact_details'] is Map ? row['contact_details']['country'] : '—')),
            _status('Agreed deposit',row['negotiated_deposit_amount'] ?? row['deposit_amount']),
            _status('Deposit',row['deposit_status']),
          ]),
          if ((row['request_message'] ?? '').toString().isNotEmpty) _status('Initial request',row['request_message']),
          if ((row['bank_account_holder'] ?? '').toString().isNotEmpty) ...[
            const Divider(color:Color(0xFF354653)),
            _status('Bank account holder',row['bank_account_holder']),
            _status('Bank name',row['bank_name']),
            _status('IBAN',row['bank_iban']),
            _status('Bank country / currency','${row['bank_country']} / ${row['bank_currency']}'),
            Wrap(spacing:6,children:[
              TextButton(onPressed:()=>_viewPrivateAgencyFile(row['id_front_path']?.toString(),'ID front'),child:const Text('VIEW ID FRONT')),
              TextButton(onPressed:()=>_viewPrivateAgencyFile(row['id_back_path']?.toString(),'ID back'),child:const Text('VIEW ID BACK')),
              TextButton(onPressed:()=>_viewPrivateAgencyFile(row['bank_proof_path']?.toString(),'Bank proof'),child:const Text('VIEW BANK PROOF')),
              TextButton(onPressed:()=>_viewReceipt(row),child:const Text('VIEW DEPOSIT RECEIPT')),
            ]),
          ],
          FutureBuilder<List<dynamic>>(
            future: messages,
            builder:(context,snapshot) {
              final rows=snapshot.data ?? const [];
              if(rows.isEmpty) return const SizedBox.shrink();
              return Container(
                width:double.infinity, margin:const EdgeInsets.only(top:8),
                padding:const EdgeInsets.all(10),
                decoration:BoxDecoration(color:const Color(0xFF263644),borderRadius:BorderRadius.circular(10)),
                child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  const Text('REQUEST CONVERSATION',style:TextStyle(color:_gold,fontWeight:FontWeight.w900,fontSize:11)),
                  for(final item in rows)
                    Padding(padding:const EdgeInsets.only(top:6),child:Text('${item['sender_role']=='owner'?'OWNER':'APPLICANT'}: ${item['message']}',style:const TextStyle(color:Colors.white,fontSize:12))),
                ]),
              );
            },
          ),
          if ((row['review_note'] ?? '').toString().trim().isNotEmpty) _status('Latest note',row['review_note']),
          if (pending) ...[
            const Divider(color: Color(0xFF354653)),
            Wrap(spacing:8,runSpacing:8,children:[
              if (canReply)
                FilledButton.icon(onPressed:()=>_replyToInquiry(row),icon:const Icon(Icons.chat),label:const Text('REPLY / REQUEST DOCUMENTS')),
              if (pendingDocs || status=='pending') ...[
                OutlinedButton.icon(onPressed:()=>_viewPrivateAgencyFile(row['id_front_path']?.toString(),'ID front'),icon:const Icon(Icons.badge),label:const Text('ID FRONT')),
                OutlinedButton.icon(onPressed:()=>_viewPrivateAgencyFile(row['id_back_path']?.toString(),'ID back'),icon:const Icon(Icons.badge_outlined),label:const Text('ID BACK')),
                if (row['bank_proof_path'] != null)
                  OutlinedButton(onPressed:()=>_viewPrivateAgencyFile(row['bank_proof_path']?.toString(),'Bank proof'),child:const Text('BANK PROOF')),
                if (row['deposit_receipt_path'] != null)
                  OutlinedButton.icon(onPressed:()=>_viewReceipt(row),icon:const Icon(Icons.receipt),label:const Text('VIEW RECEIPT')),
                if (!depositVerified && row['deposit_receipt_path'] != null)
                  OutlinedButton(onPressed:()=>_setDepositStatus(row,'verified'),child:const Text('VERIFY DEPOSIT')),
                if (row['deposit_status'] != 'rejected' && row['deposit_receipt_path'] != null)
                  TextButton(onPressed:()=>_setDepositStatus(row,'rejected'),child:const Text('REJECT DEPOSIT')),
                if (pendingDocs) ...[
                  FilledButton(
                    onPressed: depositVerified ? () => _reviewApplication(row,'approved') : null,
                    child: const Text('APPROVE AGENCY'),
                  ),
                  if (!depositVerified)
                    const Text('Verify the agreed deposit receipt first. Approval becomes available immediately after verification.',
                      style: TextStyle(color: _muted, fontSize: 11)),
                ],
                TextButton(onPressed:()=>_reviewApplication(row,'rejected'),child:const Text('REJECT APPLICATION')),
              ],
            ]),
          ],
        ],
      )),
    );
  }

  Future<void> _setAgencyStatus(Map<String, dynamic> row, String status) async {
    final agencyId = (row['agency_id'] ?? '').toString();
    if (agencyId.isEmpty) return;
    final label = status == 'approved' ? 'reactivate' : 'suspend';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panel,
        title: Text('${label.toUpperCase()} AGENCY'),
        content: Text(status == 'approved'
            ? 'Restore this agency and its registration code access?'
            : 'Suspend this agency and disable its registration codes? Existing records and balances will remain intact.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('CONFIRM')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final raw = await Backend.client.rpc('owner_set_agency_status', params: {
        'p_agency_id': agencyId,
        'p_status': status,
      });
      if (raw is Map && raw['success'] != true) {
        throw StateError('The server did not confirm the agency status change.');
      }
      _message(status == 'approved' ? 'Agency reactivated.' : 'Agency suspended.');
      await _load();
    } catch (error) {
      _message('Agency status could not be changed: $error');
    }
  }

  Future<void> _setAgencyCommission(Map<String, dynamic> row) async {
    final agencyId = (row['agency_id'] ?? '').toString();
    if (agencyId.isEmpty) return;
    final controller = TextEditingController(
      text: (row['commission_percent'] ?? 0).toString(),
    );
    final valueText = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panel,
        title: const Text('Set Agency Commission'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Commission percentage (0–100)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('CANCEL')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('SAVE')),
        ],
      ),
    );
    controller.dispose();
    if (valueText == null) return;
    final value = double.tryParse(valueText);
    if (value == null || value < 0 || value > 100) {
      _message('Enter a commission percentage from 0 to 100.');
      return;
    }
    try {
      final raw = await Backend.client.rpc('owner_set_agency_commission', params: {
        'p_agency_id': agencyId,
        'p_commission_percent': value,
      });
      if (raw is Map && raw['success'] != true) {
        throw StateError('The server did not confirm the commission update.');
      }
      _message('Agency commission updated to ${value.toStringAsFixed(2)}%.');
      await _load();
    } catch (error) {
      _message('Agency commission could not be updated: $error');
    }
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
            Text(
              (row['agency_status'] ?? '').toString().toUpperCase(),
              style: TextStyle(
                color: row['agency_status'] == 'approved'
                    ? Colors.greenAccent
                    : row['agency_status'] == 'suspended'
                        ? Colors.orangeAccent
                        : Colors.redAccent,
                fontSize: 10,
                fontWeight: FontWeight.w900,
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Agency owner controls',
              onSelected: (action) {
                if (action == 'commission') {
                  _setAgencyCommission(row);
                } else {
                  _setAgencyStatus(row, action);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'commission', child: Text('Set commission rate')),
                if ((row['agency_status'] ?? '') == 'approved')
                  const PopupMenuItem(value: 'suspended', child: Text('Suspend agency')),
                if ((row['agency_status'] ?? '') == 'suspended')
                  const PopupMenuItem(value: 'approved', child: Text('Reactivate agency')),
              ],
            ),
          ]),
          const SizedBox(height: 8),
          Wrap(children: [
            _status('Type', row['agency_type']),
            _status('Commission', '${row['commission_percent']}%'),
            if ((row['agency_type'] ?? '').toString().toLowerCase() != 'topup')
              _status('Active hosts', row['active_hosts']),
            if (['topup', 'both'].contains((row['agency_type'] ?? '').toString().toLowerCase())) ...[
              _status('Top-up agents', row['active_topup_agents']),
              _status('Top-up stock • Coins', row['topup_stock_coins']),
            ],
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
    final filteredAgencies = _agencies.where((row) {
      final status = (row['agency_status'] ?? '').toString().toLowerCase();
      final statusMatches = _statusFilter == 'all' ||
          (_statusFilter == 'active' && status == 'approved') ||
          (_statusFilter == 'suspended' && status == 'suspended');
      return statusMatches && _matchesSearch(row);
    }).toList();
    final filteredApplications = _rows.where(_matchesSearch).toList();
    final activeCount = _agencies.where((row) => row['agency_status'] == 'approved').length;
    final suspendedCount = _agencies.where((row) => row['agency_status'] == 'suspended').length;
    final pendingCount = _rows.where((row) =>
        ['inquiry', 'upload_requested', 'documents_submitted', 'pending'].contains(row['application_status'])).length;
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
        if (_loading) const Center(child: ZoonlBrandLoader(size: 28)),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Could not load agency records: ' + _error!,
              style: const TextStyle(color: Color(0xFFE47777)),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
          child: Column(children: [
            Row(children: [
              _summaryCard('TOTAL AGENCIES', _agencies.length.toString(), Icons.business_outlined),
              const SizedBox(width: 7),
              _summaryCard('ACTIVE', activeCount.toString(), Icons.verified_outlined),
              const SizedBox(width: 7),
              _summaryCard('SUSPENDED', suspendedCount.toString(), Icons.pause_circle_outline),
              const SizedBox(width: 7),
              _summaryCard('OPEN REQUESTS', pendingCount.toString(), Icons.assignment_outlined),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Search agency name, ID, type or country',
                filled: true,
                fillColor: const Color(0xFF263644),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () { _searchController.clear(); setState(() {}); },
                        icon: const Icon(Icons.close),
                      ),
              ),
            ),
            const SizedBox(height: 7),
            Wrap(spacing: 7, children: [
              ChoiceChip(label: const Text('ALL'), selected: _statusFilter == 'all',
                onSelected: (_) => setState(() => _statusFilter = 'all')),
              ChoiceChip(label: const Text('ACTIVE'), selected: _statusFilter == 'active',
                onSelected: (_) => setState(() => _statusFilter = 'active')),
              ChoiceChip(label: const Text('SUSPENDED'), selected: _statusFilter == 'suspended',
                onSelected: (_) => setState(() => _statusFilter = 'suspended')),
            ]),
          ]),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
            children: [
              const Text('OFFICIAL AGENCY DIRECTORY',
                  style: TextStyle(color: _sectionAccent, fontWeight: FontWeight.w900, letterSpacing: .8)),
              const SizedBox(height: 8),
              if (filteredAgencies.isEmpty && !_loading)
                const Text('No approved agencies are registered yet.', style: TextStyle(color: Color(0xFF51465F))),
              for (final agency in filteredAgencies) _agencyCard(agency),
              const SizedBox(height: 14),
              const Text('AGENCY APPLICATION REVIEW QUEUE',
                  style: TextStyle(color: _sectionAccent, fontWeight: FontWeight.w900, letterSpacing: .8)),
              const SizedBox(height: 8),
              if (filteredApplications.isEmpty && !_loading)
                const Text('No agency applications have reached the server yet. Ask the applicant to check the submission status and any validation message.', style: TextStyle(color: Color(0xFF51465F))),
              for (final row in filteredApplications) _applicationCard(row),
            ],
          ),
        ),
      ],
    );
  }
}
