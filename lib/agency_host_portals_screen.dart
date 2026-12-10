import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/backend.dart';
import 'host_verification_screen.dart';

const _agencyInk = Color(0xFF2E2140);
const _agencyPurple = Color(0xFF8061A8);
const _agencyGold = Color(0xFF67D7D0);
const _agencyLilac = Color(0xFFF2ECF8);
const _agencyMuted = Color(0xFF766B80);
const _agencyCountryDialCodes = <String, String>{
  'Afghanistan': '+93', 'Australia': '+61', 'Bahrain': '+973',
  'Bangladesh': '+880', 'Canada': '+1', 'China': '+86', 'Egypt': '+20',
  'France': '+33', 'Germany': '+49', 'India': '+91', 'Indonesia': '+62',
  'Iraq': '+964', 'Italy': '+39', 'Japan': '+81', 'Jordan': '+962',
  'Kenya': '+254', 'Kuwait': '+965', 'Malaysia': '+60', 'Nepal': '+977',
  'Netherlands': '+31', 'New Zealand': '+64', 'Nigeria': '+234',
  'Oman': '+968', 'Pakistan': '+92', 'Philippines': '+63', 'Qatar': '+974',
  'Saudi Arabia': '+966', 'Singapore': '+65', 'South Africa': '+27',
  'Sri Lanka': '+94', 'Switzerland': '+41', 'Thailand': '+66',
  'Turkey': '+90', 'United Arab Emirates': '+971',
  'United Kingdom': '+44', 'United States': '+1',
};

String _agencyE164(String dialCode, String rawNumber) {
  var digits = rawNumber.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.startsWith('00')) digits = digits.substring(2);
  final codeDigits = dialCode.replaceAll(RegExp(r'[^0-9]'), '');
  var national = digits.startsWith(codeDigits)
      ? digits.substring(codeDigits.length)
      : digits;
  if (national.startsWith('0')) national = national.substring(1);
  return '$dialCode$national';
}

String _agencyNationalNumber(String rawNumber, String dialCode) {
  final digits = rawNumber.replaceAll(RegExp(r'[^0-9]'), '');
  final codeDigits = dialCode.replaceAll(RegExp(r'[^0-9]'), '');
  return digits.startsWith(codeDigits) ? digits.substring(codeDigits.length) : digits;
}

String _agencyCurrencyForCountry(String country) => switch (country) {
  'Afghanistan' => 'AFN',
  'Australia' => 'AUD',
  'Bahrain' => 'BHD',
  'Bangladesh' => 'BDT',
  'Canada' => 'CAD',
  'China' => 'CNY',
  'Egypt' => 'EGP',
  'France' || 'Germany' || 'Italy' || 'Netherlands' => 'EUR',
  'India' => 'INR',
  'Indonesia' => 'IDR',
  'Iraq' => 'IQD',
  'Japan' => 'JPY',
  'Jordan' => 'JOD',
  'Kenya' => 'KES',
  'Kuwait' => 'KWD',
  'Malaysia' => 'MYR',
  'Nepal' => 'NPR',
  'New Zealand' => 'NZD',
  'Nigeria' => 'NGN',
  'Oman' => 'OMR',
  'Pakistan' => 'PKR',
  'Philippines' => 'PHP',
  'Qatar' => 'QAR',
  'Saudi Arabia' => 'SAR',
  'Singapore' => 'SGD',
  'South Africa' => 'ZAR',
  'Sri Lanka' => 'LKR',
  'Switzerland' => 'CHF',
  'Thailand' => 'THB',
  'Turkey' => 'TRY',
  'United Arab Emirates' => 'AED',
  'United Kingdom' => 'GBP',
  'United States' => 'USD',
  _ => 'USD',
};


class OfficialAgencyPortalScreen extends StatefulWidget {
  const OfficialAgencyPortalScreen({super.key});

  @override
  State<OfficialAgencyPortalScreen> createState() =>
      _OfficialAgencyPortalScreenState();
}

class _OfficialAgencyPortalScreenState
    extends State<OfficialAgencyPortalScreen> {
  bool _loading = true;
  bool _submitting = false;
  bool _hostAndAdultVerified = false;
  String? _uploadStatus;
  double _uploadProgress = 0;
  String? _error;
  Map<String, dynamic> _dashboard = {};
  List<Map<String, dynamic>> _applications = [];
  Map<String, Map<String, dynamic>> _agencyReports = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final uid = Backend.currentUserId;
      if (uid == null) throw StateError('Sign in is required.');
      final verificationRows = await Backend.client
          .from('host_verification_submissions')
          .select('date_of_birth')
          .eq('user_id', uid)
          .eq('verification_status', 'approved')
          .limit(1);
      final verificationRow = verificationRows.isEmpty ? null : verificationRows.first;
      final verifiedDob = DateTime.tryParse((verificationRow?['date_of_birth'] ?? '').toString());
      final today = DateTime.now();
      final adultCutoff = DateTime(today.year - 18, today.month, today.day);
      final hostAndAdultVerified = verifiedDob != null && !verifiedDob.isAfter(adultCutoff);
      final dynamic result =
          await Backend.client.rpc('get_my_agency_dashboard');
      final dashboard = result is Map
          ? Map<String, dynamic>.from(result)
          : <String, dynamic>{};
      final dynamic agenciesRaw = dashboard['agencies'];
      final dynamic membersRaw = dashboard['members'];
      dashboard['agencies'] = agenciesRaw is List
          ? agenciesRaw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      dashboard['members'] = membersRaw is List
          ? membersRaw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      final appsRaw = await Backend.client
          .from('agency_applications')
          .select('*')
          .eq('applicant_id', Backend.currentUserId!)
          .order('created_at', ascending: false)
          .limit(10);
      final reports = <String, Map<String, dynamic>>{};
      final monthStart = DateTime(DateTime.now().year, DateTime.now().month)
          .toIso8601String().split('T').first;
      for (final agency in (dashboard['agencies'] as List<Map<String, dynamic>>)) {
        final agencyId = agency['id']?.toString();
        if (agencyId == null || agencyId.isEmpty) continue;
        final reportRaw = await Backend.client.rpc('get_my_agency_earning_report', params: {
          'p_agency_id': agencyId,
          'p_month_start': monthStart,
        });
        if (reportRaw is Map) {
          reports[agencyId] = Map<String, dynamic>.from(reportRaw);
        }
      }
      if (!mounted) return;
      setState(() {
        _dashboard = dashboard;
        _applications = appsRaw.map((e) => Map<String, dynamic>.from(e)).toList();
        _agencyReports = reports;
        _hostAndAdultVerified = hostAndAdultVerified;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Agency portal could not load. $e';
        _loading = false;
      });
    }
  }

  Future<void> _startApplication() async {
    if (!_hostAndAdultVerified) {
      _message('Approved Host ID verification and verified adult identity (18+) are required before an agency request can be sent.');
      return;
    }
    final name = TextEditingController();
    final phone = TextEditingController();
    final whatsapp = TextEditingController();
    final message = TextEditingController();
    String country = 'United Arab Emirates';
    String dialCode = _agencyCountryDialCodes[country] ?? '+971';
    String type = 'streamer';
    final form = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Request an Official Agency'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const _AgencySeal(size: 66),
                const Text('Step 1 of 2 • Approved Host ID verification and adult verification (18+) are required. Send your agency name and contact details first. Do not pay or upload documents until the Owner replies.'),
                TextField(controller: name, decoration: const InputDecoration(labelText: 'Proposed agency name')),
                DropdownButtonFormField<String>(
                  value: country, isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Agency country'),
                  items: const ['Afghanistan','Australia','Bahrain','Bangladesh','Canada','China','Egypt','France','Germany','India','Indonesia','Iraq','Italy','Japan','Jordan','Kenya','Kuwait','Malaysia','Nepal','Netherlands','New Zealand','Nigeria','Oman','Pakistan','Philippines','Qatar','Saudi Arabia','Singapore','South Africa','Sri Lanka','Switzerland','Thailand','Turkey','United Arab Emirates','United Kingdom','United States']
                    .map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
                  onChanged: (v) => setDialogState(() {
                    country = v ?? country;
                    dialCode = _agencyCountryDialCodes[country] ?? '+971';
                  }),
                ),
                DropdownButtonFormField<String>(
                  value: type, decoration: const InputDecoration(labelText: 'Agency category'),
                  items: const [
                    DropdownMenuItem(value: 'streamer', child: Text('Streamer Agency')),
                    DropdownMenuItem(value: 'topup', child: Text('Top-up Agency')),
                    DropdownMenuItem(value: 'both', child: Text('Streamer + Top-up Agency')),
                  ],
                  onChanged: (v) => setDialogState(() => type = v ?? 'streamer'),
                ),
                TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: 'Mobile number', prefixText: '$dialCode ')),
                TextField(controller: whatsapp, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: 'WhatsApp number', prefixText: '$dialCode ')),
                TextField(controller: message, minLines: 3, maxLines: 5, decoration: const InputDecoration(labelText: 'Message to Owner • request, question or discount request')),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(onPressed: () {
              final mobileDigits = phone.text.replaceAll(RegExp(r'[^0-9]'), '');
              final whatsappDigits = whatsapp.text.replaceAll(RegExp(r'[^0-9]'), '');
              if (name.text.trim().isEmpty ||
                  mobileDigits.length < 6 || mobileDigits.length > 15 ||
                  whatsappDigits.length < 6 || whatsappDigits.length > 15 ||
                  message.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter the agency name, valid mobile and WhatsApp numbers, and a message.')));
                return;
              }
              Navigator.pop(dialogContext, true);
            }, child: const Text('Send request')),
          ],
        ),
      ),
    );
    try {
      if (form != true) return;
      setState(() => _submitting = true);
      await Backend.client.rpc('submit_agency_inquiry', params: {
        'p_proposed_name': name.text.trim(),
        'p_agency_type': type,
        'p_contact_details': {
          'country': country,
          'calling_code': dialCode,
          'phone': _agencyE164(dialCode, phone.text),
          'whatsapp': _agencyE164(dialCode, whatsapp.text),
        },
        'p_message': message.text.trim(),
      });
      _message('Agency request sent to Owner. Track the reply in this portal.');
      await _load();
    } on PostgrestException catch (e) {
      _message('Agency request failed: ${e.message}');
    } catch (e) {
      _message('Agency request failed: $e');
    } finally {
      name.dispose(); phone.dispose(); whatsapp.dispose(); message.dispose();
      if (mounted) setState(() => _submitting = false);
    }
  }


  Future<void> _editOwnAgencyDetails(Map<String, dynamic> app) async {
    final contact = app['contact_details'] is Map ? Map<String, dynamic>.from(app['contact_details'] as Map) : <String, dynamic>{};
    final dialCode = _agencyCountryDialCodes[(contact['country'] ?? '').toString()] ?? '+971';
    final phone = TextEditingController(text: _agencyNationalNumber((contact['phone'] ?? '').toString(), dialCode));
    final whatsapp = TextEditingController(text: _agencyNationalNumber((contact['whatsapp'] ?? '').toString(), dialCode));
    final holder = TextEditingController(text: (app['bank_account_holder'] ?? '').toString());
    final bank = TextEditingController(text: (app['bank_name'] ?? '').toString());
    final iban = TextEditingController(text: (app['bank_iban'] ?? '').toString());
    String bankCountry = (app['bank_country'] ?? contact['country'] ?? 'United Arab Emirates').toString();
    final currency = TextEditingController(
      text: (app['bank_currency'] ?? _agencyCurrencyForCountry(bankCountry)).toString(),
    );
    final saved = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Update Agency Contact and Bank Details'),
      content: SizedBox(width: 460, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: 'Mobile number', prefixText: '$dialCode ')),
        TextField(controller: whatsapp, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: 'WhatsApp number', prefixText: '$dialCode ')),
        TextField(controller: holder, decoration: const InputDecoration(labelText: 'Account holder name')),
        TextField(controller: bank, decoration: const InputDecoration(labelText: 'Bank name')),
        TextField(controller: iban, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'IBAN / account number')),
        TextField(controller: currency, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Currency code')),
        DropdownButtonFormField<String>(
          value: bankCountry,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Bank account country'),
          items: const ['Afghanistan','Australia','Bahrain','Bangladesh','Canada','China','Egypt','France','Germany','India','Indonesia','Iraq','Italy','Japan','Jordan','Kenya','Kuwait','Malaysia','Nepal','Netherlands','New Zealand','Nigeria','Oman','Pakistan','Philippines','Qatar','Saudi Arabia','Singapore','South Africa','Sri Lanka','Switzerland','Thailand','Turkey','United Arab Emirates','United Kingdom','United States']
            .map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
          onChanged: (v) {
            if (v != null) {
              bankCountry = v;
              currency.text = _agencyCurrencyForCountry(v);
            }
          },
        ),
        const SizedBox(height: 8),
        const Text('Changes are saved to your agency application and sent to the Owner for review. Adult verification remains required.', style: TextStyle(fontSize: 11)),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('CANCEL')),
        FilledButton(onPressed: () {
          if (phone.text.trim().isEmpty || whatsapp.text.trim().isEmpty || holder.text.trim().isEmpty || bank.text.trim().isEmpty || iban.text.trim().isEmpty || currency.text.trim().isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Complete all contact and bank fields.')));
            return;
          }
          Navigator.pop(ctx, true);
        }, child: const Text('SAVE CHANGES')),
      ],
    ));
    if (saved == true) {
      try {
        await Backend.client.rpc('agency_update_own_payment_details', params: {
          'p_application_id': app['id'].toString(),
          'p_phone': _agencyE164(dialCode, phone.text),
          'p_whatsapp': _agencyE164(dialCode, whatsapp.text),
          'p_account_holder': holder.text.trim(), 'p_bank_name': bank.text.trim(), 'p_iban': iban.text.trim(),
          'p_bank_country': bankCountry, 'p_bank_currency': currency.text.trim().toUpperCase(),
        });
        _message('Agency contact and bank details updated.');
        await _load();
      } catch (e) { _message('Details could not be updated: $e'); }
    }
    phone.dispose(); whatsapp.dispose(); holder.dispose(); bank.dispose(); iban.dispose(); currency.dispose();
  }

  Widget _sharedPaymentCards(Map<String, dynamic> app) {
    return FutureBuilder<List<dynamic>>(
      future: Backend.client.rpc('get_my_shared_agency_payment_accounts', params: {'p_application_id': app['id'].toString()})
          .then((value) => value is List ? value : <dynamic>[]),
      builder: (context, snapshot) {
        final cards = snapshot.data ?? const [];
        if (cards.isEmpty) return const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 10),
          const Text('PAYMENT DETAILS SHARED BY OWNER', style: TextStyle(color: _agencyPurple, fontWeight: FontWeight.w900, fontSize: 11)),
          for (final raw in cards) Builder(builder: (context) {
            final card = Map<String, dynamic>.from(raw as Map);
            Widget field(String label, dynamic rawValue) {
              final value = (rawValue ?? '').toString().trim();
              if (value.isEmpty) return const SizedBox.shrink();
              return Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: const TextStyle(color: _agencyMuted, fontSize: 9, fontWeight: FontWeight.w800)),
                  SelectableText(value, style: const TextStyle(color: _agencyInk, fontWeight: FontWeight.w700, fontSize: 12)),
                ])),
                IconButton(tooltip: 'Copy ${label}', onPressed: () async { await Clipboard.setData(ClipboardData(text: value)); _message('${label} copied.'); }, icon: const Icon(Icons.copy_rounded, color: _agencyPurple, size: 18)),
              ]));
            }
            return Container(
              margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFE4F8F5), Color(0xFFF0E8FF), Color(0xFFFFEAF1)]), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFB7DCD7))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text((card['label'] ?? 'Owner payment account').toString(), style: const TextStyle(color: _agencyInk, fontWeight: FontWeight.w900, fontSize: 14)),
                Text('${card['country'] ?? ''} • ${card['currency'] ?? ''} • ${card['method_type'] ?? ''}', style: const TextStyle(color: _agencyPurple, fontSize: 10, fontWeight: FontWeight.w800)),
                const Divider(color: Color(0xFFD6CDE6)),
                field('Account holder', card['account_holder']), field('Bank', card['bank_name']),
                field('Account number', card['account_number']), field('IBAN', card['iban']),
                field('Wallet provider', card['wallet_provider']), field('Wallet number', card['wallet_number']),
                field('Branch details', card['branch_details']), field('Instructions', card['instructions']),
                const Text('This private card is shown only for this application and will disappear after the deposit receipt is submitted.', style: TextStyle(color: _agencyMuted, fontSize: 10)),
              ]),
            );
          }),
        ]);
      },
    );
  }

  Future<void> _sendAgencyMessage(Map<String, dynamic> app) async {
    final controller = TextEditingController();
    final result = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Message the Owner'),
      content: TextField(controller: controller,minLines:3,maxLines:5,decoration:const InputDecoration(labelText:'Your message')),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,controller.text.trim().isNotEmpty),child:const Text('Send')),
      ],
    ));
    if(result==true) {
      try {
        await Backend.client.rpc('send_agency_application_message',params:{
          'p_application_id':app['id'].toString(),
          'p_message':controller.text.trim(),
        });
        _message('Message sent to Owner.');
        await _load();
      } catch(e) { _message('Message could not be sent: $e'); }
    }
    controller.dispose();
  }

  Future<void> _uploadAgencyDocuments(Map<String, dynamic> application) async {
    final holder = TextEditingController();
    final bank = TextEditingController();
    final iban = TextEditingController();
    final reference = TextEditingController();
    final country = (application['contact_details'] is Map
      ? (application['contact_details']['country'] ?? '').toString() : '').toString();
    String bankCountry = country.isEmpty ? 'United Arab Emirates' : country;
    XFile? front; XFile? back; XFile? bankProof; XFile? receipt;
    final form = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, setDialogState) => AlertDialog(
        title: const Text('Step 2 • Secure Agency Documents'),
        content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Owner has requested documents. Upload both sides of your ID, bank proof and the agreed USD ${application['negotiated_deposit_amount'] ?? 300} deposit receipt. Select the country where your own bank account is held.'),
          TextField(controller: holder, decoration: const InputDecoration(labelText: 'Bank account holder name')),
          TextField(controller: bank, decoration: const InputDecoration(labelText: 'Bank name')),
          TextField(controller: iban, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'IBAN / account number')),
          DropdownButtonFormField<String>(
            value: bankCountry.isEmpty ? 'United Arab Emirates' : bankCountry,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Bank account country'),
            items: const ['Afghanistan','Australia','Bahrain','Bangladesh','Canada','China','Egypt','France','Germany','India','Indonesia','Iraq','Italy','Japan','Jordan','Kenya','Kuwait','Malaysia','Nepal','Netherlands','New Zealand','Nigeria','Oman','Pakistan','Philippines','Qatar','Saudi Arabia','Singapore','South Africa','Sri Lanka','Switzerland','Thailand','Turkey','United Arab Emirates','United Kingdom','United States']
              .map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) => setDialogState(() => bankCountry = v ?? bankCountry),
          ),
          Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text('Currency: ${_agencyCurrencyForCountry(bankCountry)}', style: const TextStyle(fontWeight: FontWeight.w700)))),
          TextField(controller: reference, decoration: const InputDecoration(labelText: 'Deposit transaction reference (optional)')),
          _pickAgencyFile('ID card front', front, (v) => setDialogState(() => front = v)),
          _pickAgencyFile('ID card back', back, (v) => setDialogState(() => back = v)),
          _pickAgencyFile('Bank proof / account confirmation', bankProof, (v) => setDialogState(() => bankProof = v)),
          _pickAgencyFile('Agreed deposit receipt', receipt, (v) => setDialogState(() => receipt = v)),
          const Text('Your bank account name and IBAN are used for agency settlements. ZOONL LIVE will not ask you to upload another person’s bank account. Files are stored in private storage and visible only to authorized reviewers.'),
        ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            if (holder.text.trim().isEmpty || bank.text.trim().isEmpty || iban.text.trim().isEmpty || front == null || back == null || bankProof == null || receipt == null) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('All ID, bank and deposit documents are required.')));
              return;
            }
            Navigator.pop(dialogContext, true);
          }, child: const Text('Submit documents')),
        ],
      )),
    );
    try {
      if (form != true) return;
      setState(() { _submitting = true; _uploadProgress = 0; _uploadStatus = 'Preparing secure document upload…'; });
      final uid = Backend.currentUserId!;
      var completedUploads = 0;
      Future<String> upload(XFile file, String label) async {
        final ext = file.name.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
        final path = '$uid/agency_${application['id']}_${label}_${DateTime.now().microsecondsSinceEpoch}.$ext';
        if (mounted) setState(() => _uploadStatus = 'Uploading $label…');
        await Backend.client.storage.from('agency-documents-private').uploadBinary(path, await file.readAsBytes(),
          fileOptions: FileOptions(contentType: ext == 'png' ? 'image/png' : 'image/jpeg', upsert: false));
        completedUploads++;
        if (mounted) setState(() { _uploadProgress = completedUploads / 4; _uploadStatus = '$label uploaded successfully'; });
        return path;
      }
      final frontPath = await upload(front!, 'id_front');
      final backPath = await upload(back!, 'id_back');
      final bankPath = await upload(bankProof!, 'bank_proof');
      final receiptPath = await upload(receipt!, 'deposit_receipt');
      final currency = _agencyCurrencyForCountry(bankCountry);
      await Backend.client.rpc('submit_agency_documents', params: {
        'p_application_id': application['id'],
        'p_id_front_path': frontPath, 'p_id_back_path': backPath,
        'p_bank_account_holder': holder.text.trim(), 'p_bank_name': bank.text.trim(),
        'p_bank_iban': iban.text.trim(), 'p_bank_country': bankCountry, 'p_bank_currency': currency,
        'p_bank_proof_path': bankPath, 'p_deposit_reference': reference.text.trim().isEmpty ? 'Receipt uploaded' : reference.text.trim(),
        'p_deposit_receipt_path': receiptPath,
      });
      if (mounted) setState(() { _uploadProgress = 1; _uploadStatus = 'All documents uploaded and submitted successfully. Owner review is pending.'; });
      _message('Agency documents uploaded successfully. Owner verification is pending.');
      await _load();
    } catch (e) {
      if (mounted) setState(() => _uploadStatus = 'Upload failed. No successful submission was recorded.');
      _message('Document submission failed: $e');
    } finally {
      holder.dispose(); bank.dispose(); iban.dispose(); reference.dispose();
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _pickAgencyFile(String label, XFile? file, ValueChanged<XFile?> onPicked) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: OutlinedButton.icon(
      onPressed: () async {
        final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
        if (picked != null) onPicked(picked);
      },
      icon: const Icon(Icons.upload_file),
      label: Text(file == null ? 'Upload $label' : '$label selected'),
    ),
  );

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) {
    final agencies = (_dashboard['agencies'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final members = (_dashboard['members'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Official Agency Portal'),
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const _AgencyPortalBanner(),
                  const SizedBox(height: 14),
                  if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
                  if (agencies.isEmpty && !_applications.any((app) => ['inquiry','upload_requested','documents_submitted','pending'].contains(app['application_status']))) ...[
                    const _AgencyInfoCard(
                      title: 'Apply for an Official Agency',
                      detail: 'An agency request can be sent only after approved Host ID verification and verified adult identity (18+). Choose the agency country first so the mobile and WhatsApp country code is filled automatically. The Owner will reply with the next step.',
                      icon: Icons.business_center,
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: _submitting || !_hostAndAdultVerified ? null : _startApplication,
                      icon: const Icon(Icons.add_business),
                      label: Text(_submitting ? 'Submitting…' : 'Apply for Official Agency'),
                    ),
                    if (!_hostAndAdultVerified) ...[
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text('Host ID verification must be approved and the applicant must be 18+ before an agency request is enabled.',
                          style: TextStyle(color: _agencyMuted, fontSize: 12)),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => const HostVerificationScreen(),
                          ));
                          if (mounted) await _load();
                        },
                        icon: const Icon(Icons.verified_user_outlined),
                        label: const Text('OPEN HOST VERIFICATION'),
                      ),
                    ],
                  ],
                  for (final agency in agencies) ...[
                    _OfficialAgencyIdCard(agency: agency),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: _MetricCard(label: 'ACTIVE HOSTS', value: '${agency['member_count'] ?? 0}', icon: Icons.groups_2)),
                        const SizedBox(width: 8),
                        Expanded(child: _MetricCard(label: 'PORTAL STATUS', value: 'APPROVED', icon: Icons.verified)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final entry in ((agency['earnings_by_currency'] is Map)
                        ? Map<String, dynamic>.from(agency['earnings_by_currency'] as Map).entries
                        : <MapEntry<String, dynamic>>[])) ...[
                      Row(
                        children: [
                          Expanded(child: _MetricCard(
                            label: 'GROSS ${entry.key}',
                            value: (entry.value['gross_earnings'] ?? 0).toString(),
                            icon: Icons.account_balance_wallet_outlined,
                          )),
                          const SizedBox(width: 8),
                          Expanded(child: _MetricCard(
                            label: 'AGENCY COMMISSION',
                            value: (entry.value['agency_commission'] ?? 0).toString(),
                            icon: Icons.payments_outlined,
                          )),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _MetricCard(
                        label: 'HOST EARNINGS • ${entry.key}',
                        value: (entry.value['host_earnings'] ?? 0).toString(),
                        icon: Icons.groups_2,
                      ),
                      const SizedBox(height: 8),
                    ],
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: () => _openAgencyPopup(
                        agency,
                        members,
                        _agencyReports[agency['id']?.toString()] ?? <String, dynamic>{},
                      ),
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Open Agency Control Popup'),
                    ),
                  ],
                  if (_uploadStatus != null) ...[
                    Container(
                      margin: const EdgeInsets.only(top: 8, bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFE2F8F3), Color(0xFFEDE5FF)]), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFF9ADFD4))),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [const Icon(Icons.cloud_done_rounded, color: Color(0xFF398B7D)), const SizedBox(width: 8), Expanded(child: Text(_uploadStatus!, style: const TextStyle(color: _agencyInk, fontWeight: FontWeight.w700)))]),
                        const SizedBox(height: 9),
                        ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: _uploadProgress, minHeight: 7, backgroundColor: Colors.white, color: const Color(0xFF43BDAE))),
                      ]),
                    ),
                  ],
                  if (_applications.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    const Text('APPLICATION HISTORY', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .8)),
                    for (final app in _applications)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.business_outlined),
                              title: Text((app['proposed_name'] ?? 'Agency application').toString()),
                              subtitle: Text('Status: ${app['application_status']} • Agreed deposit: ${app['negotiated_deposit_amount'] ?? 300} USD\\n${app['owner_upload_request'] ?? app['review_note'] ?? 'Waiting for Owner reply'}'),
                            ),
                            _sharedPaymentCards(app),
                            if (['documents_submitted','approved'].contains(app['application_status']))
                              Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: _submitting ? null : () => _editOwnAgencyDetails(app), icon: const Icon(Icons.edit_note), label: const Text('EDIT MY BANK / CONTACT DETAILS'))),
                            FutureBuilder<List<dynamic>>(
                              future: Backend.client.from('agency_application_messages').select('sender_role,message,created_at').eq('application_id',app['id'].toString()).order('created_at'),
                              builder:(context,snapshot) {
                                final msgs=snapshot.data ?? const [];
                                if(msgs.isEmpty) return const SizedBox.shrink();
                                return Container(
                                  width:double.infinity,padding:const EdgeInsets.all(10),
                                  decoration:BoxDecoration(color:_agencyLilac,borderRadius:BorderRadius.circular(10)),
                                  child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                                    const Text('OWNER / APPLICANT MESSAGES',style:TextStyle(fontWeight:FontWeight.w900,fontSize:11,color:_agencyPurple)),
                                    for(final m in msgs)
                                      Padding(padding:const EdgeInsets.only(top:5),child:Text('${m['sender_role']=='owner'?'OWNER':'YOU'}: ${m['message']}',style:const TextStyle(color:_agencyInk,fontSize:12))),
                                  ]),
                                );
                              },
                            ),
                            Wrap(spacing:8,children:[
                              if (!['approved','rejected'].contains(app['application_status']))
                                TextButton.icon(onPressed:()=>_sendAgencyMessage(app),icon:const Icon(Icons.chat),label:const Text('MESSAGE OWNER')),
                              if (app['application_status']=='upload_requested')
                                FilledButton.icon(onPressed:_submitting?null:()=>_uploadAgencyDocuments(app),icon:const Icon(Icons.upload_file),label:const Text('UPLOAD REQUIRED DOCUMENTS')),
                            ]),
                          ]),
                        ),
                      ),
                  ],
                  if (agencies.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    const Text('HOST DIRECTORY', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .8)),
                    for (final member in members)
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.account_circle_outlined, color: _agencyPurple),
                          title: Text((member['display_name'] ?? 'ZOONL Host').toString()),
                          subtitle: Text('ZOONL ID: ${member['zoonl_id'] ?? '—'} • Role: ${member['member_role']} • Status: ${member['member_status']}'),
                          trailing: Text((member['joined_at'] ?? '').toString().split('T').first, style: const TextStyle(fontSize: 10)),
                        ),
                      ),
                  ],
                ],
              ),
            ),
    );
  }

  Future<void> _openAgencyPopup(
    Map<String, dynamic> agency,
    List<Map<String, dynamic>> members,
    Map<String, dynamic> report,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: SizedBox(
          width: 560,
          height: MediaQuery.of(context).size.height * .78,
          child: _AgencyControlPopup(agency: agency, members: members, report: report),
        ),
      ),
    );
  }
}

class OfficialHostPortalScreen extends StatefulWidget {
  const OfficialHostPortalScreen({super.key});

  @override
  State<OfficialHostPortalScreen> createState() => _OfficialHostPortalScreenState();
}

class _OfficialHostPortalScreenState extends State<OfficialHostPortalScreen> {
  bool _loading = true;
  bool _submitting = false;
  String _source = 'direct';
  final TextEditingController _agencyCode = TextEditingController();
  Map<String, dynamic>? _kyc;
  Map<String, dynamic>? _application;
  String? _agencyName;
  String? _officialAgencyCode;
  String? _agencyLookupError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _agencyCode.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final uid = Backend.currentUserId;
      if (uid == null) throw StateError('Sign in is required.');
      final kyc = await Backend.client
          .from('host_verification_submissions')
          .select('verification_status,date_of_birth,country,review_note,reviewed_at')
          .eq('user_id', uid)
          .order('created_at', ascending: false)
          .limit(1);
      final apps = await Backend.client
          .from('host_applications')
          .select('id,application_status,registration_source,agency_id,agency_code,review_note,created_at')
          .eq('user_id', uid)
          .order('created_at', ascending: false)
          .limit(1);
      Map<String, dynamic>? agency;
      final agencyId = apps.isEmpty ? null : apps.first['agency_id']?.toString();
      if (agencyId != null && agencyId.isNotEmpty) {
        agency = await Backend.client
            .from('agencies')
            .select('agency_name,agency_code,agency_status')
            .eq('id', agencyId)
            .maybeSingle();
      }
      if (!mounted) return;
      setState(() {
        _kyc = kyc.isEmpty ? null : Map<String, dynamic>.from(kyc.first);
        _application = apps.isEmpty ? null : Map<String, dynamic>.from(apps.first);
        _agencyName = agency?['agency_name']?.toString();
        _officialAgencyCode = agency?['agency_code']?.toString();
        if (_application?['registration_source'] == 'agency') _source = 'agency';
        _agencyCode.text = (_application?['agency_code'] ?? '').toString();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _message('Host portal could not load: $e');
    }
  }

  Future<void> _lookupAgency() async {
    setState(() => _agencyLookupError = null);
    try {
      final result = await Backend.client.rpc('lookup_official_agency', params: {
        'p_agency_code': _agencyCode.text.trim(),
      });
      if (result is! Map) throw StateError('Agency lookup returned an invalid response.');
      setState(() {
        _agencyName = result['agency_name']?.toString();
        _officialAgencyCode = result['agency_code']?.toString();
      });
      _message('Official agency found: ${_agencyName ?? 'Agency'}');
    } on PostgrestException catch (e) {
      setState(() {
        _agencyName = null;
        _officialAgencyCode = null;
        _agencyLookupError = 'Agency ID could not be verified.';
      });
      _message(e.message.contains('INVALID_OR_INACTIVE_AGENCY_CODE')
          ? 'Invalid or inactive Agency ID.'
          : 'Agency lookup failed: ${e.message}');
    } catch (e) {
      _message('Agency lookup failed: $e');
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_source == 'agency' && _agencyCode.text.trim().isEmpty) {
      _message('Enter the official Agency ID / registration code.');
      return;
    }
    setState(() => _submitting = true);
    try {
      await Backend.client.rpc('submit_host_application', params: {
        'p_registration_source': _source,
        'p_agency_code': _source == 'agency' ? _agencyCode.text.trim() : null,
      });
      _message('Host application submitted. The Owner will review it.');
      await _load();
    } on PostgrestException catch (e) {
      final message = e.message;
      _message(message.contains('APPROVED_ADULT_KYC_REQUIRED')
          ? 'Approved adult ID verification is required before host registration.'
          : message.contains('INVALID_OR_INACTIVE_AGENCY_CODE')
              ? 'That Agency ID is invalid or inactive. Check the code with the agency.'
              : message.contains('HOST_APPLICATION_ALREADY_EXISTS')
                  ? 'A pending or approved host application already exists.'
                  : 'Host registration failed: $message');
    } catch (e) {
      _message('Host registration failed: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) {
    final kycStatus = (_kyc?['verification_status'] ?? '').toString();
    final kycApproved = kycStatus == 'approved';
    final appStatus = (_application?['application_status'] ?? '').toString();
    final locked = appStatus == 'pending' || appStatus == 'approved';
    return Scaffold(
      appBar: AppBar(title: const Text('Official Host Portal')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const _HostPortalBanner(),
                const SizedBox(height: 14),
                _AgencyInfoCard(
                  title: 'ID Verification',
                  detail: kycApproved
                      ? 'Your adult identity verification is approved.'
                      : kycStatus == 'pending'
                          ? 'Your ID verification is under process. Please wait for Owner review. You will be notified after approval or if more information is needed.'
                          : kycStatus == 'rejected'
                              ? 'Your ID verification was not approved. Review the Owner note below and submit the corrected information.'
                              : 'No ID verification has been submitted yet. Host registration unlocks after your 18+ ID verification is approved.',
                  icon: kycApproved ? Icons.verified_user : kycStatus == 'pending' ? Icons.hourglass_top : Icons.lock_outline,
                ),
                if (_application != null) ...[
                  const SizedBox(height: 10),
                  Card(
                    child: ListTile(
                      leading: Icon(appStatus == 'approved' ? Icons.verified : Icons.hourglass_top,
                          color: appStatus == 'approved' ? Colors.green : _agencyGold),
                      title: Text('Host application: ${appStatus.toUpperCase()}'),
                      subtitle: Text(appStatus == 'pending'
                          ? 'Your Host application is under process. Please wait for Owner approval.'
                          : appStatus == 'approved'
                              ? 'Your Host registration is approved. Your earning and agency attribution are active.'
                              : (_application?['review_note'] ?? 'Review the Owner note and update your application.').toString()),
                    ),
                  ),
                ],
                if (appStatus == 'approved' && _source == 'agency')
                  _AgencyIdMiniCard(code: _officialAgencyCode ?? _agencyCode.text, agencyName: _agencyName ?? 'Registered Agency'),
                const SizedBox(height: 14),
                if (appStatus == 'approved') ...[
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.verified, color: Colors.green, size: 32),
                      title: const Text('YOU ARE AN APPROVED HOST'),
                      subtitle: Text(
                        'Your Host registration is already approved. No further Host application is required. '
                        '${_application?['registration_source'] == 'agency' ? 'Agency: ${_agencyName ?? _officialAgencyCode ?? _application?['agency_code'] ?? 'Registered Agency'}' : 'Registration: Self / Direct'}',
                      ),
                    ),
                  ),
                ] else ...[
                  const Text('CHOOSE HOST REGISTRATION TYPE', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .7)),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'direct', label: Text('Self / Direct'), icon: Icon(Icons.person_outline)),
                      ButtonSegment(value: 'agency', label: Text('Agency'), icon: Icon(Icons.business_outlined)),
                    ],
                    selected: {_source},
                    onSelectionChanged: locked || !kycApproved ? null : (values) => setState(() => _source = values.first),
                  ),
                if (_source == 'direct')
                  const _AgencyInfoCard(
                    title: 'Main Branch / Direct Host',
                    detail: 'Your application is recorded as Main Branch / Self-Direct. The Owner policy defines a 70% direct-host share; the actual amount must be posted by the verified server-side earning ledger.',
                    icon: Icons.account_balance,
                  )
                else ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _agencyCode,
                    enabled: !locked && kycApproved,
                    textCapitalization: TextCapitalization.characters,
                    onChanged: (_) => setState(() {
                      _agencyName = null;
                      _officialAgencyCode = null;
                    }),
                    decoration: const InputDecoration(
                      labelText: 'Official Agency ID',
                      hintText: 'ZAG-XXXXXXXX',
                      prefixIcon: Icon(Icons.verified),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: locked || !kycApproved ? null : _lookupAgency,
                    icon: const Icon(Icons.search),
                    label: const Text('Verify Agency ID'),
                  ),
                  if (_agencyName != null)
                    _AgencyIdMiniCard(code: _officialAgencyCode ?? _agencyCode.text, agencyName: _agencyName!),
                  if (_agencyLookupError != null)
                    Text(_agencyLookupError!, style: const TextStyle(color: Colors.red, fontSize: 11)),
                  const SizedBox(height: 6),
                  const Text('The system checks the official Owner-issued code and displays the registered agency name before host registration.',
                      style: TextStyle(fontSize: 11, color: _agencyMuted)),
                ],
                ],
                const SizedBox(height: 14),
                if (appStatus != 'approved')
                  FilledButton.icon(
                    onPressed: locked || !kycApproved || _submitting ? null : _submit,
                    icon: const Icon(Icons.send),
                    label: Text(_submitting ? 'Submitting…' : 'Submit Host Registration'),
                  ),
                const SizedBox(height: 8),
                const Text('Applications require approved adult ID verification and Owner review. No agency ID or verified badge is issued by typing an arbitrary number.',
                    style: TextStyle(fontSize: 11, color: _agencyMuted)),
              ],
            ),
    );
  }
}

class _AgencyControlPopup extends StatelessWidget {
  final Map<String, dynamic> agency;
  final List<Map<String, dynamic>> members;
  final Map<String, dynamic> report;
  const _AgencyControlPopup({required this.agency, required this.members, required this.report});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Agency Control Center'), automaticallyImplyLeading: false,
      actions: [IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close))]),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      _OfficialAgencyIdCard(agency: agency),
      const SizedBox(height: 12),
      _AgencyInfoCard(title: 'Agency identity', detail: 'This official agency identity is assigned by ZOONL LIVE. The Agency ID is also the code hosts use during registration.', icon: Icons.shield),
      const SizedBox(height: 12),
      const Text('MONTHLY AGENCY ACCOUNT', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .8)),
      if (report['totals'] is Map) ...[
        _MetricCard(label: 'GROSS DIAMONDS', value: '${(report['totals'] as Map)['gross_diamonds'] ?? 0}', icon: Icons.diamond_outlined),
        _MetricCard(label: 'AGENCY COMMISSION • DIAMONDS', value: '${(report['totals'] as Map)['agency_commission_diamonds'] ?? 0}', icon: Icons.account_balance_wallet_outlined),
        _MetricCard(label: 'HOST EARNINGS • DIAMONDS', value: '${(report['totals'] as Map)['host_earning_diamonds'] ?? 0}', icon: Icons.groups_2),
      ] else
        const _AgencyInfoCard(title: 'Monthly ledger', detail: 'No monthly earning records are available yet.', icon: Icons.receipt_long),
      const SizedBox(height: 12),
      const Text('HOST-BY-HOST DAILY AND MONTHLY HISTORY', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .8)),
      for (final host in ((report['hosts'] as List?) ?? const <dynamic>[]).whereType<Map>())
        Card(child: ListTile(
          leading: const Icon(Icons.person, color: _agencyPurple),
          title: Text((host['display_name'] ?? 'ZOONL Host').toString()),
          subtitle: Text(
            'ZOONL ID: ${host['zoonl_id'] ?? '—'} • ${host['member_status']}\n'
            'Today: ${host['daily_diamonds'] ?? 0} Diamonds • Month gross: ${host['monthly_gross_diamonds'] ?? 0} • Agency share: ${host['monthly_agency_commission_diamonds'] ?? 0}',
          ),
          trailing: Text(
            '${host['monthly_host_earning_diamonds'] ?? 0}\nDiamonds',
            textAlign: TextAlign.end,
            style: const TextStyle(color: _agencyPurple, fontWeight: FontWeight.w900),
          ),
          onTap: () {
            final raw = host['daily_records'];
            final records = raw is List ? raw.whereType<Map>().toList() : <Map>[];
            showDialog<void>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: Text((host['display_name'] ?? 'ZOONL Host').toString() + ' • Daily Ledger'),
                content: SizedBox(
                  width: 440,
                  child: records.isEmpty
                      ? const Text('No daily earning records for this month.')
                      : SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final record in records)
                                ListTile(
                                  title: Text((record['date'] ?? '').toString()),
                                  subtitle: Text('Gross: ' + (record['gross_diamonds'] ?? 0).toString() +
                                      ' • Agency: ' + (record['agency_commission_diamonds'] ?? 0).toString()),
                                  trailing: Text((record['host_earning_diamonds'] ?? 0).toString()),
                                ),
                            ],
                          ),
                        ),
                ),
                actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('CLOSE'))],
              ),
            );
          },
        )),
      const SizedBox(height: 12),
      const _AgencyInfoCard(title: 'Agency rules', detail: 'Host earnings and agency commission are attributed from approved server-side earning records. Agency-specific rates are controlled by Owner settings. The portal does not invent or locally calculate commission.', icon: Icons.rule_folder),
    ]),
  );
}

class _AgencyPortalBanner extends StatelessWidget {
  const _AgencyPortalBanner();
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0xFF30203F), Color(0xFF76548E)]),
      borderRadius: BorderRadius.circular(20),
      boxShadow: [BoxShadow(color: _agencyPurple.withOpacity(.2), blurRadius: 18, offset: const Offset(0, 7))],
    ),
    child: Row(children: [
      const _AgencySeal(size: 76),
      const SizedBox(width: 14),
      const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('ZOONL LIVE', style: TextStyle(color: Colors.white70, fontSize: 11, letterSpacing: 2)),
        SizedBox(height: 4),
        Text('OFFICIAL AGENCY PORTAL', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
        SizedBox(height: 4),
        Text('Agency identity • Host directory • Owner approval', style: TextStyle(color: Colors.white70, fontSize: 10)),
      ])),
    ]),
  );
}

class _HostPortalBanner extends StatelessWidget {
  const _HostPortalBanner();
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0xFF3B2A50), Color(0xFF9277B4)]),
      borderRadius: BorderRadius.circular(20),
    ),
    child: const Row(children: [
      _AgencySeal(size: 66),
      SizedBox(width: 14),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('ZOONL LIVE', style: TextStyle(color: Colors.white70, fontSize: 11, letterSpacing: 2)),
        SizedBox(height: 4),
        Text('OFFICIAL HOST PORTAL', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
        SizedBox(height: 4),
        Text('Registration • Verification • Agency identity', style: TextStyle(color: Colors.white70, fontSize: 10)),
      ])),
    ]),
  );
}

class _OfficialAgencyIdCard extends StatelessWidget {
  final Map<String, dynamic> agency;
  const _OfficialAgencyIdCard({required this.agency});
  @override
  Widget build(BuildContext context) {
    final code = (agency['agency_code'] ?? '').toString();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF332443), Color(0xFF76558E)]),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _agencyGold, width: 1.4),
      ),
      child: Row(children: [
        const _AgencySeal(size: 74),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('ZOONL LIVE • OFFICIAL AGENCY', style: TextStyle(color: Colors.white70, fontSize: 9, letterSpacing: 1.2)),
          const SizedBox(height: 5),
          Text((agency['agency_name'] ?? 'Official Agency').toString(), style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
          const SizedBox(height: 7),
          Text('AGENCY ID  $code', style: const TextStyle(color: Color(0xFFFFE6A8), fontWeight: FontWeight.w900, letterSpacing: 1)),
          const SizedBox(height: 5),
          const Row(children: [
            Icon(Icons.verified, color: Color(0xFF9FE1C0), size: 15),
            SizedBox(width: 5),
            Text('OWNER APPROVED • OFFICIAL', style: TextStyle(color: Color(0xFFBDEAD1), fontSize: 9, fontWeight: FontWeight.w800)),
          ]),
        ])),
      ]),
    );
  }
}

class _AgencyIdMiniCard extends StatelessWidget {
  final String code;
  final String agencyName;
  const _AgencyIdMiniCard({required this.code, required this.agencyName});
  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: const _AgencySeal(size: 42),
      title: Text(agencyName),
      subtitle: Text(code.isEmpty ? 'Agency registration approved' : 'Official Agency ID: $code'),
      trailing: const Icon(Icons.verified, color: Colors.green),
    ),
  );
}

class _AgencySeal extends StatelessWidget {
  final double size;
  const _AgencySeal({required this.size});
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: const LinearGradient(colors: [Color(0xFFFFE8AE), Color(0xFFC49A4D), Color(0xFFFFF0C8)]),
      border: Border.all(color: const Color(0xFFFFF4D6), width: 2),
      boxShadow: [BoxShadow(color: Colors.black.withOpacity(.18), blurRadius: 8)],
    ),
    padding: EdgeInsets.all(size * .09),
    child: Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF39274A),
        border: Border.all(color: const Color(0xFFFFE8AE), width: 1),
      ),
      child: Icon(Icons.verified_user_rounded, color: const Color(0xFFFFE8AE), size: size * .48),
    ),
  );
}

class _AgencyInfoCard extends StatelessWidget {
  final String title;
  final String detail;
  final IconData icon;
  const _AgencyInfoCard({required this.title, required this.detail, required this.icon});
  @override
  Widget build(BuildContext context) => Card(
    color: _agencyLilac,
    child: ListTile(
      leading: Icon(icon, color: _agencyPurple, size: 28),
      title: Text(title, style: const TextStyle(color: _agencyInk, fontWeight: FontWeight.w900)),
      subtitle: Text(detail, style: const TextStyle(color: _agencyMuted, fontSize: 11, height: 1.4)),
    ),
  );
}

class _MetricCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  const _MetricCard({required this.label, required this.value, required this.icon});
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(13),
      child: Row(children: [
        Icon(icon, color: _agencyPurple),
        const SizedBox(width: 8),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 9, color: _agencyMuted, fontWeight: FontWeight.w800)),
          Text(value, style: const TextStyle(fontSize: 16, color: _agencyInk, fontWeight: FontWeight.w900)),
        ])),
      ]),
    ),
  );
}
