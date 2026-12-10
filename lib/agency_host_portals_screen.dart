import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/backend.dart';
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
  bool _kycApproved = false;
  String _kycStatus = 'not submitted';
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
      final kycRows = await Backend.client
          .from('host_verification_submissions')
          .select('verification_status')
          .eq('user_id', uid)
          .order('created_at', ascending: false)
          .limit(1);
      final kycStatus = kycRows.isEmpty
          ? 'not submitted'
          : (kycRows.first['verification_status'] ?? 'not submitted').toString();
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
          .select('id,proposed_name,application_status,deposit_status,deposit_amount,review_note,created_at')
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
        _kycStatus = kycStatus;
        _kycApproved = kycStatus == 'approved';
        _applications = appsRaw.map((e) => Map<String, dynamic>.from(e)).toList();
        _agencyReports = reports;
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
    final name = TextEditingController();
    String country = 'United Arab Emirates';
    final phone = TextEditingController();
    final whatsapp = TextEditingController();
    final reference = TextEditingController();
    XFile? receipt;
    String type = 'streamer';

    final form = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Apply for an Official Agency'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _AgencySeal(size: 66),
                  const SizedBox(height: 8),
                  TextField(controller: name, decoration: const InputDecoration(labelText: 'Proposed official agency name')),
                  DropdownButtonFormField<String>(
                    value: country,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Agency country'),
                    items: const [
                      'Afghanistan','Australia','Bahrain','Bangladesh','Canada','China','Egypt','France','Germany','India','Indonesia','Iraq','Italy','Japan','Jordan','Kenya','Kuwait','Malaysia','Nepal','Netherlands','New Zealand','Nigeria','Oman','Pakistan','Philippines','Qatar','Saudi Arabia','Singapore','South Africa','Sri Lanka','Switzerland','Thailand','Turkey','United Arab Emirates','United Kingdom','United States'
                    ].map((value) => DropdownMenuItem(value: value, child: Text(value))).toList(),
                    onChanged: (value) => setDialogState(() => country = value ?? 'United Arab Emirates'),
                  ),
                  DropdownButtonFormField<String>(
                    value: type,
                    decoration: const InputDecoration(labelText: 'Agency category'),
                    items: const [
                      DropdownMenuItem(value: 'streamer', child: Text('Streamer Agency')),
                      DropdownMenuItem(value: 'topup', child: Text('Top-up Agency')),
                      DropdownMenuItem(value: 'both', child: Text('Streamer + Top-up Agency')),
                    ],
                    onChanged: (v) => setDialogState(() => type = v ?? 'streamer'),
                  ),
                  TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Contact phone')),
                  TextField(controller: whatsapp, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'WhatsApp')),
                  TextField(controller: reference, decoration: const InputDecoration(labelText: 'USD 300 deposit reference')),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
                      if (picked != null) setDialogState(() => receipt = picked);
                    },
                    icon: const Icon(Icons.receipt_long),
                    label: Text(receipt == null ? 'Attach deposit receipt' : 'Receipt selected'),
                  ),
                  const Text('The existing Owner policy requires a USD 300 deposit receipt. The agency is not official until the receipt is verified and the Owner approves the application.',
                      style: TextStyle(fontSize: 11, color: _agencyMuted)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty || country.isEmpty ||
                    phone.text.trim().isEmpty || whatsapp.text.trim().isEmpty ||
                    reference.text.trim().isEmpty || receipt == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Complete all agency details and attach the receipt.')),
                  );
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Submit application'),
            ),
          ],
        ),
      ),
    );

    try {
      if (form != true || receipt == null) return;
      final uid = Backend.currentUserId;
      if (uid == null) throw StateError('Sign in is required.');
      setState(() => _submitting = true);
      final ext = receipt!.name.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
      final path = '$uid/agency_deposit_${DateTime.now().microsecondsSinceEpoch}.$ext';
      await Backend.client.storage.from('agency-documents-private').uploadBinary(
        path,
        await receipt!.readAsBytes(),
        fileOptions: FileOptions(
          contentType: ext == 'png' ? 'image/png' : 'image/jpeg',
          upsert: false,
        ),
      );
      await Backend.client.rpc('submit_agency_application', params: {
        'p_proposed_name': name.text.trim(),
        'p_agency_type': type,
        'p_contact_details': {
          'country': country,
          'phone': phone.text.trim(),
          'whatsapp': whatsapp.text.trim(),
        },
        'p_deposit_reference': reference.text.trim(),
        'p_deposit_receipt_path': path,
      });
      _message('Agency application submitted. Owner review is required.');
      await _load();
    } on PostgrestException catch (e) {
      _message(e.message.contains('ADULT_VERIFICATION_REQUIRED')
          ? 'Approved adult ID verification is required before agency registration.'
          : 'Application failed: ${e.message}');
    } catch (e) {
      _message('Application failed: $e');
    } finally {
      name.dispose();
      phone.dispose();
      whatsapp.dispose();
      reference.dispose();
      if (mounted) setState(() => _submitting = false);
    }
  }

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
                  if (agencies.isEmpty) ...[
                    _AgencyInfoCard(
                      title: _kycApproved ? 'Your agency portal is not activated yet' : 'Adult ID verification required',
                      detail: _kycApproved
                          ? 'Submit the agency application with the required deposit receipt. The Owner verifies the deposit and approves the application before issuing your official ZAG Agency ID.'
                          : 'Your latest ID verification status is: $_kycStatus. Agency applications are accepted only after approved adult ID verification. Open Verify Your ID, complete the steps and wait for Owner review.',
                      icon: _kycApproved ? Icons.lock_clock : Icons.verified_user_outlined,
                    ),
                    const SizedBox(height: 10),
                    if (!_kycApproved)
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HostVerificationScreen())).then((_) => _load()),
                        icon: const Icon(Icons.badge_outlined),
                        label: const Text('Open ID Verification'),
                      ),
                    FilledButton.icon(
                      onPressed: !_kycApproved || _submitting ? null : _startApplication,
                      icon: const Icon(Icons.add_business),
                      label: Text(_submitting ? 'Submitting…' : 'Apply for Official Agency'),
                    ),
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
                  if (_applications.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    const Text('APPLICATION HISTORY', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .8)),
                    for (final app in _applications)
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.business_outlined),
                          title: Text((app['proposed_name'] ?? 'Agency application').toString()),
                          subtitle: Text('Application: ${app['application_status']} • Deposit: ${app['deposit_status']} • Amount: ${app['deposit_amount']} USD'),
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
                const SizedBox(height: 14),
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
