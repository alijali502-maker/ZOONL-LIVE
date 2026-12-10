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
    final note = await _askNote(
      decision == 'approved' ? 'Approve agency application' : 'Reject agency application',
      'Internal review note (optional)',
    );
    if (note == null) return;

    try {
      if (decision == 'approved') {
        if (row['application_status'] != 'documents_submitted') {
          _message('The applicant must submit the requested documents before approval.');
          return;
        }
        final receiptPath = (row['deposit_receipt_path'] ?? '').toString().trim();
        if (receiptPath.isEmpty) {
          _message('The agreed deposit receipt must be uploaded before approval.');
          return;
        }
        if (row['deposit_status'] != 'verified') {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              backgroundColor: _panel,
              title: const Text('Verify receipt and approve?', style: TextStyle(color: _gold)),
              content: Text(
                'Confirm that you personally checked the uploaded deposit receipt and the agreed amount of USD ${row['negotiated_deposit_amount'] ?? row['deposit_amount']}. The deposit will be marked verified first, then the agency application will be approved.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('CANCEL'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('VERIFY & APPROVE'),
                ),
              ],
            ),
          );
          if (confirmed != true) return;
          await Backend.client.rpc(
            'owner_set_agency_deposit_status',
            params: {
              'p_application_id': row['id'].toString(),
              'p_deposit_status': 'verified',
              'p_review_note': note,
            },
          );
        }
      }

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
      await _load();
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


  Future<void> _editAgencyPaymentAccount([Map<String, dynamic>? account]) async {
    final label = TextEditingController(text: (account?['label'] ?? '').toString());
    final country = TextEditingController(text: (account?['country'] ?? 'Pakistan').toString());
    final currency = TextEditingController(text: (account?['currency'] ?? 'PKR').toString());
    final holder = TextEditingController(text: (account?['account_holder'] ?? '').toString());
    final bank = TextEditingController(text: (account?['bank_name'] ?? '').toString());
    final number = TextEditingController(text: (account?['account_number'] ?? '').toString());
    final iban = TextEditingController(text: (account?['iban'] ?? '').toString());
    final provider = TextEditingController(text: (account?['wallet_provider'] ?? '').toString());
    final wallet = TextEditingController(text: (account?['wallet_number'] ?? '').toString());
    final instructions = TextEditingController(text: (account?['instructions'] ?? '').toString());
    final branch = TextEditingController(text: (account?['branch_details'] ?? '').toString());
    const currencyByCountry = {
      'Pakistan': 'PKR', 'United Arab Emirates': 'AED', 'Saudi Arabia': 'SAR',
      'United States': 'USD', 'United Kingdom': 'GBP', 'India': 'INR',
      'Qatar': 'QAR', 'Kuwait': 'KWD', 'Bahrain': 'BHD', 'Oman': 'OMR',
    };
    var method = (account?['method_type'] ?? 'bank').toString();
    var active = account?['is_active'] != false;
    final saved = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setDialogState) => AlertDialog(
      backgroundColor: _panel,
      title: Text(account == null ? 'Add Owner Payment Account' : 'Edit Owner Payment Account', style: const TextStyle(color: _gold)),
      content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: label, decoration: const InputDecoration(labelText: 'Card label (e.g. Pakistan Bank)')),
        DropdownButtonFormField<String>(
          value: currencyByCountry.containsKey(country.text) ? country.text : 'Pakistan',
          decoration: const InputDecoration(labelText: 'Account country'),
          items: currencyByCountry.keys.map((value) => DropdownMenuItem(value: value, child: Text(value))).toList(),
          onChanged: (value) {
            if (value == null) return;
            setDialogState(() { country.text = value; currency.text = currencyByCountry[value]!; });
          },
        ),
        DropdownButtonFormField<String>(
          value: currencyByCountry.values.contains(currency.text.toUpperCase()) ? currency.text.toUpperCase() : 'PKR',
          decoration: const InputDecoration(labelText: 'Currency'),
          items: currencyByCountry.values.toSet().map((value) => DropdownMenuItem(value: value, child: Text(value))).toList(),
          onChanged: (value) { if (value != null) setDialogState(() => currency.text = value); },
        ),
        DropdownButtonFormField<String>(value: method, decoration: const InputDecoration(labelText: 'Payment method'),
          items: const [DropdownMenuItem(value:'bank',child:Text('Bank account')),DropdownMenuItem(value:'wallet',child:Text('Mobile wallet')),DropdownMenuItem(value:'other',child:Text('Other'))],
          onChanged: (v) => setDialogState(() => method = v ?? 'bank')),
        TextField(controller: holder, decoration: const InputDecoration(labelText: 'Account holder name')),
        TextField(controller: bank, decoration: const InputDecoration(labelText: 'Bank name')),
        TextField(controller: number, decoration: const InputDecoration(labelText: 'Account number')),
        TextField(controller: iban, decoration: const InputDecoration(labelText: 'IBAN')),
        TextField(controller: provider, decoration: const InputDecoration(labelText: 'Wallet provider (if applicable)')),
        TextField(controller: wallet, decoration: const InputDecoration(labelText: 'Wallet / mobile number')),
        TextField(controller: branch, decoration: const InputDecoration(labelText: 'Branch details')),
        TextField(controller: instructions, minLines: 2, maxLines: 3, decoration: const InputDecoration(labelText: 'Payment instructions')),
        SwitchListTile(value: active, onChanged: (v) => setDialogState(() => active = v), title: const Text('Account is active')),
        const SizedBox(height: 8),
        const Text('This card is private. It is only shown to an agency after you explicitly share it in that agency conversation.', style: TextStyle(color: _muted, fontSize: 11)),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('CANCEL')),
        FilledButton(onPressed: () {
          if (label.text.trim().isEmpty || country.text.trim().isEmpty || currency.text.trim().isEmpty || holder.text.trim().isEmpty ||
              (number.text.trim().isEmpty && iban.text.trim().isEmpty && wallet.text.trim().isEmpty)) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter label, country, currency, account holder and at least one account identifier.')));
            return;
          }
          Navigator.pop(ctx, true);
        }, child: const Text('SAVE ACCOUNT')),
      ],
    )));
    if (saved == true) {
      try {
        await Backend.client.rpc('owner_save_agency_payment_account', params: {
          'p_account_id': account?['id'],
          'p_label': label.text.trim(),
          'p_country': country.text.trim(),
          'p_currency': currency.text.trim().toUpperCase(),
          'p_method_type': method,
          'p_account_holder': holder.text.trim(),
          'p_bank_name': bank.text.trim(),
          'p_account_number': number.text.trim(),
          'p_iban': iban.text.trim(),
          'p_wallet_provider': provider.text.trim(),
          'p_wallet_number': wallet.text.trim(),
          'p_branch_details': branch.text.trim(),
          'p_instructions': instructions.text.trim(),
          'p_is_active': active,
        });
        _message('Payment account saved privately.');
        if (mounted) setState(() {});
      } catch (e) { _message('Payment account could not be saved: $e'); }
    }
    label.dispose(); country.dispose(); currency.dispose(); holder.dispose(); bank.dispose();
    number.dispose(); iban.dispose(); provider.dispose(); wallet.dispose(); instructions.dispose(); branch.dispose();
  }

  Future<void> _manageAgencyPaymentAccounts() async {
    await showDialog<void>(context: context, builder: (ctx) => Dialog(
      backgroundColor: _panel,
      child: SizedBox(width: 560, height: 520, child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('OWNER PAYMENT ACCOUNTS', style: TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 6),
          const Text('Saved accounts stay private until you share one with a specific agency.', style: TextStyle(color: _muted, fontSize: 11)),
          const SizedBox(height: 10),
          Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: () async { await _editAgencyPaymentAccount(); if (ctx.mounted) Navigator.pop(ctx); }, icon: const Icon(Icons.add), label: const Text('ADD ACCOUNT'))),
          const Divider(color: _muted),
          Expanded(child: FutureBuilder<List<dynamic>>(
            future: Backend.client.rpc('owner_list_agency_payment_accounts').then((value) => value is List ? value : <dynamic>[]),
            builder: (context, snapshot) {
              final accounts = snapshot.data ?? const [];
              if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
              if (accounts.isEmpty) return const Center(child: Text('No payment accounts saved yet.', style: TextStyle(color: _muted)));
              return ListView(children: [for (final raw in accounts) Builder(builder: (context) {
                final a = Map<String, dynamic>.from(raw as Map);
                return Card(color: const Color(0xFF243442), child: ListTile(
                  title: Text('${a['label']} • ${a['country']} (${a['currency']})', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                  subtitle: Text('${a['method_type']} • ${a['account_holder']} • ${a['is_active'] == true ? 'Active' : 'Inactive'}', style: const TextStyle(color: _muted)),
                  trailing: IconButton(icon: const Icon(Icons.edit, color: _gold), onPressed: () async { await _editAgencyPaymentAccount(a); if (ctx.mounted) Navigator.pop(ctx); }),
                ));
              })]);
            },
          )),
          Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CLOSE'))),
        ]),
      )),
    ));
  }

  Future<void> _shareAgencyPaymentAccount(Map<String, dynamic> application) async {
    try {
      final rawAccounts = await Backend.client.rpc('owner_list_agency_payment_accounts');
      final accounts = rawAccounts is List ? rawAccounts.where((a) => a is Map && a['is_active'] == true).toList() : <dynamic>[];
      if (accounts.isEmpty) { _message('Save an active Owner payment account first.'); return; }
      final selected = await showDialog<String>(context: context, builder: (ctx) => SimpleDialog(
        backgroundColor: _panel,
        title: const Text('Share payment card with this agency', style: TextStyle(color: _gold)),
        children: [for (final raw in accounts) Builder(builder: (context) {
          final a = Map<String, dynamic>.from(raw as Map);
          return SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, a['id'].toString()),
            child: ListTile(
              leading: const Icon(Icons.account_balance_wallet, color: _gold),
              title: Text(a['label'].toString(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              subtitle: Text('${a['country']} • ${a['currency']} • ${a['method_type']}', style: const TextStyle(color: _muted)),
            ),
          );
        })],
      ));
      if (selected == null) return;
      await Backend.client.rpc('owner_share_agency_payment_account', params: {'p_application_id': application['id'].toString(), 'p_account_id': selected});
      _message('Payment card shared only with ${application['proposed_name'] ?? 'this agency'}. It will hide after the deposit receipt is submitted.');
    } catch (e) { _message('Could not share payment card: $e'); }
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
          if (row['contact_details'] is Map) ...[
            _status('Mobile', (row['contact_details']['phone'] ?? 'not provided').toString()),
            _status('WhatsApp', (row['contact_details']['whatsapp'] ?? 'not provided').toString()),
          ],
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
              if (canReply || status == 'upload_requested')
                OutlinedButton.icon(onPressed:()=>_shareAgencyPaymentAccount(row),icon:const Icon(Icons.account_balance_wallet),label:const Text('SEND PAYMENT CARD')),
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
                if (status != 'approved' && status != 'rejected') ...[
                  FilledButton.icon(
                    onPressed: pendingDocs && row['deposit_receipt_path'] != null
                        ? () => _reviewApplication(row, 'approved')
                        : null,
                    icon: const Icon(Icons.verified_rounded),
                    label: Text(depositVerified ? 'APPROVE AGENCY' : 'VERIFY & APPROVE AGENCY'),
                  ),
                  if (!pendingDocs)
                    const Text('Approval unlocks after the applicant uploads the requested documents.',
                      style: TextStyle(color: _muted, fontSize: 11)),
                  if (pendingDocs && !depositVerified)
                    const Text('Verify the agreed deposit receipt first. Approval unlocks after verification.',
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
              OutlinedButton.icon(onPressed: _manageAgencyPaymentAccounts, icon: const Icon(Icons.account_balance_wallet_outlined, size: 16), label: const Text('ACCOUNTS')),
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
