import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/backend.dart';
import 'core/zoonl_theme.dart';
import 'host_verification_screen.dart';

const _agencyInk = Color(0xFF2E2140);
const _agencyPurple = Color(0xFF8061A8);
const _agencyGold = Color(0xFF67D7D0);
const _agencyLilac = Color(0xFFF2ECF8);
const _agencyMuted = Color(0xFF766B80);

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
  String? _error;
  Map<String, dynamic> _dashboard = {};
  List<Map<String, dynamic>> _applications = [];
  Map<String, Map<String, dynamic>> _agencyReports = {};
  List<Map<String, dynamic>> _agencyTopupChannels = [];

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
      final ownPublic = await Backend.client.from('user_public_profiles')
          .select('zoonl_id')
          .eq('user_id', uid)
          .maybeSingle();
      final ownZoonlId = (ownPublic?['zoonl_id'] ?? '').toString();
      for (final agency in (dashboard['agencies'] as List<Map<String, dynamic>>)) {
        final agencyId = agency['id']?.toString();
        if (agencyId == null || agencyId.isEmpty) continue;
        if ((agency['agency_zoonl_id'] ?? '').toString() != ownZoonlId) continue;
        final reportRaw = await Backend.client.rpc('get_my_agency_earning_report', params: {
          'p_agency_id': agencyId,
          'p_month_start': monthStart,
        });
        if (reportRaw is Map) {
          reports[agencyId] = Map<String, dynamic>.from(reportRaw);
        }
      }
      final agencyIds = (dashboard['agencies'] as List<Map<String, dynamic>>)
          .map((agency) => agency['id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toList();
      List<Map<String, dynamic>> topupChannels = [];
      if (agencyIds.isNotEmpty) {
        final channelRows = await Backend.client
            .from('manual_topup_payment_channels')
            .select('id,agency_id,label,country,payment_method,account_name,account_number,whatsapp_number,instructions,is_active')
            .eq('is_active', true)
            .order('label');
        final allChannels = List<Map<String, dynamic>>.from(channelRows);
        topupChannels = allChannels.where((channel) {
          final assignedAgency = channel['agency_id']?.toString();
          return assignedAgency == null || agencyIds.contains(assignedAgency);
        }).toList();
      }
      if (!mounted) return;
      setState(() {
        _dashboard = dashboard;
        _applications = appsRaw.map((e) => Map<String, dynamic>.from(e)).toList();
        _agencyReports = reports;
        _agencyTopupChannels = topupChannels;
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

  List<Map<String, dynamic>> _channelsForAgency(Map<String, dynamic> agency) {
    final agencyId = agency['id']?.toString();
    final specific = _agencyTopupChannels
        .where((channel) => channel['agency_id']?.toString() == agencyId)
        .toList();
    if (specific.isNotEmpty) return specific;
    return _agencyTopupChannels
        .where((channel) => channel['agency_id'] == null)
        .toList();
  }

  Future<void> _sellTopupCoins(Map<String, dynamic> agency) async {
    if (agency['is_topup_agent'] != true) {
      _message('This account is not assigned as an Official Top-up Agent for this agency.');
      return;
    }
    final receiverId = TextEditingController();
    final amount = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFFF8F2FF),
        title: const Text('Send Top-up Coins', style: TextStyle(color: Color(0xFF50366F), fontWeight: FontWeight.w900)),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Official Top-up ID: ${agency['official_topup_id']} • Available stock: ${agency['topup_balance_coins']} coins',
              style: const TextStyle(color: Color(0xFF72558D), fontWeight: FontWeight.w800, fontSize: 12)),
            TextField(controller: receiverId, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Recipient ZOONL ID')),
            TextField(controller: amount, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Coins to send')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
          FilledButton(onPressed: () {
            final coins = int.tryParse(amount.text.trim());
            if (receiverId.text.trim().isEmpty || coins == null || coins <= 0) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Enter a recipient ZOONL ID and a valid coin amount.')),
              );
              return;
            }
            if (coins > ((agency['topup_balance_coins'] as num?)?.toInt() ?? 0)) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('The requested amount exceeds the available Top-up stock.')),
              );
              return;
            }
            Navigator.pop(dialogContext, true);
          }, child: const Text('SEND COINS')),
        ],
      ),
    );
    try {
      if (confirmed != true) return;
      final result = await Backend.client.rpc('agency_sell_topup_coins', params: {
        'p_agency_id': agency['id'],
        'p_receiver_zoonl_id': receiverId.text.trim(),
        'p_coins': int.parse(amount.text.trim()),
      });
      final data = result is Map ? Map<String, dynamic>.from(result) : <String, dynamic>{};
      _message('Top-up sent to ${data['receiver_zoonl_id'] ?? receiverId.text.trim()}. Remaining stock: ${data['topup_balance_coins'] ?? 'updated'}.');
      await _load();
    } catch (error) {
      _message('Top-up sale failed: $error');
    } finally {
      receiverId.dispose();
      amount.dispose();
    }
  }

  Future<void> _startApplication() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final whatsapp = TextEditingController();
    final message = TextEditingController();
    String country = 'United Arab Emirates';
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
                const Text('Step 1 of 2 • Send your request first. Do not pay or upload documents yet. The Owner will reply here with the next step and any approved discount.'),
                TextField(controller: name, decoration: const InputDecoration(labelText: 'Proposed agency name')),
                DropdownButtonFormField<String>(
                  value: country, isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Agency country'),
                  items: const ['Afghanistan','Australia','Bahrain','Bangladesh','Canada','China','Egypt','France','Germany','India','Indonesia','Iraq','Italy','Japan','Jordan','Kenya','Kuwait','Malaysia','Nepal','Netherlands','New Zealand','Nigeria','Oman','Pakistan','Philippines','Qatar','Saudi Arabia','Singapore','South Africa','Sri Lanka','Switzerland','Thailand','Turkey','United Arab Emirates','United Kingdom','United States']
                    .map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
                  onChanged: (v) => setDialogState(() => country = v ?? country),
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
                TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile number with country code')),
                TextField(controller: whatsapp, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'WhatsApp number')),
                TextField(controller: message, minLines: 3, maxLines: 5, decoration: const InputDecoration(labelText: 'Message to Owner • request, question or discount request')),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(onPressed: () {
              if (name.text.trim().isEmpty || phone.text.trim().isEmpty || whatsapp.text.trim().isEmpty || message.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Complete the agency name, contact numbers and message.')));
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
        'p_contact_details': {'country': country, 'phone': phone.text.trim(), 'whatsapp': whatsapp.text.trim()},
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
    XFile? front; XFile? back; XFile? bankProof; XFile? receipt;
    final form = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, setDialogState) => AlertDialog(
        title: const Text('Step 2 • Secure Agency Documents'),
        content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Owner has requested documents. Upload both sides of your ID, bank proof and the agreed USD ${application['negotiated_deposit_amount'] ?? 300} deposit receipt. Bank country must match $country. Use an account you own.'),
          TextField(controller: holder, decoration: const InputDecoration(labelText: 'Bank account holder name')),
          TextField(controller: bank, decoration: const InputDecoration(labelText: 'Bank name')),
          TextField(controller: iban, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'IBAN / account number')),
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
      setState(() => _submitting = true);
      final uid = Backend.currentUserId!;
      Future<String> upload(XFile file, String label) async {
        final ext = file.name.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
        final path = '$uid/agency_${application['id']}_${label}_${DateTime.now().microsecondsSinceEpoch}.$ext';
        await Backend.client.storage.from('agency-documents-private').uploadBinary(path, await file.readAsBytes(),
          fileOptions: FileOptions(contentType: ext == 'png' ? 'image/png' : 'image/jpeg', upsert: false));
        return path;
      }
      final frontPath = await upload(front!, 'id_front');
      final backPath = await upload(back!, 'id_back');
      final bankPath = await upload(bankProof!, 'bank_proof');
      final receiptPath = await upload(receipt!, 'deposit_receipt');
      final currency = country == 'United Arab Emirates' ? 'AED' : country == 'Pakistan' ? 'PKR' : country == 'Saudi Arabia' ? 'SAR' : country == 'United States' ? 'USD' : country == 'United Kingdom' ? 'GBP' : country == 'India' ? 'INR' : country == 'Qatar' ? 'QAR' : country == 'Kuwait' ? 'KWD' : country == 'Bahrain' ? 'BHD' : country == 'Oman' ? 'OMR' : country == 'Canada' ? 'CAD' : country == 'Australia' ? 'AUD' : 'USD';
      await Backend.client.rpc('submit_agency_documents', params: {
        'p_application_id': application['id'],
        'p_id_front_path': frontPath, 'p_id_back_path': backPath,
        'p_bank_account_holder': holder.text.trim(), 'p_bank_name': bank.text.trim(),
        'p_bank_iban': iban.text.trim(), 'p_bank_country': country, 'p_bank_currency': currency,
        'p_bank_proof_path': bankPath, 'p_deposit_reference': reference.text.trim().isEmpty ? 'Receipt uploaded' : reference.text.trim(),
        'p_deposit_receipt_path': receiptPath,
      });
      _message('Agency documents submitted. Owner verification is pending.');
      await _load();
    } catch (e) {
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
                  if (agencies.any((agency) => agency['is_topup_agent'] == true))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: SizedBox(width: double.infinity, child: FilledButton.icon(
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => const OfficialTopupAgentPortalScreen(),
                        )),
                        icon: const Icon(Icons.verified_user_rounded),
                        label: const Text('OPEN OFFICIAL TOP-UP AGENT PORTAL'),
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8058A8), foregroundColor: Colors.white),
                      )),
                    ),
                  const SizedBox(height: 14),
                  if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
                  if (agencies.isEmpty && !_applications.any((app) => ['inquiry','upload_requested','documents_submitted','pending'].contains(app['application_status']))) ...[
                    const _AgencyInfoCard(
                      title: 'Apply for an Official Agency',
                      detail: 'Agency registration is separate from Host registration. You can request a Streamer, Top-up or Combined Agency without first becoming a Host or completing Host ID Verification. The Owner will reply with the next steps.',
                      icon: Icons.business_center,
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: _submitting ? null : _startApplication,
                      icon: const Icon(Icons.add_business),
                      label: Text(_submitting ? 'Submitting…' : 'Apply for Official Agency'),
                    ),
                  ],
                  for (final agency in agencies) ...[
                    _OfficialAgencyIdCard(agency: agency),
                    if (['topup', 'both'].contains((agency['agency_type'] ?? '').toString().toLowerCase())) ...[
                      const SizedBox(height: 10),
                      _AgencyTopupAgentCard(
                        officialId: (agency['official_topup_id'] ?? 'Pending').toString(),
                        balance: (agency['topup_balance_coins'] as num?)?.toInt() ?? 0,
                        onSell: agency['is_topup_agent'] == true ? () => _sellTopupCoins(agency) : null,
                      ),
                      const SizedBox(height: 10),
                      _AgencyTopupChannelCard(
                        channels: _channelsForAgency(agency),
                      ),
                    ],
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
                            currencyKind: entry.key.toLowerCase().contains('diamond') ? ZoonlCurrencyKind.diamonds : null,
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


class OfficialTopupAgentPortalScreen extends StatefulWidget {
  const OfficialTopupAgentPortalScreen({super.key});
  @override
  State<OfficialTopupAgentPortalScreen> createState()=>_OfficialTopupAgentPortalScreenState();
}
class _OfficialTopupAgentPortalScreenState extends State<OfficialTopupAgentPortalScreen>{
  bool loading=true; String? error;
  List<Map<String,dynamic>> agents=[]; List<Map<String,dynamic>> history=[];
  @override void initState(){super.initState();_load();}
  int stock(Map<String,dynamic>a)=>(a['topup_balance_coins'] as num?)?.toInt()??0;
  void msg(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  Future<void> _load()async{
    if(!mounted)return;setState(()=>loading=true);
    try{
      final raw=await Backend.client.rpc('get_my_topup_agent_dashboard');
      final d=raw is Map?Map<String,dynamic>.from(raw):<String,dynamic>{};
      final a=d['agents'] is List?(d['agents'] as List).whereType<Map>().map((x)=>Map<String,dynamic>.from(x)).toList():<Map<String,dynamic>>[];
      final h=d['history'] is List?(d['history'] as List).whereType<Map>().map((x)=>Map<String,dynamic>.from(x)).toList():<Map<String,dynamic>>[];
      if(!mounted)return;setState(() { agents = a; history = h; loading = false; error = null; });
    }catch(e){if(mounted)setState(() { loading = false; error = e.toString(); });}
  }
  Future<void> _contact(Map<String,dynamic>a,{bool copy=false})async{
    final number=(a['official_whatsapp_number']??'').toString().trim();
    final digits=number.replaceAll(RegExp(r'[^0-9]'),'');
    if(digits.isEmpty){msg('Official WhatsApp number has not been registered by the agency owner.');return;}
    if(copy){await Clipboard.setData(ClipboardData(text:number));msg('WhatsApp number copied.');return;}
    if(!await launchUrl(Uri.parse('https://wa.me/$digits'),mode:LaunchMode.externalApplication))msg('WhatsApp could not be opened.');
  }
  Future<void> _send(Map<String,dynamic>a)async{
    final id=TextEditingController(),amount=TextEditingController();
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      backgroundColor:const Color(0xFFFFFBFF),title:const Text('Official Top-up'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('Official Agent #${a['official_topup_id']} • Stock: ${stock(a)}'),
        TextField(controller:id,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Recipient ZOONL ID')),
        TextField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Coins to credit')),
      ]),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('CANCEL')),
        FilledButton(onPressed:(){
          final n=int.tryParse(amount.text.trim());
          if(id.text.trim().isEmpty||n==null||n<=0||n>stock(a)){msg('Check recipient ID, amount and available stock.');return;}
          Navigator.pop(ctx,true);
        },child:const Text('CONFIRM TOP-UP')),
      ],
    ));
    try{
      if(ok!=true)return;
      final raw=await Backend.client.rpc('agency_sell_topup_coins',params:{
        'p_agency_id':a['agency_id'],'p_receiver_zoonl_id':id.text.trim(),'p_coins':int.parse(amount.text.trim()),
      });
      final d=raw is Map?Map<String,dynamic>.from(raw):<String,dynamic>{};
      msg('Top-up credited to ZOONL ID ${d['receiver_zoonl_id']??id.text.trim()}.');await _load();
    }catch(e){msg('Top-up failed: $e');}finally{id.dispose();amount.dispose();}
  }
  Widget _agent(Map<String,dynamic>a)=>Container(
    margin:const EdgeInsets.only(bottom:14),padding:const EdgeInsets.all(17),
    decoration:BoxDecoration(
      gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFF6D4BA1),Color(0xFF9B70C8),Color(0xFF54BFC2)]),
      borderRadius:BorderRadius.circular(23),border:Border.all(color:const Color(0xFFFFE8C5),width:1.5),
      boxShadow:const [BoxShadow(color:Color(0x33704C9B),blurRadius:17,offset:Offset(0,7))]),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[const Icon(Icons.verified_rounded,color:Color(0xFFFFE7A9),size:29),const SizedBox(width:8),
        const Expanded(child:Text('ZOONL LIVE',style:TextStyle(color:Colors.white,fontWeight:FontWeight.w900,letterSpacing:1.2))),
        Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:7),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFFFFE9B9),Color(0xFFD8F6FF)]),borderRadius:BorderRadius.circular(18)),
          child:const Text('OFFICIAL TOP-UP AGENT',style:TextStyle(color:Color(0xFF51366F),fontSize:9,fontWeight:FontWeight.w900)))]),
      const SizedBox(height:14),const Text('OFFICIAL AGENT NUMBER',style:TextStyle(color:Color(0xFFECE0FF),fontSize:10,fontWeight:FontWeight.w800)),
      Text('#${a['official_topup_id']}',style:const TextStyle(color:Colors.white,fontSize:30,fontWeight:FontWeight.w900,letterSpacing:1.4)),
      Text((a['agency_name']??'Official Agency').toString(),style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700)),
      const SizedBox(height:12),
      Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:const Color(0x33FFFFFF),borderRadius:BorderRadius.circular(14)),
        child:Row(children:[const Icon(Icons.inventory_2_rounded,color:Color(0xFFFFE8B0),size:26),const SizedBox(width:9),
          const Expanded(child:Text('AVAILABLE COIN STOCK',style:TextStyle(color:Colors.white70,fontSize:10,fontWeight:FontWeight.w800))),
          Text(stock(a).toString(),style:const TextStyle(color:Colors.white,fontSize:20,fontWeight:FontWeight.w900)),
          const ZoonlCurrencyIcon(kind:ZoonlCurrencyKind.coins,size:23)])),
      Row(children:[
        Expanded(child:OutlinedButton.icon(onPressed:()=>_contact(a),icon:const Icon(Icons.chat),label:const Text('WHATSAPP'),style:OutlinedButton.styleFrom(foregroundColor:Colors.white,side:const BorderSide(color:Colors.white70)))),
        IconButton(onPressed:()=>_contact(a,copy:true),icon:const Icon(Icons.copy,color:Colors.white),tooltip:'Copy WhatsApp number')]),
      if((a['official_whatsapp_number']??'').toString().isEmpty)const Text('Official WhatsApp contact is not set by the agency owner.',style:TextStyle(color:Color(0xFFFFF0D5),fontSize:10)),
      SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:stock(a)>0?()=>_send(a):null,icon:const Icon(Icons.send),label:const Text('SEND COINS TO USER'),
        style:FilledButton.styleFrom(backgroundColor:const Color(0xFFFFE5A8),foregroundColor:const Color(0xFF4D356A)))),
    ]));
  Widget _receipt(Map<String,dynamic>r){
    final dt=DateTime.tryParse((r['created_at']??'').toString())?.toLocal();
    return Container(margin:const EdgeInsets.only(bottom:9),padding:const EdgeInsets.all(13),
      decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(16),border:Border.all(color:const Color(0xFFE5D7F4))),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[const Icon(Icons.receipt_long,color:Color(0xFF8B64B7)),const SizedBox(width:7),
          const Expanded(child:Text('ZOONL LIVE • OFFICIAL TOP-UP RECEIPT',style:TextStyle(color:Color(0xFF76519B),fontSize:9,fontWeight:FontWeight.w900))),
          Text('+${r['coins']??0}',style:const TextStyle(color:Color(0xFF278D79),fontWeight:FontWeight.w900)),
          const ZoonlCurrencyIcon(kind:ZoonlCurrencyKind.coins,size:19)]),
        const SizedBox(height:6),Text((r['receiver_name']??'ZOONL User').toString(),style:const TextStyle(color:Color(0xFF38264F),fontWeight:FontWeight.w900)),
        Text('ZOONL ID ${r['receiver_zoonl_id']??'N/A'} • Agent #${r['official_topup_id']??''}',style:const TextStyle(color:Color(0xFF7D7089),fontSize:10)),
        if(dt!=null)Text(dt.toString().substring(0,16),style:const TextStyle(color:Color(0xFF9B90A5),fontSize:10)),
      ]));
  }
  @override Widget build(BuildContext context)=>Scaffold(
    backgroundColor:const Color(0xFFF5F0FA),
    appBar:AppBar(title:const Text('Official Top-up Agent Portal'),backgroundColor:const Color(0xFFF0E7FA),foregroundColor:const Color(0xFF45315E),
      actions:[IconButton(onPressed:loading?null:_load,icon:const Icon(Icons.refresh))]),
    body:loading?const Center(child:CircularProgressIndicator()):RefreshIndicator(onRefresh:_load,child:ListView(padding:const EdgeInsets.all(16),children:[
      if(error!=null)Text('Portal error: $error',style:const TextStyle(color:Colors.red)),
      if(agents.isEmpty)const _AgencyInfoCard(title:'No active Top-up Agent assignment',detail:'Your official access appears after the Owner assigns your account.',icon:Icons.support_agent),
      for(final a in agents)_agent(a),
      const Text('TOP-UP HISTORY',style:TextStyle(color:Color(0xFF634781),fontWeight:FontWeight.w900,letterSpacing:1)),
      const SizedBox(height:9),
      if(history.isEmpty)const _AgencyInfoCard(title:'No top-up transactions yet',detail:'Completed transfers appear here as receipts. The recipient receives an in-app notification.',icon:Icons.receipt_long),
      for(final r in history)_receipt(r),
    ])));
}



class OfficialHostContactPanel extends StatefulWidget {
  final String? agencyId;
  const OfficialHostContactPanel({super.key, this.agencyId});
  @override
  State<OfficialHostContactPanel> createState() => _OfficialHostContactPanelState();
}
class _OfficialHostContactPanelState extends State<OfficialHostContactPanel> {
  final TextEditingController _number = TextEditingController();
  String _agencyNumber = '';
  bool _loading = true;
  bool _saving = false;
  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _number.dispose(); super.dispose(); }
  Future<void> _load() async {
    try {
      final uid = Backend.currentUserId;
      if (uid == null) throw StateError('Sign in is required.');
      final profile = await Backend.client.from('profiles').select('host_whatsapp_number').eq('id', uid).maybeSingle();
      Map<String,dynamic>? agency;
      if ((widget.agencyId ?? '').isNotEmpty) {
        agency = await Backend.client.from('agencies').select('official_whatsapp_number').eq('id', widget.agencyId!).maybeSingle();
      }
      if (!mounted) return;
      setState(() {
        _number.text = (profile?['host_whatsapp_number'] ?? '').toString();
        _agencyNumber = (agency?['official_whatsapp_number'] ?? '').toString();
        _loading = false;
      });
    } catch (_) { if (mounted) setState(() => _loading = false); }
  }
  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }
  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await Backend.client.rpc('set_my_host_whatsapp_number', params: {'p_number': _number.text.trim()});
      _message('Official Host WhatsApp contact saved.');
      await _load();
    } catch (e) { _message('Could not save WhatsApp number: ' + e.toString()); }
    finally { if (mounted) setState(() => _saving = false); }
  }
  Future<void> _open() async {
    final number = _agencyNumber.trim().isNotEmpty ? _agencyNumber.trim() : _number.text.trim();
    final digits = number.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) { _message('Add your WhatsApp number or ask the agency owner to register its official contact.'); return; }
    final ok = await launchUrl(Uri.parse('https://wa.me/' + digits), mode: LaunchMode.externalApplication);
    if (!ok) _message('WhatsApp could not be opened.');
  }
  @override
  Widget build(BuildContext context) {
    final agencyContact = _agencyNumber.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF6B8FD4), Color(0xFF9B83D1), Color(0xFF62C8C2)]),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFFFE8C5), width: 1.3),
        boxShadow: const [BoxShadow(color: Color(0x22705CA0), blurRadius: 14, offset: Offset(0, 6))],
      ),
      child: _loading ? const Center(child: CircularProgressIndicator()) : Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(children: [
            Icon(Icons.verified_user_rounded, color: Color(0xFFFFE7AD), size: 28),
            SizedBox(width: 8),
            Expanded(child: Text('ZOONL LIVE • OFFICIAL HOST', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: .7))),
            Icon(Icons.shield_rounded, color: Color(0xFFFFE7AD)),
          ]),
          const SizedBox(height: 8),
          Text(agencyContact ? 'OFFICIAL AGENCY WHATSAPP' : 'OFFICIAL HOST WHATSAPP',
            style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w900)),
          Text(agencyContact ? _agencyNumber : (_number.text.isEmpty ? 'Not added yet' : _number.text),
            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
          OutlinedButton.icon(onPressed: _open, icon: const Icon(Icons.chat_rounded), label: const Text('OPEN WHATSAPP'),
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white70))),
          const Divider(color: Color(0x66FFFFFF)),
          const Text('YOUR HOST WHATSAPP NUMBER', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
          TextField(controller: _number, keyboardType: TextInputType.phone,
            style: const TextStyle(color: Color(0xFF3D2D57), fontWeight: FontWeight.w700),
            decoration: InputDecoration(hintText: '+971 5X XXX XXXX', filled: true, fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none))),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFFE7AD), foregroundColor: const Color(0xFF4B3768)),
            child: Text(_saving ? 'SAVING…' : 'SAVE HOST CONTACT'))),
          const Text('The agency number is shown first when available. Your own contact is optional.',
            style: TextStyle(color: Colors.white70, fontSize: 10)),
        ],
      ),
    );
  }
}

class OfficialHostEarningsPanel extends StatefulWidget {
  const OfficialHostEarningsPanel({super.key});
  @override
  State<OfficialHostEarningsPanel> createState() => _OfficialHostEarningsPanelState();
}
class _OfficialHostEarningsPanelState extends State<OfficialHostEarningsPanel> {
  late Future<dynamic> _future;
  @override
  void initState() { super.initState(); _future = Backend.client.rpc('get_my_earning_dashboard'); }
  String _duration(dynamic value) {
    final m = (value as num?)?.toInt() ?? 0;
    return (m ~/ 60).toString() + 'h ' + (m % 60).toString() + 'm';
  }
  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()));
      }
      if (snapshot.hasError || snapshot.data is! Map) {
        return const _AgencyInfoCard(title: 'Host earnings unavailable',
          detail: 'The earning dashboard could not be loaded. Pull to refresh the portal and try again.',
          icon: Icons.error_outline_rounded);
      }
      final data = Map<String,dynamic>.from(snapshot.data as Map);
      final earnings = data['earnings'] is List ? (data['earnings'] as List).whereType<Map>().take(10).toList() : <Map>[];
      final live = data['daily_live'] is List ? (data['daily_live'] as List).whereType<Map>().take(10).toList() : <Map>[];
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('HOST EARNINGS & LIVE HISTORY',
          style: TextStyle(color: Color(0xFF5E467B), fontWeight: FontWeight.w900, letterSpacing: .7)),
        const SizedBox(height: 9),
        Row(children: [
          Expanded(child: _MetricCard(label: 'DIAMONDS BALANCE', value: (data['diamonds_balance'] ?? 0).toString(),
            icon: Icons.diamond_outlined, currencyKind: ZoonlCurrencyKind.diamonds)),
          const SizedBox(width: 8),
          Expanded(child: _MetricCard(label: 'GIFT EARNINGS', value: (data['gift_earning_diamonds'] ?? 0).toString(),
            icon: Icons.card_giftcard, currencyKind: ZoonlCurrencyKind.diamonds)),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _MetricCard(label: 'LIVE TIME', value: _duration(data['live_duration_minutes']), icon: Icons.timer_outlined)),
          const SizedBox(width: 8),
          Expanded(child: _MetricCard(label: 'VALID DAYS', value: (data['valid_days'] ?? 0).toString(), icon: Icons.calendar_month_outlined)),
        ]),
        const SizedBox(height: 12),
        const Text('RECENT EARNING RECORDS', style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF72548F))),
        if (earnings.isEmpty) const _AgencyInfoCard(title: 'No earning records yet',
          detail: 'Gift earnings appear here after the verified earning ledger posts them.', icon: Icons.receipt_long),
        for (final row in earnings) Card(color: Colors.white, child: ListTile(
          leading: const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.diamonds, size: 27),
          title: Text((row['event_type'] ?? 'Earning').toString() + ' • ' + (row['streamer_diamonds'] ?? 0).toString() + ' diamonds',
            style: const TextStyle(color: Color(0xFF49365E), fontWeight: FontWeight.w800)),
          subtitle: Text((row['created_at'] ?? row['source_date'] ?? '').toString()))),
        const SizedBox(height: 8),
        const Text('DAILY LIVE HISTORY', style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF72548F))),
        if (live.isEmpty) const _AgencyInfoCard(title: 'No live sessions recorded yet',
          detail: 'Completed live sessions and valid days appear here.', icon: Icons.live_tv),
        for (final row in live) Card(color: Colors.white, child: ListTile(
          leading: const Icon(Icons.live_tv_rounded, color: Color(0xFF8061A8)),
          title: Text((row['date'] ?? 'Live day').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text('Total: ' + _duration(row['total_minutes']) + ' • Longest: ' + _duration(row['longest_continuous_minutes'])),
          trailing: Icon(row['valid_day'] == true ? Icons.verified_rounded : Icons.schedule_rounded,
            color: row['valid_day'] == true ? Colors.green : const Color(0xFFB18A54)))),
      ]);
    },
  );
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
                if (appStatus == 'approved') ...[
                  OfficialHostContactPanel(agencyId: _application?['agency_id']?.toString()),
                  const SizedBox(height: 14),
                  const OfficialHostEarningsPanel(),
                  const SizedBox(height: 14),
                ],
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
        _MetricCard(label: 'GROSS DIAMONDS', value: '${(report['totals'] as Map)['gross_diamonds'] ?? 0}', icon: Icons.diamond_outlined, currencyKind: ZoonlCurrencyKind.diamonds),
        _MetricCard(label: 'AGENCY COMMISSION • DIAMONDS', value: '${(report['totals'] as Map)['agency_commission_diamonds'] ?? 0}', icon: Icons.account_balance_wallet_outlined, currencyKind: ZoonlCurrencyKind.diamonds),
        _MetricCard(label: 'HOST EARNINGS • DIAMONDS', value: '${(report['totals'] as Map)['host_earning_diamonds'] ?? 0}', icon: Icons.groups_2, currencyKind: ZoonlCurrencyKind.diamonds),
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
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.diamonds, size: 26),
              const SizedBox(width: 4),
              Text(
                '${host['monthly_host_earning_diamonds'] ?? 0}\nDiamonds',
                textAlign: TextAlign.end,
                style: const TextStyle(color: _agencyPurple, fontWeight: FontWeight.w900),
              ),
            ],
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

class _AgencyTopupAgentCard extends StatelessWidget {
  final String officialId;
  final int balance;
  final VoidCallback? onSell;
  const _AgencyTopupAgentCard({
    required this.officialId,
    required this.balance,
    required this.onSell,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFE8F2), Color(0xFFE5DCFF), Color(0xFFD8F4FF)],
      ),
      borderRadius: BorderRadius.circular(17),
      border: Border.all(color: const Color(0xFFE2A4E6), width: 1.5),
      boxShadow: const [BoxShadow(color: Color(0x337D68B0), blurRadius: 12, offset: Offset(0, 4))],
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Icon(Icons.verified_rounded, color: Color(0xFF7953A5), size: 24),
        const SizedBox(width: 7),
        const Expanded(child: Text('OFFICIAL TOP-UP AGENT',
          style: TextStyle(color: Color(0xFF51366F), fontWeight: FontWeight.w900, letterSpacing: .6))),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        const Expanded(child: Text('Official Top-up ID', style: TextStyle(color: Color(0xFF78618F), fontSize: 11))),
        Text(officialId, style: const TextStyle(color: Color(0xFF50366F), fontWeight: FontWeight.w900, fontSize: 16)),
      ]),
      const SizedBox(height: 5),
      Row(children: [
        const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 29),
        const SizedBox(width: 7),
        const Expanded(child: Text('AVAILABLE TOP-UP STOCK', style: TextStyle(color: Color(0xFF78618F), fontSize: 10, fontWeight: FontWeight.w900))),
        Text(balance.toString(), style: const TextStyle(color: Color(0xFF50366F), fontWeight: FontWeight.w900, fontSize: 18)),
      ]),
      const SizedBox(height: 8),
      SizedBox(width: double.infinity, child: FilledButton.icon(
        onPressed: onSell,
        icon: const Icon(Icons.send_rounded),
        label: const Text('SEND COINS TO USER'),
        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF7853A5), foregroundColor: Colors.white),
      )),
    ]),
  );
}

class _AgencyTopupChannelCard extends StatelessWidget {
  final List<Map<String, dynamic>> channels;
  const _AgencyTopupChannelCard({required this.channels});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFF7F0FF),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFBFA8F2)),
      boxShadow: const [BoxShadow(color: Color(0x227D68B0), blurRadius: 10, offset: Offset(0, 3))],
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 30),
        const SizedBox(width: 8),
        const Expanded(child: Text('AGENCY TOP-UP PORTAL',
          style: TextStyle(color: _agencyInk, fontWeight: FontWeight.w900, letterSpacing: .6))),
      ]),
      const SizedBox(height: 8),
      if (channels.isEmpty)
        const Text('No active payment channel is assigned to this agency yet. Contact the Owner to assign one.',
          style: TextStyle(color: _agencyMuted, fontSize: 12))
      else
        for (final channel in channels) ...[
          const Divider(height: 12),
          Text((channel['label'] ?? 'Payment channel').toString(),
            style: const TextStyle(color: _agencyInk, fontWeight: FontWeight.w900)),
          Text('${channel['payment_method'] ?? ''} • ${channel['country'] ?? ''}',
            style: const TextStyle(color: _agencyMuted, fontSize: 11)),
          const SizedBox(height: 3),
          Text('Account: ${channel['account_name'] ?? ''}',
            style: const TextStyle(color: _agencyInk, fontSize: 12, fontWeight: FontWeight.w700)),
          SelectableText((channel['account_number'] ?? '').toString(),
            style: const TextStyle(color: _agencyPurple, fontSize: 13, fontWeight: FontWeight.w900)),
          if ((channel['whatsapp_number'] ?? '').toString().isNotEmpty)
            Text('WhatsApp: ${channel['whatsapp_number']}',
              style: const TextStyle(color: _agencyInk, fontSize: 11)),
          if ((channel['instructions'] ?? '').toString().isNotEmpty)
            Text((channel['instructions'] ?? '').toString(),
              style: const TextStyle(color: _agencyMuted, fontSize: 11)),
        ],
    ]),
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
  final ZoonlCurrencyKind? currencyKind;
  const _MetricCard({required this.label, required this.value, required this.icon, this.currencyKind});
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(13),
      child: Row(children: [
        if (currencyKind != null)
          ZoonlCurrencyIcon(kind: currencyKind!, size: 30)
        else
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
